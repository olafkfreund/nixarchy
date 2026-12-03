#!/usr/bin/env bash
# Start-time bench for disposable VMs (#2088). Run by hand, not a check: it
# boots real VMs. For each template it creates bench-<t>, runs it detached
# three times, reads the timing nixarchy-vm records, and removes the VM.
#
#   tests/bench/microvm-start.sh [template...]     # default: shell
#
# The first run of a template may build it; the others show the warm cost.
# Compare a host with programs.nixarchy.vm.prebuild set and one without.
set -euo pipefail

templates=("$@")
[ "${#templates[@]}" -gt 0 ] || templates=(shell)
runs=3
stop_limit=90

if nixarchy vm list --json | jq -e 'any(.[]; .name | startswith("bench-"))' > /dev/null; then
  echo "microvm-start: a bench-* VM already exists; remove it first (nixarchy vm list)." >&2
  exit 1
fi

created=""
cleanup() {
  [ -n "$created" ] || return 0
  stopped "$created" || stop_bounded "$created" || true
  nixarchy vm rm "$created" > /dev/null 2>&1 || echo "microvm-start: could not remove $created; remove it by hand." >&2
  created=""
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

stopped() {
  nixarchy vm list --json | jq -e --arg n "$1" 'any(.[]; .name == $n and .running == false)' > /dev/null
}

# A stop right after start can land before the guest handles it, and
# `nixarchy vm stop` waits for QEMU to exit, so each ask is under a timeout:
# ask again, outside the measured interval, until the limit.
ask_stop() { timeout 15 nixarchy vm stop "$1" > /dev/null 2>&1 || true; }
stop_bounded() {
  local name=$1
  ask_stop "$name"
  for i in $(seq 1 "$stop_limit"); do
    stopped "$name" && return 0
    if [ $((i % 15)) -eq 0 ]; then ask_stop "$name"; fi
    sleep 1
  done
  echo "microvm-start: $name did not stop within ${stop_limit}s." >&2
  return 1
}

printf '%-18s %3s  %-8s %9s %9s\n' template run source build_ms start_ms
for t in "${templates[@]}"; do
  name="bench-$t"
  nixarchy vm create "$name" --template "$t" > /dev/null
  created=$name
  for run in $(seq 1 "$runs"); do
    nixarchy vm run --detach "$name" > /dev/null
    nixarchy vm list --json |
      jq -r --arg n "$name" --arg t "$t" --arg r "$run" \
        '.[] | select(.name == $n) | .timing // {} |
         [$t, $r, (.source // "?"), (.build_ms // "?" | tostring), (.start_ms // "?" | tostring)] | @tsv' |
      while IFS=$'\t' read -r a b c d e; do printf '%-18s %3s  %-8s %9s %9s\n' "$a" "$b" "$c" "$d" "$e"; done
    stop_bounded "$name"
  done
  cleanup
done
