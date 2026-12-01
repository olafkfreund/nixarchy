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

# #2023: help for each subcommand, `--` ending the options, and new names that
# start with a letter. The fixture is `nixarchy vm help` at 21034537, before
# the change: the panel reads it (check (h) in microvm-template.nix), so it
# must not move by a byte.
rm -f "$MUTATION_STATE"
cat > "$work/usage" <<'USAGE'
nixarchy vm -- disposable NixOS MicroVMs. No root, no rebuild.

  nixarchy vm templates [--json] List what's available
  nixarchy vm list [--json]       List VMs you have created
  nixarchy vm create <name> [--template t]
                                  Make one (default template: shell)
  nixarchy vm run [--detach] <name>
                                  Build (if needed) and attach -- Ctrl-A X to
                                   leave the console without stopping the VM.
                                   --detach runs it in the background instead
  nixarchy vm console <name>      Attach to a detached VM -- Ctrl-] leaves it running
  nixarchy vm set-template <name> <template> [--keep-volumes]
                                  Switch a stopped VM's template; the next run rebuilds.
                                   Refuses over existing volumes unless told
  nixarchy vm stop <name>         Ask a running VM to shut down
  nixarchy vm rm <name>           Delete a VM and its state

A permanent, boot-time machine is a different thing:
  programs.nixarchy.services.microvm.machines.<name> in your own flake.
USAGE
section() {
  on=false
  while IFS= read -r line; do
    case "$line" in
      "  nixarchy vm $1 "* | "  nixarchy vm $1") on=true ;;
      "  nixarchy vm "* | "") on=false ;;
    esac
    if [ "$on" = true ]; then printf '%s\n' "$line"; fi
  done < "$work/usage"
}

# (a) Every subcommand answers -h and --help with exactly its own section,
# on stdout, with nothing on stderr and no change on disk.
for sub in templates list create run console set-template stop rm; do
  section "$sub" > "$work/want"
  if [ ! -s "$work/want" ]; then
    echo "FAIL: (a) the fixture has no '$sub' section" >&2
    fail=1
  fi
  for flag in --help -h; do
    before=$(ls -A "$state")
    if ! "$vm" "$sub" "$flag" > "$work/out" 2> "$work/err"; then
      echo "FAIL: (a) '$sub $flag' did not exit 0" >&2
      fail=1
    elif ! cmp -s "$work/want" "$work/out"; then
      echo "FAIL: (a) '$sub $flag' did not print exactly its section" >&2
      fail=1
    elif [ -s "$work/err" ]; then
      echo "FAIL: (a) '$sub $flag' wrote to stderr" >&2
      fail=1
    fi
    if [ "$(ls -A "$state")" != "$before" ]; then
      echo "FAIL: (a) '$sub $flag' changed the state directory" >&2
      fail=1
    fi
  done
done

# (b) A new name must start with a letter, typed as a user would.
for n in -x --x 1abc; do
  if "$vm" create "$n" > "$work/out" 2> "$work/err"; then
    echo "FAIL: (b) create accepted '$n'" >&2
    fail=1
  elif ! grep -q 'must start with a letter' "$work/err"; then
    echo "FAIL: (b) create refused '$n' without saying why" >&2
    fail=1
  fi
  if [ -e "$state/$n" ]; then
    echo "FAIL: (b) create left a directory for '$n'" >&2
    fail=1
    rm -rf -- "${state:?}/$n"
  fi
done

# (c) --help after a name prints help and creates nothing.
section create > "$work/want"
if ! "$vm" create help-probe --help > "$work/out" 2> "$work/err" ||
   ! cmp -s "$work/want" "$work/out" || [ -s "$work/err" ] ||
   [ -e "$state/help-probe" ]; then
  echo "FAIL: (c) 'create help-probe --help' did not just print help" >&2
  fail=1
fi

# (d) VMs with names the old rule allowed stay manageable, and `--` makes an
# option-like name a name.
for n in -old 9old --detach --; do
  mkdir -p -- "$state/$n"
  printf 'shell\n' > "$state/$n/template"
done
for args in "-- -old" "9old" "-- --detach" "-- --"; do
  read -r -a argv <<< "$args"
  n=${argv[${#argv[@]}-1]}
  if ! "$vm" rm "${argv[@]}" > "$work/out" 2>&1 || [ -e "$state/$n" ]; then
    echo "FAIL: (d) 'rm $args' did not remove '$n'" >&2
    cat "$work/out" >&2
    fail=1
  fi
done
if "$vm" run -- --detach > "$work/out" 2>&1 ||
   ! grep -q "no VM named '--detach'" "$work/out" ||
   grep -q 'vm create' "$work/out"; then
  echo "FAIL: (d) 'run -- --detach' did not read --detach as a name" >&2
  fail=1
fi

# (e) The top-level help is the fixture, byte for byte.
for flag in help --help -h; do
  if ! "$vm" "$flag" > "$work/out" 2> "$work/err" ||
     ! cmp -s "$work/usage" "$work/out" || [ -s "$work/err" ]; then
    echo "FAIL: (e) '$flag' changed the top-level help" >&2
    fail=1
  fi
done

# (f) `--` is not stripped before list's or templates' own --json.
for sub in list templates; do
  "$vm" "$sub" > "$work/want" 2>&1 || true
  if ! "$vm" "$sub" -- --json > "$work/out" 2>&1 || [ ! -s "$work/out" ] ||
     ! cmp -s "$work/want" "$work/out"; then
    echo "FAIL: (f) '$sub -- --json' changed behaviour" >&2
    fail=1
  fi
done
[ "$fail" -eq 0 ]
echo 'VM name validation, literal templates and post-lock unit checks passed'
