{ inputs, pkgs, ... }:
# The menu scripts patched to explain and exit 1 (#1304) call no writer.
#
# checks.menu-actions classifies rows; it cannot tell that a patched script
# really stops before its first writer, because it reads text. This runs each
# one with every writer stubbed to record its call, and holds three things:
# nothing was written, the declarative line was printed, and the exit was 1.
# Writes are checked first, so a script that reaches a stub and exits 0
# because the stub succeeded reports the writer, not just its status.
#
# Two cases vary their input on purpose, because a check that holds the input
# constant proves nothing about it: fingerprint with and without fprintd (the
# enabled run must get as far as enrollment), and the timezone under two picks.
let
  shipped = pkgs.nixarchy-omarchy or pkgs.omarchy;
in
pkgs.runCommand "nixarchy-menu-guidance"
  {
    nativeBuildInputs = [
      pkgs.bash
      pkgs.coreutils
      pkgs.gnugrep
    ];
    bin = "${shipped}/share/omarchy/bin";
    rawBin = "${inputs.omarchy}/bin";
    pin = inputs.omarchy.rev or "";
    shell = pkgs.runtimeShell;
  }
  ''
    set -euo pipefail
    real_home=$HOME
    export HOME=$TMPDIR/home
    export XDG_DATA_HOME=$HOME/.local/share
    export XDG_STATE_HOME=$HOME/.local/state
    export XDG_CONFIG_HOME=$HOME/.config
    export XDG_CACHE_HOME=$HOME/.cache
    mkdir -p "$HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME"
    export USER=tester
    base=$PATH
    writes=$TMPDIR/writes
    notify=$TMPDIR/notify

    # mk <dir> <name> <exit> [record]: a stub that exits <exit>.
    mk() {
      mkdir -p "$1"
      if [ "''${4:-}" = record ]; then
        printf '#!%s\necho "%s $*" >> "%s"\nexit %s\n' "$shell" "$2" "$writes" "$3" > "$1/$2"
      else
        printf '#!%s\nexit %s\n' "$shell" "$3" > "$1/$2"
      fi
      chmod +x "$1/$2"
    }

    rec=$TMPDIR/rec
    for w in sudo pkexec hostnamectl nmcli tee usermod gpasswd systemctl pacman omarchy-pkg-drop rm reboot modprobe; do
      mk "$rec" "$w" 0 record
    done
    # timedatectl records only a set-*; a list answers from the pick.
    printf '#!%s\ncase "$1" in\n  set-*) echo "timedatectl $*" >> "%s" ;;\n  list-timezones) cat "%s/pick" ;;\nesac\nexit 0\n' "$shell" "$writes" "$TMPDIR" > "$rec/timedatectl"
    chmod +x "$rec/timedatectl"
    for q in fprintd-verify omarchy-shell omarchy-state; do mk "$rec" "$q" 0; done

    fails=()
    ok=()

    bash ${./quattro-drive.sh} "$bin" "$rawBin"

    # case <label> <stubdir> <marker-file> <marker> <script> [args...]
    run_case() {
      local label=$1 stubs=$2 where=$3 marker=$4 script=$5
      shift 5
      : > "$writes"; : > "$notify"
      export PATH=$stubs:$rec:$bin:$base
      local rc=0
      "$bin/$script" "$@" > "$TMPDIR/out" 2>&1 </dev/null || rc=$?
      local bad=0
      if [ -s "$writes" ]; then
        fails+=("menu-guidance: $label called $(head -n1 "$writes")"); bad=1
      fi
      local file=$TMPDIR/out
      [ "$where" = notify ] && file=$notify
      if ! grep -qF -- "$marker" "$file"; then
        fails+=("menu-guidance: $label did not name $marker"); bad=1
      fi
      if [ "$rc" -ne 1 ]; then
        fails+=("menu-guidance: $label exited $rc"); bad=1
      fi
      if [ "$bad" -eq 0 ]; then ok+=("$label: exit 1, named $marker, no writer called"); fi
    }

    mk "$TMPDIR/s-gum" gum 0
    run_case "dns Cloudflare" "$TMPDIR/s-gum" out 'networking.nameservers' omarchy-dns Cloudflare
    run_case "dns Custom" "$TMPDIR/s-gum" out 'networking.nameservers' omarchy-dns Custom
    # Upstream's edit /etc/fstab and enable a unit (#2258).
    for action in setup remove; do
      for option in swapDevices boot.resumeDevice; do
        run_case "hibernation $action ($option)" "$rec" out "$option" "omarchy-hibernation-$action"
      done
    done
    # edge-only: quattro efcf615 added Setup > Network > Hostname.
    if [ -e "$bin/omarchy-setup-hostname" ]; then
      run_case "setup hostname" "$TMPDIR/s-gum" out 'networking.hostName' omarchy-setup-hostname workshop
    fi

    if [ -f "$rawBin/../etc/sudoers.d/omarchy-bluetooth" ]; then
      for action in start stop; do
        run_case "Bluetooth service $action" "$rec" out 'hardware.bluetooth.enable' omarchy-bluetooth "$action"
        run_case "Bluetooth service $action JSON" "$rec" out 'hardware.bluetooth.enable' omarchy-bluetooth --json "$action"
      done
      bt=$TMPDIR/bt
      mkdir -p "$bt"
      printf '#!%s\nif [ "$*" = "is-active bluetooth.service" ]; then\n  echo inactive\n  exit 3\nfi\necho "systemctl $*" >> "%s"\nexit 92\n' "$shell" "$writes" > "$bt/systemctl"
      chmod +x "$bt/systemctl"
      : > "$writes"
      PATH=$bt:$rec:$bin:$base "$bin/omarchy-bluetooth" status > "$TMPDIR/bt-status"
      grep -qF 'hardware.bluetooth.enable' "$TMPDIR/bt-status"
      [ ! -s "$writes" ]
    fi

    for tiny in omarchy-system-reboot-tiny omarchy-system-tiny; do
      [ -f "$rawBin/$tiny" ] || continue
      export PATH=$base
      export XDG_RUNTIME_DIR=$TMPDIR/tiny-runtime
      export OMARCHY_TINY_CMDLINE=$TMPDIR/cmdline
      mkdir -p "$XDG_RUNTIME_DIR"
      printf '%s\n' omarchy.tiny > "$OMARCHY_TINY_CMDLINE"
      mk "$TMPDIR/tiny-bin" omarchy-system 0 record
      mk "$TMPDIR/tiny-bin" touch 0 record
      mk "$TMPDIR/tiny-bin" mkdir 0 record
      run_case "$tiny (default)" "$TMPDIR/tiny-bin" out 'Tiny is unavailable' "$tiny"
      actions=(off take status)
      if [ "$tiny" = omarchy-system-tiny ]; then actions+=(on); fi
      for action in "''${actions[@]}"; do
        run_case "$tiny $action" "$TMPDIR/tiny-bin" out 'Tiny is unavailable' "$tiny" "$action"
      done
      [ -z "$(ls -A "$XDG_RUNTIME_DIR")" ]
      [ ! -e "$XDG_STATE_HOME/omarchy/tiny" ]
      tree=$bin/..
      menu=$tree/default/omarchy/omarchy-menu.jsonc
      if grep -Fq 'system.tiny' "$menu"; then
        echo "Tiny is reachable from the packaged menu" >&2
        exit 1
      fi
      grep -F '"system.reboot":' "$menu" | grep -F '"alt":"system.firmware"' >/dev/null
      if grep -Ei 'tiny' "$tree/default/uwsm/default" | grep -Ev '^[[:space:]]*#'; then
        echo "Tiny is reachable from the packaged login hook" >&2
        exit 1
      fi
    done

    export PATH=$base
    if [ -f "$rawBin/omarchy-system-tiny" ]; then
      (
        unset OMARCHY_TINY DBUS_SESSION_BUS_ADDRESS
        desktop=$TMPDIR/desktop
        mkdir -p "$desktop"
        mk "$desktop" hyprctl 0
        mk "$desktop" omarchy-i18n 0
        printf '#!%s\nprintf "%%s\\n" "$*" >> "%s"\necho "u 732"\n' "$shell" "$notify" > "$desktop/busctl"
        chmod +x "$desktop/busctl"
        export PATH=$desktop:$bin:$base
        [ "$(omarchy-notification-send -p 'Test hint')" = 732 ]
        : > "$notify"
        for attempt in 1 2; do omarchy-hyprland-window-tile; done
        [ -f "$XDG_STATE_HOME/omarchy/window-tile-hinted" ]
        [ "$(wc -l < "$notify")" -eq 1 ]
        grep -qF 'org.freedesktop.Notifications Notify' "$notify"
      )
    fi

    if [ -f "$rawBin/../default/splash/plymouth" ]; then
      tree=$bin/..
      splash=$tree/default/splash
      # The boot shell.qml is also vendored. Only greeter.qml starts at login.
      greeterFiles=("$tree/../../libexec/nixarchy-greetd" "$splash/greeter.lua"
        "$splash/ui/greeter.qml" "$splash/ui/"[A-Z]*.qml
        "$tree/default/sddm/hyprland.lua" "$tree/../sddm/themes/omarchy/"*.qml)
      for file in "''${greeterFiles[@]}"; do
        [ -s "$file" ]
        if grep -E '(default/splash|omarchy-splash)/plymouth|/ui/shell\.qml' "$file"; then
          echo "$file: greeter reaches the Arch splash unlock path" >&2
          exit 1
        fi
      done
    fi

    if [ -f "$rawBin/omarchy-install-gaming-epic" ]; then
      run_case 'Epic installer' "$rec" out 'Manage game software declaratively' omarchy-install-gaming-epic
    fi

    for action in install remove; do
      name=omarchy-$action-gaming-xbox-controllers
      if [ -f "$rawBin/$name" ]; then
        run_case "$name" "$rec" out 'Manage Xbox controller drivers' "$name"
      fi
    done

    # pick <kind> <setup|remove>: the command as this pin ships it. #21459 merged each
    # pair into omarchy-security-<kind>, whose removal is --disable (#2155).
    pick() {
      if [ -e "$rawBin/omarchy-security-$1" ]; then
        if [ "$2" = remove ]; then echo "omarchy-security-$1 --disable"; else echo "omarchy-security-$1"; fi
      else
        echo "omarchy-$2-security-$1"
      fi
    }
    mk "$TMPDIR/s-sd-set" gum 0
    mk "$TMPDIR/s-sd-set" omarchy-sudo-docker 0
    # shellcheck disable=SC2046
    run_case "setup sudoless-docker" "$TMPDIR/s-sd-set" out 'extraGroups' $(pick sudoless-docker setup)
    mk "$TMPDIR/s-sd-rm" gum 0
    mk "$TMPDIR/s-sd-rm" omarchy-sudo-docker 1
    # shellcheck disable=SC2046
    run_case "remove sudoless-docker" "$TMPDIR/s-sd-rm" out 'extraGroups' $(pick sudoless-docker remove)

    # shellcheck disable=SC2046
    run_case "remove fido2" "$TMPDIR/s-gum" out 'only then delete the registration' $(pick fido2 remove)

    # The merged scripts' status probe reads the PAM stack through $stacks, which
    # the literal-path guard cannot see, so every --active arm must be ours (#2155).
    for kind in fido2 fingerprint; do
      [ -e "$rawBin/omarchy-security-$kind" ] || continue
      arms=$(grep -F -- '--active)' "$bin/omarchy-security-$kind" || true)
      test -n "$arms"
      other=$(grep -vF 'stacks=/etc/pam.d; grep -qs pam_' <<<"$arms" || true)
      if [ -n "$other" ]; then
        echo "omarchy-security-$kind has an --active arm that is not the read-only probe:" >&2
        echo "$arms" >&2
        exit 1
      fi
    done

    mk "$TMPDIR/s-fp" gum 0
    mk "$TMPDIR/s-fp" omarchy-hw-fingerprint 0
    fp=$(pick fingerprint setup)
    run_case "setup fingerprint, fprintd off" "$TMPDIR/s-fp" out 'Enable the reader first' "$fp" --terminal

    # The opposite: with fprintd on, the guard must let the script reach enrollment.
    mk "$TMPDIR/s-fp-on" gum 0
    mk "$TMPDIR/s-fp-on" omarchy-hw-fingerprint 0
    mk "$TMPDIR/s-fp-on" fprintd-enroll 0
    : > "$writes"
    export PATH=$TMPDIR/s-fp-on:$rec:$bin:$base
    bash "$bin/$fp" --terminal > "$TMPDIR/out" 2>&1 </dev/null || true
    if grep -qx 'sudo fprintd-enroll tester' "$writes"; then
      ok+=("setup fingerprint, fprintd on: reached sudo fprintd-enroll tester")
    else
      fails+=("menu-guidance: setup fingerprint never reaches fprintd-enroll with fprintd on")
    fi

    # The timezone under two picks: the line must carry the pick it was given.
    for tz in Europe/Oslo Asia/Tokyo; do
      printf '%s\n' "$tz" > "$TMPDIR/pick"
      mkdir -p "$TMPDIR/s-tz"
      printf '#!%s\ncat "%s/pick"\n' "$shell" "$TMPDIR" > "$TMPDIR/s-tz/omarchy-menu-select"
      printf '#!%s\necho "$*" >> "%s"\n' "$shell" "$notify" > "$TMPDIR/s-tz/omarchy-notification-send"
      chmod +x "$TMPDIR"/s-tz/*
      run_case "timezone $tz" "$TMPDIR/s-tz" notify "time.timeZone = \"$tz\"" omarchy-menu-timezone
    done

    # Use only recorders on the remover's PATH. The runner itself uses the build tools.
    export PATH=$base
    gaming=$TMPDIR/gaming
    mkdir -p "$gaming"
    export gaming writes
    recorders="pgrep pkill kill killall ps sleep sudo pkexec pacman omarchy-pkg-present
      omarchy-pkg-drop omarchy-lifecycle-dispatch update-desktop-database rm"
    export recorders
    for tool in $recorders; do
      mk "$gaming/bin" "$tool" 0 record
    done
    printf '#!%s\nprintf "nixarchy-app-disable %%s %%s\\n" "$#" "$*" >> "$writes"\nexit "$writer_status"\n' \
      "$shell" > "$gaming/bin/nixarchy-app-disable"
    chmod +x "$gaming/bin/nixarchy-app-disable"

    ${pkgs.python3}/bin/python3 -I - <<'PYTHON'
    import os
    import shutil
    import subprocess
    from pathlib import Path

    raw, package, root, log = map(Path, (os.environ[k] for k in ("rawBin", "bin", "gaming", "writes")))
    prefix = "omarchy-remove-gaming-"
    mapped = "heroic lutris minecraft moonlight retroarch steam".split()
    refusal = {"battlenet": "Manage Battle.net in your NixOS configuration."}
    no_epic = {"c3bc97e5a35245fc57e81048227e214a1ca64ee5", "885482ad0c17a54e8fdc4f4fe7998a21a911f14a"}
    pin = os.environ["pin"]
    if pin == "68a637db93ab5bdfcb839bff3005814445533ab4" or (
        pin not in no_epic and (raw / (prefix + "epic")).exists()
    ):
        refusal["epic"] = "Manage game software declaratively in your NixOS configuration."
    expected = set(mapped) | refusal.keys() | {"geforce-now", "xbox-cloud", "xbox-controllers"}
    if (raw / "omarchy-install-gaming-tools").exists():  # 237a63e dropped both halves
        expected.add("tools")
    for tree in raw, package:
        names = {p.name[len(prefix):] for p in tree.glob(prefix + "*") if p.is_file() and os.access(p, os.X_OK)}
        entries = {p.name[len(prefix):] for p in tree.glob(prefix + "*")}
        assert names == entries == expected, f"{tree}: executable inventory {sorted(names)}, entries {sorted(entries)}"

    def preflight(path):
        name = path.name[len(prefix):]
        source = (raw / path.name).read_bytes().split(b"\n")
        headers = [line for line in source if line.startswith(b"# omarchy:") and b"requires-sudo" not in line]
        assert len(headers) == 1 and headers[0].startswith(b"# omarchy:summary="), f"{path.name}: unexpected metadata"
        body = (f'exec nixarchy-app-disable {name}' if name in mapped else
                f'echo "{refusal[name]}" >&2\nexit 1')
        shebang, _, rest = path.read_bytes().partition(b"\n")
        if shebang not in {b"#!${pkgs.bash}/bin/bash", b"#!${pkgs.bashInteractive}/bin/bash"} or (
            rest != b"\n" + headers[0] + b"\n\n" + body.encode() + b"\n"
        ):
            raise ValueError(f"{path.name}: unexpected executable body or dispatch metadata")

    protected = [package / (prefix + name) for name in [*mapped, *refusal]]
    for path in protected:
        preflight(path)

    home = root / "home"
    stubs = root / "bin"
    env = dict(HOME=str(home), USER="tester", PATH=str(stubs), writes=str(log))
    for key in ("DATA", "CONFIG", "CACHE", "STATE"):
        env[f"XDG_{key}_HOME"] = str(root / "xdg" / key.lower())
    for tool in [*os.environ["recorders"].split(), "nixarchy-app-disable"]:
        assert shutil.which(tool, path=env["PATH"]) == str(stubs / tool), tool

    paths = [home / p for p in ("Games/battlenet/drive_c/save", "Games/Heroic/game", ".wine/drive_c/save",
                                 ".minecraft/saves/world/level.dat", ".steam/libraryfolders.vdf")]
    for data in (home / ".local/share", Path(env["XDG_DATA_HOME"])):
        paths.extend(data / p for p in ("Steam/steamapps/common/game", "lutris/library", "com.epicgames.eglv2/prefix/save"))
    for config in (home / ".config", Path(env["XDG_CONFIG_HOME"])):
        paths.extend(config / p for p in ("autostart/epic-games-launcher.desktop", "autostart/eglv2.desktop",
                                          "Moonlight Game Streaming Project/hosts", "retroarch/saves/game.srm",
                                          "heroic/settings.json", "steam/settings"))
    for cache in (home / ".cache", Path(env["XDG_CACHE_HOME"])):
        paths.extend(cache / p for p in ("steam/cache", "com.epicgames.eglv2/cache"))
    outside = root.parent / "outside-gaming"
    paths.append(outside)
    for p in paths:
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(os.fsencode(p))
    (home / "Games/Heroic/library").symlink_to(outside)

    def snapshot():
        return {p: (("link", os.readlink(p)) if p.is_symlink() else None if p.is_dir() else p.read_bytes())
                for p in [outside, *home.rglob("*"), *(root / "xdg").rglob("*")]}

    baseline = snapshot()

    def exercise(path):
        preflight(path)
        name = path.name[len(prefix):]
        for status in ([0, 73] if name in mapped else [0]):
            log.write_bytes(b"")
            result = subprocess.run([path], env=dict(env, writer_status=str(status)), cwd=home,
                                    stdin=subprocess.DEVNULL, capture_output=True, timeout=10)
            calls = f"nixarchy-app-disable 1 {name}\n".encode() if name in mapped else b""
            stderr = b"" if name in mapped else (refusal[name] + "\n").encode()
            assert log.read_bytes() == calls, f"{path.name}: calls {log.read_bytes()!r}, expected {calls!r}"
            assert result.returncode == (status if name in mapped else 1), f"{path.name}: exit {result.returncode}"
            assert (result.stdout, result.stderr) == (b"", stderr), f"{path.name}: {result.stdout!r} {result.stderr!r}"
            assert snapshot() == baseline, f"{path.name}: fixture changed"

    for path in protected:
        exercise(path)

    # Exercise the same byte guard on a private copy. Even a broken guard cannot
    # execute the raw mutation: only the restored copy reaches exercise().
    steam = package / (prefix + "steam")
    copy = root / steam.name
    good = steam.read_bytes()
    original = (raw / steam.name).read_bytes().splitlines(keepends=True)[1:]
    upstream_body = b"".join(line for line in original if not line.startswith(b"# omarchy:"))
    delegate = b"exec nixarchy-app-disable steam\n"
    for label, broken in [
        ("upstream body", good.removesuffix(delegate) + upstream_body.lstrip(b"\n")),
        ("wrong ID", good.removesuffix(delegate) + b"exec nixarchy-app-disable heroic\n"),
    ]:
        copy.write_bytes(broken)
        copy.chmod(0o755)
        log.write_bytes(b"untouched\n")
        try:
            preflight(copy)
        except ValueError as error:
            assert copy.name in str(error), error
            print(f"{label} rejected: {error}")
        else:
            raise AssertionError(f"{copy.name}: guard accepted {label}")
        assert log.read_bytes() == b"untouched\n" and snapshot() == baseline, f"{label}: side effects"
        copy.write_bytes(good)
        exercise(copy)
    PYTHON

    [ ! -e "$real_home" ] || fails+=("menu-guidance: wrote outside the fixture: $real_home")

    if [ "''${#ok[@]}" -gt 0 ]; then printf 'ok: %s\n' "''${ok[@]}"; fi
    if [ "''${#fails[@]}" -gt 0 ]; then
      printf '%s\n' "''${fails[@]}" >&2
      exit 1
    fi
    touch $out
  ''
