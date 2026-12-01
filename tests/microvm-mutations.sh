#!/usr/bin/env bash
set -euo pipefail
vm=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work/home" XDG_STATE_HOME="$work/state"
export MUTATION_STATE="$work/unit-state"
mkdir -p "$HOME" "$XDG_STATE_HOME/nixarchy/microvm"
state="$XDG_STATE_HOME/nixarchy/microvm"
fail=0

# Never reach the host's user manager or start a real VM from this check.
systemctl() { if [ -f "$MUTATION_STATE" ]; then echo activating; else echo inactive; fi; }
nix() { [ -z "${NIX_CALL_MARKER:-}" ] || touch "$NIX_CALL_MARKER"; echo 'unexpected build' >&2; return 99; }
systemd-run() { echo 'unexpected detached launch' >&2; return 99; }
export -f systemctl nix systemd-run

# A name accepted by create is accepted everywhere, and traversal is refused
# before constructing a path. Each iteration gets disposable parent state.
for op in create run console set-template stop rm; do
  for name in . .. ../outside 'bad/name'; do
    mkdir -p "$state" "$XDG_STATE_HOME/nixarchy/outside"
    printf 'unchanged\n' > "$XDG_STATE_HOME/nixarchy/template"
    args=("$op" "$name")
    [ "$op" != set-template ] || args+=(shell)
    if "$vm" "${args[@]}" > "$work/error" 2>&1 ||
      ! grep -q 'name must be' "$work/error"; then
      echo "FAIL: $op accepted or failed to validate '$name'" >&2
      fail=1
    fi
    if [ "$(cat "$XDG_STATE_HOME/nixarchy/template" 2>/dev/null || true)" != unchanged ]; then
      echo "FAIL: $op changed the parent directory" >&2
      fail=1
    fi
  done
done
mkdir -p "$state"
"$vm" create safe-name_1 >/dev/null
for template in '.*' 'shell$' $'shell\npersistent'; do
  if "$vm" create bad-template --template "$template" > "$work/error" 2>&1; then
    echo "FAIL: create accepted literal nonexistent template '$template'" >&2
    fail=1
    rm -rf "$state/bad-template"
  fi
  if "$vm" set-template safe-name_1 "$template" > "$work/error" 2>&1; then
    echo "FAIL: set-template accepted literal nonexistent template '$template'" >&2
    fail=1
  fi
done

# Mirror the refused-share table with real directories. Relocate the static
# roots in a copy of the CLI so the check also runs in a Nix build sandbox.
share_vm="$work/share-vm"
sed -e "s|/run/agenix|$work/run/agenix|g" -e "s| /root | $work/root |g" "$vm" > "$share_vm"
chmod +x "$share_vm"
share_home="$work/homes/u"
share_state="$share_home/.local/state"
alternate_state="$work/var/lib"
mkdir -p "$work/run/agenix" "$work/root" "$share_home/.ssh/id" \
  "$share_home/src" "$share_home/.config/nvim" "$work/homes/user" "$work/srv/data" \
  "$share_state/nixarchy/microvm/x/current" "$alternate_state/nixarchy/microvm"
while IFS='|' read -r source reason; do
  case_state=$share_state
  if [ "$source" = "$alternate_state" ]; then
    case_state=$alternate_state
  fi
  if HOME="$share_home" XDG_STATE_HOME="$case_state" "$share_vm" create share-rule \
    --share "$source:/work" > "$work/share-result" 2>&1; then
    if [ -n "$reason" ]; then
      echo "FAIL: share rule accepted '$source'" >&2
      fail=1
    fi
    HOME="$share_home" XDG_STATE_HOME="$case_state" "$share_vm" rm share-rule >/dev/null
  elif [ -z "$reason" ] || ! grep -Fq -- "$reason" "$work/share-result"; then
    echo "FAIL: unexpected share rule result for '$source' (expected '$reason')" >&2
    cat "$work/share-result" >&2
    fail=1
  fi
done <<TABLE
$share_home|share source is a home directory: $share_home
$share_home/.ssh/id|overlaps protected path $share_home/.ssh
$work/homes|overlaps protected path $share_state/nixarchy/microvm
/|overlaps protected path
$work/run/agenix|overlaps protected path $work/run/agenix
$work/run|overlaps protected path $work/run/agenix
$work/root|overlaps protected path $work/root
$alternate_state|overlaps protected path $alternate_state/nixarchy/microvm
$share_state/nixarchy/microvm/x/current|overlaps protected path $share_state/nixarchy/microvm
$share_home/src|
$share_home/.config/nvim|
$work/srv/data|
$work/homes/user|
TABLE

# Model the deterministic handoff: the old inactive observation expires as
# the lock is acquired. A post-lock unit check must refuse every mutator.
flock() {
  command flock "$@" || return
  touch "$MUTATION_STATE"
}
export -f flock
for op in rm set-template run detach; do
  rm -f "$MUTATION_STATE"
  "$vm" create "race-$op" >/dev/null
  case "$op" in
    detach) args=(run --detach "race-$op") ;;
    set-template) args=(set-template "race-$op" persistent) ;;
    *) args=("$op" "race-$op") ;;
  esac
  if "$vm" "${args[@]}" > "$work/error" 2>&1 ||
    ! grep -q 'running' "$work/error" ||
    [ ! -f "$MUTATION_STATE" ] ||
    [ "$(cat "$state/race-$op/template" 2>/dev/null || true)" != shell ]; then
    echo "FAIL: $op did not refuse the unit becoming active at lock acquisition" >&2
    fail=1
  fi
done
# The prebuilt runner is the active unit: it must still accept the handoff.
"$vm" create prebuilt >/dev/null
mkdir -p "$state/prebuilt/current/bin"
printf '#!%s\nexit 0\n' "$(command -v bash)" > "$state/prebuilt/current/bin/microvm-run"
chmod +x "$state/prebuilt/current/bin/microvm-run"
if ! "$vm" run --prebuilt prebuilt; then
  echo 'FAIL: the prebuilt runner refused its own active unit' >&2
  fail=1
fi

# A status probe can own the same lock briefly. Its holder waits until the
# mutation reaches flock, so a loaded builder cannot make the old -n pass by
# releasing the fixture before the command starts.
rm -f "$MUTATION_STATE"
"$vm" create brief >/dev/null
export MUTATION_ATTEMPT="$work/mutation-attempt"
flock() { date +%s%3N > "$MUTATION_ATTEMPT"; command flock "$@"; }
export -f flock
(
  exec 7>"$state/brief/.lock"
  command flock -x 7
  touch "$work/brief-ready"
  for _ in $(seq 1 100); do
    [ ! -e "$MUTATION_ATTEMPT" ] || break
    sleep 0.01
  done
  sleep 0.3
) &
brief_holder=$!
for _ in $(seq 1 100); do
  [ ! -e "$work/brief-ready" ] || break
  sleep 0.01
done
exec 6>"$state/brief/.lock"
if [ ! -e "$work/brief-ready" ] || command flock -n 6; then
  echo 'FAIL: brief-lock fixture did not hold the VM lock' >&2
  fail=1
fi
exec 6>&-
if ! "$vm" rm brief > "$work/brief-error" 2>&1; then
  echo 'FAIL: a brief status lock made rm falsely report an active VM' >&2
  cat "$work/brief-error" >&2
  fail=1
elif [ ! -e "$MUTATION_ATTEMPT" ]; then
  echo 'FAIL: brief-lock mutation never attempted flock' >&2
  fail=1
else
  echo 'brief status lock released before rm acquired the mutation lock'
fi
wait "$brief_holder"

# A real runner owns its lock indefinitely. Run must refuse within the
# two-second bound with the same error, before calling nix build.
"$vm" create busy >/dev/null
(
  exec 7>"$state/busy/.lock"
  command flock -x 7
  touch "$work/busy-ready"
  while [ ! -e "$work/release-busy" ]; do sleep 0.05; done
) &
busy_holder=$!
for _ in $(seq 1 100); do
  [ ! -e "$work/busy-ready" ] || break
  sleep 0.01
done
exec 6>"$state/busy/.lock"
if [ ! -e "$work/busy-ready" ] || command flock -n 6; then
  echo 'FAIL: busy-lock fixture did not hold the VM lock' >&2
  fail=1
fi
exec 6>&-
export NIX_CALL_MARKER="$work/nix-called"
export MUTATION_ATTEMPT="$work/busy-attempt"
if timeout 10 "$vm" run busy > "$work/busy-error" 2>&1; then
  echo 'FAIL: run started while a runner held its lock' >&2
  fail=1
fi
if [ -s "$MUTATION_ATTEMPT" ]; then
  elapsed=$(( $(date +%s%3N) - $(cat "$MUTATION_ATTEMPT") ))
else
  elapsed=0
fi
if [ "$(cat "$work/busy-error")" != "nixarchy-vm: 'busy' is already running." ] ||
   [ -e "$NIX_CALL_MARKER" ] || [ "$elapsed" -lt 1500 ] || [ "$elapsed" -gt 5000 ]; then
  echo "FAIL: a running VM did not refuse in about two seconds with the exact busy message ($elapsed ms)" >&2
  cat "$work/busy-error" >&2
  fail=1
else
  echo "running VM refused with the exact busy message after $elapsed ms"
fi
touch "$work/release-busy"
wait "$busy_holder"
unset -f flock
[ "$fail" -eq 0 ]
echo 'VM name validation, literal templates and post-lock unit checks passed'
