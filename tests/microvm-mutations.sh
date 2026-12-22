#!/usr/bin/env bash
# shellcheck disable=SC2329 # Exported stubs are invoked by the CLI.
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
# A stale owner/instance pair must fail even when the label is reused.
owner='  agent "one"\two  '
"$vm" create labeled --owner "$owner" >/dev/null
for generation in first replacement; do
  [[ $(stat -c %a "$state/labeled" "$state/.locks") == $'700\n700' ]]
  [[ $(stat -c %a "$state/labeled/owner" "$state/labeled/instance" "$state/.locks/labeled.lifecycle") == $'600\n600\n600' ]]
  cmp <(printf '%s' "$owner") "$state/labeled/owner"
  instance=$(cat "$state/labeled/instance")
  [[ $instance =~ ^[0-9a-f]{32}$ ]]
  if [ "$generation" = first ]; then
    previous=$instance
    "$vm" rm labeled >/dev/null
    "$vm" create labeled --owner "$owner" >/dev/null
  elif [[ $instance == "$previous" ]]; then
    echo 'FAIL: same-name, same-owner recreation retained the old VM instance' >&2
    exit 1
  fi
done
mkdir "$state/legacy"
"$vm" list --json | jq -e --arg owner "$owner" '
  any(.[]; .name == "legacy" and has("owner") and .owner == null) and
  any(.[]; .name == "safe-name_1" and has("owner") and .owner == null) and
  any(.[]; .name == "labeled" and .owner == $owner and (has("instance") | not))
' >/dev/null
for label in "" $'left\nright' $'left\rright' $'\xff'; do
  if "$vm" create invalid --owner "$label" >"$work/error" 2>&1 ||
    [ -e "$state/invalid" ] || compgen -G "$state/.create.*" >/dev/null; then
    echo 'FAIL: invalid owner published a VM' >&2
    exit 1
  fi
done
if "$vm" create invalid --owner "$owner" --template missing >"$work/error" 2>&1 || [ -e "$state/invalid" ]; then
  echo 'FAIL: failed create published a VM' >&2
  exit 1
fi
chmod 644 "$state/labeled/owner"
if "$vm" list --json >"$work/error" 2>&1 || ! grep -q "unsafe file" "$work/error" ||
   "$vm" run labeled >"$work/error" 2>&1 || ! grep -q "unsafe file" "$work/error"; then
  echo 'FAIL: damaged private owner metadata accepted' >&2
  exit 1
fi
chmod 600 "$state/labeled/owner"
(
  # Pause a real listing at the name lock and change the row under its feet.
  exec 7<"$state/.locks/labeled.lifecycle"
  command flock 7
  export LIST_BARRIER="$work/list-waiting"
  flock() {
    if [[ $* == 5 && $(readlink /proc/self/fd/5) == */labeled.lifecycle ]]; then touch "$LIST_BARRIER"; fi
    command flock "$@"
  }
  export -f flock
  "$vm" list --json 7<&- > "$work/list" &
  listing=$!
  for _ in {1..200}; do [ ! -e "$LIST_BARRIER" ] || break; sleep 0.02; done
  test -e "$LIST_BARRIER"
  printf '%s' replacement > "$state/labeled/owner"
  exec 7<&-
  wait "$listing"
  jq -e 'any(.[]; .name == "labeled" and .owner == "replacement")' "$work/list" >/dev/null
)
"$vm" rm labeled >/dev/null
"$vm" rm legacy >/dev/null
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

# Both public startup paths must release lifecycle while the guest is alive.
(
  export RUNNER_STUB="$work/lifetime"
  mkdir -p "$RUNNER_STUB/bin"
  lifetime_vm="$work/lifetime-vm"
  # This is a lock-order test. The work-slots VM test runs the real mount
  # namespace, which is unavailable in a hosted Nix build sandbox.
  sed -E "s|runner=\(/nix/store/[^/]+/bin/unshare --user --map-current-user|runner=($RUNNER_STUB/bin/namespace --user --map-current-user|" "$vm" > "$lifetime_vm"
  grep -Fq "runner=($RUNNER_STUB/bin/namespace --user --map-current-user" "$lifetime_vm"
  chmod 0755 "$lifetime_vm"
  {
    printf '#!%s\n' "$(command -v bash)"
    cat <<'NAMESPACE'
set -eu
[[ $# == 11 && $1 == --user && $2 == --map-current-user && $4 == --mount &&
   $8 == -euc && ${10} == _ && -f ${11}/hostname ]]
exec ./current/bin/microvm-run
NAMESPACE
  } > "$RUNNER_STUB/bin/namespace"
  nix() { ln -sfnT "$RUNNER_STUB" "${!#}"; }
  systemd-run() {
    while [ "$1" != -- ]; do shift; done
    shift 5 # -- dtach -N SOCKET -z
    "$@" 9>&- > "$RUNNER_STUB/unit.log" 2>&1 &
  }
  export -f nix systemd-run
  {
    printf '#!%s\n' "$(command -v bash)"
    cat <<'RUNNER'
set -eu
command flock -n "../.locks/${PWD##*/}.lifecycle" true || {
  echo 'FAIL: lifecycle lock still held while the runner is alive' >&2
  exit 1
}
if command flock -n .lock true; then exit 1; fi
touch started
for _ in {1..300}; do [ ! -e finished ] || exit 0; sleep 0.05; done
exit 1
RUNNER
  } > "$RUNNER_STUB/bin/microvm-run"
  {
    printf '#!%s\n' "$(command -v bash)"
    # shellcheck disable=SC2016 # Expand in the stub runner.
    printf '%s\n' 'command flock -n "../.locks/${PWD##*/}.lifecycle" true && touch finished'
  } > "$RUNNER_STUB/bin/microvm-shutdown"
  chmod +x "$RUNNER_STUB/bin/"*
  for mode in attached detached; do
    "$vm" create "$mode" --owner "$owner" >/dev/null
    args=(run)
    [ "$mode" != detached ] || args+=(--detach)
    NIXARCHY_VM_DETACH_TIMEOUT=5 "$lifetime_vm" "${args[@]}" "$mode" > "$work/start.log" 2>&1 &
    starter=$!
    for _ in {1..150}; do [ ! -e "$state/$mode/started" ] || break; sleep 0.05; done
    test -e "$state/$mode/started" || { cat "$work/start.log" >&2; exit 1; }
    if [ "$mode" = detached ]; then wait "$starter"; fi
    timeout 5 "$vm" list --json | jq -e --arg mode "$mode" 'any(.[]; .name == $mode and .running)' >/dev/null
    timeout 5 "$vm" stop "$mode"
    if [ "$mode" = attached ]; then wait "$starter"; fi
  done
)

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
  if [ -n "$reason" ] && [ -e "$case_state/nixarchy/microvm/share-rule" ]; then
    echo "FAIL: rejecting share source '$source' left a VM directory" >&2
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

reject_share_create() {
  local name=$1 reason=$2
  shift 2
  if "$vm" create "$name" "$@" > "$work/share-result" 2>&1 ||
    ! grep -Fq -- "$reason" "$work/share-result" || [ -e "$state/$name" ]; then
    echo "FAIL: create accepted the share, gave the wrong reason (expected '$reason'), or left a VM directory" >&2
    cat "$work/share-result" >&2
    fail=1
    rm -rf -- "${state:?}/${name:?}"
  fi
}

mkdir -p "$HOME/src" "$work/"$'tab\tdir' "$work/"$'line\ndir'
touch "$work/file"
ln -s "$work/"$'line\ndir' "$work/line-alias"
repo="$HOME/fixture"
linked="$HOME/linked checkout"
git init -q "$repo"
git -C "$repo" worktree add -q --orphan -b linked "$linked"
mkdir -p "$linked/sub" "$linked-sibling" "$HOME/fake/.git"
git init -q --bare "$HOME/bare"
ln -s "$linked-sibling" "$linked/escape"
reject_share_create reject 'require --worktree' --owner agent --share "$linked:/work:rw"
for root in "$HOME/fake" "$HOME/src" "$HOME/bare" "$linked/sub"; do
  GIT_DIR="$repo/.git" GIT_WORK_TREE="$repo" \
    reject_share_create reject 'Git worktree' --owner agent --worktree "$root" --share "$root:/work:rw"
done
for source in "$linked-sibling" "$linked/escape"; do
  reject_share_create reject 'outside selected worktree' --owner agent --worktree "$linked" --share "$source:/work:rw"
done
mkdir -p "$HOME/.ssh"
git init -q "$HOME/.ssh"
reject_share_create reject 'overlaps protected path' --owner agent --worktree "$HOME/.ssh" --share "$HOME/.ssh:/work:rw"
for root in "$repo" "$linked"; do
  GIT_DIR="$HOME/bare" GIT_WORK_TREE="$HOME/fake" \
    "$vm" create selected --worktree "$root" --share "$root:/work:rw" --owner agent >/dev/null
  [[ $(stat -c %a "$state/selected/worktree") == 600 ]]
  cmp "$state/selected/worktree" <(printf '%s' "$root")
  "$vm" rm selected >/dev/null
done
"$vm" create guarded --owner agent --worktree "$linked" --share "$linked/sub:/work:rw" >/dev/null
mkdir -p "$state/guarded/current/share/microvm/virtiofs/work0"
touch "$state/guarded/current/share/microvm/virtiofs/work0/socket"
mv "$linked/sub" "$linked/saved"
ln -s "$linked-sibling" "$linked/sub"
if "$vm" run --prebuilt guarded >"$work/error" 2>&1; then exit 1; fi
grep -Eq 'Not a directory|refusing|changed' "$work/error"
test ! -S "$state/guarded/work0.sock"
git -C "$repo" worktree move "$linked" "$HOME/moved"
if GIT_WORK_TREE="$repo" "$vm" run --prebuilt guarded >"$work/error" 2>&1; then exit 1; fi
grep -Fq "$linked" "$work/error"
"$vm" rm guarded >/dev/null

reject_share_create reject '--share needs host:guest[:ro|:rw]' --share
reject_share_create reject '--share needs host:guest[:ro|:rw]' --share "$HOME/src"
reject_share_create reject 'bad share mode: rx' --share "$HOME/src:/work:rx"
reject_share_create reject 'bad share source' --share ':/work'
for source in "$work/"$'tab\tdir' "$work/"$'line\ndir' "$work/line-alias"; do
  reject_share_create reject 'bad share source' --share "$source:/work"
done
for source in "$work/missing" "$work/file"; do
  reject_share_create reject 'share source must be an existing directory' --share "$source:/work"
done
for target in '' work '/bad path' /work/../escape; do
  reject_share_create reject 'bad guest path' --share "$HOME/src:$target"
done
for target in / /mnt //etc /nix /mnt/host /mnt/.work /mnt/.share /proc /sys /dev /run /etc; do
  reject_share_create reject 'refused guest path' --share "$HOME/src:$target"
  case "$target" in
    /|/mnt) ;;
    *) reject_share_create reject 'refused guest path' --share "$HOME/src:$target/child" ;;
  esac
done
reject_share_create "$(printf 'v%040d' 0)" 'name must be at most 40 characters' --share "$HOME/src:/work"
reject_share_create reject 'at most four --share options' \
  --share "$HOME/src:/a" --share "$HOME/src:/b" --share "$HOME/src:/c" \
  --share "$HOME/src:/d" --share "$HOME/src:/e"

if ! "$vm" create shared --share \~/src:/work >/dev/null ||
  ! diff -u <(printf 'work0\t%s\t/work\tro\n' "$HOME/src") "$state/shared/work"; then
  echo 'FAIL: create did not store the canonical default read-only share' >&2
  fail=1
fi
if ! "$vm" list --json | jq -e --arg host "$HOME/src" '
  any(.[]; .name == "shared" and .shares == [{host: $host, guest: "/work", mode: "ro"}]) and
  any(.[]; .name == "safe-name_1" and .shares == [])
' >/dev/null; then
  echo 'FAIL: list --json did not report the share and the empty shares array' >&2
  fail=1
fi

# An exported function wins over writeShellApplication's runtimeInputs on PATH.
export SHARE_DAEMON_FIXTURE="$work"
cat > "$work/virtiofsd.py" <<'PY'
import argparse
import os
import socket
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("--socket-path", required=True)
parser.add_argument("--shared-dir", required=True)
parser.add_argument("--readonly", action="store_true")
args, _ = parser.parse_known_args()
if args.socket_path == "secrets.sock":
    assert os.path.samestat(os.fstat(7), os.stat(args.shared_dir))
    if os.getenv("DROP_LEASE"):
        os.close(7)
fixture = Path(os.environ["SHARE_DAEMON_FIXTURE"])
if os.getenv("SWAP_SNAPSHOT") and args.socket_path == "work3.sock":
    snapshot = Path(os.environ["SWAP_SNAPSHOT"])
    snapshot.rename(snapshot.with_name("moved"))
    snapshot.mkdir(mode=0o700)
    (snapshot / "OUTSIDE").write_bytes(b"synthetic sentinel")
assert not Path("/proc/self/fd/9").exists(), "virtiofsd inherited the VM lock"
(fixture / f"{args.socket_path}.pid").write_text(f"{os.getpid()}\n")
(fixture / f"{args.socket_path}.args").write_text(
    f"{os.getcwd()}\t{args.shared_dir}\t{args.readonly}\n"
)
with socket.socket(socket.AF_UNIX) as server:
    server.bind(args.socket_path)
    server.listen()
    server.settimeout(0.1)
    while fixture.is_dir():
        try:
            server.accept()[0].close()
        except TimeoutError:
            pass
PY
# shellcheck disable=SC2329 # Exported for the CLI subprocess.
virtiofsd() { exec python3 "$SHARE_DAEMON_FIXTURE/virtiofsd.py" "$@"; }
# shellcheck disable=SC2329 # Exported for the CLI subprocess.
unshare() { [ "$*" = '--user true' ] && [ "${SHARE_TEST_USERNS:-yes}" = yes ]; }
export -f virtiofsd unshare

# The secrets supervisor execs the daemon directly. Substitute the same stub
# used by the ordinary slots, including its actual process and inherited FDs.
mock_vm="$work/runner-vm"
sed "s|[^ ]*/bin/virtiofsd |$work/fixture-virtiofsd |g" "$vm" > "$mock_vm"
chmod +x "$mock_vm"
# shellcheck disable=SC2016 # Expand in the child daemon.
printf '#!%s\nexec python3 "$SHARE_DAEMON_FIXTURE/virtiofsd.py" "$@"\n' "$(command -v bash)" > "$work/fixture-virtiofsd"
chmod +x "$work/fixture-virtiofsd"

shared_dir="$state/shared"
mkdir -p "$shared_dir/current/bin" "$shared_dir/current/share/microvm/virtiofs/work0"
touch "$shared_dir/current/share/microvm/virtiofs/work0/socket"
mkdir -p "$shared_dir/current/share/microvm/virtiofs/secrets"
capability="$shared_dir/current/share/microvm/virtiofs/secrets/socket"
echo secrets.sock > "$capability"
snapshot="$state/.snapshots/shared"
snap="$snapshot/export"
{
  printf '#!%s\n' "$(command -v bash)"
  cat <<'BASH'
for slot in work{0..3} secrets; do
  [ -S "$slot.sock" ] || exit 2
done
if command flock -n .lock true; then exit 3; fi
command flock -n ../.locks/shared.lifecycle true || exit 4
if [ -e "$SHARE_DAEMON_FIXTURE/hold" ]; then
  echo "$$" > "$SHARE_DAEMON_FIXTURE/holding"
  while [ -e "$SHARE_DAEMON_FIXTURE/hold" ]; do sleep 0.05; done
  exit 0
fi
echo ran >> "$SHARE_DAEMON_FIXTURE/runner"
exit 49
BASH
} > "$shared_dir/current/bin/microvm-run"
chmod +x "$shared_dir/current/bin/microvm-run"

if SHARE_TEST_USERNS=no "$mock_vm" run --prebuilt shared > "$work/share-result" 2>&1 ||
  ! grep -Fq 'work shares require unprivileged user namespaces' "$work/share-result"; then
  echo 'FAIL: launch did not explain that unprivileged user namespaces are unavailable' >&2
  fail=1
fi

if DROP_LEASE=1 "$mock_vm" run --prebuilt shared > "$work/error" 2>&1 ||
   ! grep -q 'did not retain snapshot lease' "$work/error" || [ -e "$snapshot" ]; then
  cat "$work/error" >&2
  echo 'FAIL: a daemon dropping its lease did not fail closed and clean up' >&2
  exit 1
fi

if SWAP_SNAPSHOT="$snap" "$mock_vm" run --prebuilt shared > "$work/error" 2>&1 ||
   ! grep -q 'snapshot identity changed' "$work/error" || [ ! -f "$snap/OUTSIDE" ]; then
  echo 'FAIL: exporter or teardown accepted a substituted snapshot' >&2
  exit 1
fi
rm "$snap/OUTSIDE"
rm "$snapshot/identity"
rmdir "$snap" "$snapshot/moved" "$snapshot"

for attempt in 1 2; do
  rm -f "$work/"work{0..3}.sock.{pid,args}
  status=0
  timeout 10 "$mock_vm" run --prebuilt shared > "$work/share-result" 2>&1 || status=$?
  if [ "$status" -ne 49 ]; then
    echo "FAIL: share runner attempt $attempt did not reach the runner and return its status (got $status)" >&2
    cat "$work/share-result" >&2
    fail=1
  fi
  for slot in work{0..3} secrets; do
    source="$shared_dir/work-empty"
    if [ "$slot" = secrets ]; then source="$snap"; fi
    if [ "$slot" = work0 ]; then source="$HOME/src"; fi
    if ! diff -u <(printf '%s\t%s\tTrue\n' "$shared_dir" "$source") "$work/$slot.sock.args"; then
      echo "FAIL: $slot did not start in the VM directory with the expected read-only source" >&2
      fail=1
    fi
    if [ ! -s "$work/$slot.sock.pid" ] || kill -0 "$(cat "$work/$slot.sock.pid")" 2>/dev/null; then
      echo "FAIL: $slot was missing or still alive after the runner failed" >&2
      fail=1
    fi
  done
done
if ! diff -u <(printf 'work0 /work ro\n') "$shared_dir/share/work"; then
  echo 'FAIL: the guest manifest did not contain the slot, target, and mode' >&2
  fail=1
fi

# Check a coherent snapshot after a writer stalls inside the import. Clear
# once the runner has it, then independently release the runner and exporter.
"$vm" create other >/dev/null
printf synthetic-old | "$vm" secret import shared TOKEN --stdin
printf synthetic-other | "$vm" secret import other TOKEN --stdin
mv "$capability" "$work/saved-capability"
(
  # Retain the existing stale out-link even on paths that request a build.
  nix() { return 0; }
  export -f nix
  for mode in foreground --detach --prebuilt; do
    args=(run)
    if [ "$mode" != foreground ]; then args+=("$mode"); fi
    if "$mock_vm" "${args[@]}" shared > "$work/error" 2>&1 || ! grep -q rebuild "$work/error"; then
      echo "FAIL: $mode accepted a configured legacy runner" >&2
      exit 1
    fi
  done
)
mv "$work/saved-capability" "$capability"

for slot in work{0..3}; do
  cp "$shared_dir/work" "$work/saved-work"
  printf '%s\t%s\t/work\tro\n' "$slot" "$state/other/secrets" > "$shared_dir/work"
  if "$mock_vm" run --prebuilt shared > "$work/error" 2>&1 ||
     ! grep -q 'private VM state' "$work/error" || [ -e "$snapshot" ]; then
    echo "FAIL: unsafe $slot source or partial startup cleanup" >&2
    exit 1
  fi
  mv "$work/saved-work" "$shared_dir/work"
done
if [ "${NIXARCHY_TEST_SECOND_UID:-}" = 1 ]; then
  # A named ACL can grant write access even when the owning group has none.
  setfacl -m u:1:rwx "$HOME"
  if "$mock_vm" run --prebuilt shared > "$work/error" 2>&1 ||
     ! grep -q 'substitutable share ancestor' "$work/error" || [ -e "$snapshot" ]; then
    echo 'FAIL: share validation missed the effective ACL write permission' >&2
    exit 1
  fi
  setfacl -x u:1 "$HOME"
  # mkdir(0700) and open(0600) must mask this grant on every new snapshot.
  setfacl -m d:u:1:rwx "$state/.snapshots"
fi
# The protected directory can itself have been redirected under a normal
# looking source. The source is its ancestor after resolution.
mv "$state/other/secrets" "$HOME/src/private"
ln -s "$HOME/src/private" "$state/other/secrets"
if "$mock_vm" run --prebuilt shared > "$work/error" 2>&1 ||
   ! grep -q 'private VM state' "$work/error" || [ -e "$snapshot" ]; then
  echo 'FAIL: work source exposed another VM through a resolved ancestor' >&2
  exit 1
fi
rm "$state/other/secrets"
mv "$HOME/src/private" "$state/other/secrets"
for part in share work-empty; do
  case "$part" in
    share) refusal="refusing redirected staging directory" ;;
    work-empty) refusal="share source changed since create: $shared_dir/work-empty" ;;
  esac
  rm -f "$work"/work{0..3}.sock.args "$work/secrets.sock.args"
  runner_count=$(wc -l < "$work/runner")
  mv "$shared_dir/$part" "$shared_dir/$part.saved"
  ln -s "$state/other/secrets" "$shared_dir/$part"
  if "$mock_vm" run --prebuilt shared > "$work/error" 2>&1 ||
     ! grep -Fq -- "$refusal" "$work/error" || [ -e "$state/other/secrets/hostname" ] ||
     [ -e "$snapshot" ] || [ "$(wc -l < "$work/runner")" != "$runner_count" ] ||
     [ "$(cat "$state/other/secrets/TOKEN")" != synthetic-other ]; then
    cat "$work/error" >&2
    echo "FAIL: redirected $part was not refused with private state untouched" >&2
    exit 1
  fi
  for args in "$work"/work{0..3}.sock.args "$work/secrets.sock.args"; do
    if [ -f "$args" ] && grep -Fq -- "$state/other/secrets" "$args"; then
      echo "FAIL: an exporter opened the redirected $part" >&2
      exit 1
    fi
  done
  rm "$shared_dir/$part"
  mv "$shared_dir/$part.saved" "$shared_dir/$part"
done

touch "$work/hold"
mkfifo "$work/input"
"$vm" secret import shared TOKEN --stdin < "$work/input" &
writer=$!
exec 5>"$work/input"
printf synthetic-new >&5
for _ in {1..200}; do
  compgen -G "$shared_dir/.secret-*" >/dev/null && break
  sleep 0.02
done
compgen -G "$shared_dir/.secret-*" >/dev/null
"$mock_vm" run --prebuilt shared 5>&- > "$work/held.log" 2>&1 &
launcher=$!
for _ in {1..200}; do
  command flock -n "$shared_dir/.lock" true || break
  sleep 0.02
done
if command flock -n "$shared_dir/.lock" true || [ -e "$snapshot" ]; then
  echo 'FAIL: launch did not wait behind the pending import' >&2
  exit 1
fi
exec 5>&-
wait "$writer"
for _ in {1..250}; do
  [ ! -s "$work/holding" ] || break
  sleep 0.02
done
test -s "$work/holding" || { cat "$work/held.log" >&2; exit 1; }
test "$(stat -c %a "$state/.snapshots" "$snapshot" "$snap")" = $'700\n700\n700'
test "$(stat -c %a "$snap/TOKEN")" = 600
test ! -e "$snap/identity"
test ! -e "$snap/exporting"
# A subordinate UID range is available on the manager's host. Pre-open both
# directories so the test measures their permissions even under a private HOME.
if [ "$(id -u)" -eq 0 ] || [ "${NIXARCHY_TEST_SECOND_UID:-}" = 1 ]; then
  uid_probe=(python3 -)
  if [ "$(id -u)" -ne 0 ]; then
    uid_probe=("$(type -P unshare)" --user --map-auto --map-root-user -- "${uid_probe[@]}")
  fi
  "${uid_probe[@]}" 7<"$state/.snapshots" 8<"$snap" <<'PYUID'
import os
os.setuid(1)
assert os.geteuid() == 1
for action in (
    lambda: os.open("TOKEN", os.O_RDONLY, dir_fd=8),
    lambda: os.rename("shared", "substituted", src_dir_fd=7, dst_dir_fd=7),
):
    try:
        action()
    except PermissionError:
        continue
    raise SystemExit("second UID could access or replace the snapshot")
PYUID
fi
"$vm" secret clear shared
test "$(cat "$snap/TOKEN")" = synthetic-new
kill -KILL "$launcher"
wait "$launcher" 2>/dev/null || true
if "$vm" rm shared > "$work/error" 2>&1 || ! grep -q running "$work/error"; then exit 1; fi
rm "$work/hold"
for _ in {1..200}; do
  command flock -n "$shared_dir/.lock" true && break
  sleep 0.02
done
if "$vm" rm shared > "$work/error" 2>&1 || ! grep -q busy "$work/error"; then exit 1; fi
test "$(cat "$snap/TOKEN")" = synthetic-new
for slot in work{0..3} secrets; do kill "$(cat "$work/$slot.sock.pid")"; done
# Wait for the orphan supervisor to reap its exporter.
for _ in {1..200}; do
  [ -e "$snapshot/exporting" ] || break
  sleep 0.02
done
test ! -e "$snapshot/exporting"
touch "$work/hold"
rm "$work/holding"
"$mock_vm" run --prebuilt shared > "$work/held.log" 2>&1 &
launcher=$!
for _ in {1..250}; do
  [ ! -s "$work/holding" ] || break
  sleep 0.02
done
test -s "$work/holding"
test -d "$snap" && test ! -e "$snap/TOKEN"
rm "$work/hold"
wait "$launcher"
test ! -e "$snapshot"
test "$(cat "$state/other/secrets/TOKEN")" = synthetic-other

# Release launch and clear from the same config-lock barrier. Only the full
# pair and the empty set are valid, whichever operation acquires it first.
printf synthetic-first | "$vm" secret import shared FIRST --stdin
printf synthetic-last | "$vm" secret import shared LAST --stdin
exec 6<>"$state/.config-locks/shared"
command flock -x 6
touch "$work/hold"
rm "$work/holding"
"$mock_vm" run --prebuilt shared 6>&- > "$work/held.log" 2>&1 &
launcher=$!
"$vm" secret clear shared 6>&- &
clearer=$!
for _ in {1..200}; do
  command flock -n "$shared_dir/.lock" true || break
  sleep 0.02
done
if command flock -n "$shared_dir/.lock" true; then exit 1; fi
exec 6>&-
wait "$clearer"
for _ in {1..250}; do
  [ ! -s "$work/holding" ] || break
  sleep 0.02
done
test -s "$work/holding"
if [ -e "$snap/FIRST" ] || [ -e "$snap/LAST" ]; then
  test "$(cat "$snap/FIRST")" = synthetic-first
  test "$(cat "$snap/LAST")" = synthetic-last
fi
kill -TERM "$launcher"
status=0
wait "$launcher" || status=$?
test "$status" = 143
test ! -e "$snapshot"
rm "$work/hold"

mv "$HOME/src" "$HOME/src-original"
ln -s "$HOME/src-original" "$HOME/src"
if timeout 10 "$mock_vm" run --prebuilt shared > "$work/share-result" 2>&1 ||
  ! grep -Fq -- 'share source changed since create' "$work/share-result" ||
  ! diff -u <(printf 'ran\nran\n') "$work/runner"; then
  echo 'FAIL: run did not refuse the share source after it was swapped for a symlink' >&2
  cat "$work/share-result" >&2
  fail=1
fi
unset -f virtiofsd unshare

# Model the deterministic handoff: the old inactive observation expires as
# the lock is acquired. A post-lock unit check must refuse every mutator.
flock() {
  command flock "$@" || return
  if [[ $(readlink "/proc/self/fd/${!#}") == */.lock ]]; then touch "$MUTATION_STATE"; fi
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
echo unsupported > "$state/prebuilt/.generation"
exec {old_launch}<"$state/prebuilt/.generation"
if ! "$vm" run --prebuilt prebuilt; then
  echo 'FAIL: the prebuilt runner refused its own active unit' >&2
  fail=1
fi
if [[ /proc/self/fd/$old_launch -ef $state/prebuilt/.generation ]]; then
  echo 'FAIL: legacy prebuilt relaunch reused its launch identity' >&2
  fail=1
fi
exec {old_launch}<&-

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

# Interpose a real shared probe at the final mutation flock (after any
# preliminary probe). Release it only once the failed attempt drops lifecycle.
for op in rm set-template run; do
  "$vm" create "late-$op" >/dev/null
  export LATE_VM="$state/late-$op" LATE_READY="$work/late-$op"
  touch "$LATE_VM/.lock"
  (
    for _ in {1..300}; do [ ! -e "$LATE_READY.start" ] || break; sleep .01; done
    test -e "$LATE_READY.start"
    exec 7<"$LATE_VM/.lock"
    command flock -s 7
    touch "$LATE_READY.held"
    command flock -w 2 "$state/.locks/late-$op.lifecycle" true
  ) &
  holder=$!
  (
    flock() {
      if [[ $1 = -n && $(readlink "/proc/self/fd/${!#}") = "$LATE_VM/.lock" &&
            " ${FUNCNAME[*]} " = *" lock_stopped_fd "* && ! -e $LATE_READY.start ]]; then
        touch "$LATE_READY.start"
        for _ in {1..200}; do [ ! -e "$LATE_READY.held" ] || break; sleep .01; done
        test -e "$LATE_READY.held" || exit 1
      fi
      command flock "$@"
    }
    export -f flock
    args=("$op" "late-$op")
    [ "$op" != set-template ] || args+=(persistent)
    if [ "$op" = run ]; then
      if NIX_CALL_MARKER="$work/late-run-build" "$vm" "${args[@]}" >"$work/late-run.log" 2>&1; then exit 1; fi
      test -e "$work/late-run-build"
    else
      "$vm" "${args[@]}"
    fi
  ) || { echo "FAIL: $op refused a status probe at final lock acquisition" >&2; fail=1; }
  wait "$holder"
done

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

# Record operator stops with private fixture state and synthetic unit status.
(
  export XDG_STATE_HOME="$work/batch" BATCH_LOG="$work/batch.log"
  state="$XDG_STATE_HOME/nixarchy/microvm"
  systemctl() { local unit=${!#}; [[ -e $XDG_STATE_HOME/nixarchy/microvm/${unit#nixarchy-vm-}/live ]] && echo active; }
  export -f systemctl
  test "$("$vm" stop-agents --help)" = 'usage: nixarchy vm stop-agents'
  if "$vm" stop-agents injected-name; then exit 1; fi
  runner_pids=()
  for name in first absent ended failed handoff human idle recreated relabeled relaunched slow stopping survivor unit-only; do
    args=(--owner ' agent one ')
    case "$name" in human) args=() ;; survivor) args=(--owner 'agent two') ;; esac
    "$vm" create "$name" "${args[@]}" >/dev/null
    dir="$state/$name"
    mkdir -p "$dir/current/bin"
    [[ $name = idle ]] || touch "$dir/live"
    if [[ $name != idle && $name != unit-only ]]; then
      command flock "$dir/.lock" bash -c '
        touch "$1/runner-ready"
        while [[ -d $2 && ! -e $2/release-runners && ! -e $1/runner-exit ]]; do
          sleep 0.05
        done
      ' bash "$dir" "$work" &
      runner_pids+=("$!")
      for _ in {1..100}; do [[ -e $dir/runner-ready ]] && break; sleep 0.02; done
      test -e "$dir/runner-ready"
    fi
    [[ $name = absent ]] || echo unsupported > "$dir/.generation"
    if [[ $name = stopping ]]; then echo stopped > "$dir/.generation"; fi
    {
      printf '#!%s\n' "$(command -v bash)"
      cat <<'RECORD'
set -eu
if read -r; then exit 90; fi
if [[ ${PWD##*/} = slow ]]; then
  sleep 4 &
  wait "$!"
  exit 0
fi
echo "$NIXARCHY_VM_MCP_OWNER" >&2
echo "${PWD##*/}" >> "$BATCH_LOG"
if [[ ${PWD##*/} = first ]]; then
  printf replacement > ../relabeled/owner
  mv ../recreated ../.old
  cp -a ../.old ../recreated
  # Preserve the launch inode so only the independent instance guard can refuse.
  ln -f ../.old/.generation ../recreated/.generation
  ln -f ../.old/.lock ../recreated/.lock
  printf '%032d' 1 > ../recreated/instance
fi
[[ ${PWD##*/} != failed ]] || exit 1
rm -f live
touch runner-exit
RECORD
    } > "$dir/current/bin/microvm-shutdown"
    chmod +x "$dir/current/bin/microvm-shutdown"
  done
  flock() {
    # Interpose on the child's locks, after selection. The second handoff
    # acquisition models an incoming launch while stop dropped lifecycle.
    if [[ ${selected_fd:-} && ${name:-} = relaunched && $* = 7 ]]; then
      echo replacement > .incoming && mv .incoming .generation
    elif [[ ${selected_fd:-} && ${name:-} = handoff && $* = '-n 6' && ! -e .handoff ]]; then
      touch .handoff
      echo handoff > .incoming
      return 1
    elif [[ ${selected_fd:-} && ${name:-} = handoff && $* = 5 && -e .incoming ]]; then
      mv .incoming .generation
    elif [[ ${selected_fd:-} && ${name:-} = ended && $* = 7 ]]; then
      rm -f live .lock
    fi
    command flock "$@"
  }
  timeout() {
    if [[ ${6:-} = slow ]]; then
      command timeout -k "$2" 1 "${@:4}"
    else
      command timeout "$@"
    fi
  }
  export -f flock timeout
  if NIXARCHY_VM_MCP_OWNER=unrelated "$vm" stop-agents <<< n > "$work/batch-result" 2> "$work/batch-errors"; then
    echo 'FAIL: batch reported success for refused targets' >&2
    exit 1
  fi
  diff -u <(printf '%s\n' failed first survivor) "$BATCH_LOG"
  test "$(head -n 1 "$work/batch-errors")" = 'nixarchy-vm: failed to stop: absent stopping ended failed handoff recreated relabeled relaunched slow unit-only'
  if grep -Eq 'agent (one|two)|[a-f0-9]{32}' "$work/batch-result" "$work/batch-errors"; then exit 1; fi
  grep -Fq "'slow' stop timed out" "$work/batch-result"
  command flock -xn "$state/.locks/slow.lifecycle" true
  command flock -xn "$state/slow" true
  grep -Fq "'stopping' is still running after an earlier stop request" "$work/batch-result"
  for name in absent ended failed handoff recreated relaunched; do
    grep -Fq "'$name'" "$work/batch-result"
  done
  for name in human idle recreated relabeled ended unit-only; do test "$(cat "$state/$name/.generation")" = unsupported; done
  test ! -e "$state/absent/.generation"
  test "$(cat "$state/relaunched/.generation")" = replacement
  test "$(cat "$state/handoff/.generation")" = handoff
  rm -f "$state"/*/live
  touch "$work/release-runners"
  wait "${runner_pids[@]}"
  "$vm" stop-agents
)

# nixarchy-clone: choosing the template is the opt-in, so create and
# set-template into it print the notice, and no other template does (#2369).
clone_says() { grep -Fq "is a nixarchy-clone" "$1" && grep -Fq "stays valid after it stops" "$1"; }
"$vm" create twin --template nixarchy-clone > "$work/clone-out"
clone_says "$work/clone-out" || { echo 'FAIL: create of a clone printed no notice' >&2; fail=1; }
"$vm" create plain --template nixarchy-desktop > "$work/clone-out"
! clone_says "$work/clone-out" || { echo 'FAIL: create of a desktop VM printed the clone notice' >&2; fail=1; }
"$vm" set-template plain shell > "$work/clone-out"
! clone_says "$work/clone-out" || { echo 'FAIL: set-template to shell printed the clone notice' >&2; fail=1; }
"$vm" set-template plain nixarchy-clone > "$work/clone-out"
clone_says "$work/clone-out" || { echo 'FAIL: set-template into a clone printed no notice' >&2; fail=1; }
"$vm" rm twin >/dev/null
"$vm" rm plain >/dev/null

# nixarchy-clone mirror (#2369, plan step 2). Every launch here ends at the
# failing `nix` stub, so "passes" means clone_prepare let it reach the build.
(
  export HOME="$work/clone-home" XDG_STATE_HOME="$work/clone-state"
  export NIX_STORE_LOG="$work/nix-store.log"
  cstate=$XDG_STATE_HOME/nixarchy/microvm
  m=$cstate/twin/home
  mkdir -p "$HOME" "$cstate"
  nix-store() {
    printf '%s\n' "$*" >> "$NIX_STORE_LOG"
    local real="" root=""
    while (($#)); do
      case $1 in --realise) real=$2; shift ;; --add-root) root=$2; shift ;; esac
      shift
    done
    ln -sfn "$real" "$root"
  }
  export -f nix-store
  die() { echo "FAIL: clone: $*" >&2; exit 1; }
  launch() {
    rm -f "$work/nix-called"
    NIX_CALL_MARKER="$work/nix-called" "$vm" run "$@" > "$work/clone-run" 2>&1 < /dev/null || true
  }
  passes() { launch "$@"; [ -e "$work/nix-called" ] || die "run $* was refused: $(cat "$work/clone-run")"; }
  refuses() {
    local why=$1
    shift
    launch "$@"
    [ ! -e "$work/nix-called" ] || die "run $* was not refused"
    grep -Fq -- "$why" "$work/clone-run" || die "run $* refused without '$why': $(cat "$work/clone-run")"
  }
  absent() { local p; for p in "$@"; do [ ! -e "$m/$p" ] && [ ! -L "$m/$p" ] || die "mirror has $p"; done; }
  present() { local p; for p in "$@"; do [ -e "$m/$p" ] || die "mirror lacks $p"; done; }
  owner_exclude() { mkdir -p "$HOME/.config/nixarchy"; printf '%s\n' "$@" > "$HOME/.config/nixarchy/clone-exclude"; }

  # One file under every built-in entry, plus the allowlisted ones.
  cd "$HOME"
  denied=(Documents/x .local/state/llm-index/private.db .ssh/id_ed25519 .ssh/sub/k
    .gnupg/private-keys-v1.d/k.key .gnupg/random_seed .config/op/x .password-store/x
    .config/sops/x .age/x .config/age/x .config/syncthing/x .local/state/syncthing/x
    .config/systemd/user/x.service .cache/x .local/share/containers/x .local/share/Trash/x
    proj/a.ppk proj/a.p12 a.pfx .config/chromium/SingletonLock disk.qcow2 a.img b.iso)
  allowed=(.ssh/id_ed25519.pub .ssh/config .ssh/config.d/work .ssh/known_hosts .ssh/authorized_keys
    .gnupg/pubring.kbx .gnupg/trustdb.gpg .gnupg/gpg.conf .gnupg/gpg-agent.conf .gnupg/dirmngr.conf
    .gnupg/sshcontrol .gnupg/common.conf .gnupg/public-keys.d/pubring.db keep.txt .config/gh/hosts.yml)
  for p in "${denied[@]}" "${allowed[@]}"; do mkdir -p "$(dirname "$p")"; echo "fixture $p" > "$p"; done
  mkdir -p big && head -c 2000000 /dev/zero > big/blob
  head -c 3000000 /dev/zero > Documents/huge
  ln -s "$(readlink -f "$(command -v bash)")" storelink
  ln -s /nix/store/00000000000000000000000000000000-gone/x dangling
  store_top=$(readlink -f "$(command -v bash)")
  store_top=/nix/store/$(echo "${store_top#/nix/store/}" | cut -d/ -f1)
  cd "$work"

  "$vm" create twin --template nixarchy-clone > "$work/clone-out"
  grep -Fq "is not /home/<user>" "$work/clone-out" || die "create did not say the home is not /home/<user>"

  # Invalid caps are refused before anything is copied.
  for cap in 0 -1 abc 0.0; do
    refuses "positive number" --clone-max-gib "$cap" twin
    [ ! -e "$m" ] || die "--clone-max-gib $cap copied the home"
  done
  # Over the cap on a first launch: names big/, never the larger, excluded Documents/.
  refuses "over the 0.001 GiB cap" --clone-max-gib 0.001 twin
  grep -q ' big$' "$work/clone-run" || die "the cap refusal did not name big/"
  ! grep -q Documents "$work/clone-run" || die "the cap refusal named Documents"

  rm -f "$NIX_STORE_LOG"
  passes --clone-max-gib 1 twin
  absent "${denied[@]}"
  present "${allowed[@]}"
  [ -e "$cstate/twin/clone-scan-ok" ] || die "a clean scan wrote no clone-scan-ok"
  [ ! -e "$cstate/twin/clone-gcroots" ] || die "clone-gcroots outlived a failed launch"
  grep -Fq -- "--realise $store_top --add-root $cstate/twin/clone-gcroots/" "$NIX_STORE_LOG" || die "no GC root for a store link"
  ! grep -Fq gone "$NIX_STORE_LOG" || die "a dangling store link was rooted"
  ! grep -q owner_home "$cstate/twin/clone-launch.json" || die "owner_home set for a home outside /home"
  if [ ! -e "/etc/profiles/per-user/${USER:-$(id -un)}" ]; then
    ! grep -q user_profile "$cstate/twin/clone-launch.json" || die "user_profile set with no profile"
  fi

  # Same cap after an unchanged copy.
  refuses "over the 0.001 GiB cap" --clone-max-gib 0.001 twin
  grep -q ' big$' "$work/clone-run" && ! grep -q Documents "$work/clone-run" || die "second cap refusal named the wrong entries"

  # An incremental launch with nothing changed never reads stdin.
  rm -f "$work/nix-called"
  sleep 60 | NIX_CALL_MARKER="$work/nix-called" timeout 30 "$vm" run twin > "$work/clone-run" 2>&1 || true
  [ -e "$work/nix-called" ] || die "an incremental launch with stdin open did not finish: $(cat "$work/clone-run")"

  # The owner home override, and one that is not /home/<user>.
  NIXARCHY_VM_CLONE_OWNER_HOME=/home/fixture passes twin
  grep -Fq '"owner_home": "/home/fixture"' "$cstate/twin/clone-launch.json" || die "owner home override ignored"
  NIXARCHY_VM_CLONE_OWNER_HOME=/tmp/x passes twin
  ! grep -q owner_home "$cstate/twin/clone-launch.json" || die "owner home /tmp/x accepted"

  # Owner exclusions, including an allowlisted public key, and the grammar.
  mkdir -p "$HOME/Secret" "$HOME/.hidden" && echo s > "$HOME/Secret/s" && echo h > "$HOME/.hidden/h"
  cp "$HOME/.ssh/id_ed25519.pub" "$HOME/.ssh/id_x.pub"
  owner_exclude .ssh/id_x.pub Secret/ .hidden/
  passes twin
  absent .ssh/id_x.pub Secret/s .hidden/h
  present .ssh/id_ed25519.pub
  owner_exclude '# a comment' '' '+ Documents/'
  refuses "clone-exclude line 3 is an rsync rule" twin
  for rule in '- x' 'merge x' 'P x' '!'; do owner_exclude "$rule"; refuses "is an rsync rule" twin; done
  # Newly excluded after a first launch: gone after the second.
  owner_exclude
  passes twin
  present keep.txt
  owner_exclude keep.txt
  passes twin
  absent keep.txt
  owner_exclude

  # Protected paths that resolve elsewhere in the home, glob characters included.
  mv "$HOME/Documents" "$HOME/archive" && ln -s archive "$HOME/Documents"
  passes twin
  absent archive
  mkdir -p "$HOME/arch[1]" && echo marker > "$HOME/arch[1]/m"
  rm "$HOME/Documents" && mv "$HOME/archive" "$HOME/archive.d" && ln -s 'arch[1]' "$HOME/Documents"
  passes twin
  absent 'arch[1]'
  present archive.d/x
  rm -r "$HOME/Documents" "$HOME/arch[1]" && mv "$HOME/archive.d" "$HOME/Documents"

  # Symlinked excluded directories and symlinked parents of excluded directories.
  mkdir -p "$HOME/dotfiles/user-units" && echo unit > "$HOME/dotfiles/user-units/x.service" && echo keep > "$HOME/dotfiles/keep"
  mv "$HOME/.config/systemd/user" "$work/systemd-user.saved" && ln -s "$HOME/dotfiles/user-units" "$HOME/.config/systemd/user"
  passes twin
  absent .config/systemd/user dotfiles/user-units/x.service
  present dotfiles/keep
  rm "$HOME/.config/systemd/user" && mv "$work/systemd-user.saved" "$HOME/.config/systemd/user"
  rm -r "$HOME/dotfiles"

  mkdir -p "$HOME/dotfiles/systemd/user" && echo unit > "$HOME/dotfiles/systemd/user/x.service" && echo keep > "$HOME/dotfiles/keep" && echo other > "$HOME/dotfiles/systemd/other"
  mv "$HOME/.config/systemd" "$work/systemd.saved" && ln -s "$HOME/dotfiles/systemd" "$HOME/.config/systemd"
  passes twin
  absent dotfiles/systemd/user
  present dotfiles/keep dotfiles/systemd/other
  rm "$HOME/.config/systemd" && mv "$work/systemd.saved" "$HOME/.config/systemd"
  rm -r "$HOME/dotfiles"

  # Hard links to a privacy file, in the home, behind a symlink, and in a share.
  ln "$HOME/Documents/x" "$HOME/notes.txt"
  refuses "notes.txt" twin
  absent notes.txt
  rm "$HOME/notes.txt"
  mv "$HOME/Documents" "$HOME/archive" && ln -s archive "$HOME/Documents"
  ln "$HOME/archive/x" "$HOME/y"
  refuses "hard links to a protected file" twin
  grep -q '\by\b' "$work/clone-run" || die "the hard-link refusal did not name y"
  rm "$HOME/y" "$HOME/Documents" && mv "$HOME/archive" "$HOME/Documents"
  mkdir -p "$work/outside" && ln "$HOME/Documents/x" "$work/outside/m"
  "$vm" create linked --template nixarchy-clone --share "$work/outside:/data:ro" > /dev/null
  refuses "$work/outside/m" linked
  "$vm" rm linked > /dev/null
  rm "$work/outside/m"

  # A state dir inside the home is never copied, not even itself.
  (
    export XDG_STATE_HOME="$HOME/.local/state"
    "$vm" create inner --template nixarchy-clone > /dev/null
    passes inner
    [ ! -e "$HOME/.local/state/nixarchy/microvm/inner/home/.local/state/nixarchy/microvm" ] || die "the state dir was copied"
    "$vm" rm inner > /dev/null
  )

  # Mirror permissions: 0700 root, no group or other bits, writable dirs.
  chmod 0755 "$HOME" && mkdir -p "$HOME/ro" && echo r > "$HOME/ro/f" && chmod 0555 "$HOME/ro"
  passes twin
  [ "$(stat -c %a "$m")" = 700 ] || die "mirror root is not 0700"
  [ -z "$(find "$m" ! -type l -perm /077 -print -quit)" ] || die "mirror has group or other bits"
  [ -z "$(find "$m" -type d ! -perm -u+w -print -quit)" ] || die "mirror has a read-only directory"
  chmod 0755 "$HOME/ro"

  # rsync failures fail the launch; a scan that cannot read fails it too.
  echo u > "$HOME/unreadable" && chmod 000 "$HOME/unreadable"
  refuses "rsync exit 23" twin
  [ ! -e "$cstate/twin/clone-scan-ok" ] || die "clone-scan-ok survived a failed rsync"
  rm -f "$HOME/unreadable"
  passes twin
  echo r > "$HOME/r.txt"
  passes twin
  chmod 000 "$HOME/r.txt" "$m/r.txt"
  rm -f "$cstate/twin/clone-scan-ok"
  refuses "could not read every copied file" twin
  [ ! -e "$cstate/twin/clone-scan-ok" ] || die "clone-scan-ok survived a failed scan"
  chmod 600 "$HOME/r.txt" "$m/r.txt"
  passes twin

  # A future clone-scan-ok forces a full scan: a key planted in an unchanged
  # mirror file (same size and mtime, so rsync skips it) is found.
  printf '%-64s\n' x > "$HOME/plain.txt"
  passes twin
  printf '%-64s\n' '-----BEGIN OPENSSH PRIVATE KEY-----' > "$m/plain.txt"
  touch -r "$HOME/plain.txt" "$m/plain.txt"
  touch -d '+1 day' "$cstate/twin/clone-scan-ok"
  refuses "plain.txt" twin
  absent plain.txt

  # A private key under any name refuses twice, the source unchanged, until excluded.
  mkdir -p "$HOME/proj" && printf '%s\n' '-----BEGIN RSA PRIVATE KEY-----' abc > "$HOME/proj/key.pem"
  cp "$HOME/proj/key.pem" "$work/key.copy"
  refuses "proj/key.pem" twin
  absent proj/key.pem
  refuses "proj/key.pem" twin
  cmp -s "$HOME/proj/key.pem" "$work/key.copy" || die "the scan changed the source"
  owner_exclude proj/key.pem
  passes twin
  absent proj/key.pem

  # --detach also releases the GC roots when the build fails.
  rm -f "$work/nix-called"
  NIX_CALL_MARKER="$work/nix-called" "$vm" run --detach twin > "$work/clone-run" 2>&1 || true
  [ -e "$work/nix-called" ] || die "detached launch was refused: $(cat "$work/clone-run")"
  [ ! -e "$cstate/twin/clone-gcroots" ] || die "clone-gcroots outlived a failed detached launch"

  # Plan step 3: shares of a clone. Sources that are, contain or lie in a
  # protected path, and targets that would hide the home, are refused at create.
  create_refuses() {
    local why=$1
    shift
    if "$vm" create badshare "$@" > "$work/clone-run" 2>&1 || [ -e "$cstate/badshare" ]; then die "create $* was accepted"; fi
    grep -Fq -- "$why" "$work/clone-run" || die "create $* refused without '$why': $(cat "$work/clone-run")"
  }
  mkdir -p "$HOME/.local/state/llm-index/sub" "$HOME/proj" "$HOME/shared"
  create_refuses "overlaps protected path" --share "$HOME/Documents:/data:ro" --template nixarchy-clone
  create_refuses "share source" --template nixarchy-clone --share "$HOME:/x:ro"
  create_refuses "overlaps protected path" --template nixarchy-clone --share "$HOME/.local/state/llm-index/sub:/y:ro"
  for target in /home /home/dev /mnt/.clone-lower /mnt/.clone-lower/x /home/fixture /home/fixture/x; do
    NIXARCHY_VM_CLONE_OWNER_HOME=/home/fixture create_refuses "would hide the copied home" \
      --template nixarchy-clone --share "$HOME/proj:$target:ro"
  done
  NIXARCHY_VM_CLONE_OWNER_HOME=/home/fixture "$vm" create okshare --template nixarchy-clone \
    --share "$HOME/proj:/home/dev/project:ro" --share "$HOME/shared:/home/shared/project:ro" > /dev/null ||
    die "a share below /home/dev or at /home/shared/project was refused"
  "$vm" rm okshare > /dev/null
  # set-template re-checks recorded shares; the launch checks them again.
  "$vm" create switch --template shell --share "$HOME/proj:/home/dev:ro" > /dev/null
  if "$vm" set-template switch nixarchy-clone > "$work/clone-run" 2>&1; then die "set-template kept a share hiding /home/dev"; fi
  grep -Fq "would hide the copied home" "$work/clone-run" || die "set-template refused for another reason: $(cat "$work/clone-run")"
  "$vm" rm switch > /dev/null
  "$vm" create switch --template shell > /dev/null
  "$vm" set-template switch nixarchy-clone > /dev/null
  printf 'work0\t%s\t/data\tro\n' "$HOME/Documents" > "$cstate/switch/work"
  refuses "share source $HOME/Documents overlaps protected path" switch
  "$vm" rm switch > /dev/null

  # --prebuilt takes the run flags, refuses --detach, and refuses a runner
  # built for the other template.
  launch --prebuilt --detach twin
  grep -Fq -- "--prebuilt cannot be combined with --detach" "$work/clone-run" || die "--prebuilt --detach was not refused"
  launch --prebuilt --clone-max-gib 2 twin
  grep -Fq "has a runner built for another template" "$work/clone-run" || die "a clone launched a runner without the clone-home tag"
  launch --prebuilt -- twin
  grep -Fq "has a runner built for another template" "$work/clone-run" || die "'--prebuilt -- <name>' stopped working"
  "$vm" create desk2 --template nixarchy-desktop > /dev/null
  mkdir -p "$work/fake-runner/share/microvm/virtiofs/clone-home"
  echo clone-home.sock > "$work/fake-runner/share/microvm/virtiofs/clone-home/socket"
  ln -s "$work/fake-runner" "$cstate/desk2/current"
  launch --prebuilt desk2
  grep -Fq "has a nixarchy-clone runner" "$work/clone-run" || die "a desktop VM launched a clone runner"
  "$vm" rm desk2 > /dev/null

  # Bind mounts alias protected directories past every pathname check.
  # shellcheck disable=SC2016 # Expanded inside the namespace.
  if ! unshare --user --map-root-user --mount --propagation private true 2> "$work/userns"; then
    echo "SKIP bind-mount: $(cat "$work/userns")"
  else
    export vm work cstate m
    export -f die launch passes refuses absent present create_refuses owner_exclude
    in_ns() { unshare --user --map-root-user --mount --propagation private bash -euo pipefail -c "$1"; }
    echo bindmarker > "$HOME/Documents/bind-marker"
    in_ns 'mkdir -p "$HOME/alias" && mount --bind "$HOME/Documents" "$HOME/alias"
      passes twin
      absent alias/bind-marker
      grep -q "not copied: .*alias" "$work/clone-run" || die "the notice did not name alias"' || die "bind case: Documents at alias"
    in_ns 'mkdir -p "$HOME/archive" && echo archmarker > "$HOME/archive/m" && mount --bind "$HOME/archive" "$HOME/Documents"
      passes twin
      absent archive/m' || die "bind case: archive over Documents"
    in_ns 'mkdir -p "$HOME/archive2" "$HOME/Documents/project" && echo a2 > "$HOME/archive2/m"
      mount --bind "$HOME/archive2" "$HOME/Documents/project"
      passes twin
      absent archive2/m
      create_refuses "backed by the same files as protected" --template nixarchy-clone --share "$HOME/archive2:/a:ro"' || die "bind case: archive2 at Documents/project"
    in_ns 'mkdir -p "$HOME/Documents/up" && mount --bind "$(dirname "$HOME")" "$HOME/Documents/up"
      refuses "Documents/up shows your whole home" twin' || die "bind case: home parent at Documents/up"
    in_ns 'touch "$HOME/f" && mount --bind "$HOME/Documents/x" "$HOME/f"
      passes twin
      absent f
      grep -q "not copied: .*\bf\b" "$work/clone-run" || die "the notice did not name f"' || die "bind case: file mount"
    in_ns 'mkdir -p "$work/outside/inner" && "$vm" create sharer --template nixarchy-clone --share "$work/outside:/o:ro" > /dev/null
      mount --bind "$HOME/Documents" "$work/outside/inner"
      refuses "has a mount point below it: $work/outside/inner" sharer
      "$vm" rm sharer > /dev/null' || die "bind case: mount below a share"
    in_ns 'mkdir -p "$HOME/Documents/sub" && mount --bind "$HOME/Documents" "$work/outside"
      create_refuses "share source $work/outside is backed" --template nixarchy-clone --share "$work/outside:/o:ro"
      create_refuses "share source $work/outside/sub is backed" --template nixarchy-clone --share "$work/outside/sub:/o:ro"' || die "bind case: share of a Documents bind"
    in_ns 'mkdir -p "$HOME/Documents/sub" "$HOME/proj" && mount --bind "$HOME" "$work/outside"
      create_refuses "is backed" --template nixarchy-clone --share "$work/outside/Documents/sub:/o:ro"
      "$vm" create okbind --template nixarchy-clone --share "$work/outside/proj:/o:ro" > /dev/null || die "an ordinary directory under a home bind was refused"
      "$vm" rm okbind > /dev/null' || die "bind case: share under a home bind"
    # findmnt escapes a line break; decoded, it would split into two paths.
    export NLDIR="$HOME/bind"$'\n'"m"
    in_ns 'mkdir -p "$NLDIR" && mount --bind "$HOME/Documents" "$NLDIR"
      refuses "line break in its name" twin' || die "bind case: mount point with a line break"
    rm -rf "$NLDIR"
    rm -f "$HOME/f" && rm -rf "$HOME/alias" "$HOME/archive" "$HOME/archive2" "$HOME/Documents/up" "$HOME/Documents/project"
  fi

  # A protected directory that cannot be read through has unknown inodes, so
  # its hard links cannot be checked: refuse rather than trust a partial walk.
  mkdir -p "$HOME/Documents/locked" && chmod 000 "$HOME/Documents/locked"
  refuses "cannot read everything under" twin
  chmod 700 "$HOME/Documents/locked" && rmdir "$HOME/Documents/locked"
  # A protected path whose resolved name has a line break cannot be one rule.
  for nl in "$HOME/nl"$'\n'"dir" "$HOME/nltail"$'\n'; do
    mv "$HOME/.local/state/llm-index" "$nl" && ln -s "$nl" "$HOME/.local/state/llm-index"
    refuses "line break" twin
    rm "$HOME/.local/state/llm-index" && mv "$nl" "$HOME/.local/state/llm-index"
  done

  # mcp-connect needs this launch's token, so a stopped clone has none to send;
  # the run flags that turn the clone's default forwarding off parse.
  if "$vm" mcp-connect twin > "$work/clone-run" 2>&1 < /dev/null; then die "mcp-connect reached a stopped clone"; fi
  grep -Fq "is not running" "$work/clone-run" || die "mcp-connect refused without 'is not running': $(cat "$work/clone-run")"
  passes --no-ssh-agent --no-gpg-agent twin

  # A mirror is never a share; other templates get no mirror and no launch record.
  if "$vm" create sharemirror --share "$m:/x:ro" > /dev/null 2>&1; then die "a mirror was accepted as a share"; fi
  "$vm" create desk --template nixarchy-desktop > /dev/null
  passes desk
  [ ! -e "$cstate/desk/home" ] && [ ! -e "$cstate/desk/clone-launch.json" ] || die "a desktop VM got a mirror"
  "$vm" rm desk > /dev/null
  "$vm" rm twin > /dev/null
  [ ! -e "$cstate/twin" ] || die "rm left the mirror"
) || fail=1

[ "$fail" -eq 0 ]
echo 'VM name validation, literal templates, host shares and post-lock unit checks passed'
