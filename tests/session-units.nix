# The native session's user units ship from a manifest, with no /usr or bare
# /bin/bash left, and never beside a unit the module declares itself (#2258).
{
  pkgs,
  omarchy,
  userServices,
}:
let
  nativeSession = builtins.pathExists "${omarchy.src}/bin/omarchy-system-session";
  # Quattro's Tailscale bridges (#2350); the tag has none.
  shipsBridge = builtins.pathExists "${omarchy.src}/default/systemd/user/omarchy-tailscale-bridge@.service";
  bridgeUnits = [
    "omarchy-tailscale-bridge-receive@.service"
    "omarchy-tailscale-bridge@.service"
  ];
  manifest = pkgs.lib.optionals shipsBridge bridgeUnits ++ [
    "app-.scope.d/10-omarchy.conf"
    "app-@autostart.service.d/10-omarchy.conf"
    "app-flatpak-.scope.d/10-omarchy-session.conf"
    "omarchy-hyprland.service"
    "omarchy-session-shutdown.target"
    "omarchy-session.target"
    "omarchy-sleep-lock.service.d/10-omarchy-session.conf"
  ];
  # Base units the evaluated module declares; a drop-in beside a shipped unit is the design.
  # The sleep monitor keeps upstream's lifetime on each pin (#2258).
  sleepPartOf = pkgs.lib.concatStringsSep " " userServices.omarchy-sleep-lock.partOf;
  declared = map (n: "${n}.service") (
    builtins.attrNames (pkgs.lib.filterAttrs (_: s: s.overrideStrategy != "asDropin") userServices)
  );
in
pkgs.runCommand "nixarchy-session-units"
  {
    nativeBuildInputs = [
      pkgs.coreutils
      pkgs.diffutils
      pkgs.findutils
      pkgs.gawk
      pkgs.git
      pkgs.gnugrep
      pkgs.gnused
      pkgs.iproute2
      pkgs.jq
      pkgs.openssh
      pkgs.python3
      pkgs.util-linux
    ];
  }
  (
    if nativeSession then
      ''
        set -euo pipefail
        want=$(sed -n 's/^PartOf=//p' ${omarchy}/share/omarchy/default/systemd/user/omarchy-sleep-lock.service)
        [ -n "$want" ] || { echo "FAIL: read no PartOf from upstream's omarchy-sleep-lock.service" >&2; exit 1; }
        if [ "$want" != ${pkgs.lib.escapeShellArg sleepPartOf} ]; then
          echo "FAIL: omarchy-sleep-lock is PartOf ${sleepPartOf}; upstream's unit says $want" >&2
          exit 1
        fi
        units=${omarchy}/lib/systemd/user
        [ -d "$units" ] || { echo "FAIL: $units is missing" >&2; exit 1; }
        (cd "$units" && find . -type f | sed 's|^\./||' | LC_ALL=C sort) > installed
        printf '%s\n' ${pkgs.lib.escapeShellArgs manifest} | LC_ALL=C sort > wanted
        if ! diff -u wanted installed >&2; then
          echo "FAIL: the installed user units are not the manifest" >&2
          exit 1
        fi
        # modules/nixos.nix links upstream's slice unrewritten (#2272).
        slice=${omarchy}/share/omarchy/etc/systemd/user/app-graphical.slice
        [ -f "$slice" ] || { echo "FAIL: $slice is missing" >&2; exit 1; }
        if grep -nE '/usr/|/bin/bash' "$slice" >&2; then
          echo "FAIL: upstream's app-graphical.slice needs a rewrite now; link a rewritten copy" >&2
          exit 1
        fi
        if grep -rn '/usr/' "$units" >&2; then
          echo "FAIL: a session unit still names /usr" >&2
          exit 1
        fi
        if grep -rnE '(^|[=[:space:]])-?/bin/bash' "$units" >&2; then
          echo "FAIL: a session unit runs /bin/bash, which NixOS does not have" >&2
          exit 1
        fi
        ${pkgs.lib.optionalString shipsBridge ''
          # #2350: enable links named instances from [Install]; nothing links a bare template.
          installTarget() { sed -n '/^\[Install\]/,/^\[/s/^WantedBy=//p' "$units/$1"; }
          for pair in omarchy-tailscale-bridge@.service:default.target \
            omarchy-tailscale-bridge-receive@.service:graphical-session.target; do
            got=$(installTarget "''${pair%%:*}")
            [ "$got" = "''${pair#*:}" ] || { echo "FAIL: ''${pair%%:*}'s [Install] WantedBy is '$got', want ''${pair#*:}" >&2; exit 1; }
          done
          if find -L "$units" -path '*.wants/*' -name 'omarchy-tailscale-bridge*' | grep . >&2; then
            echo "FAIL: a bare bridge template is linked into a .wants directory" >&2
            exit 1
          fi
          b=$units/omarchy-tailscale-bridge@.service
          grep -qx 'ConditionPathExists=/run/current-system/sw/bin/tailscaled' "$b" &&
            grep -q '^ExecStart=/run/current-system/sw/bin/tailscaled ' "$b" ||
            { echo "FAIL: the bridge does not run and gate on /run/current-system/sw/bin/tailscaled" >&2; exit 1; }
          grep -qx 'ExecStart=/run/current-system/sw/bin/omarchy-tailscale-receive --bridge %i' \
            "$units/omarchy-tailscale-bridge-receive@.service" &&
            [ -x ${omarchy}/bin/omarchy-tailscale-receive ] ||
            { echo "FAIL: the bridge receiver does not run the package's omarchy-tailscale-receive" >&2; exit 1; }

          # #2350: `add` must save no store path, which a collection deletes; run the built function.
          script=${omarchy}/share/omarchy/bin/omarchy-tailscale-bridge upstream=${omarchy.src}/bin/omarchy-tailscale-bridge
          callers=$(grep -cxF '  enable_units "$name" || add_failed "$name" "$attempt"' "$script" || true)
          [ "$callers" = 2 ] || { echo "FAIL: $callers of the bridge's 2 callers run enable_units and add_failed" >&2; exit 1; }
          if grep -nF 'enable --now $(units' "$script" >&2; then
            echo "FAIL: the bridge still runs systemctl --user enable" >&2
            exit 1
          fi
          { sed -n '/^units() {/p; /^enable_units() {/,/^}/p' "$script"; printf 'enable_units work\n'; } > enable.sh
          mkdir stub
          printf '%s\n' '#!${pkgs.runtimeShell}' 'echo "$*" >> "$CALLS"' '[ "$2" != start ] || exit "''${START_RC:-0}"' > stub/systemctl
          chmod +x stub/systemctl
          main=omarchy-tailscale-bridge recv=omarchy-tailscale-bridge-receive
          enable() { CALLS=$PWD/calls XDG_CONFIG_HOME=$PWD/$1 PATH=$PWD/stub:$PATH ${pkgs.runtimeShell} -euo pipefail enable.sh; }
          links() { (cd "$1/systemd/user" && find . ! -type d -printf '%P -> %l\n' | sort); }
          printf '%s\n' "default.target.wants/$main@work.service -> /etc/systemd/user/$main@.service" \
            "graphical-session.target.wants/$recv@work.service -> /etc/systemd/user/$recv@.service" > want
          # The four links the old `add` made, to a build that has been collected.
          d=old/systemd/user gone=/nix/store/00000000000000000000000000000000-omarchy-edge-gone/share/systemd/user
          mkdir -p "$d/default.target.wants" "$d/graphical-session.target.wants"
          ln -s "$gone/$main@.service" "$d/$main@work.service"
          ln -s "$gone/$recv@.service" "$d/$recv@work.service"
          ln -s "$gone/$main@.service" "$d/default.target.wants/$main@work.service"
          ln -s "$gone/$recv@.service" "$d/graphical-session.target.wants/$recv@work.service"
          cp -a old oldlinks
          enable old || { echo "FAIL: enable_units failed over an old bridge's links" >&2; exit 1; }
          links old | diff want - >&2 || { echo "FAIL: an old bridge's links are not replaced by the two /etc links" >&2; exit 1; }
          printf '%s\n' '--user daemon-reload' "--user start $main@work.service $recv@work.service" | diff - calls >&2 ||
            { echo "FAIL: enable_units does not reload and start both units" >&2; exit 1; }
          enable old || { echo "FAIL: a second add fails on its own links" >&2; exit 1; }
          for n in $(seq 20); do
            mkdir -p "pair$n" && cp -a oldlinks/. "pair$n/"
            enable "pair$n" & a=$!
            enable "pair$n" & b=$!
            { wait "$a" && wait "$b"; } || { echo "FAIL: two adds at once: one fails" >&2; exit 1; }
            links "pair$n" | diff want - >&2 || { echo "FAIL: two adds at once leave other links" >&2; exit 1; }
          done
          # What the user put there stays.
          for kind in mask file link store; do
            mkdir -p "$kind/systemd/user"
            unit=$kind/systemd/user/$main@work.service
            case $kind in
              mask) ln -s /dev/null "$unit" ;;
              file) echo mine > "$unit" ;;
              link) ln -s "$PWD/mine@.service" "$unit" ;;
              store) ln -s "/nix/store/00000000000000000000000000000000-my-units/share/systemd/user/$main@.service" "$unit" ;;
            esac
            before=$(stat -c '%F %N' "$unit")
            enable "$kind" || { echo "FAIL: enable_units fails beside the user's own $kind" >&2; exit 1; }
            [ "$(stat -c '%F %N' "$unit")" = "$before" ] || { echo "FAIL: enable_units replaced the user's own $kind" >&2; exit 1; }
          done
          for kind in wmask wfile; do
            mkdir -p "$kind/systemd/user/default.target.wants"
            unit=$kind/systemd/user/default.target.wants/$main@work.service
            case $kind in
              wmask) ln -s /dev/null "$unit" ;;
              wfile) echo mine > "$unit" ;;
            esac
            before=$(stat -c '%F %N' "$unit")
            if enable "$kind"; then echo "FAIL: enable_units does not report the user's own .wants entry ($kind)" >&2; exit 1; fi
            [ "$(stat -c '%F %N' "$unit")" = "$before" ] || { echo "FAIL: enable_units replaced the user's own .wants entry ($kind)" >&2; exit 1; }
          done
          if START_RC=1 enable failing; then
            echo "FAIL: enable_units hides a unit that did not start" >&2
            exit 1
          fi

          # #2386: the whole script, where Home Manager owns the files it edits.
          fail() { echo "FAIL: bridge, $case: $*" >&2; exit 1; }
          stub() { { echo '#!${pkgs.runtimeShell}'; cat; } > "fake/$1"; chmod +x "fake/$1"; }
          mkdir fake run
          stub tailscale <<'EOF'
          case "$*" in
            *status*) echo '{"BackendState":"Running","CurrentTailnet":{"Name":"example.com","MagicDNSSuffix":"ex.ts.net"}}' ;;
            *) echo '[]' ;;
          esac
          EOF
          stub systemctl <<'EOF'
          echo "$*" >> "$CALLS"
          case "$2" in start | enable) exit "$START_RC" ;; esac
          EOF
          stub omarchy-notification-send <<'EOF'
          echo "$*" >> "$NOTES"
          EOF
          for c in omarchy-i18n omarchy-runs-browser omarchy-restart-browser omarchy-shell omarchy-refresh-shell tailscaled; do stub "$c" < /dev/null; done
          # quattro e51e1f0: add refuses first when Tailscale is not installed.
          ln -s ${omarchy}/bin/omarchy-cmd-present fake/
          sock=$PWD/run/omarchy-tailscale-bridge-example.com.sock
          python3 -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$sock"
          # bridge <home> <script> <args>: its status, with output in <home>.out
          bridge() {
            env -i HOME="$PWD/$1" XDG_RUNTIME_DIR="$PWD/run" PATH="$PWD/fake:$PATH" \
              CALLS="$PWD/$1.calls" NOTES="$PWD/$1.notes" START_RC="$rc" \
              ${pkgs.runtimeShell} "$2" "''${@:3}" < /dev/null > "$1.out" 2> "$1.err"
          }
          include='~/.config/omarchy/ssh/tailscale-bridges.conf'
          sshWarning='ssh does not know the bridge' webWarning='A browser does not open the bridge websites'
          sshFix="programs.ssh.includes = [ \"$include\" ];"
          owned() { mkdir "$1.ro"; cat > "$1.ro/file"; chmod 555 "$1.ro"; ln -s "$PWD/$1.ro/file" "$1/$2"; }
          warns() { # <home> <text> <yes|no>
            for where in "$1.err" "$1.notes"; do
              got=no; if [ -e "$where" ] && grep -qF "$2" "$where"; then got=yes; fi
              [ "$got" = "$3" ] || fail "'$2' in $where: $got, want $3"
            done
          }
          files() { (cd "$1" && find . -type f ! -path './.local/*' | sort | while read -r f; do echo "== $f $(stat -c %a "$f")"; cat "$f"; done); }
          # What ssh itself does with the include of a case.
          proxied() {
            sed "s|~/|$PWD/$1/|g" "$1/.ssh/config" > "$1.sshconf"
            effective=$(ssh -G -F "$1.sshconf" server.example.com.local) || fail "ssh cannot read the configuration"
            [[ $effective == *"proxycommand omarchy-tailscale-bridge connect"* ]]
          }
          for case in plain nossh managed included scoped unindented flags failing; do
            h=home-$case rc=0
            mkdir -p "$h/.config"
            [ "$case" = nossh ] || mkdir -m 700 "$h/.ssh"
            wantSsh=no wantWeb=no
            case $case in
              plain | failing) echo 'Host x' > "$h/.ssh/config"; echo --flag > "$h/.config/chromium-flags.conf" ;;
              managed) echo 'Host x' | owned "$h" .ssh/config; wantSsh=yes ;;
              included) printf '%s\n' "Include ~/other.conf $include" "" 'Host x' | owned "$h" .ssh/config ;;
              scoped) printf '%s\n' 'Host x' "  Include $include" | owned "$h" .ssh/config; wantSsh=yes ;;
              unindented) printf '%s\n' 'Host x' "Include $include" | owned "$h" .ssh/config; wantSsh=yes ;;
              flags) echo 'Host x' > "$h/.ssh/config"; echo --flag | owned "$h" .config/chromium-flags.conf; wantWeb=yes ;;
            esac
            if [ -e "$h.ro" ]; then
              cp "$h.ro/file" "$h.before"
              if touch "$h.ro/probe" 2>/dev/null; then fail "the read-only directory is writable, so this proves nothing"; fi
            fi
            state=$h/.local/state/omarchy/tailscale-bridges/example.com
            bothUnits="omarchy-tailscale-bridge@example.com.service omarchy-tailscale-bridge-receive@example.com.service"
            if [ "$case" = failing ]; then
              rc=1
              if bridge "$h" "$script" add example.com; then fail "add hides a failed start"; fi
              [ ! -e "$state" ] || fail "a failed start leaves the bridge's state"
              continue
            fi
            bridge "$h" "$script" add example.com || { cat "$h.err" >&2; fail "add fails"; }
            grep -qx -- "--user start $bothUnits" "$h.calls" || fail "add does not start both units"
            grep -qx 'MAGICDNS=ex.ts.net' "$state/env" || fail "add does not save the MagicDNS name"
            warns "$h" "$sshWarning" "$wantSsh"
            warns "$h" "$sshFix" "$wantSsh"
            warns "$h" "$webWarning" "$wantWeb"
            warns "$h" "$PWD/$h/.config/chromium-flags.conf" "$wantWeb"
            case $case in
              scoped | unindented | managed) if proxied "$h"; then fail "ssh reaches the bridge, so the warning is wrong"; fi ;;
              *) proxied "$h" || fail "ssh does not reach the bridge" ;;
            esac
            case $case in plain | nossh)
              mkdir -p "up-$h/.config"
              if [ "$case" = plain ]; then
                mkdir -m 700 "up-$h/.ssh"; echo 'Host x' > "up-$h/.ssh/config"; echo --flag > "up-$h/.config/chromium-flags.conf"
              fi
              bridge "up-$h" "$upstream" add example.com || fail "upstream's own add fails"
              diff <(files "up-$h") <(files "$h") >&2 || fail "add writes other files than upstream's" ;;
            esac
            rm -f "$h.notes"
            bridge "$h" "$script" remove example.com || { cat "$h.err" >&2; fail "remove fails"; }
            warns "$h" "$sshWarning" no
            warns "$h" "$webWarning" no
            grep -qx -- "--user disable --now $bothUnits" "$h.calls" || fail "remove does not disable both units"
            [ ! -e "$state" ] || fail "remove leaves the bridge's state"
            if grep -rq 'example.com' "$h/.config/omarchy"; then fail "remove leaves the bridge in a generated file"; fi
            case $case in plain | nossh)
              bridge "up-$h" "$upstream" remove example.com || fail "upstream's own remove fails"
              diff <(files "up-$h") <(files "$h") >&2 || fail "remove writes other files than upstream's" ;;
            esac
            if [ -e "$h.ro" ]; then
              cmp "$h.before" "$h.ro/file" || fail "the managed file changed"
              [ "$(ls -A "$h.ro")" = file ] || fail "a file was left beside the managed one"
              [ -n "$(find "$h" -type l -lname "$PWD/$h.ro/file")" ] || fail "the managed link was replaced"
            fi
          done
        ''}
        # Every hook interpreter is a store path, so a stopping session cannot run the next generation's.
        hooks=$(grep -hoE '^Exec[A-Za-z]+=-?[^ ]+' "$units/omarchy-hyprland.service" | grep -v '^ExecStart=' || true)
        [ -n "$hooks" ] || { echo "FAIL: read no hook lines from omarchy-hyprland.service" >&2; exit 1; }
        if printf '%s\n' "$hooks" | grep -vE '=-?/nix/store/[a-z0-9]{32}-[^/]+/bin/bash$' >&2; then
          echo "FAIL: a session hook does not run a store bash" >&2
          exit 1
        fi
        printf '%s\n' ${pkgs.lib.escapeShellArgs declared} > declared
        [ -s declared ] || { echo "FAIL: the evaluated module declares no user services" >&2; exit 1; }
        for f in $(cat installed); do
          case $f in */*) continue ;; esac
          if grep -qxF "$f" declared; then
            echo "FAIL: $f is shipped as a base unit and also declared by the module" >&2
            exit 1
          fi
        done
        echo "session units: $(wc -l < installed) files, the manifest exactly"
        touch $out
      ''
    else
      ''
        set -euo pipefail
        want=$(sed -n 's/^PartOf=//p' ${omarchy}/share/omarchy/default/systemd/user/omarchy-sleep-lock.service)
        [ -n "$want" ] || { echo "FAIL: read no PartOf from upstream's omarchy-sleep-lock.service" >&2; exit 1; }
        if [ "$want" != ${pkgs.lib.escapeShellArg sleepPartOf} ]; then
          echo "FAIL: omarchy-sleep-lock is PartOf ${sleepPartOf}; upstream's unit says $want" >&2
          exit 1
        fi
        if [ -e ${omarchy}/lib/systemd/user ]; then
          echo "FAIL: a uwsm pin ships user units it does not start" >&2
          exit 1
        fi
        echo "session units: none on a uwsm pin"
        touch $out
      ''
  )
