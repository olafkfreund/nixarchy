{
  pkgs,
  reference,
  upstream,
}:
# Quattro's hardware-specific pieces, checked without the hardware (#2281).
# Why: docs/internals/tests/vm-boot.md#hardware-gates-what-no-machine-here-can-run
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
    # (b) The rule udev reads is upstream's, and every active line of it is gated on that NIC.
    rule=${cfg.environment.etc."udev/rules.d".source}/${ruleName}
    active=0
    while IFS= read -r line; do
      [[ $line =~ ^[[:space:]]*(#|$) ]] && continue
      active=1
      for part in 'DRIVER=="dwmac-motorcomm"' 'ATTR{vendor}=="0x1f0a"' 'ATTR{device}=="0x6801"' \
        'ATTR{power/control}="auto"'; do
        if [[ $line != *"$part"* ]]; then
          echo "hardware-gates (b): an active line of ${ruleName} lacks $part: $line" >&2
          exit 1
        fi
      done
    done < "$rule"
    if [ "$active" != 1 ]; then
      echo "hardware-gates (b): ${ruleName} has no active line" >&2
      exit 1
    fi
    if ! cmp -s "$rule" ${upstreamRule}; then
      echo "hardware-gates (b): the installed ${ruleName} differs from the pinned source's" >&2
      exit 1
    fi
  ''}

  touch $out
''
