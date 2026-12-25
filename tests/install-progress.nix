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

    # What runs as root: a /usr/bin command NixOS lacks, and one found by name.
    prompt=''${setup%/*}/omarchy-sudo-prompt
    for case in "/usr/bin/tailscale up|/run/current-system/sw/bin/tailscale up" "docker ps|docker ps"; do
      : > "$LOG"
      read -ra words <<< "''${case%|*}"
      env -u WAYLAND_DISPLAY "$prompt" "''${words[@]}" < /dev/null
      grep -qx "sudo ''${case#*|}" "$LOG" || bad "sudo-prompt ''${case%|*}: $(cat "$LOG")"
    done
    [ ! -e "$FORBIDDEN" ] || bad "ran: $(cat "$FORBIDDEN")"
    [ ! -e ${omarchy}/share/omarchy/default/polkit/org.omarchy.apply-app-setup.policy ] || bad "the root setup's polkit policy ships"

    [ "$fails" = 0 ] || exit 1
    touch $out
  ''
