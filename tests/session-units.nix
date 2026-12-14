# The native session's user units ship from a manifest, with no /usr or bare
# /bin/bash left, and never beside a unit the module declares itself (#2258).
{ pkgs, omarchy }:
let
  nativeSession = builtins.pathExists "${omarchy.src}/bin/omarchy-system-session";
  manifest = [
    "app-@autostart.service.d/10-omarchy.conf"
    "app-flatpak-.scope.d/10-omarchy.conf"
    "app-graphical.slice"
    "omarchy-hyprland.service"
    "omarchy-session-shutdown.target"
    "omarchy-session.target"
    "omarchy-sleep-lock.service.d/10-omarchy-session.conf"
  ];
in
pkgs.runCommand "nixarchy-session-units"
  {
    nativeBuildInputs = [
      pkgs.coreutils
      pkgs.findutils
      pkgs.gawk
      pkgs.gnugrep
    ];
  }
  (
    if nativeSession then
      ''
        set -euo pipefail
        units=${omarchy}/lib/systemd/user
        [ -d "$units" ] || { echo "FAIL: $units is missing" >&2; exit 1; }
        (cd "$units" && find . -type f | sed 's|^\./||' | LC_ALL=C sort) > installed
        printf '%s\n' ${pkgs.lib.escapeShellArgs manifest} | LC_ALL=C sort > wanted
        if ! diff -u wanted installed >&2; then
          echo "FAIL: the installed user units are not the manifest" >&2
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
        # Base units the module declares under systemd.user.services, by their attribute names.
        awk '/^      user.services = \{/ {on=1; next} on && /^      \};/ {exit}
             on && match($0, /^        "?([A-Za-z0-9@_.-]+)"? = \{$/, m) {print m[1]".service"}' \
          ${../modules/nixos.nix} > declared
        [ -s declared ] || { echo "FAIL: read no unit names from modules/nixos.nix" >&2; exit 1; }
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
        if [ -e ${omarchy}/lib/systemd/user ]; then
          echo "FAIL: a uwsm pin ships user units it does not start" >&2
          exit 1
        fi
        echo "session units: none on a uwsm pin"
        touch $out
      ''
  )
