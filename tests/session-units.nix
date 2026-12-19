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
      pkgs.findutils
      pkgs.gnugrep
      pkgs.gnused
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
