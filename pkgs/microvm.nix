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
# `exec`s it from inside `~/.local/state/nixarchy/microvm/<name>/` -- that
# directory, not a Nix parameter, is what makes it "alice's shell" instead of
# "bob's". modules/microvm/guest.nix reads the runtime hostname from
# `share/hostname`, the only part of that directory the guest can see (#1076).
{
  lib,
  writeShellApplication,
  writeText,
  runCommandLocal,
  coreutils,
  gnugrep,
  util-linux,
  jq,
  dtach,
  systemd,
  self,
}:
let
  templates = import ../data/microvm-templates.nix;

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
in
writeShellApplication {
  name = "nixarchy-vm";
  runtimeInputs = [
    coreutils
    gnugrep
    util-linux # flock
    jq # --json output, never assembled by string concatenation (#762)
    dtach # the detached console behind `run --detach` and `console`
    systemd # systemd-run --user, which owns a detached VM's runner
  ];
  # `nix` itself is deliberately not in runtimeInputs: it is the system's
  # own nix, already first on PATH, and pinning a second copy here would be
  # a second place for its version to drift from the one everything else on
  # the machine uses.
  text = ''
        stateDir="''${XDG_STATE_HOME:-$HOME/.local/state}/nixarchy/microvm"
        templates=${templateDir}
        flakeUrl=${lib.escapeShellArg flakeUrl}
        fallbackUrl=${lib.escapeShellArg fallbackUrl}

        list_templates() {
          if [ "''${1:-}" = --json ]; then
            jq -R -s 'split("\n") | map(select(length > 0) | split("\t") | {name: .[0], label: .[1], note: .[2]})' \
              < "$templates/index.tsv"
            return
          fi
          echo "Templates:"
          while IFS=$'\t' read -r name label note; do
            printf '  %-10s %s\n' "$name" "$label"
            printf '  %-10s   %s\n' "" "$note"
          done < "$templates/index.tsv"
        }

        template_exists() {
          local candidate rest
          while IFS=$'\t' read -r candidate rest; do
            [ "$candidate" != "$1" ] || return 0
          done < "$templates/index.tsv"
          return 1
        }

        # KVM present and writable -> the real thing. Absent or not (yet) writable
        # -> the -tcg (software CPU) variant, which is slower but boots anywhere,
        # including nixarchy running inside a VM without nested virtualisation.
        # Preflight rather than letting qemu fail: its own message for a missing
        # /dev/kvm ("Could not access KVM kernel module: No such file or
        # directory") reads like a broken install, not an unavailable feature.
        variant() {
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
          exec 8>"$1/.lock"
          if flock -n 8; then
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

        list_vms() {
          # Fields are only ever added: nixarchy.microvm reads this (#762).
          if [ "''${1:-}" = --json ]; then
            for dir in "$stateDir"/*/; do
              [ -d "$dir" ] || continue
              dir=''${dir%/}
              jq -n --arg name "$(basename "$dir")" \
                --arg template "$(cat "$dir/template" 2>/dev/null || echo "?")" \
                --argjson running "$([ "$(vm_status "$dir")" = running ] && echo true || echo false)" \
                --arg dir "$dir" \
                '{name: $name, template: $template, running: $running, dir: $dir}'
            done | jq -s .
            return
          fi
          if [ ! -d "$stateDir" ] || [ -z "$(ls -A "$stateDir" 2>/dev/null)" ]; then
            echo "No VMs yet. 'nixarchy vm create <name>' to make one."
            return
          fi
          echo "VMs:"
          for dir in "$stateDir"/*/; do
            [ -d "$dir" ] || continue
            name=$(basename "$dir")
            tmpl=$(cat "$dir/template" 2>/dev/null || echo "?")
            status=$(vm_status "$dir")
            printf '  %-16s template=%-10s %s\n' "$name" "$tmpl" "$status"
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

        create_vm() {
          name="''${1?usage: nixarchy vm create <name> [--template t]}"
          shift
          template=shell
          while [ $# -gt 0 ]; do
            case "$1" in
              --template)
                template="''${2:?--template needs a value}"
                shift 2
                ;;
              *)
                echo "nixarchy-vm: unknown argument '$1'" >&2
                exit 1
                ;;
            esac
          done

          validate_name "$name"

          if ! template_exists "$template"; then
            echo "nixarchy-vm: no template '$template'." >&2
            list_templates >&2
            exit 1
          fi

          dir="$stateDir/$name"
          if [ -e "$dir" ]; then
            echo "nixarchy-vm: '$name' already exists." >&2
            exit 1
          fi

          mkdir -p "$dir"
          mkdir -p "$dir/share" "$dir/policy"
          echo "$template" > "$dir/template"
          # #1076: the 9p share has no security_model, so a guest can plant
          # share/hostname as a symlink; rm first so the host never opens
          # through it and overwrites whatever it points at.
          rm -f "$dir/share/hostname"
          echo "$name" > "$dir/share/hostname"

          echo "Created '$name' from the '$template' template."
          echo "  nixarchy vm run $name"
        }

        need_vm() {
          name="''${2?$1}"
          validate_name "$name"
          dir="$stateDir/$name"
          if [ ! -d "$dir" ]; then
            echo "nixarchy-vm: no VM named '$name'. 'nixarchy vm create $name' first." >&2
            exit 1
          fi
        }

        build_vm() {
          template=$(cat "$dir/template")
          attr="microvm-$template"
          [ "$(variant)" = "tcg" ] && attr="$attr-tcg"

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

        # Held for the life of this process -- including across the exec in
        # exec_vm, since a plain `exec N>file` redirection is not
        # close-on-exec. A second `run` of the same name hits this while the
        # first is still up, and refuses instead of two qemus racing over one
        # 9p share and one volume image.
        take_lock() {
          exec 9>"$dir/.lock"
          if ! flock "$@" 9; then
            echo "nixarchy-vm: '$name' is already running." >&2
            exit 1
          fi
        }

        # A detached unit can become active before its runner takes the lock.
        # Check after acquiring it so an earlier inactive observation cannot
        # authorize a mutation during that handoff. The prebuilt runner uses
        # take_lock directly: it is the active unit we refuse everywhere else.
        lock_stopped_vm() {
          take_lock -w 2
          if unit_busy "$dir"; then
            echo "nixarchy-vm: '$name' is already running -- 'nixarchy vm stop $name' first." >&2
            exit 1
          fi
        }

        exec_vm() {
          # The guest sees share/ only (#1076); made here too, for VMs created before it.
          mkdir -p "$dir/share"
          if [ -L "$dir/policy" ]; then
            echo "nixarchy-vm: '$dir/policy' is a symlink; refusing to share it." >&2
            exit 1
          fi
          mkdir -p "$dir/policy"
          if [ -e "$dir/share/allow-hosts" ]; then
            echo "nixarchy-vm: ignoring legacy '$dir/share/allow-hosts'; copy reviewed entries to '$dir/policy/allow-hosts' on the host." >&2
          fi
          # #1076: rm first -- a previous guest could have planted
          # share/hostname as a symlink (no security_model on the 9p share),
          # and we hold the flock here, so there is no race to overwrite it.
          rm -f "$dir/share/hostname"
          echo "$name" > "$dir/share/hostname"
          cd "$dir"
          exec ./current/bin/microvm-run
        }

        run_vm() {
          need_vm "usage: nixarchy vm run [--detach] <name>" "$@"
          lock_stopped_vm
          build_vm
          exec_vm
        }

        # The half a detached unit runs: already built, so lock and launch.
        # Waits rather than refusing: detach_vm still holds the lock when the
        # unit starts, and its start-up poll takes it for an instant after.
        launch_vm() {
          need_vm "usage: nixarchy vm run --prebuilt <name>" "$@"
          take_lock -w 30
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
          need_vm "usage: nixarchy vm run --detach <name>" "$@"
          lock_stopped_vm
          build_vm
          rm -f "$dir/console.sock"
          systemd-run --user --unit="nixarchy-vm-$name" --collect --quiet \
            --setenv=XDG_STATE_HOME="''${XDG_STATE_HOME:-$HOME/.local/state}" \
            -- "$(command -v dtach)" -N "$dir/console.sock" -z \
            "$(readlink -f "$0")" run --prebuilt "$name"
          exec 9>&-
          timeout=''${NIXARCHY_VM_DETACH_TIMEOUT:-30}
          for _ in $(seq 1 $((timeout * 5))); do
            if lock_held "$dir"; then
              echo "'$name' is running in the background. 'nixarchy vm console $name' to attach."
              return 0
            fi
            sleep 0.2
          done
          echo "nixarchy-vm: '$name' did not start within ''${timeout}s." >&2
          echo "  See: journalctl --user -u nixarchy-vm-$name" >&2
          exit 1
        }

        run_cmd() {
          case "''${1:-}" in
            --detach) shift; dispatch_name detach_vm 1 "$@" ;;
            --prebuilt) shift; dispatch_name launch_vm 1 "$@" ;;
            *) dispatch_name run_vm 1 "$@" ;;
          esac
        }

        console_vm() {
          need_vm "usage: nixarchy vm console <name>" "$@"
          if [ ! -S "$dir/console.sock" ]; then
            echo "nixarchy-vm: '$name' is not detached -- 'nixarchy vm run $name' attaches directly." >&2
            exit 1
          fi
          # Not `exec`: that would skip a shell function, and the check's
          # dtach stub is one.
          dtach -a "$dir/console.sock" -e '^]' -r winch
        }

        set_template() {
          need_vm "usage: nixarchy vm set-template <name> <template> [--keep-volumes]" "$@"
          template="''${2:?usage: nixarchy vm set-template <name> <template> [--keep-volumes]}"
          keep=false
          [ "''${3:-}" = --keep-volumes ] && keep=true
          if ! template_exists "$template"; then
            echo "nixarchy-vm: no template '$template'." >&2
            list_templates >&2
            exit 1
          fi
          lock_stopped_vm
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
          echo "$template" > "$dir/template"
          echo "'$name' now uses the '$template' template; the next 'nixarchy vm run $name' rebuilds it."
        }

        stop_vm() {
          name="''${2?usage: nixarchy vm stop <name>}"
          validate_name "$name" "$1"
          dir="$stateDir/$name"
          if [ ! -d "$dir" ] || [ ! -e "$dir/current" ]; then
            echo "nixarchy-vm: no VM named '$name'." >&2
            exit 1
          fi
          ( cd -- "$dir" && ./current/bin/microvm-shutdown )
        }

        rm_vm() {
          name="''${2?usage: nixarchy vm rm <name>}"
          validate_name "$name" "$1"
          dir="$stateDir/$name"
          if [ ! -d "$dir" ]; then
            echo "nixarchy-vm: no VM named '$name'." >&2
            exit 1
          fi
          lock_stopped_vm
          # Removing the directory removes the out-link with it, which is how the
          # GC root goes away -- there is nothing else to clean up.
          rm -rf -- "$dir"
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
              create) operands='<name> [--template t]' ;;
              run) operands='[--detach] <name>' ;;
              console) operands='<name>' ;;
              set-template) operands='<name> <template> [--keep-volumes]' ;;
              stop|rm) operands='[--] <name>' ;;
              *) operands= ;;
            esac
            if [ -n "$operands" ]; then
              printf 'usage: nixarchy vm %s %s\n' "$1" "$operands"
              exit 0
            fi
            ;;
        esac

        case "''${1:-}" in
          # Always 0: the -tcg fallback in `variant` above means this works on
          # every nixarchy machine, KVM or not, so #226's menu group has
          # nothing to gate on beyond "this command exists".
          --check) exit 0 ;;
          templates) shift; list_templates "$@" ;;
          "") list_templates ;;
          list) shift; list_vms "$@" ;;
          create) shift; dispatch_name create_vm 1 "$@" ;;
          run) shift; run_cmd "$@" ;;
          console) shift; dispatch_name console_vm 1 "$@" ;;
          set-template) shift; dispatch_name set_template 2 "$@" ;;
          stop) shift; dispatch_name stop_vm 1 "$@" ;;
          rm) shift; dispatch_name rm_vm 1 "$@" ;;
          -h|--help|help)
            cat <<'USAGE'
    nixarchy vm -- disposable NixOS MicroVMs. No root, no rebuild.

      nixarchy vm templates [--json] List what's available
      nixarchy vm list [--json]       List VMs you have created
      nixarchy vm create <name> [--template t]
                                      Make one (default template: shell)
      nixarchy vm run [--detach] <name>
                                      Build (if needed) and attach -- Ctrl-A X to
                                       leave the console without stopping the VM.
                                       --detach runs it in the background instead
      nixarchy vm console <name>      Attach to a detached VM -- Ctrl-] leaves it running
      nixarchy vm set-template <name> <template> [--keep-volumes]
                                      Switch a stopped VM's template; the next run rebuilds.
                                       Refuses over existing volumes unless told
      nixarchy vm stop <name>         Ask a running VM to shut down
      nixarchy vm rm <name>           Delete a VM and its state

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
