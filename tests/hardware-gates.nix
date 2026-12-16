{
  pkgs,
  reference,
  upstream,
}:
# Quattro's hardware-specific pieces, checked without the hardware (#2281).
# Why: tests/AGENTS.md#hardware-gates-what-no-machine-here-can-run
let
  inherit (pkgs) lib;
  cfg = reference.config;
  ruleName = "60-omarchy-motorcomm-pm.rules";
  upstreamRule = "${upstream}/etc/udev/rules.d/${ruleName}";
  ships = builtins.pathExists upstreamRule;
  # By name: testing each package's contents would build every udev package at evaluation.
  motorcomm = builtins.filter (
    p: (p.name or "") == "omarchy-motorcomm-pm-udev"
  ) cfg.services.udev.packages;
  tree = "${cfg.programs.nixarchy.package}/share/omarchy";
in
assert lib.assertMsg (ships || motorcomm == [ ])
  "hardware-gates (b): the source has no ${ruleName}, and a Motorcomm udev package is installed anyway";
assert lib.assertMsg (!ships || builtins.length motorcomm == 1)
  "hardware-gates (b): the source ships ${ruleName}, and ${toString (builtins.length motorcomm)} Motorcomm udev packages are installed, not 1";
pkgs.runCommand "nixarchy-hardware-gates" { } ''
  set -euo pipefail
  units=${cfg.system.build.etc}/etc/systemd

  # (a) Nothing the machine starts runs the hardware hooks nixarchy does not port.
  rc=0
  hits=$(grep -RlF -e omarchy-system-sleep-brcmfmac -e omarchy-hw-mt7925-bluetooth-shutdown \
    "$units/system/" "$units/user/") || rc=$?
  if [ "$rc" -gt 1 ]; then
    echo "hardware-gates (a): grep could not read the unit tree (exit $rc)" >&2
    exit 1
  fi
  if [ -n "$hits" ]; then
    echo "hardware-gates (a): a unit or drop-in runs a hardware hook nixarchy does not port:" >&2
    printf '  %s\n' $hits >&2
    exit 1
  fi

  ${lib.optionalString ships ''
    # (b) The Motorcomm rule is upstream's, and still matches only that NIC.
    rule=${builtins.head motorcomm}/lib/udev/rules.d/${ruleName}
    content=$(<"$rule")
    found=0
    while IFS= read -r line; do
      [[ $line =~ ^[[:space:]]*# ]] && continue
      if [[ $line == *'DRIVER=="dwmac-motorcomm"'* && $line == *'ATTR{vendor}=="0x1f0a"'* \
        && $line == *'ATTR{device}=="0x6801"'* ]]; then
        found=1
      fi
    done <<< "$content"
    if [ "$found" != 1 ]; then
      echo "hardware-gates (b): no active line of ${ruleName} matches the driver, vendor and device together" >&2
      exit 1
    fi
    if ! cmp -s "$rule" ${upstreamRule}; then
      echo "hardware-gates (b): the installed ${ruleName} differs from the pinned source's" >&2
      exit 1
    fi
  ''}

  # (c) While the agent desktop tool is refused, the app launcher does not offer it.
  stub=${tree}/bin/omarchy-agent-computer
  if [ -f "$stub" ] && grep -qF 'issues/2295' "$stub"; then
    if grep -qF '"agent"' ${tree}/default/hypr/apps.lua; then
      echo "hardware-gates (c): apps.lua lists \"agent\" while omarchy-agent-computer refuses (#2295)" >&2
      exit 1
    fi
  fi

  touch $out
''
