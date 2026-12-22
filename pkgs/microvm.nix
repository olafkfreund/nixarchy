# `nixarchy vm <subcommand>` -- disposable MicroVM sandboxes, the user-scoped
# half of #221's "two halves, both wanted". No root, no rebuild:
# `~/.local/state/nixarchy/microvm/<name>/` is the whole state a VM has, and
# creating or destroying one touches nothing this repo's modules manage. The
# declarative half -- machines that autostart at boot -- is
# `programs.nixarchy.services.microvm` (modules/services/microvm.nix, #223).
#
# Its own file rather than another entry in modules/apps.nix's package list,
# same reason as pkgs/secret.nix: `checks.microvm-template` has to exercise
# the real command, not a copy of it.
#
# Two behaviours here are load-bearing, both from #221 and both asserted by
# `checks.microvm-template` rather than trusted:
#
#   * `nix build --out-link`, never `nix run`. `nix run` registers no GC
#     root, and a `nix-collect-garbage` while a guest is running takes the
#     store it is 9p-mounted on out from under it -- reads start returning
#     ENOENT for anything not already in page cache. `--out-link` is an
#     indirect root under /nix/var/nix/gcroots/auto, which is what lets `rm`
#     make the root go away simply by removing the link.
#   * A `flock` on the VM's own directory for the life of the qemu process,
#     so a second `run` of the same name refuses instead of two qemus racing
#     over the same 9p-shared hostdir.
#
# The name is never a Nix argument (#221): `run` builds ONE closure per
# template (from this flake, at the revision this system was built from) and
# launches it from inside `~/.local/state/nixarchy/microvm/<name>/` -- that
# directory, not a Nix parameter, is what makes it "alice's shell" instead of
# "bob's". modules/microvm/guest.nix reads the runtime hostname from
# `share/hostname`, the only part of that directory the guest can see (#1076).
{
  lib,
  writeShellApplication,
  writeText,
  runCommandLocal,
  bash,
  coreutils,
  git,
  gnugrep,
  gnupg,
  util-linux,
  jq,
  python3,
  dtach,
  socat,
  rsync,
  findutils,
  systemd,
  virtiofsd,
  self,
  sandboxSkillDir ? ./omarchy/skills/microvm-sandbox,
  prebuilt ? { },
  # The same templates built the way NIXPKGS_ALLOW_UNFREE=1 builds them (#2088).
  prebuiltUnfree ? { },
  variantForTest ? null,
  profileRegistry ? "/etc/nixarchy/microvm-profiles.json",
}:
let
  mcpPython = python3.withPackages (ps: [ ps.pyyaml ]);
  templates = import ../data/microvm-templates.nix;
  refusedShares = import ../data/microvm-refused-shares.nix;
  cloneExclude = ../data/microvm-clone-exclude.txt;
  # Private-key headers: PEM and OpenSSH keys, PGP private-key blocks, age.
  cloneKeyPatterns = writeText "nixarchy-clone-key-patterns" ''
    -----BEGIN ([A-Z0-9]+ )*PRIVATE KEY( BLOCK)?-----
    AGE-SECRET-KEY-
  '';

  # `self.rev` is what mkFlake.nix uses to pin the generated installer flake,
  # and it throws on a dirty tree because that pin has to survive forever on
  # an installed machine. This is not that -- unlike mkFlake.nix, this
  # package is evaluated by every ordinary `nixosModules.nixarchy` consumer,
  # including every check in this repo's own flake, so evaluation has to keep
  # working with no rev at all, dirty tree included.
  #
  # On a dirty tree there is no `self.rev`, only `self.dirtyRev`: the
  # underlying commit with "-dirty" appended, which is NOT a ref GitHub can
  # resolve -- handed to `nix build github:...` verbatim it 404s at `run`
  # time, with nix's fetch error as the only word on why. So the suffix is
  # stripped and the underlying commit pinned instead. Even a clean rev is a
  # promise rather than a guarantee -- a commit never pushed resolves no
  # better -- which is why run_vm below falls back to `main`, out loud, when
  # the pinned rev cannot be fetched. Worst case is therefore a `nix build`
  # against `main` instead of the exact commit, and the user is told so.
  # checks.microvm-template asserts both halves, on a pinned fake dirtyRev
  # rather than whatever state CI's checkout happens to be in.
  rev = lib.removeSuffix "-dirty" (self.rev or self.dirtyRev or "main");
  flakeUrl = "github:olafkfreund/nixarchy/${rev}";
  fallbackUrl = "github:olafkfreund/nixarchy/main";
  agentForwarding = runCommandLocal "microvm-agent-forwarding.py" { } ''
    substitute ${./microvm-agent-forwarding.py} "$out" --replace-fail '"gpgconf"' '"${gnupg}/bin/gpgconf"'
  '';

  metadata = writeText "microvm-metadata.py" ''
    import json
    import os
    import re
    import runpy
    import secrets
    import subprocess
    import sys
    from contextlib import ExitStack
    from pathlib import Path

    private = runpy.run_path("${./microvm-secrets.py}")
    operation, root, name, *args = sys.argv[1:]
    require = private["require"]

    def worktree(stack, root):
        require(root and os.path.isabs(root), "labeled writable shares require --worktree")
        fd = private["opened"](stack, root, private["DIRECTORY"])
        os.fchdir(fd)
        def git(*args):
            result = subprocess.run(["${git}/bin/git", "--literal-pathspecs", *args],
                env={"GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null"},
                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
            require(result.returncode == 0, "invalid Git worktree")
            return result.stdout
        path = os.fsencode(root)
        require(git("rev-parse", "--is-inside-work-tree", "--show-toplevel") == b"true\n" + path + b"\n",
                "expected the exact Git worktree root")
        entries = git("worktree", "list", "--porcelain", "-z").split(b"\0\0")
        require(any(entry.split(b"\0", 1)[0] == b"worktree " + path for entry in entries),
                "unregistered Git worktree")
        return fd

    def contained(root, source):
        require(source == os.path.realpath(source, strict=True), "writable share source changed")
        require(root and os.path.commonpath([root, source]) == root, "writable share outside selected worktree")

    try:
        with ExitStack() as stack:
            if operation == "init-mcp-owner":
                require(name in ("claude", "codex", "opencode", "pi"), "invalid client")
                path = Path(root) / "nixarchy"
                require(path.is_absolute() and ".." not in path.parts, "invalid state path")
                missing = []
                while not os.path.lexists(path):
                    missing.append(path.name)
                    path = path.parent
                parent = private["state_directory"](stack, path)
                for part in reversed(missing):
                    try:
                        os.mkdir(part, 0o700, dir_fd=parent)
                        os.fsync(parent)
                    except FileExistsError:
                        pass
                    parent = private["opened"](stack, part, private["DIRECTORY"], parent)
                    private["check_directory"](parent)
                area = private["directory"](stack, parent, "vm-mcp", create=True)
                state = private["directory"](stack, area, "owners", create=True)
                if not os.path.lexists(f"/proc/self/fd/{state}/{name}"):
                    # An unnamed inode has no incomplete or stale public name, even on interruption.
                    fd = private["opened"](stack, ".", os.O_TMPFILE | os.O_RDWR, state)
                    os.fchmod(fd, 0o600)
                    generation = secrets.token_hex(32).encode()
                    require(os.write(fd, generation) == len(generation), "short owner write")
                    os.fsync(fd)
                    try:
                        os.link(f"/proc/self/fd/{fd}", name, dst_dir_fd=state)
                        os.fsync(state)
                        os.fsync(area)
                        os.fsync(parent)
                    except FileExistsError:
                        pass
            elif operation != "select":
                state = private["state_directory"](stack, root)
            if operation == "select":
                worktree(stack, args[0])
                for source in args[1:]:
                    contained(args[0], source)
            elif operation == "lock":
                locks = private["directory"](stack, state, ".locks", create=True)
                for suffix in (".lifecycle", ".launch"):
                    fd = private["opened"](stack, name + suffix,
                        os.O_CREAT | os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, locks)
                    private["regular"](os.fstat(fd))
            elif operation in ("read-owner", "init-mcp-owner"):
                private["check_directory"](state, private=True)
                fd = private["opened"](stack, name, os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW, state)
                private["regular"](os.fstat(fd))
                if operation == "init-mcp-owner":
                    require(os.fstat(fd).st_size == 64, "invalid owner generation")
                with os.fdopen(fd, "r", encoding="utf-8", newline="", closefd=False) as stream:
                    owner = stream.read()
                require(owner and not any(c in owner for c in "\0\r\n"), "invalid launcher owner")
                private["still_named"](state, name, fd)
                if operation == "init-mcp-owner":
                    require(re.fullmatch("[0-9a-f]{64}", owner), "invalid owner generation")
                else:
                    print(json.dumps(owner))
            elif operation == "initialize":
                os.umask(0o077)
                directory = Path(root, name)
                owner = os.fsencode(args[0]).decode("utf-8")
                if owner:
                    (directory / "owner").write_text(owner, encoding="utf-8")
                if args[1]:
                    (directory / "worktree").write_bytes(os.fsencode(args[1]))
                (directory / "instance").write_text(secrets.token_hex(16), encoding="ascii")
            else:
                vm = private["opened"](stack, name, private["DIRECTORY"], state)
                private["check_directory"](vm)
                def record(key):
                    try:
                        fd = private["opened"](stack, key, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, vm)
                    except FileNotFoundError:
                        return None
                    private["check_directory"](vm, private=True)
                    private["regular"](os.fstat(fd))
                    with os.fdopen(fd, "rb", closefd=False) as f:
                        return os.fsdecode(f.read()) if key == "worktree" else f.read().decode("utf-8")

                owner, instance = record("owner"), record("instance")
                require(instance is None or re.fullmatch("[0-9a-f]{32}", instance), "invalid VM instance")
                require(owner is None or (instance and owner and not any(c in owner for c in "\0\r\n")),
                        "invalid VM owner")
                if operation == "operator-snapshot":
                    if owner:
                        print(instance, owner, sep="\n")
                elif operation in ("snapshot", "authorize"):
                    require(owner and owner == os.environ.get("NIXARCHY_VM_MCP_OWNER"), "VM owner mismatch")
                    if operation == "authorize":
                        require(args == [instance], "VM instance changed")
                    else:
                        print(instance)
                elif operation == "verify-worktree":
                    selected = record("worktree")
                    if selected or args:
                        fd = worktree(stack, selected)
                        if args:
                            source, = args
                            contained(selected, source)
                            for part in Path(source).relative_to(selected).parts:
                                fd = private["opened"](stack, part, private["DIRECTORY"], fd)
                            require(os.path.samestat(os.fstat(fd), os.fstat(7)), "writable share identity changed")
                else:
                    print(json.dumps(owner))
    except (OSError, ValueError) as error:
        sys.exit("nixarchy-vm: " + str(error))
  '';

  # One file per template plus a tab-separated index -- same shape as
  # the retired pkgs/box.nix's templateDir, and for the same reason: the script then
  # knows nothing about the catalogue beyond "read this directory", so a new
  # template is a change to data/microvm-templates.nix and nothing else.
  templateDir = runCommandLocal "nixarchy-vm-templates" { } ''
    mkdir -p $out
    cp ${
      writeText "index.tsv" (
        lib.concatMapStrings (n: "${n}\t${templates.${n}.label}\t${templates.${n}.note}\n") (
          lib.attrNames templates
        )
      )
    } $out/index.tsv
  '';
  writeRunners =
    subdir: runners:
    lib.concatStringsSep "\n" (
      lib.mapAttrsToList (
        name: runner:
        "printf '%s\\n' ${lib.escapeShellArg "${runner}"} > \"$out\"/${subdir}${lib.escapeShellArg name}"
      ) runners
    );
  prebuiltDir = runCommandLocal "nixarchy-vm-prebuilt" { } ''
    mkdir -p "$out/unfree"
    ${writeRunners "" prebuilt}
    ${writeRunners "unfree/" prebuiltUnfree}
  '';
in
writeShellApplication {
  name = "nixarchy-vm";
  passthru = { inherit agentForwarding prebuiltDir; };
  runtimeInputs = [
    coreutils
    gnugrep
    util-linux # flock
    jq # --json output, never assembled by string concatenation (#762)
    dtach # the detached console behind `run --detach` and `console`
    systemd # systemd-run --user, which owns a detached VM's runner
    virtiofsd
    socat # stop --force: QMP quit on the guest's control socket (#2121)
    rsync # the nixarchy-clone mirror of the owner's home (#2369)
    findutils # its key scan and hard-link check
  ];
  # `nix` itself is deliberately not in runtimeInputs: it is the system's
  # own nix, already first on PATH, and pinning a second copy here would be
  # a second place for its version to drift from the one everything else on
  # the machine uses.
  text = ''
        stateDir="''${XDG_STATE_HOME:-$HOME/.local/state}/nixarchy/microvm"
        templates=${templateDir}
        profileRegistry=${lib.escapeShellArg profileRegistry}
        prebuilt=${prebuiltDir}
        prebuiltUsable=${if self ? rev then "true" else "false"}
        flakeUrl=${lib.escapeShellArg flakeUrl}
        fallbackUrl=${lib.escapeShellArg fallbackUrl}
        unset NIXARCHY_VM_LAUNCH_DIR snapshot_fd
        forward=(${python3}/bin/python3 -I ${agentForwarding})
        lanes=()
        sshLane=""
        gpgLane=""
        credential_refs=()

        template_rows() {
          cat "$templates/index.tsv"
          if [ -f "$profileRegistry" ]; then
            jq -r 'keys[] | [., ., "Host profile"] | @tsv' "$profileRegistry"
          fi
        }

        list_templates() {
          if [ "''${1:-}" = --json ]; then
            template_rows | jq -R -s 'split("\n") | map(select(length > 0) | split("\t") | {name: .[0], label: .[1], note: .[2]})'
            return
          fi
          echo "Templates:"
          template_rows | while IFS=$'\t' read -r name label note; do
            printf '  %-10s %s\n' "$name" "$label"
            printf '  %-10s   %s\n' "" "$note"
          done
        }

        builtin_template() {
          local candidate rest
          while IFS=$'\t' read -r candidate rest; do
            [ "$candidate" != "$1" ] || return 0
          done < "$templates/index.tsv"
          return 1
        }

        profile_exists() {
          [ -f "$profileRegistry" ] && jq -e --arg name "$1" 'has($name)' "$profileRegistry" >/dev/null
        }

        template_exists() {
          builtin_template "$1" || profile_exists "$1"
        }

        # KVM present and writable -> the real thing. Absent or not (yet) writable
        # -> the -tcg (software CPU) variant, which is slower but boots anywhere,
        # including nixarchy running inside a VM without nested virtualisation.
        # Preflight rather than letting qemu fail: its own message for a missing
        # /dev/kvm ("Could not access KVM kernel module: No such file or
        # directory") reads like a broken install, not an unavailable feature.
        variant() {
          # Sandbox fixtures force the variant without depending on /dev/kvm.
          ${lib.optionalString (variantForTest != null) ''
            local forcedVariant=${lib.escapeShellArg variantForTest}
            if [ -n "$forcedVariant" ]; then echo "$forcedVariant"; return; fi
          ''}
          if [ ! -e /dev/kvm ]; then
            cat >&2 <<'EOF'
    nixarchy-vm: /dev/kvm does not exist on this machine.

    Either virtualisation is off in firmware (Intel VT-x / AMD-V), or this is
    itself a VM without nested virtualisation exposed to it. Falling back to
    the software-emulated CPU runner, which works here but is slower.
    EOF
            echo "tcg"
            return
          fi
          if [ ! -w /dev/kvm ]; then
            cat >&2 <<'EOF'
    nixarchy-vm: /dev/kvm exists but is not writable by you.

    You were likely just added to the kvm group -- group membership is read at
    login, so this needs a logout/login (or reboot) to take effect. Falling
    back to the software-emulated CPU runner for this run.
    EOF
            echo "tcg"
            return
          fi
          echo "kvm"
        }

        # Whether anything holds the VM's lock: a runner, or a detach mid-build.
        lock_held() {
          [ -e "$1/.lock" ] || return 1
          exec 8<>"$1/.lock"
          if flock -s -n 8; then
            exec 8>&-
            return 1
          fi
          exec 8>&-
          return 0
        }

        # A detached VM's unit, from its start until its runner takes the
        # lock. The lock cannot be handed to it (systemd-run inherits no fd),
        # so the unit itself covers that gap for everything that refuses.
        unit_busy() {
          case "$(systemctl --user is-active "nixarchy-vm-$(basename -- "$1")" 2>/dev/null)" in
            active|activating|reloading) return 0 ;;
          esac
          return 1
        }

        # "running" or "stopped": the lock, or a unit about to take it.
        vm_status() {
          if lock_held "$1" || unit_busy "$1"; then
            echo running
          else
            echo stopped
          fi
        }

        secret_state() {
          ${python3}/bin/python3 -I ${./microvm-secrets.py} "$stateDir" "$@"
        }

        secret_cmd() {
          case "''${1:-}" in
            import)
              local LC_ALL=C
              [[ $# -ge 4 && $3 =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || share_error "expected secret import VM NAME (--stdin | --op FIELD | --agenix PATH)"
              ;;
            list|clear) [[ $# == 2 ]] || share_error "expected secret $1 VM" ;;
            *) share_error "expected secret import, list or clear" ;;
          esac
          validate_name "$2"
          secret_state "$@"
        }

        lifecycle_lock() {
          # The helper checks ancestors and opens the persistent lock without following links.
          # Only the owner can replace the checked entry before this shell opens it.
          ${python3}/bin/python3 -I ${metadata} lock "$stateDir" "$1" || return 1
          exec 5<"$stateDir/.locks/$1.lifecycle" || return 1
          shift
          flock "$@" 5
        }

        vm_owner() {
          ${python3}/bin/python3 -I ${metadata} owner "$stateDir" "$1"
        }

        list_vms() {
          local shares secrets forwarding timing owner_json
          local -a dirs=("$stateDir"/*/)
          # Fields are only ever added: nixarchy.microvm reads this (#762).
          if [ "''${1:-}" = --json ]; then
            for dir in "''${dirs[@]}"; do
              [ -d "$dir" ] || continue
              dir=''${dir%/}
              lifecycle_lock "''${dir##*/}"
              [ -d "$dir" ] || continue
              owner_json=$(vm_owner "''${dir##*/}") || return 1
              forwarding=$(cd -- "$dir" && "''${forward[@]}" list) || forwarding='[]'
              secrets=$(secret_state list "''${dir##*/}" | jq -Rs 'split("\n") | map(select(length > 0))') || return 1
              shares='[]'
              if [ -f "$dir/work" ]; then
                shares=$(jq -Rs 'split("\n") | map(select(length > 0) | split("\t") | {host: .[1], guest: .[2], mode: .[3]})' < "$dir/work")
              fi
              timing=$(jq -cse 'select(length == 1) | .[0] | objects' "$dir/timing" 2>/dev/null) || timing=null
              jq -n --arg name "$(basename "$dir")" \
                --arg template "$(cat "$dir/template" 2>/dev/null || echo "?")" \
                --argjson running "$([ "$(vm_status "$dir")" = running ] && echo true || echo false)" \
                --arg dir "$dir" --argjson owner "$owner_json" --argjson forwarding "$forwarding" \
                --argjson shares "$shares" --argjson secrets "$secrets" --argjson timing "$timing" \
                '{name: $name, owner: $owner, template: $template, running: $running, dir: $dir, shares: $shares, secrets: $secrets, forwarding: $forwarding, timing: $timing}'
              exec 5<&-
            done | jq -s .
            return
          fi
          if [ ! -d "''${dirs[0]}" ]; then
            echo "No VMs yet. 'nixarchy vm create <name>' to make one."
            return
          fi
          echo "VMs:"
          for dir in "''${dirs[@]}"; do
            [ -d "$dir" ] || continue
            name=$(basename "$dir")
            lifecycle_lock "$name"
            [ -d "$dir" ] || continue
            vm_owner "$name" >/dev/null
            secrets=$(secret_state list "$name" | paste -sd, -) || return 1
            tmpl=$(cat "$dir/template" 2>/dev/null || echo "?")
            status=$(vm_status "$dir")
            forwarding=$(cd -- "$dir" && "''${forward[@]}" list | jq -r 'join(",")') || forwarding=
            printf '  %-16s template=%-10s %s%s%s\n' "$name" "$tmpl" "$status" "''${secrets:+ secrets=$secrets}" "''${forwarding:+ forwarding=$forwarding}"
            exec 5<&-
          done
        }

        validate_name() {
          local LC_ALL=C
          case "$1" in
            *[!a-zA-Z0-9_-]*|"") ;;
            [a-zA-Z]*) return 0 ;;
            *)
              if [ "''${2:-}" = true ]; then return 0; fi
              # An old-rule name with a VM behind it: say how to remove it (#2036).
              # The first branch has ruled out '/', '.' and empty, so the path is safe.
              if [ -d "$stateDir/$1" ]; then
                echo "nixarchy-vm: name must begin with an ASCII letter and contain only ASCII letters, digits, '-' or '_'." >&2
                echo "  '$1' was named under the old rule: 'nixarchy vm rm -- $1' removes it; create it again with a name that starts with a letter." >&2
                vols=""
                for f in "$stateDir/$1"/*.img; do
                  [ -e "$f" ] || continue
                  vols="''${vols:+$vols, }''${f##*/}"
                done
                if [ -n "$vols" ]; then
                  echo "  It has volumes ($vols): 'rm' deletes them, so copy out what you need first." >&2
                fi
                exit 1
              fi
              ;;
          esac
          echo "nixarchy-vm: name must begin with an ASCII letter and contain only ASCII letters, digits, '-' or '_'." >&2
          exit 1
        }

        share_error() {
          printf 'nixarchy-vm: %s\n' "$*" >&2
          exit 1
        }

        # Keep the component boundary checks and messages in sync with refusedShare.
        check_share_source() {
          local source=$1 home suffix protectedPath entry
          home=$(realpath -m -- "$HOME")
          ${lib.optionalString (builtins.elem "" refusedShares.home) ''
            [ "$source" != "$home" ] || share_error "share source is a home directory: $source"
          ''}
          local -a protected=(${lib.escapeShellArgs refusedShares.absolute} "$stateDir")
          for suffix in ${
            lib.escapeShellArgs (builtins.filter (entry: entry != "") refusedShares.home)
          }; do
            protected+=("''${home%/}/$suffix")
          done
          for protectedPath in "''${protected[@]}"; do
            for entry in "$protectedPath" "$(realpath -m -- "$protectedPath")"; do
              if [[ $source == "$entry" || $source == "''${entry%/}/"* || $entry == "''${source%/}/"* ]]; then
                share_error "share source $source overlaps protected path $entry"
              fi
            done
          done
        }

        # An old or redirected VM can have private state outside the lexical root.
        check_private_overlap() {
          local source private resolved
          IFS= read -r -d "" source < <(realpath -ez -- "$1") || share_error "invalid share directory"
          for private in "$stateDir"/*/secrets "$stateDir"/*/home "$stateDir"/*/.launch-* "$stateDir"/.snapshots "$stateDir"/.snapshots/*; do
            [ -e "$private" ] || [ -L "$private" ] || continue
            IFS= read -r -d "" resolved < <(realpath -mz -- "$private") || share_error "invalid private path"
            if [[ $source == "$resolved" || $source == "''${resolved%/}/"* || $resolved == "''${source%/}/"* ]]; then
              share_error "share overlaps private VM state"
            fi
          done
        }

        runner_capability() {
          if [ "$(cat "$dir/current/share/microvm/virtiofs/secrets/socket" 2>/dev/null)" = secrets.sock ]; then
            echo current
          else
            echo legacy
          fi
        }

        check_guest_path() {
          local LC_ALL=C target=$1 normalized protected
          [[ $target =~ ^/[A-Za-z0-9._/-]*$ && ! $target =~ (^|/)\.\.(/|$) ]] ||
            share_error "bad guest path: $target"
          # Only the guest mount unit can resolve guest symlinks.
          normalized=$(realpath -ms -- "$target")
          for protected in /nix /mnt/host /mnt/.work /mnt/.share /proc /sys /dev /run /etc; do
            if [[ $normalized == "$protected" || $normalized == "$protected/"* || $protected == "''${normalized%/}/"* ]]; then
              share_error "refused guest path: $target"
            fi
          done
        }

        # Printed to stdout by create and set-template into nixarchy-clone, so
        # MCP create returns it too (#2369). Choosing the template is the opt-in.
        clone_notice() {
          cat <<NOTICE
    '$1' is a nixarchy-clone: every launch copies your home into this VM's state.
      Left out: Documents, the llm-index database, VM state, private ssh and gpg
      keys, password stores and caches. Add your own exclusions, one path per
      line, to ~/.config/nixarchy/clone-exclude.
      Copied as they are: browser sessions and plain-text tokens (gh, cloud CLIs,
      .netrc, .git-credentials). A session or token used or refreshed in the VM
      stays valid after it stops; revoke it at its provider to end it.
      ssh and gpg agents are forwarded by default (--no-ssh-agent, --no-gpg-agent).
      Connect an MCP client with: nixarchy vm mcp-connect $1
    NOTICE
          clone_env_notes
        }

        create_vm() {
          name="''${1?usage: nixarchy vm create <name> [--template t] [--owner agent-id] [--worktree root] [--share host:guest[:ro|:rw]]}"
          shift
          template=shell
          local spec host guest mode count=0 owner="" selected=""
          local -a shares=() writable=()
          validate_name "$name"
          [ "''${#name}" -le 40 ] || share_error "name must be at most 40 characters."
          while [ $# -gt 0 ]; do
            case "$1" in
              --worktree)
                [[ -z $selected && -n ''${2:-} ]] || share_error "--worktree requires one existing directory"
                IFS= read -r -d "" selected < <(realpath -ez -- "$2") ||
                  share_error "--worktree requires one existing directory"
                shift 2
                ;;
              --owner)
                [[ -z $owner && -n ''${2:-} && $2 != *[$'\r\n']* ]] || share_error "--owner requires one nonempty single-line label"
                owner=$2
                shift 2
                ;;
              --template)
                template="''${2:?--template needs a value}"
                shift 2
                ;;
              --share)
                [ "$count" -lt 4 ] || share_error "at most four --share options are allowed."
                spec="''${2:?--share needs host:guest[:ro|:rw]}"
                [[ $spec == *:* ]] || share_error "--share needs host:guest[:ro|:rw]."
                host=''${spec%%:*}
                guest=''${spec#*:}
                mode=ro
                if [[ $guest == *:* ]]; then
                  mode=''${guest#*:}
                  guest=''${guest%%:*}
                fi
                [[ $mode == ro || $mode == rw ]] || share_error "bad share mode: $mode"
                check_guest_path "$guest"
                [[ -n $host && $host != *[$'\t\n']* ]] || share_error "bad share source: $host"
                case $host in
                  \~/*) host="$HOME/''${host:2}" ;;
                esac
                if ! IFS= read -r -d "" host < <(realpath -ez -- "$host") || [ ! -d "$host" ]; then
                  share_error "share source must be an existing directory: ''${spec%%:*}"
                fi
                [[ $host != *[$'\t\n']* ]] || share_error "bad share source: $host"
                check_share_source "$host"
                if [ "$mode" = rw ]; then writable+=("$host"); fi
                shares+=("work$count"$'\t'"$host"$'\t'"$guest"$'\t'"$mode")
                count=$((count + 1))
                shift 2
                ;;
              *)
                echo "nixarchy-vm: unknown argument '$1'" >&2
                exit 1
                ;;
            esac
          done

          if [[ -n $selected || ( -n $owner && ''${#writable[@]} -gt 0 ) ]]; then
            [ -n "$selected" ] || share_error "labeled writable shares require --worktree"
            ${python3}/bin/python3 -I ${metadata} select "$stateDir" . "$selected" "''${writable[@]}"
          fi

          if ! template_exists "$template"; then
            echo "nixarchy-vm: no template '$template'." >&2
            list_templates >&2
            exit 1
          fi
          if [ "$template" = nixarchy-clone ]; then
            for spec in "''${shares[@]}"; do
              IFS=$'\t' read -r _ host guest _ <<<"$spec"
              clone_check_guest_path "$guest"
              clone_check_share_source "$host"
            done
          fi

          dir="$stateDir/$name"
          (umask 077; mkdir -p -- "$stateDir")
          lifecycle_lock "$name"
          if [ -e "$dir" ] || [ -L "$dir" ]; then
            echo "nixarchy-vm: '$name' already exists." >&2
            exit 1
          fi

          pending_root=$(mktemp -d -- "$stateDir/.create.XXXXXXXXXX")
          trap 'rm -rf -- "$pending_root"' EXIT
          pending="$pending_root/$name"
          mkdir -m 700 "$pending"
          local i
          for ((i=0; i<''${#credential_refs[@]}; i+=3)); do
            stateDir="$pending_root" secret_cmd import "$name" "''${credential_refs[@]:i:3}"
          done
          mkdir "$pending/share" "$pending/policy"
          printf '%s\n' "$template" > "$pending/template"
          printf '%s\n' "$name" > "$pending/share/hostname"
          if [ "$count" -gt 0 ]; then
            printf '%s\n' "''${shares[@]}" > "$pending/work"
          fi
          ${python3}/bin/python3 -I ${metadata} initialize "$pending_root" "$name" "$owner" "$selected"
          mv -T -- "$pending" "$dir"
          rm -rf -- "$pending_root"
          trap - EXIT

          echo "Created '$name' from the '$template' template."
          echo "  nixarchy vm run $name"
          if [ "$template" = nixarchy-clone ]; then clone_notice "$name"; fi
        }

        need_vm() {
          local locking=$1
          shift
          name="''${2?$1}"
          validate_name "$name"
          if [ "$locking" = locked ]; then lifecycle_lock "$name"; fi
          dir="$stateDir/$name"
          if [ ! -d "$dir" ]; then
            echo "nixarchy-vm: no VM named '$name'. 'nixarchy vm create $name' first." >&2
            exit 1
          fi
        }

        build_vm() {
          local vmVariant runner runnerFile
          template=$(cat "$dir/template")
          vmVariant=$(variant)
          if ! builtin_template "$template"; then
            profile_exists "$template" || share_error "no template '$template'."
            runner=$(jq -er --arg name "$template" --arg variant "$vmVariant" '.[$name][$variant] | strings' "$profileRegistry") ||
              share_error "profile '$template' has no $vmVariant runner."
            [[ $runner == /nix/store/* && -f $runner/bin/microvm-run && -x $runner/bin/microvm-run ]] ||
              share_error "profile '$template' has an unusable $vmVariant runner."
            if ! nix-store --realise "$runner" --add-root "$dir/current" >/dev/null ||
              [[ $(readlink -- "$dir/current") != "$runner" ]]; then
              share_error "could not root the $vmVariant runner for profile '$template'."
            fi
            buildSource=prebuilt
            return
          fi
          attr="microvm-$template"
          [ "$vmVariant" = tcg ] && attr="$attr-tcg"

          buildSource=flake
          # An unfree run differs (agent-claude gains claude-code), so it takes
          # the runner prebuilt with unfree allowed, or the flake when there is none.
          runnerFile=$prebuilt/$template
          [ -n "''${NIXPKGS_ALLOW_UNFREE:-}" ] && runnerFile=$prebuilt/unfree/$template
          if [ "$vmVariant" != tcg ] &&
            [ "$prebuiltUsable" = true ] && [ -f "$runnerFile" ] &&
            runner=$(cat "$runnerFile") && nix build "$runner" --out-link "$dir/current"; then
            buildSource=prebuilt
            return 0
          fi

          # Never `nix run`: see the header comment on why that would leave this
          # guest's store share unprotected from garbage collection.
          #
          # The pinned rev is this system's own commit, but only a commit
          # GitHub actually has can be fetched -- a dirty checkout's stripped
          # rev and an unpushed local commit both fail here. Falling back to
          # main, with a word about it, beats nix's bare fetch error, which
          # says nothing a user can act on.
          #
          # A pure `nix build github:...` cannot see this system's
          # allowUnfree, and nixpkgs' own override for that case
          # (NIXPKGS_ALLOW_UNFREE=1) is read by getEnv, which pure
          # evaluation returns empty. So the variable buys --impure, and
          # nothing else does: the runner then differs from the public one
          # by exactly the unfree packages a template probes for
          # (modules/microvm/templates/agent-claude.nix), and is built here.
          if ! nix build ''${NIXPKGS_ALLOW_UNFREE:+--impure} "$flakeUrl#$attr" --out-link "$dir/current"; then
            [ "$flakeUrl" != "$fallbackUrl" ] || exit 1
            echo "nixarchy-vm: could not build $flakeUrl#$attr." >&2
            echo "This machine was built from a commit GitHub does not have" >&2
            echo "(a dirty checkout, or one never pushed). Falling back to" >&2
            echo "$fallbackUrl -- the template may differ from the commit" >&2
            echo "this system was built from." >&2
            nix build ''${NIXPKGS_ALLOW_UNFREE:+--impure} "$fallbackUrl#$attr" --out-link "$dir/current"
          fi
        }

        # Held for the life of the launcher and inherited by the runner.
        # A second `run` of the same name hits this while the
        # first is still up, and refuses instead of two qemus racing over one
        # 9p share and one volume image.
        flock_vm() {
          local fd=$1
          shift
          if ! flock "$@" "$fd"; then
            echo "nixarchy-vm: '$name' is already running." >&2
            exit 1
          fi
        }

        # Try the actual mutation lock. On contention, pin its inode, drop
        # lifecycle for the bounded wait, then retry once in lifecycle-first order.
        with_runner_slot() {
          [[ ! -L $dir ]] || share_error "refusing redirected VM directory"
          [[ ! -L $dir/.lock && ( ! -e $dir/.lock || -f $dir/.lock ) ]] || share_error "invalid VM lock"
          if "$@"; then return; fi
          exec 8<"$dir/.lock"
          exec 5<&-
          flock_vm 8 -w 2
          flock -u 8
          lifecycle_lock "$name"
          [[ /proc/self/fd/8 -ef "$dir/.lock" ]] || share_error "VM changed while waiting for runner lock"
          exec 8<&-
          if ! "$@"; then
            echo "nixarchy-vm: '$name' is already running." >&2
            exit 1
          fi
        }

        lock_stopped_vm() {
          exec 9<>"$dir/.lock" || exit 1
          lock_stopped_fd 9 >/dev/null
        }

        lock_stopped_fd() {
          flock -n -E 75 "$1" || {
            [ "$?" -eq 75 ] || exit 1
            echo busy
            return 1
          }
          # A detached unit may have become active just before lock acquisition.
          if unit_busy "$dir"; then
            echo "nixarchy-vm: '$name' is already running -- 'nixarchy vm stop $name' first." >&2
            exit 1
          fi
        }

        stop_share_processes() {
          trap "" INT TERM
          if [ -n "$runner_pid" ]; then
            kill "$runner_pid" 2>/dev/null || true
          fi
          if [ "''${#daemon_pids[@]}" -gt 0 ]; then
            kill "''${daemon_pids[@]}" 2>/dev/null || true
            wait "''${daemon_pids[@]}" 2>/dev/null || true
          fi
          if [ -n "$runner_pid" ]; then
            wait "$runner_pid" 2>/dev/null || true
          fi
          clone_release
          if [[ -n ''${serving_dir:-} ]]; then rm -rf -- "$serving_dir"; fi
          if [ -n "$snapshot_id" ]; then
            exec 9>&-
            secret_state finish "$name" "$snapshot_id" || exit 1
          fi
        }

        launch_signal() {
          # Record the process before the EXIT trap can run.
          if [ "$spawning" = 1 ]; then deferred_status=$1; else exit "$1"; fi
        }

        finish_spawn() {
          spawning=0
          [ "$deferred_status" = 0 ] || exit "$deferred_status"
        }

        start_share_daemons() {
          unshare --user true || share_error "work shares require unprivileged user namespaces."
          local slot source target mode extra fd path uid gid pid
          local -a slots=(work{0..3})
          local -A sources=() modes=()
          local -a manifest=() flags=()
          if [ -f work ]; then
            while IFS=$'\t' read -r slot source target mode extra || [ -n "$slot" ]; do
              [[ $slot == work[0-3] && $source == /* && -z $extra && ( $mode == ro || $mode == rw ) ]] ||
                share_error "invalid share record for '$slot'."
              [ -z "''${sources[$slot]+defined}" ] || share_error "duplicate share slot: $slot"
              check_guest_path "$target"
              sources[$slot]=$source
              modes[$slot]=$mode
              manifest+=("$slot $target $mode")
            done < work
          fi

          if [[ $launch_owner != null ]]; then
            for slot in "''${slots[@]}"; do
              [[ ''${modes[$slot]:-ro} == rw ]] || continue
              source=''${sources[$slot]}
              exec {fd}<"$source/."
              ${python3}/bin/python3 -I ${metadata} verify-worktree "$stateDir" "$name" "$source" 7<&"$fd"
              ${python3}/bin/python3 -I ${./microvm-secrets.py} verify-source "$source" 8<&"$fd"
              check_share_source "$source"
              check_private_overlap "$source"
              exec {fd}<&-
            done
          fi
          mkdir -p work-empty
          uid=$(id -u)
          gid=$(id -g)
          if [ -n "$snapshot_id" ]; then slots+=(secrets); fi
          # nixarchy-clone: the mirror, read-only on its own tag (#2369).
          if [ -f current/share/microvm/virtiofs/clone-home/socket ]; then slots+=(clone-home); fi
          for slot in "''${slots[@]}"; do
            rm -f -- "$slot.sock"
            source=''${sources[$slot]:-"$PWD/work-empty"}
            flags=(--readonly)
            if [ "''${modes[$slot]:-ro}" = rw ]; then
              flags=()
            fi
            if [ "$slot" = secrets ]; then source="$stateDir/.snapshots/$name/export"; fi
            if [ "$slot" = clone-home ]; then source="$PWD/home"; fi
            if ! exec {fd}<"$source/."; then
              share_error "share source must be an existing directory: $source"
            fi
            if ! IFS= read -r -d "" path < <(realpath -ez -- "/proc/self/fd/$fd") || [ "$path" != "$source" ]; then
              share_error "share source changed since create: $source"
            fi
            if [ "$slot" != secrets ] && [ "$slot" != clone-home ]; then
              ${python3}/bin/python3 -I ${./microvm-secrets.py} verify-source "$path" 8<&"$fd"
              check_private_overlap "$path"
              if [ -n "''${sources[$slot]+defined}" ]; then check_share_source "$path"; fi
            fi
            # Map the caller to namespace root for setup, then present it as dev in the guest.
            flags+=(--shared-dir="$path" --socket-path="$slot.sock" --sandbox=namespace
              --uid-map=":0:$uid:1:" --gid-map=":0:$gid:1:"
              --translate-uid=map:1000:0:1 --translate-gid=map:100:0:1)
            spawning=1
            if [ "$slot" = secrets ]; then
              ${python3}/bin/python3 -I ${./microvm-secrets.py} export "$path" "$snapshot_id" \
                ${virtiofsd}/bin/virtiofsd "''${flags[@]}" 7<&"$fd" {fd}<&- 9>&- &
            elif [[ $launch_owner != null && ''${modes[$slot]:-ro} == rw ]]; then
              ${python3}/bin/python3 -I ${metadata} verify-worktree "$stateDir" "$name" "$source" 7<&"$fd"
              # shellcheck disable=SC2016 # Expanded in the private mount namespace.
              ${util-linux}/bin/unshare --user --map-root-user --mount --propagation private ${bash}/bin/bash -euc '
                exec 6<"$1/."
                [[ /proc/self/fd/6 -ef /proc/self/fd/7 ]] || { echo "writable share identity changed" >&2; exit 1; }
                ${util-linux}/bin/mount --no-canonicalize --bind /proc/self/fd/6 "$2"
                exec 6<&- 7<&-
                exec ${virtiofsd}/bin/virtiofsd --shared-dir="$2" --socket-path="$3.sock" --sandbox=namespace \
                  --translate-uid=map:1000:0:1 --translate-gid=map:100:0:1
              ' _ "$source" "$serving_dir/pin" "$slot" 7<&"$fd" {fd}<&- 9>&- &
            else
              virtiofsd "''${flags[@]}" {fd}<&- 9>&- &
            fi
            pid=$!
            daemon_pids+=("$pid")
            exec {fd}<&-
            finish_spawn
            for _ in {1..50}; do
              [ ! -S "$slot.sock" ] || break
              kill -0 "$pid" 2>/dev/null || share_error "virtiofsd exited while starting $slot."
              sleep 0.1
            done
            if [ ! -S "$slot.sock" ] || ! kill -0 "$pid" 2>/dev/null; then
              share_error "virtiofsd did not start for $slot."
            fi
          done

          if [ -n "$snapshot_id" ]; then secret_state leased "$name" "$snapshot_id"; fi

          # The previous guest could have planted a symlink at this path (#1076).
          rm -f "$exchange/work"
          if [ "''${#manifest[@]}" -gt 0 ]; then
            printf '%s\n' "''${manifest[@]}" > "$exchange/work"
          fi
        }

        exec_vm() {
          # The guest sees share/ only (#1076); made here too, for VMs created before it.
          local launch_owner exchange serving_dir=""
          local -a runner=(./current/bin/microvm-run)
          launch_owner=$(vm_owner "$name") || exit 1
          exchange="$dir/share"
          snapshot_id=
          daemon_pids=()
          runner_pid=
          spawning=1
          deferred_status=0
          trap stop_share_processes EXIT
          trap 'launch_signal 130' INT
          trap 'launch_signal 143' TERM
          local -a prepare_args
          prepare_args=("$(runner_capability)")
          if [ "''${prepare_args[0]}" = current ] && [ "$(cat "$dir/template")" = nixarchy-clone ]; then
            prepare_args+=(clone)
          fi
          snapshot_id=$(secret_state prepare "$name" "''${prepare_args[@]}") || exit 1
          if [ -n "''${snapshot_fd:-}" ]; then
            printf '%s\n' "$snapshot_id" >&"$snapshot_fd"
            exec {snapshot_fd}>&-
          fi
          finish_spawn
          [ ! -L "$dir/share" ] || share_error "refusing redirected staging directory"
          mkdir -p "$dir/share"
          check_private_overlap "$dir/share"
          if [ -L "$dir/policy" ]; then
            echo "nixarchy-vm: '$dir/policy' is a symlink; refusing to share it." >&2
            exit 1
          fi
          mkdir -p "$dir/policy"
          check_private_overlap "$dir/policy"
          if [ -e "$dir/share/allow-hosts" ]; then
            echo "nixarchy-vm: ignoring legacy '$dir/share/allow-hosts'; copy reviewed entries to '$dir/policy/allow-hosts' on the host." >&2
          fi
          if [[ $launch_owner != null ]]; then
            ${python3}/bin/python3 -I ${metadata} verify-worktree "$stateDir" "$name"
            serving_dir=$(mktemp -d -- "$dir/.serving.XXXXXXXXXX")
            exchange="$serving_dir/metadata"
            mkdir -- "$exchange" "$serving_dir/pin"
            # The runner (including older prebuilt runners) resolves its 9p source as ./share.
            # shellcheck disable=SC2016 # Expanded in the private mount namespace.
            runner=(${util-linux}/bin/unshare --user --map-current-user --keep-caps --mount --propagation private ${bash}/bin/bash -euc '
              ${util-linux}/bin/mount --bind "$1" share
              ${util-linux}/bin/mount -o remount,bind,ro share
              exec ${util-linux}/bin/setpriv --bounding-set=-all --inh-caps=-all --ambient-caps=-all ./current/bin/microvm-run
            ' _ "$exchange")
          fi
          # #1076: rm first -- a previous guest could have planted
          # share/hostname as a symlink (no security_model on the 9p share),
          # and we hold the flock here, so there is no race to overwrite it.
          rm -f "$exchange/hostname"
          echo "$name" > "$exchange/hostname"
          cd -P -- "$dir"
          if [ ! -f current/share/microvm/virtiofs/work0/socket ]; then
            [ ! -f work ] || share_error "this runner does not support work shares."
            [ -z "$snapshot_id" ] || share_error "incomplete runner; rebuild the disposable runner"
            if [[ $launch_owner == null ]]; then exec ./current/bin/microvm-run; fi
          else
            start_share_daemons
          fi
          spawning=1
          env --default-signal=INT,QUIT "''${runner[@]}" <&0 &
          runner_pid=$!
          finish_spawn
          local status=0
          wait "$runner_pid" || status=$?
          runner_pid=
          exit "$status"
        }

        write_timing() {
          local timingFile
          timingFile=$(mktemp -- "$dir/.timing.XXXXXX") || return 0
          if ! jq -n --argjson build_ms "$1" --argjson start_ms "$2" --arg source "$3" --argjson at "$4" \
            '{$build_ms, $start_ms, $source, $at}' > "$timingFile" || ! mv -fT -- "$timingFile" "$dir/timing"; then
            rm -f -- "$timingFile" || true
          fi
        }

        run_vm() {
          local t0 t1 buildSource
          need_vm locked "usage: nixarchy vm run [--detach] <name>" "$@"
          apply_lanes
          vm_owner "$name" >/dev/null
          with_runner_slot lock_stopped_vm
          launch_gate
          exec 5<&-
          t0=$(date +%s%N)
          build_vm
          t1=$(date +%s%N)
          write_timing "$(((t1 - t0) / 1000000))" null "$buildSource" "$((t1 / 1000000000))"
          if supervised_launch; then forward_launch attached; fi
          exec 6<&-
          exec_vm
        }

        command_capable() {
          ${python3}/bin/python3 -IB ${./microvm-commands.py} capable "$dir/current"
        }

        supervised_launch() {
          # A clone's token and GC roots are the supervisor's to remove (#2369).
          if command_capable || [ "$(cat "$dir/template")" = nixarchy-clone ]; then
            return 0
          fi
          exec 7<"$stateDir/.locks/$name.launch"
          flock 7 || exit 1
          if [ ! -s "$dir/.generation" ]; then echo unsupported > "$dir/.generation" || exit 1; fi
          exec 7<&-
          (( ''${#lanes[@]} ))
        }

        forward_launch() {
          local cli
          cli=$(readlink -f "$0")
          cd -P -- "$dir"
          exec "''${forward[@]}" "$1" "$cli" "''${lanes[@]}"
        }

        # ---- nixarchy-clone: the host mirror of the owner's home (#2369) ----
        # Every rule clone_prepare generates goes through one escaper: rsync
        # reads `\` as an escape only in a pattern that has a wildcard.
        clone_rule_path() {
          local p=$1
          if [[ $p == *[*?[]* ]]; then
            p=''${p//\\/\\\\}
            p=''${p//\*/\\*}
            p=''${p//\?/\\?}
            p=''${p//\[/\\[}
          fi
          printf '%s' "$p"
        }

        # Resolve a path while keeping any trailing line break, and refuse one:
        # command substitution would otherwise drop a trailing newline and name
        # a different path in the rsync filter or privacy list.
        clone_realpath() {
          local rp
          rp=$(realpath -m -- "$1" && printf x) || exit 1
          rp=''${rp%x}
          rp=''${rp%$'\n'}
          if [[ $rp == *[$'\n\r']* ]]; then
            share_error "a path to leave out has a line break in its name: $rp"
          fi
          printf '%s\n' "$rp"
        }

        # Unresolved $HOME when it is a /home/<user> path the guest can link,
        # else a valid NIXARCHY_VM_CLONE_OWNER_HOME, else nothing.
        clone_owner_home() {
          local re='^/home/[a-z_][a-z0-9_-]{0,31}$'
          if [[ $HOME =~ $re ]]; then
            printf '%s' "$HOME"
          elif [[ ''${NIXARCHY_VM_CLONE_OWNER_HOME:-} =~ $re ]]; then
            printf '%s' "$NIXARCHY_VM_CLONE_OWNER_HOME"
          fi
        }

        # The owner's home-manager user profile. /etc/profiles always wins; the
        # override is read only when it is absent (the test sandboxes have none).
        clone_user_profile() {
          local user=''${USER:-$(id -un)} p
          if [ -e "/etc/profiles/per-user/$user" ]; then
            realpath -e -- "/etc/profiles/per-user/$user"
          elif [ -n "''${NIXARCHY_VM_CLONE_USER_PROFILE:-}" ]; then
            p=$(realpath -e -- "$NIXARCHY_VM_CLONE_USER_PROFILE") || share_error "NIXARCHY_VM_CLONE_USER_PROFILE does not exist."
            [[ $p =~ ^/nix/store/[a-z0-9]{32}-[^/]+$ ]] || share_error "NIXARCHY_VM_CLONE_USER_PROFILE is not a store path: $p"
            printf '%s\n' "$p"
          fi
        }

        clone_env_notes() {
          local home got m
          local -a named=()
          home=$(clone_realpath "$HOME") || exit 1
          got=$(clone_mount_points) || exit 1
          while IFS= read -r m; do
            if [[ $m == "$home/"* ]]; then named+=("''${m#"$home/"}"); fi
          done <<<"$got"
          if ((''${#named[@]})); then
            echo "  Mount points under your home are not copied: ''${named[*]}"
          fi
          if [ -z "$(clone_owner_home)" ]; then
            echo "  Your home ($HOME) is not /home/<user>: absolute paths under it in your configuration will not resolve in the guest."
          fi
          got=$(clone_user_profile) || exit 1
          if [ -z "$got" ]; then
            echo "  No home-manager user profile at /etc/profiles/per-user/''${USER:-$(id -un)}: your own programs will not be on the guest's PATH."
          fi
        }

        # Mount points, decoded from findmnt's \xNN escapes, one per line.
        # A name with a line break cannot be one line here or in the rsync
        # filter, so it refuses rather than splitting into two wrong paths.
        clone_mount_points() {
          local t got
          got=$(findmnt -rn -o TARGET) || share_error "cannot list mount points."
          while IFS= read -r t; do
            if [[ $t == *'\x0a'* || $t == *'\x0d'* ]]; then
              share_error "a mount point has a line break in its name, so it cannot be left out reliably: $t"
            fi
            printf '%b\n' "$t"
          done <<<"$got"
        }

        # The backing location of an existing path: its device and the path
        # inside that filesystem (FSROOT joined with the part below TARGET).
        # A bind mount keeps its own pathname under realpath; this does not.
        clone_backing() {
          local got majmin target fsroot rel loc
          got=$(findmnt -n -r -o MAJ:MIN,TARGET,FSROOT -T "$1") || share_error "cannot read the mount of $1"
          read -r majmin target fsroot <<<"$got"
          target=$(printf '%b' "$target")
          fsroot=$(printf '%b' "$fsroot")
          if [ "$target" = / ]; then rel=$1; else rel=''${1#"$target"}; fi
          loc=''${fsroot%/}$rel
          printf '%s\t%s\n' "$majmin" "''${loc:-/}"
        }

        # Whether location $2 is $1 or inside it (whole components).
        clone_within() {
          [[ $2 == "$1" || $1 == / || $2 == "''${1%/}/"* ]]
        }

        # The protected backing set: the backing location of each existing
        # protected path ($@) and of every mount point at or below one.
        clone_protected_backing() {
          local p rp m got
          local -a mounts=()
          got=$(clone_mount_points) || exit 1
          mapfile -t mounts <<<"$got"
          for p in "$@"; do
            rp=$(clone_realpath "$p") || exit 1
            [ -e "$rp" ] || continue
            got=$(clone_backing "$rp") || exit 1
            printf '%s\t%s\n' "$got" "$rp"
            for m in "''${mounts[@]}"; do
              if [[ $m != "$rp" && $m == "''${rp%/}/"* ]]; then
                got=$(clone_backing "$m") || exit 1
                printf '%s\t%s\n' "$got" "$m"
              fi
            done
          done
        }

        # The privacy entries of the mirror; the share check adds secrets.
        clone_privacy_paths() {
          local home
          home=$(clone_realpath "$HOME") || exit 1
          clone_realpath "$home/Documents"
          clone_realpath "$home/.local/state/llm-index"
          clone_realpath "$stateDir"
        }

        clone_secret_paths() {
          local home suffix
          home=$(clone_realpath "$HOME") || exit 1
          clone_privacy_paths
          for suffix in .ssh .gnupg .password-store .local/share/keyrings .config/sops .age; do
            printf '%s\n' "$home/$suffix"
          done
        }

        # A --share source of a clone must not be, contain or lie inside a
        # protected path, by name or by backing location, and no mount point
        # may sit below it. Run by create, set-template and every launch.
        clone_check_share_source() {
          local source=$1 p rp entry m dev loc sdev sloc got
          local -a protected=() mounts=()
          got=$(clone_secret_paths) || exit 1
          mapfile -t protected <<<"$got"
          for p in "''${protected[@]}"; do
            rp=$(clone_realpath "$p") || exit 1
            for entry in "$p" "$rp"; do
              if clone_within "$entry" "$source" || clone_within "$source" "$entry"; then
                share_error "share source $source overlaps protected path $entry"
              fi
            done
          done
          got=$(clone_mount_points) || exit 1
          mapfile -t mounts <<<"$got"
          for m in "''${mounts[@]}"; do
            if [[ $m != "$source" && $m == "''${source%/}/"* ]]; then
              share_error "share source $source has a mount point below it: $m"
            fi
          done
          got=$(clone_backing "$source") || exit 1
          IFS=$'\t' read -r sdev sloc <<<"$got"
          got=$(clone_protected_backing "''${protected[@]}") || exit 1
          while IFS=$'\t' read -r dev loc p; do
            if [ "$dev" = "$sdev" ] && { clone_within "$loc" "$sloc" || clone_within "$sloc" "$loc"; }; then
              share_error "share source $source is backed by the same files as protected $p"
            fi
          done <<<"$got"
        }

        # A clone's share must not hide its home: /home, /home/dev, the owner
        # alias and anything under it, the raw lower, or an ancestor of any.
        # Below /home/dev is allowed.
        clone_check_guest_path() {
          local target owner p
          target=$(realpath -ms -- "$1")
          owner=$(clone_owner_home)
          for p in /home /home/dev /mnt/.clone-lower ''${owner:+"$owner"}; do
            if clone_within "$target" "$p" ||
              { [ "$p" != /home ] && [ "$p" != /home/dev ] && clone_within "$p" "$target"; }; then
              share_error "a nixarchy-clone cannot share at $1: it would hide the copied home."
            fi
          done
        }

        # Both checks for every share recorded in $dir/work (set-template, launch).
        clone_check_recorded_shares() {
          local source target
          [ -f "$1/work" ] || return 0
          while IFS=$'\t' read -r _ source target _; do
            clone_check_guest_path "$target"
            clone_check_share_source "$source"
          done < "$1/work"
        }

        # The owner's exclude-only file, as `- <pattern>` rules.
        clone_owner_rules() {
          local f="$HOME/.config/nixarchy/clone-exclude" line n=0
          local prefix='^[-+!:PRHS]([ ,]|$)' keyword='^(merge|dir-merge|include|exclude|clear)([ ,]|$)'
          [ -f "$f" ] || return 0
          while IFS= read -r line || [ -n "$line" ]; do
            n=$((n + 1))
            [[ -z $line || $line == \#* || $line == \;* ]] && continue
            if [[ $line =~ $prefix || $line =~ $keyword ]]; then
              share_error "$f line $n is an rsync rule; list only paths to leave out: $line"
            fi
            printf -- '- %s\n' "$line"
          done < "$f"
        }

        clone_release() {
          if [ -n "''${clone_active:-}" ]; then rm -rf -- "$dir/clone-gcroots"; fi
        }

        # Called from launch_gate under the VM lock, so before any build.
        clone_prepare() {
          local start=$SECONDS home rp m dev loc hdev hloc status size cap list hits f p base t got
          local profile owner_home missing=0 json r
          local -a rules=() mounts=() privacy=() rsync_args=() shares=() hit_files=() prune=()
          local -A priv_inodes=() roots=()
          if [ "$(cat "$dir/template")" != nixarchy-clone ]; then
            rm -f -- "$dir/clone-launch.json"
            return 0
          fi
          clone_active=1
          trap clone_release EXIT
          rm -rf -- "$dir/clone-gcroots"
          home=$(clone_realpath "$HOME") || exit 1

          # Protected paths that resolve elsewhere inside $HOME, and the state dir.
          for p in Documents .local/state/llm-index .ssh .gnupg .config/op .password-store .config/sops .age .config/age .config/syncthing .local/state/syncthing .config/systemd/user; do
            rp=$(clone_realpath "$home/$p") || exit 1
            if [[ $rp != "$home/$p" && $rp == "$home/"* ]]; then rules+=("- /$(clone_rule_path "''${rp#"$home/"}")"); fi
          done
          rp=$(clone_realpath "$stateDir") || exit 1
          if [[ $rp == "$home/"* ]]; then rules+=("- /$(clone_rule_path "''${rp#"$home/"}")"); fi

          # Mount points below $HOME: --one-file-system compares devices only,
          # so a bind mount of a protected directory would be copied again.
          got=$(clone_mount_points) || exit 1
          mapfile -t mounts <<<"$got"
          for m in "''${mounts[@]}"; do
            if [[ $m == "$home/"* ]]; then rules+=("- /$(clone_rule_path "''${m#"$home/"}")"); fi
          done

          # Members of the protected backing set inside $HOME's backing are
          # excluded there; one that contains $HOME's backing refuses.
          got=$(clone_backing "$home") || exit 1
          IFS=$'\t' read -r hdev hloc <<<"$got"
          got=$(clone_privacy_paths) || exit 1
          mapfile -t privacy <<<"$got"
          got=$(clone_protected_backing "''${privacy[@]}") || exit 1
          while IFS=$'\t' read -r dev loc p; do
            [ "$dev" = "$hdev" ] || continue
            if clone_within "$loc" "$hloc"; then
              share_error "''${p#"$home/"} shows your whole home (a bind mount?); refusing to copy it."
            elif clone_within "$hloc" "$loc"; then
              rules+=("- /$(clone_rule_path "''${loc#"''${hloc%/}/"}")")
            fi
          done <<<"$got"

          # Shares, checked again at every launch.
          clone_check_recorded_shares "$dir"
          if [ -f "$dir/work" ]; then
            while IFS=$'\t' read -r _ p _ _; do shares+=("$p"); done < "$dir/work"
          fi

          # Hard links: a privacy file linked elsewhere would be copied under
          # its second name.
          for p in "''${privacy[@]}"; do
            [ -e "$p" ] || continue
            prune+=(-path "$(clone_rule_path "$p")" -o)
            # A partial walk would miss inodes, so an unreadable entry refuses.
            find "$p" -type f -links +1 -printf '%D:%i\n' > "$dir/.clone-inodes" 2>/dev/null ||
              share_error "cannot read everything under $p, so hard links to it cannot be checked."
            while IFS= read -r t; do priv_inodes[$t]=1; done < "$dir/.clone-inodes"
            rm -f "$dir/.clone-inodes"
          done
          if ((''${#priv_inodes[@]})); then
            unset 'prune[-1]'
            while IFS=$'\t' read -r -d "" t p; do
              if [ -n "''${priv_inodes[$t]:-}" ]; then hit_files+=("$p"); fi
            done < <(find "$home" -xdev \( "''${prune[@]}" \) -prune -o -type f -links +1 -printf '%D:%i\t%P\0' 2>/dev/null || true
              for p in "''${shares[@]}"; do find "$p" -xdev -type f -links +1 -printf '%D:%i\t%p\0' 2>/dev/null || true; done)
            if ((''${#hit_files[@]})); then
              share_error "these files are hard links to a protected file; move or unlink them: ''${hit_files[*]}"
            fi
          fi

          # Filter: generated rules, the owner's, then the built-in denylist.
          for r in "''${rules[@]}"; do
            if [[ $r == *[$'\n\r']* ]]; then
              share_error "a path to leave out has a line break in its name: ''${r#- }"
            fi
          done
          (umask 077; {
            printf '%s\n' "''${rules[@]}"
            clone_owner_rules
            cat ${cloneExclude}
          } > "$dir/.clone-filter") || exit 1
          rsync_args=(-a --one-file-system --filter="merge $dir/.clone-filter")

          # Size, over the whole mirror, before anything is copied.
          cap=''${cloneMaxGib:-40}
          status=0
          size=$(rsync --dry-run --stats --no-human-readable "''${rsync_args[@]}" "$home/" "$dir/home/") || status=$?
          if [ "$status" != 0 ] && [ "$status" != 24 ]; then
            rm -f -- "$dir/clone-scan-ok"
            share_error "could not read your home to copy it (rsync exit $status)."
          fi
          [[ $size =~ Total\ file\ size:\ ([0-9]+) ]] || share_error "could not measure your home."
          size=''${BASH_REMATCH[1]}
          if jq -en --argjson s "$size" --arg c "$cap" '$s > ($c | tonumber) * 1073741824' >/dev/null; then
            local empty
            empty=$(mktemp -d -- "$dir/.clone-empty.XXXXXX")
            echo "nixarchy-vm: your home is $size bytes to copy, over the ''${cap} GiB cap. Largest top-level entries:" >&2
            local -A sums=()
            local len top
            while read -r len top; do
              top=''${top%%/*}
              sums[$top]=$(( ''${sums[$top]:-0} + len ))
            done < <(rsync --dry-run --out-format='%l %n' "''${rsync_args[@]}" "$home/" "$empty/" 2>/dev/null || true)
            rm -rf -- "$empty"
            for top in "''${!sums[@]}"; do printf '%s %s\n' "''${sums[$top]}" "$top"; done | sort -rn | head -n 5 >&2
            share_error "exclude them in ~/.config/nixarchy/clone-exclude, or raise the cap with 'nixarchy vm run --clone-max-gib N $name'."
          fi

          # Copy.
          status=0
          rsync "''${rsync_args[@]}" --delete --delete-excluded --chmod=Du+rwx,go-rwx "$home/" "$dir/home/" || status=$?
          chmod 0700 "$dir/home" 2>/dev/null || true
          if [ "$status" = 24 ]; then
            echo "nixarchy-vm: some files vanished while your home was copied; the copy is otherwise complete." >&2
          elif [ "$status" != 0 ]; then
            rm -f -- "$dir/clone-scan-ok"
            share_error "copying your home failed (rsync exit $status)."
          fi

          # Private-key scan: everything until a launch has scanned clean,
          # then only what this launch's rsync wrote.
          list=$(mktemp -- "$dir/.clone-scan.XXXXXX")
          hits=$(mktemp -- "$dir/.clone-hits.XXXXXX")
          status=0
          if [ ! -e "$dir/clone-scan-ok" ] || [ "$(stat -c %Y -- "$dir/clone-scan-ok")" -gt "$(date +%s)" ]; then
            find "$dir/home" -type f -print0 > "$list" || status=$?
          else
            find "$dir/home" -type f -cnewer "$dir/clone-scan-ok" -print0 > "$list" || status=$?
          fi
          if [ "$status" = 0 ]; then
            # shellcheck disable=SC2016 # Expanded by the child shell.
            xargs -0 -r -a "$list" ${bash}/bin/bash -c 'grep -lZE -f "$0" -- "$@"; rc=$?; [ "$rc" -ge 2 ] && exit 255; exit 0' ${cloneKeyPatterns} </dev/null > "$hits" || status=$?
          fi
          mapfile -t -d "" hit_files < "$hits"
          rm -f -- "$list" "$hits"
          if ((''${#hit_files[@]})) || [ "$status" != 0 ]; then
            rm -f -- "$dir/clone-scan-ok"
            for f in "''${hit_files[@]}"; do rm -f -- "$f"; done
            if ((''${#hit_files[@]})); then
              share_error "private keys in your home; add them to ~/.config/nixarchy/clone-exclude: ''${hit_files[*]#"$dir/home/"}"
            fi
            if [ "$status" = 124 ]; then share_error "the private-key scan could not read every copied file."; fi
            share_error "the private-key scan failed (exit $status)."
          fi
          touch -- "$dir/clone-scan-ok"

          # GC roots for every store path the mirror links to, and the profile.
          profile=$(clone_user_profile) || exit 1
          mkdir -p -- "$dir/clone-gcroots"
          while IFS= read -r -d "" t; do
            p=''${t#/nix/store/}
            roots[/nix/store/''${p%%/*}]=1
          done < <(find "$dir/home" -type l -lname '/nix/store/*' -printf '%l\0')
          if [ -n "$profile" ]; then roots[$profile]=1; fi
          for p in "''${!roots[@]}"; do
            if [ ! -e "$p" ]; then missing=$((missing + 1)); continue; fi
            base=''${p##*/}
            if [[ $p == *.drv ]]; then
              nix build --out-link "$dir/clone-gcroots/$base" "$p" >/dev/null || share_error "could not root $p"
            else
              nix-store --realise "$p" --add-root "$dir/clone-gcroots/$base" >/dev/null || share_error "could not root $p"
            fi
            [[ $(readlink -- "$dir/clone-gcroots/$base") == "$p" ]] || share_error "could not root $p"
          done
          if ((missing)); then echo "nixarchy-vm: $missing store links in your home point at paths that no longer exist." >&2; fi

          owner_home=$(clone_owner_home)
          clone_env_notes >&2 || exit 1
          json=$(mktemp -- "$dir/.clone-launch.XXXXXX")
          jq -n --arg owner_home "$owner_home" --arg user_profile "$profile" \
            '{} + (if $owner_home != "" then {$owner_home} else {} end) + (if $user_profile != "" then {$user_profile} else {} end)' > "$json"
          mv -fT -- "$json" "$dir/clone-launch.json"
          if ((SECONDS - start > 5)); then echo "nixarchy-vm: copying your home took $((SECONDS - start)) s." >&2; fi
        }

        launch_gate() {
          exec 6<"$dir"
          flock 6
          local generation
          generation=$(mktemp -- "$dir/.generation.XXXXXXXXXX")
          exec 7<"$stateDir/.locks/$name.launch"
          flock 7
          mv -Tf -- "$generation" "$dir/.generation"
          exec 7<&-
          clone_prepare
        }

        # The half a detached unit runs: already built, so lock and launch.
        # Waits rather than refusing: detach_vm still holds the lock when the
        # unit starts, and its start-up poll takes it for an instant after.
        launch_vm() {
          need_vm locked "usage: nixarchy vm run --prebuilt <name>" "$@"
          apply_lanes
          vm_owner "$name" >/dev/null
          # A runner built before set-template must not start under the other
          # template's policy: a desktop runner's listener has no token (#2369).
          local cloneTag
          cloneTag=$(cat "$dir/current/share/microvm/virtiofs/clone-home/socket" 2>/dev/null || true)
          if [ "$(cat "$dir/template")" = nixarchy-clone ]; then
            [ "$cloneTag" = clone-home.sock ] ||
              share_error "'$name' has a runner built for another template; run 'nixarchy vm run $name' without --prebuilt to rebuild it."
          elif [ -n "$cloneTag" ]; then
            share_error "'$name' has a nixarchy-clone runner; run 'nixarchy vm run $name' without --prebuilt to rebuild it."
          fi
          exec 9<>"$dir/.lock"
          if ! flock -n 9; then
            # The detached parent still owns this exact runner lock during handoff.
            exec 5<&-
            flock_vm 9 -w 30
            [[ /proc/self/fd/9 -ef "$dir/.lock" ]] || share_error "VM changed during handoff"
          else
            exec 5<&-
          fi
          # A legacy prebuilt runner also needs a fresh identity, even on a direct relaunch.
          launch_gate
          if supervised_launch; then forward_launch attached; fi
          exec 6<&-
          exec_vm
        }

        # Build here, so the build log and a build failure are the caller's;
        # then a user unit owns the runner, inside dtach so `console` can
        # attach later. The lock is held from before the build until the unit
        # exists (#784's review: `rm` or a second detach used to win the
        # build window), and the unit's own launch waits for it. From then
        # on the unit is busy to everything that refuses, until its runner
        # holds the lock itself. Back only once it does.
        detach_vm() {
          local t0 t1 t2 buildSource
          need_vm locked "usage: nixarchy vm run --detach <name>" "$@"
          apply_lanes
          vm_owner "$name" >/dev/null
          with_runner_slot lock_stopped_vm
          launch_gate
          exec 5<&-
          t0=$(date +%s%N)
          build_vm
          t1=$(date +%s%N)
          if supervised_launch; then
            export NIXARCHY_VM_FORWARD_TIMING="$t0:$t1:$buildSource"
            forward_launch detach
          fi
          if [ "$(runner_capability)" = legacy ]; then secret_state prepare "$name" legacy; fi
          rm -f "$dir/console.sock"
          systemd-run --user --unit="nixarchy-vm-$name" --collect --quiet \
            --setenv=XDG_STATE_HOME="''${XDG_STATE_HOME:-$HOME/.local/state}" \
            -- "$(command -v dtach)" -N "$dir/console.sock" -z \
            "$(readlink -f "$0")" run --prebuilt "$name" 6<&-
          exec 9>&-
          timeout=''${NIXARCHY_VM_DETACH_TIMEOUT:-30}
          for _ in $(seq 1 $((timeout * 5))); do
            if lock_held "$dir"; then
              t2=$(date +%s%N)
              write_timing "$(((t1 - t0) / 1000000))" "$(((t2 - t1) / 1000000))" "$buildSource" "$((t2 / 1000000000))"
              echo "'$name' is running in the background. 'nixarchy vm console $name' to attach."
              return 0
            fi
            sleep 0.2
          done
          echo "nixarchy-vm: '$name' did not start within ''${timeout}s." >&2
          echo "  See: journalctl --user -u nixarchy-vm-$name" >&2
          exit 1
        }

        # The lanes a launch forwards, once the template is known: a clone
        # forwards both unless --no-*-agent says otherwise (#2369).
        apply_lanes() {
          local clone=false
          [ "$(cat "$dir/template")" != nixarchy-clone ] || clone=true
          lanes=()
          if [ "$sshLane" = on ] || { [ -z "$sshLane" ] && "$clone"; }; then lanes+=(ssh); fi
          if [ "$gpgLane" = on ] || { [ -z "$gpgLane" ] && "$clone"; }; then lanes+=(gpg); fi
        }

        run_cmd() {
          # Not `prebuilt`: that global names the prebuilt runner directory.
          local handler=run_vm usePrebuilt=false
          # Flags first, so --prebuilt (the detached unit, and the live tests)
          # takes the same ones (#2369).
          while (($#)); do
            case "$1" in
              --prebuilt) usePrebuilt=true ;;
              --detach) handler=detach_vm ;;
              --ssh-agent) sshLane=on ;;
              --gpg-agent) gpgLane=on ;;
              --no-ssh-agent) sshLane=off ;;
              --no-gpg-agent) gpgLane=off ;;
              --clone-max-gib)
                # A positive decimal; jq compares it in bytes (#2369).
                [[ ''${2:-} =~ ^[0-9]+(\.[0-9]+)?$ && ''${2:-} =~ [1-9] ]] ||
                  share_error "--clone-max-gib needs a positive number of GiB, e.g. 60 or 0.5"
                cloneMaxGib=$2
                shift
                ;;
              *) break ;;
            esac
            shift
          done
          if "$usePrebuilt"; then
            [ "$handler" = run_vm ] || share_error "--prebuilt cannot be combined with --detach."
            handler=launch_vm
          fi
          dispatch_name "$handler" 1 "$@"
        }

        # A clone's ai-mirror listener reads one token line before it hands the
        # connection to `ai-mirror mcp` (#2369). The token is this launch's, so
        # only a running VM has one; cat sends it, so it is never in argv.
        mcp_connect() {
          local cid
          need_vm unlocked "usage: nixarchy vm mcp-connect <name>" "$@"
          [ "$(vm_status "$dir")" = running ] || share_error "'$name' is not running."
          [ -f "$dir/mcp-token" ] || share_error "'$name' has no MCP token; only a running nixarchy-clone has one."
          cid=$(cat "$dir/vsock-cid") || share_error "'$name' has no vsock CID."
          [[ $cid =~ ^[0-9]+$ ]] || share_error "'$name' has an invalid vsock CID."
          { cat -- "$dir/mcp-token" || exit 1; exec cat; } | socat - "VSOCK-CONNECT:$cid:7000"
        }

        console_vm() {
          need_vm unlocked "usage: nixarchy vm console <name>" "$@"
          if [ ! -S "$dir/console.sock" ]; then
            echo "nixarchy-vm: '$name' is not detached -- 'nixarchy vm run $name' attaches directly." >&2
            exit 1
          fi
          # Not `exec`: that would skip a shell function, and the check's
          # dtach stub is one.
          dtach -a "$dir/console.sock" -e '^]' -r winch
        }

        set_template() {
          need_vm locked "usage: nixarchy vm set-template <name> <template> [--keep-volumes]" "$@"
          template="''${2:?usage: nixarchy vm set-template <name> <template> [--keep-volumes]}"
          keep=false
          [ "''${3:-}" = --keep-volumes ] && keep=true
          if ! template_exists "$template"; then
            echo "nixarchy-vm: no template '$template'." >&2
            list_templates >&2
            exit 1
          fi
          vm_owner "$name" >/dev/null
          with_runner_slot lock_stopped_vm
          # A volume belongs to the template that made it: k3s's disk under a
          # node VM is at best dead weight and at worst mounted where the new
          # template puts something else.
          # A loop, not `compgen -G`: writeShellApplication's bash has no
          # completion builtins, and a missing command in an `if` fails open.
          vols=""
          for f in "$dir"/*.img; do
            [ -e "$f" ] && vols="$vols ''${f##*/}"
          done
          if ! $keep && [ -n "$vols" ]; then
            echo "nixarchy-vm: '$name' has volumes made by its '$(cat "$dir/template")' template:$vols" >&2
            echo "  Pass --keep-volumes to switch anyway, or 'nixarchy vm rm $name' and create it again." >&2
            exit 1
          fi
          if [ "$template" = nixarchy-clone ]; then clone_check_recorded_shares "$dir"; fi
          echo "$template" > "$dir/template"
          echo "'$name' now uses the '$template' template; the next 'nixarchy vm run $name' rebuilds it."
          if [ "$template" = nixarchy-clone ]; then clone_notice "$name"; fi
        }

        # The caller holds lifecycle and closes both locks before selecting the next name.
        select_agent() {
          local record fd
          [[ -d $dir && ! -L $dir ]] || return 0
          record=$(${python3}/bin/python3 -I ${metadata} operator-snapshot "$stateDir" "$name") || return 1
          [[ -n $record ]] || return 0
          exec 7<"$stateDir/.locks/$name.launch" || return 1
          flock -w 30 7 || return 1
          [[ $(vm_status "$dir") = running ]] || return 0
          [[ ! -L $dir/.generation && -f $dir/.generation && -s $dir/.generation ]] || return 1
          if [[ $(cat "$dir/.generation") = stopped ]]; then
            echo "'$name' is still running after an earlier stop request. Check its status or use nixarchy vm stop '$name' to retry."
            return 1
          fi
          exec {fd}<"$dir/.generation" || return 1
          names+=("$name")
          instances+=("''${record%%$'\n'*}")
          owners+=("''${record#*$'\n'}")
          pins+=("$fd")
        }

        stop_agents() {
          [[ $# = 0 ]] || share_error "usage: nixarchy vm stop-agents"
          exec </dev/null
          local dir name fd i LC_ALL=C
          local -a names=() owners=() instances=() pins=() failed=()
          for dir in "$stateDir"/*; do
            [[ -d $dir && ! -L $dir ]] || continue
            name=''${dir##*/}
            [[ $name =~ ^[a-zA-Z][a-zA-Z0-9_-]*$ ]] || continue
            if ! { lifecycle_lock "$name" -w 30 && select_agent; } 2>/dev/null; then
              failed+=("$name")
              echo "'$name' stop selection refused."
            fi
            exec 7<&- 5<&-
          done
          for i in "''${!names[@]}"; do
            name=''${names[i]}
            fd=''${pins[i]}
            if NIXARCHY_VM_MCP_OWNER="''${owners[i]}" timeout -k 2 200 "$0" \
                --stop-selected "$name" "''${instances[i]}" "$fd" >/dev/null 2>&1; then
              echo "'$name' stop requested."
            else
              case $? in
                124|137) echo "'$name' stop timed out." ;;
                *) echo "'$name' stop failed (status $?)." ;;
              esac
              failed+=("$name")
            fi
            exec {fd}<&-
          done
          if (( ''${#failed[@]} )); then
            echo "nixarchy-vm: failed to stop: ''${failed[*]}" >&2
            return 1
          fi
        }

        selected_fd=
        owned_action=false
        # Set only by the public `stop --force`; --stop-selected and
        # --owned-action reach stop_vm directly and stay graceful.
        stop_force=false
        authorize_action() {
          if "$owned_action"; then
            ${python3}/bin/python3 -I ${metadata} authorize "$stateDir" "$name" "$expected_instance"
          fi
        }

        # One power-off is lost if it lands before the guest handles ACPI
        # (during boot), and microvm-shutdown then waits forever (#2121). Run
        # it again every NIXARCHY_VM_STOP_RESEND seconds, up to
        # NIXARCHY_VM_STOP_TIMEOUT; QEMU is never ended here.
        positive_or() { [[ ''${1:-} =~ ^[1-9][0-9]{0,5}$ ]] && echo "$1" || echo "$2"; }
        shutdown_bounded() {
          local every end left round round_end rc
          stop_limit=$(positive_or "''${NIXARCHY_VM_STOP_TIMEOUT:-}" 60)
          # Leave room for owner acknowledgement and cleanup under stop-agents' watchdog.
          if ((stop_limit > 180)); then stop_limit=180; fi
          every=$(positive_or "''${NIXARCHY_VM_STOP_RESEND:-}" 10)
          end=$((SECONDS + stop_limit))
          while left=$((end - SECONDS)); [ "$left" -gt 0 ]; do
            round=$((left < every ? left : every))
            round_end=$((SECONDS + round))
            rc=0
            # Bound the entire helper process group without granting its children
            # the caller's lifecycle lock, directory gate or revocation pin.
            timeout -k 1 "$round" ./current/bin/microvm-shutdown 5<&- 6<&- 7<&- 8<&- || rc=$?
            case "$rc" in
              0)
                # The helper also succeeds before QEMU creates its socket. Wait
                # for an actual exit, then resend if this round expires.
                while :; do
                  if [ "$(vm_status "$PWD")" = stopped ]; then return 0; fi
                  ((SECONDS < round_end)) || break
                  sleep 0.2
                done
                ;;
              124|137) ;;
              *) return "$rc" ;;
            esac
          done
          [ "$(vm_status "$PWD")" = stopped ] || return 124
        }

        # stop --force: QEMU quits at once, without a guest shutdown. Every
        # template's control socket is nixos.sock (asserted by
        # checks.microvm-template); a running VM without one is refused.
        force_quit() {
          local limit end left rc
          if [ ! -S nixos.sock ]; then
            # vm_status runs in a subshell and leaves stop's fd 8 pin intact.
            if [ "$(vm_status "$PWD")" = running ]; then
              echo "nixarchy-vm: '$name' has no QEMU control socket; stop it from its own runner." >&2
              return 1
            fi
            return 0
          fi
          limit=$(positive_or "''${NIXARCHY_VM_STOP_TIMEOUT:-}" 60)
          [ "$limit" -le 10 ] || limit=10
          end=$((SECONDS + limit))
          printf '%s\n' '{"execute":"qmp_capabilities"}' '{"execute":"quit"}' |
            timeout --foreground -k 1 "$limit" socat STDIO UNIX:nixos.sock,shut-none 5<&- 6<&- 7<&- 8<&- > /dev/null 2>&1 || true
          while left=$((end - SECONDS)); [ "$left" -gt 0 ]; do
            rc=0
            timeout --foreground -k 1 "$left" socat -u /dev/null UNIX:nixos.sock 5<&- 6<&- 7<&- 8<&- 2> /dev/null || rc=$?
            [ "$rc" != 124 ] && [ "$rc" != 137 ] || break
            if [ "$rc" != 0 ] && [ "$(vm_status "$PWD")" = stopped ]; then return 0; fi
            sleep 0.2
          done
          echo "nixarchy-vm: '$name' did not quit within ''${limit}s." >&2
          return 1
        }

        stop_vm() {
          name="''${2?usage: nixarchy vm stop <name>}"
          validate_name "$name" "$1"
          lifecycle_lock "$name"
          dir="$stateDir/$name"
          if [ ! -d "$dir" ]; then
            echo "nixarchy-vm: no VM named '$name'." >&2
            exit 1
          fi
          [[ ! -L $dir ]] || share_error "refusing redirected VM directory"
          authorize_action
          cd -- "$dir"
          exec 6<.
          exec 7<"$stateDir/.locks/$name.launch"
          flock 7
          generation=
          if [[ -n $selected_fd ]]; then
            [[ ! -L .generation && /proc/self/fd/$selected_fd -ef .generation ]] ||
              share_error "VM launch changed during stop"
            if [[ ! -s .generation || $(cat .generation) = stopped ]] || ! lock_held "$dir"; then
              share_error "VM launch ended or is changing"
            fi
          fi
          if [ -e .generation ]; then
            local revoked
            revoked=$(mktemp .generation.XXXXXXXXXX)
            echo stopped > "$revoked"
            exec 8<"$revoked"
            mv -Tf -- "$revoked" .generation
            generation=$(stat -Lc '%d:%i' /proc/self/fd/8)
          fi
          exec 7<&-
          if "$owned_action"; then
            # A detach holding the directory gate may need lifecycle for its handoff.
            # Wait outside lifecycle, then retake both in launch order before dispatch.
            while ! flock -n 6; do
              flock -u 5
              flock 6
              flock -u 6
              flock 5
            done
            authorize_action
          else
            exec 5<&-
            flock 6
          fi
          [ "$generation" = "$(stat -c '%d:%i' .generation 2>/dev/null || true)" ] || share_error "VM launch changed during stop"
          # A busy unit alone can be a detach handoff. Preserve the revocation pin on fd 8.
          if [[ -n $selected_fd ]] && ! (lock_held "$dir"); then share_error "VM launch ended"; fi
          [ -e current ] || share_error "no VM named '$name'."
          rc=0
          "''${forward[@]}" stop || rc=$?
          # An owner acknowledges revocation. This caller still checks VM exit.
          [ "$rc" = 0 ] || [ "$rc" = 2 ] || exit "$rc"
          if "$stop_force"; then
            force_quit
            return
          fi
          rc=0
          shutdown_bounded || rc=$?
          if [ "$rc" = 124 ]; then
            echo "nixarchy-vm: '$name' did not stop within ''${stop_limit}s; 'nixarchy vm stop --force $name' ends it." >&2
            return 1
          fi
          return "$rc"
        }

        remove_if_stopped() {
          local reason
          authorize_action || exit 1
          if reason=$(secret_state remove "$name" "$BASH"); then return 0; fi
          [[ $reason = busy ]] || exit 1
          return 1
        }

        rm_vm() {
          name="''${2?usage: nixarchy vm rm <name>}"
          validate_name "$name" "$1"
          lifecycle_lock "$name"
          dir="$stateDir/$name"
          if [ ! -d "$dir" ]; then
            echo "nixarchy-vm: no VM named '$name'." >&2
            exit 1
          fi
          # The helper owns the validated removal fd. Report only lock contention
          # over stdout so other errors can never trigger a destructive retry.
          export -f lock_stopped_fd unit_busy
          with_runner_slot remove_if_stopped
          echo "Removed '$name'."
        }

        dispatch_name() {
          local handler=$1 max_operands=$2 escaped=false
          shift 2
          if [ "''${1:-}" = -- ]; then
            escaped=true
            shift
            if [ "$#" -gt "$max_operands" ]; then
              echo "nixarchy-vm: too many operands after '--'." >&2
              exit 1
            fi
          fi
          case "$handler" in
            stop_vm|rm_vm) "$handler" "$escaped" "$@" ;;
            *) "$handler" "$@" ;;
          esac
        }

        case "''${2:-}" in
          -h|--help)
            case "''${1:-}" in
              templates|list) operands='[--json]' ;;
              create) operands='<name> [--template t] [--owner agent-id] [--worktree root] [--share host:guest[:ro|:rw]]' ;;
              run) operands='[--detach] [--ssh-agent] [--gpg-agent] [--no-ssh-agent] [--no-gpg-agent] [--clone-max-gib N] <name>' ;;
              wait-ready) operands='<name> [--timeout s]' ;;
              exec) operands='<name> [--result-fd N] -- <program> [arg ...]' ;;
              mcp) operands='[--owner-file PATH]' ;;
              console) operands='<name>' ;;
              mcp-connect) operands='<name>' ;;
              set-template) operands='<name> <template> [--keep-volumes]' ;;
              stop) operands='[--force] [--] <name>' ;;
              rm) operands='[--] <name>' ;;
              stop-agents) echo 'usage: nixarchy vm stop-agents'; exit 0 ;;
              secret) operands='import VM NAME (--stdin | --op FIELD | --agenix PATH) | list VM | clear VM' ;;
              *) operands= ;;
            esac
            if [ -n "$operands" ]; then
              printf 'usage: nixarchy vm %s %s\n' "$1" "$operands"
              if [ "$1" = stop ]; then
                printf '%s\n' 'Wait for guest shutdown up to NIXARCHY_VM_STOP_TIMEOUT seconds (default 60, maximum 180).' \
                  'Use --force to quit QEMU without a guest shutdown.'
              fi
              exit 0
            fi
            ;;
        esac

        case "''${1:-}" in
          --init-mcp-owner)
            [[ $# == 3 ]] || exit 1
            exec ${python3}/bin/python3 -I ${metadata} init-mcp-owner "$2" "$3" ;;
          --read-owner)
            [[ $# == 2 && $2 == /* ]] || exit 1
            exec ${python3}/bin/python3 -I ${metadata} read-owner "''${2%/*}" "''${2##*/}" ;;
          --owned-snapshot)
            [[ $# == 2 ]] || exit 1
            validate_name "$2"
            lifecycle_lock "$2"
            exec ${python3}/bin/python3 -I ${metadata} snapshot "$stateDir" "$2" ;;
          --stop-selected)
            [[ $# == 4 && $3 =~ ^[0-9a-f]{32}$ && $4 =~ ^[1-9][0-9]+$ ]] || exit 1
            owned_action=true
            expected_instance=$3
            selected_fd=$4
            stop_vm false "$2" ;;
          --owned-action)
            [[ $# == 4 && $4 =~ ^[0-9a-f]{32}$ ]] || exit 1
            owned_action=true
            expected_instance=$4
            if [[ $2 = stop ]]; then
              stop_vm false "$3"
            elif [[ $2 = rm ]]; then
              rm_vm false "$3"
            else
              exit 1
            fi ;;
          --create-with-refs)
            shift
            while [[ ''${1:-} != -- ]]; do
              [[ $# -ge 3 && ( $2 == --op || $2 == --agenix ) ]] || exit 1
              credential_refs+=("$1" "$2" "$3")
              shift 3
            done
            [[ ''${2:-} == create ]] || exit 1
            shift 2
            create_vm "$@" ;;
          _forward-runner)
            need_vm unlocked "internal forwarding launch" "$2"
            [[ $3 =~ ^\.launch-[a-zA-Z0-9_-]+$ && $4 =~ ^[0-9]+$ ]] || exit 1
            export NIXARCHY_VM_LAUNCH_DIR="$3"
            snapshot_fd=$4
            exec_vm ;;
          _forward-finish)
            validate_name "$2"
            secret_state finish "$2" "$3" ;;
          # Always 0: the -tcg fallback in `variant` above means this works on
          # every nixarchy machine, KVM or not, so #226's menu group has
          # nothing to gate on beyond "this command exists".
          --check) exit 0 ;;
          templates) shift; list_templates "$@" ;;
          "") list_templates ;;
          secret) shift; secret_cmd "$@" ;;
          list) shift; list_vms "$@" ;;
          create) shift; dispatch_name create_vm 1 "$@" ;;
          run) shift; run_cmd "$@" ;;
          wait-ready|exec)
            exec ${python3}/bin/python3 -IB ${./microvm-commands.py} host ${./microvm-secrets.py} "$stateDir" "$@" ;;
          mcp)
            shift
            if [ "$#" = 0 ]; then
              exec ${mcpPython}/bin/python3 -IB ${./microvm_mcp.py} --guide-root ${lib.escapeShellArg "${sandboxSkillDir}"}
            fi
            if [[ $# = 2 && $1 = --owner-file && $2 = /* ]]; then
              exec ${mcpPython}/bin/python3 -IB ${./microvm_mcp.py} --guide-root ${lib.escapeShellArg "${sandboxSkillDir}"} --cli "$(readlink -f -- "$0")" "$@"
            fi
            echo 'usage: nixarchy vm mcp [--owner-file PATH]' >&2
            exit 1 ;;
          console) shift; dispatch_name console_vm 1 "$@" ;;
          mcp-connect) shift; dispatch_name mcp_connect 1 "$@" ;;
          set-template) shift; dispatch_name set_template 2 "$@" ;;
          stop)
            shift
            # Only a leading flag: `stop -- --force` still names a legacy VM.
            if [ "''${1:-}" = --force ]; then
              stop_force=true
              shift
            fi
            dispatch_name stop_vm 1 "$@" ;;
          stop-agents) shift; stop_agents "$@" ;;
          rm) shift; dispatch_name rm_vm 1 "$@" ;;
          -h|--help|help)
            cat <<'USAGE'
    nixarchy vm -- disposable NixOS MicroVMs. No root, no rebuild.

      nixarchy vm templates [--json] List what's available
      nixarchy vm list [--json]       List VMs you have created
      nixarchy vm create <name> [--template t] [--owner agent-id] [--worktree root] [--share host:guest[:ro|:rw]]
                                      Make one (default template: shell)
      nixarchy vm run [--detach] [--ssh-agent] [--gpg-agent] [--no-ssh-agent] [--no-gpg-agent] [--clone-max-gib N] <name>
                                      Build (if needed) and attach -- Ctrl-A X to
                                       leave the console without stopping the VM.
                                       --detach runs it in the background instead
      nixarchy vm wait-ready <name> [--timeout s]
                                      Wait for the current guest to accept commands (default 30s)
      nixarchy vm exec <name> [--result-fd N] -- <program> [arg ...]
                                      Run a literal command as dev and stream its result
      nixarchy vm mcp [--owner-file PATH]
                                      Serve the sandbox guide and optionally bind a client owner
      nixarchy vm console <name>      Attach to a detached VM -- Ctrl-] leaves it running
      nixarchy vm mcp-connect <name>  Connect stdio to a running nixarchy-clone's ai-mirror,
                                       sending this launch's token first
      nixarchy vm set-template <name> <template> [--keep-volumes]
                                      Switch a stopped VM's template; the next run rebuilds.
                                       Refuses over existing volumes unless told
      nixarchy vm stop [--force] <name>
                                      Ask a running VM to shut down (resent for
                                      up to 60 s); --force makes QEMU quit at once
      nixarchy vm stop-agents         Ask all running agent-owned VMs to shut down
      nixarchy vm rm <name>           Delete a VM and its state
      nixarchy vm secret import VM NAME (--stdin | --op FIELD | --agenix PATH)
                                      Set a credential for the next launch
      nixarchy vm secret list VM     List the VM's credential names
      nixarchy vm secret clear VM    Clear credentials for the next launch

    A permanent, boot-time machine is a different thing:
      programs.nixarchy.services.microvm.machines.<name> in your own flake.
    USAGE
            ;;
          *)
            echo "nixarchy-vm: unknown subcommand '$1'" >&2
            exit 1
            ;;
        esac
  '';
}
