#!/usr/bin/env bash
# Both pins must identify the same direct VM check before it may gate Edge.
set -euo pipefail
stable=${STABLE_WORK_SLOTS_DRV:-}
if ! [[ "$stable" =~ ^/nix/store/[0-9a-z]{32}-nixarchy-microvm-work-slots\.drv$ ]]; then
  echo "microvm-work-slots: missing or invalid stable derivation" >&2
  exit 1
fi
candidate=$(nix eval --raw .#checks.x86_64-linux.microvm-work-slots.drvPath)
if [[ "$candidate" != "$stable" ]]; then
  printf 'microvm-work-slots: derivations differ\nstable: %s\ncandidate: %s\n' "$stable" "$candidate" >&2
  exit 1
fi
printf 'microvm-work-slots: stable and candidate share %s\n' "$candidate"
exec nix build --no-link "$candidate^out" --print-build-logs --log-format raw-with-logs
