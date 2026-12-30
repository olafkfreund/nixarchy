{
  pkgs,
  omarchy,
  omarchySrc,
}:
# A menu install shows what to enable in a terminal, never a pacman failure in a
# notification, and an app's root setup names its NixOS option (#2281).
pkgs.runCommand "nixarchy-install-progress"
  {
    nativeBuildInputs = [
      pkgs.bash
      pkgs.util-linux
    ];
  }
  ''
    bin=${omarchy}/share/omarchy/bin
    if [ ! -e ${omarchySrc}/bin/omarchy-install-progress ]; then
      [ ! -e "$bin/omarchy-install-progress" ] && [ ! -e "$bin/omarchy-apply-app-setup" ] ||
        { echo "the package ships a replacement for a command this pin lacks" >&2; exit 1; }
      echo "this pin installs without omarchy-install-progress"
      touch $out
      exit 0
    fi

    fails=0
    bad() { echo "  FAILED  $1"; fails=$((fails + 1)); }
    mkdir stub
    stub() { printf '#!%s\n%s\n' ${pkgs.bash}/bin/bash "$2" > "stub/$1"; chmod +x "stub/$1"; }
    stub omarchy-launch-floating-terminal-with-presentation 'printf "%s\n" "$#" "$1" > "$LOG"'
    stub record 'printf "<%s>" "$@" > "$LOG"; exit "''${STATUS:-0}"'
    stub sudo 'printf "sudo %s\n" "$*" >> "$LOG"'
    for forbidden in pacman pkexec systemctl usermod modprobe; do
      stub $forbidden 'echo "''${0##*/} $*" >> "$FORBIDDEN"'
    done
    export PATH=$PWD/stub:$PATH LOG=$PWD/log FORBIDDEN=$PWD/forbidden
    progress=$bin/omarchy-install-progress setup=$bin/omarchy-apply-app-setup

    # run EXPECTED-STATUS COMMAND...: stdout is a file, as from the menu.
    run() { local want=$1; shift; rm -f "$LOG"; rc=0; "$@" > stdout 2> stderr || rc=$?; [ "$rc" = "$want" ] || bad "$*: exit $rc, wanted $want: $(cat stderr)"; }
    # What the terminal was asked to run must be the command, argument for argument.
    replays() {
      [ "$(sed -n 1p "$LOG" 2>/dev/null)" = 1 ] || { bad "$1: the terminal did not get one command: $(cat "$LOG" 2>&1)"; return; }
      line=$(sed -n 2p "$LOG"); rm -f "$LOG"
      bash -c "$line"
      [ "$(cat "$LOG" 2>&1)" = "$2" ] || bad "$1: the terminal would run $(cat "$LOG" 2>&1), wanted $2"
    }

    # The menu: omarchy-install-and-launch.
    run 0 "$progress" --open org.app -- "OBS Studio" record "two words" 'a$b' "it's"
    replays menu "<two words><a\$b><it's>"
    # omarchy-agent: opens the window, and reports that nothing was installed.
    run 1 "$progress" --foreground --open org.app "Claude Code" record claude-code
    replays omarchy-agent '<claude-code>'
    # The account panel shows the output itself and needs the status.
    STATUS=7 run 7 "$progress" --foreground --quiet -- Codex record "a b"
    [ "$(cat "$LOG")" = '<a b>' ] || bad "account panel ran $(cat "$LOG")"
    # Already in a terminal: no second window.
    rm -f "$LOG"
    script -qec "$progress -- Font record 'in place'" /dev/null > /dev/null
    [ "$(cat "$LOG" 2>&1)" = '<in place>' ] || bad "in a terminal: $(cat "$LOG" 2>&1)"
    run 2 "$progress" --open org.app
    [ ! -e "$LOG" ] || bad "a call without a command opened a window"

    run 0 "$setup" --check
    # Every app upstream sets up is handled here, so a new one cannot exit 1 in an installer.
    apps=$(sed -n '/^case \$1 in/,/^esac/s/^\([a-z0-9 |-]*\)).*/\1/p' ${omarchySrc}/bin/omarchy-apply-app-setup | tr -d '|')
    [ "$(wc -w <<< "$apps")" -ge 12 ] || bad "read only these apps from upstream: $apps"
    for app in $apps; do
      case $app in --*) continue ;; esac
      want=0; [ "$app" != once ] || want=1
      run "$want" "$setup" "$app"
      case $app in
        mysql | postgresql | mariadb | redis | mongodb | mssql)
          grep -q '^sudo docker run -d --restart unless-stopped .*127\.0\.0\.1:' "$LOG" || bad "$app: $(cat "$LOG" 2>&1)" ;;
        *) [ ! -e "$LOG" ] || bad "$app ran $(cat "$LOG")" ;;
      esac
    done
    # What each message must name, and what would be false in it.
    says() { "$setup" "$1" > /dev/null 2> stderr || true; grep -qF "$2" stderr || bad "$1 does not say '$2': $(cat stderr)"; }
    says 1password programs.chromium.extensions
    says nordvpn services.nordvpn.enable
    says firefox programs.firefox.policies
    says once "was not set up"
    for app in edge zen; do
      "$setup" $app 2> stderr
      ! grep -q 'programs\.' stderr || bad "$app names an option that does not reach it: $(cat stderr)"
    done
    run 1 "$setup" no-such-app

    # What runs as root. The system's folder is a fixture; the caller's PATH, where a
    # person's own programs come first, must never decide it (#2432).
    prompt=''${setup%/*}/omarchy-sudo-prompt
    mkdir sys
    for name in docker tailscale; do printf '#!/bin/sh\n' > sys/$name; chmod +x sys/$name; done
    grep -q /run/current-system/sw/bin "$prompt" || bad "sudo-prompt does not name the system's folder"
    sed "s|/run/current-system/sw/bin|$PWD/sys|g" "$prompt" > prompt; chmod +x prompt
    stub docker 'exit 0'
    stub only-mine 'exit 0'
    as_root() { : > "$LOG"; rc=0; env -u WAYLAND_DISPLAY ./prompt "$@" < /dev/null 2> stderr || rc=$?; }
    as_root /usr/bin/tailscale up
    grep -qx "sudo $PWD/sys/tailscale up" "$LOG" || bad "sudo-prompt /usr/bin/tailscale: $(cat "$LOG" stderr)"
    as_root docker ps
    if grep -q 'type -P' ${omarchySrc}/bin/omarchy-sudo-prompt; then
      grep -qx "sudo $PWD/sys/docker ps" "$LOG" || bad "sudo-prompt docker: $(cat "$LOG" stderr)"
      as_root only-mine
      [ "$rc" = 127 ] && [ ! -s "$LOG" ] || bad "a program only in the caller's PATH: exit $rc, $(cat "$LOG")"
    else
      grep -qx "sudo docker ps" "$LOG" || bad "sudo-prompt docker: $(cat "$LOG" stderr)"
    fi

    # Upstream's removers drop the package and then delete its files, in one root shell.
    # pacman always fails here, so nothing may be deleted.
    mkdir gone
    cp ${../pkgs/omarchy/pacman-shim.sh} gone/pacman; chmod +x gone/pacman; patchShebangs gone
    for name in rm systemctl tailscale dropbox-cli xdg-settings; do
      printf '#!%s\n%s\n' ${pkgs.bash}/bin/bash 'echo "''${0##*/} $*" >> "$LOG"' > gone/$name; chmod +x gone/$name
    done
    printf '#!%s\nexec "$@"\n' ${pkgs.bash}/bin/bash > gone/root; chmod +x gone/root
    # A linked network, whose removal upstream runs before it asks pacman.
    printf '#!%s\n%s\n' ${pkgs.bash}/bin/bash '[ "$1" != list ] || { printf "home\tHome\n"; exit 0; }; echo "rm bridge $*" >> "$LOG"' > gone/omarchy-tailscale-bridge
    chmod +x gone/omarchy-tailscale-bridge
    for remover in ai-ollama service-1password service-dropbox service-tailscale "browser chrome" "browser brave"; do
      read -ra words <<< "$remover"
      : > "$LOG"; rc=0
      HOME=$PWD/home OMARCHY_SUDO=root PATH=$PWD/gone:${omarchy}/bin:$PATH \
        "$bin/omarchy-remove-''${words[0]}" "''${words[@]:1}" > stdout 2> stderr < /dev/null || rc=$?
      [ "$rc" != 0 ] || bad "removing $remover claims to have worked"
      grep -q 'pacman is not how NixOS' stderr stdout || bad "removing $remover never asked pacman: $(cat stderr)"
      ! grep '^rm ' "$LOG" || bad "removing $remover deleted files after pacman failed"
    done
    # Omarchy's script of the same name is not the Omarchy Dictation package.
    # A dictation engine with no package here stops there: the saved engine stays (#2281).
    mkdir -p home/.config/omarchy/defaults; echo voxtype > home/.config/omarchy/defaults/dictation
    for engine in dictate:omarchy-dictation hex:hex-bin; do
      [ -e "$bin/omarchy-install-dictation-''${engine%:*}" ] || continue
      rc=0; HOME=$PWD/home PATH=${omarchy}/bin:$PATH "$bin/omarchy-install-dictation-''${engine%:*}" > stdout 2>&1 < /dev/null || rc=$?
      [ "$rc" != 0 ] && grep -qF "Cannot install [''${engine#*:}]" stdout || bad "installing dictation engine $engine: exit $rc, $(cat stdout)"
      [ "$(cat home/.config/omarchy/defaults/dictation)" = voxtype ] || bad "$engine replaced the saved dictation engine"
    done
    if [ -e "$bin/omarchy-install-dictation-dictate" ]; then
      : > "$LOG"; rc=0
      HOME=$PWD/home PATH=${omarchy}/bin:$PATH "$bin/omarchy-install-dictation-dictate" > stdout 2>&1 < /dev/null || rc=$?
      [ "$rc" != 0 ] && grep -q 'Cannot install \[omarchy-dictation\]' stdout || bad "installing Omarchy Dictation: exit $rc, $(cat stdout)"
      ! PATH=${omarchy}/bin:$PATH "$bin/omarchy-pkg-present" omarchy-dictation || bad "Omarchy Dictation counts as installed"
      # Its program is `dictate`; with that, it is installed.
      mkdir -p have; printf '#!/bin/sh\n' > have/dictate; chmod +x have/dictate
      PATH=$PWD/have:${omarchy}/bin:$PATH "$bin/omarchy-pkg-present" omarchy-dictation || bad "an installed Omarchy Dictation is not seen"
      PATH=$PWD/have:${omarchy}/bin:$PATH "$bin/omarchy-pkg-add" omarchy-dictation > stdout 2>&1 || bad "adding an installed Omarchy Dictation: $(cat stdout)"
    fi
    [ ! -e "$FORBIDDEN" ] || bad "ran: $(cat "$FORBIDDEN")"
    [ ! -e ${omarchy}/share/omarchy/default/polkit/org.omarchy.apply-app-setup.policy ] || bad "the root setup's polkit policy ships"

    [ "$fails" = 0 ] || exit 1
    touch $out
  ''
