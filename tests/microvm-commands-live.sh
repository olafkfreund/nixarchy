#!/usr/bin/env bash
# Run on an idle host with prebuilt outputs. See tests/AGENTS.md.
set -euo pipefail
umask 077
if [[ ${1:-} != --isolated ]]; then
    exec env -i PATH="$PATH" TERM=xterm LC_ALL=C \
        DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$(id -u)/bus}" \
        bash "$0" --isolated "$@"
fi
shift
[[ $# == 3 && ($1 == kvm || $1 == tcg) ]] || {
    echo "usage: $0 kvm|tcg CLI-OUTPUT SHELL-RUNNER-OUTPUT" >&2; exit 2
}
variant=$1
cli=$(realpath -e "$2/bin/nixarchy-vm")
runner=$(realpath -e "$3")
[[ -x $cli && -x $runner/bin/microvm-run ]]
if [[ $variant == kvm ]]; then
    [[ -w /dev/kvm ]] || { echo "OUTSTANDING kvm: /dev/kvm unavailable"; exit 77; }
    grep -qF -- '-enable-kvm' "$runner/bin/microvm-run"
else
    grep -qF 'accel=tcg' "$runner/bin/microvm-run"
fi
for tool in dtach python3 jq flock git ssh-agent ssh-add ssh-keygen systemctl; do
    command -v "$tool" >/dev/null || { echo "missing $tool"; exit 2; }
done

# systemctl and systemd-run use this manager socket before the session bus.
manager_socket=/run/user/$(id -u)/systemd/private
[[ -S $manager_socket ]] || { echo "missing user systemd manager socket" >&2; exit 2; }
root=$(mktemp -d /mnt/data/vmtest/cm.XXXXXX)
unset SSH_AGENT_PID SSH_AUTH_SOCK GPG_AGENT_INFO NIXPKGS_ALLOW_UNFREE
export HOME="$root/h" XDG_RUNTIME_DIR="$root/r" XDG_STATE_HOME="$root/s"
export XDG_CONFIG_HOME="$root/c" XDG_DATA_HOME="$root/d" XDG_CACHE_HOME="$root/k"
export GNUPGHOME="$root/g" TMPDIR="$root/t" NIXARCHY_VM_DETACH_TIMEOUT=1200
mkdir -m700 "$HOME" "$XDG_RUNTIME_DIR" "$XDG_STATE_HOME" "$XDG_CONFIG_HOME" \
    "$XDG_DATA_HOME" "$XDG_CACHE_HOME" "$GNUPGHOME" "$TMPDIR" "$root/bin"
mkdir -m700 "$XDG_RUNTIME_DIR/systemd"
ln -s "$manager_socket" "$XDG_RUNTIME_DIR/systemd/private"
state=$XDG_STATE_HOME/nixarchy/microvm
a=cm${root##*.}a
b=cm${root##*.}b
phase=setup
exec 3>&2
exec >"$root/diagnostics" 2>&1
die() { echo "FAIL $variant: $phase ($1)" >&3; exit 1; }
wait_for() {
    local deadline=$((SECONDS + $1))
    shift
    until "$@"; do
        (( SECONDS < deadline )) || return 1
        sleep 1
    done
}
idle() {
    flock -n "$state/$1/.lock" true && ! systemctl --user is-active --quiet "nixarchy-vm-$1" &&
        [[ ! -S $state/$1/attached && ! -S $state/$1/console.sock ]]
}
cleanup() {
    local rc=$? name retain=0
    trap - EXIT INT TERM HUP
    set +e
    for name in "$a" "$b"; do
        [[ -d $state/$name ]] || continue
        if ! idle "$name"; then
            timeout 30 "$cli" stop "$name"
            wait_for 180 idle "$name" || retain=1
        fi
    done
    if [[ -n ${SSH_AGENT_PID:-} ]]; then kill "$SSH_AGENT_PID"; fi
    if (( retain )); then
        echo "FAIL $variant: shutdown unconfirmed, private state retained at $root" >&3
        exit 1
    fi
    rm -rf -- "$root"
    (( rc == 0 )) || echo "exit $rc during $variant $phase" >&3
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP
phase="user systemd manager"
systemctl --user show -p Version

# Substitute only the build/out-link boundary. Exercise the ordinary selector
# even when testing a TCG candidate on a KVM host.
export runner selected=microvm-shell
[[ -w /dev/kvm ]] || selected+=-tcg
cat > "$root/bin/nix" <<'EOF'
#!/usr/bin/env bash
set -eu
[[ $# == 4 && $1 == build && ${2##*#} == "$selected" && $3 == --out-link ]]
[[ $4 == "$XDG_STATE_HOME"/nixarchy/microvm/*/current ]]
ln -sfnT "$runner" "$4"
EOF
chmod 700 "$root/bin/nix"
export PATH="$root/bin:$PATH"
phase="synthetic signing setup"
eval "$(ssh-agent -s -a "$root/ssh")"
ssh-keygen -q -t ed25519 -N '' -f "$root/key"
ssh-add "$root/key"
ssh-add -L > "$root/public"
py=$(realpath -e "$(command -v python3)")
[[ $py == /nix/store/* ]] || die "guest needs store-backed Python"
if ! python3 -I - <<'PY'
import os, socket
os.close(os.open("/dev/vhost-vsock", os.O_RDWR))
with socket.socket(socket.AF_VSOCK, socket.SOCK_STREAM) as sock:
    sock.bind((socket.VMADDR_CID_ANY, socket.VMADDR_PORT_ANY))
    sock.listen()
PY
then
    echo "OUTSTANDING $variant: host vsock unavailable" >&3
    exit 77
fi

phase="private worktrees and secrets"
for name in "$a" "$b"; do
    git init -q "$root/$name"
    mkdir "$root/$name/work" "$root/$name/lower"
    echo "$name" > "$root/$name/work/marker"
    echo original > "$root/$name/lower/marker"
    "$cli" create "$name" --owner "$name" --worktree "$root/$name" \
        --share "$root/$name/work:/work:rw" --share "$root/$name/lower:/overlay:ro"
    python3 -Ic 'import secrets; print(secrets.token_hex(32), end="")' > "$root/$name.secret"
    "$cli" secret import "$name" LIVE_TOKEN --stdin < "$root/$name.secret"
done
guest() { local name=$1; shift; timeout 180 "$cli" exec "$name" -- "$@" </dev/null; }
ready() { "$cli" wait-ready "$1" --timeout 1200; }
power_button_ready() {
    guest "$1" sh -c 'journalctl -b -u systemd-logind --no-pager -q -o cat |
        grep -F "Watching system buttons" | grep -F "(Power Button)" >/dev/null'
}
stop() {
    wait_for 180 power_button_ready "$1" || die "logind did not start watching the power button"
    timeout 200 "$cli" stop "$1" && wait_for 180 idle "$1"
}
phase="combined and command-only launches"
"$cli" run --detach "$b"
"$cli" run --detach --ssh-agent "$a"
for name in "$a" "$b"; do
    ready "$name"
    [[ $(realpath -e "$state/$name/current") == "$runner" ]]
    [[ $(guest "$name" cat /work/marker) == "$name" ]]
    # shellcheck disable=SC2016 # Expand the guest's environment.
    guest "$name" sh -ec 'test "$(id -un)" = dev
        test "$PWD" = /home/dev
        test "$HOME" = "$PWD"
        grep -Eq "^NoNewPrivs:[[:space:]]+1$" /proc/self/status
        test ! -r /run/nixarchy-private/launch/commands.json
        echo private > /overlay/marker
        test "$(cat /overlay/marker)" = private
        printf %s "$LIVE_TOKEN" | sha256sum' > "$root/observed-hash"
    sha256sum < "$root/$name.secret" | cmp - "$root/observed-hash"
    [[ $(cat "$root/$name/lower/marker") == original ]]
done
phase="launch records and device count"
"$cli" list
"$cli" list --json > "$root/list"
python3 -I - "$root" "$state" "$a" "$b" <<'PY'
import json, sys
from pathlib import Path
root, state = map(Path, sys.argv[1:3])
a, b = sys.argv[3:]
rows = {row["name"]: row for row in json.loads((root / "list").read_bytes())}
private = []
devices = {a: [], b: []}
observed = [(root / file).read_bytes() for file in ("list", "diagnostics")]
for name in devices:
    launch, = (state / name).glob(".launch-*")
    private.append(json.loads((launch / "commands.json").read_bytes())["key"].encode())
    private.append((root / (name + ".secret")).read_bytes())
    record = launch / "forwarding.json"
    assert record.exists() == (name == a)
    assert rows[name]["running"] and rows[name]["forwarding"] == (["ssh"] if name == a else [])
    if record.exists():
        private.append(json.loads(record.read_bytes())["secret"].encode())
for proc in Path("/proc").glob("[0-9]*"):
    try:
        cwd = (proc / "cwd").readlink()
        if cwd.parent != state or cwd.name not in devices:
            continue
        args = (proc / "cmdline").read_bytes()
        observed.append(args)
        if (proc / "exe").readlink().name.lstrip(".").startswith("qemu-system-"):
            devices[cwd.name].extend(x for x in args.split(b"\0") if x.startswith(b"vhost-vsock-"))
    except (FileNotFoundError, PermissionError, ProcessLookupError):
        continue
assert all(private) and len(set(private)) == len(private), "credential reused"
assert not any(value in data for value in private for data in observed), "credential disclosed"
for name, args in devices.items():
    cid = (state / name / "vsock-cid").read_bytes().strip()
    assert args == [b"vhost-vsock-pci,guest-cid=" + cid], "expected one device with the guest CID"
PY

phase="literal argv, full duplex streams and exit records"
python3 -I - "$cli" "$a" "$py" "$root" <<'PY'
import json, subprocess, sys, tempfile
cli, name, py, root = sys.argv[1:]
def run(argv, code, stdin=b"", stdout=b"", stderr=b""):
    with tempfile.TemporaryFile(dir=root) as record:
        fd = record.fileno()
        proc = subprocess.run([cli, "exec", name, "--result-fd", str(fd), "--", *argv],
                              input=stdin, capture_output=True, pass_fds=(fd,), timeout=180)
        assert proc.returncode == code and proc.stdout == stdout and proc.stderr == stderr
        record.seek(0)
        line, = record.readlines()
        assert line.endswith(b"\n") and json.loads(line) == {"kind": "exit", "code": code}

args = [b"", b"two words", b"'\"", b"a\nb", b"-x", b"--", b"*", b"$(false)", b"\xff"]
run([py, "-Ic", "import os,sys; sys.stdout.buffer.write(b'\\0'.join(map(os.fsencode,sys.argv[1:])))",
     *args], 0, stdout=b"\0".join(args))
data = bytes(range(256)) * 1024
run([py, "-Ic", "import sys; sys.stderr.buffer.write(bytes(range(255,-1,-1))*1024); "
     "sys.stdout.buffer.write(sys.stdin.buffer.read())"], 0, data, data, bytes(range(255,-1,-1))*1024)
for code in (42, 125, 255):
    run(["sh", "-c", 'echo "nixarchy-vm: transport failed" >&2; exit "$1"', "_", str(code)],
        code, stderr=b"nixarchy-vm: transport failed\n")
PY

phase="concurrent commands and selected SSH agent"
guest "$a" sh -ec 'echo run >> /work/count; until test -e /work/release; do sleep 0.2; done' &
held=$!
wait_for 90 test -s "$root/$a/work/count"
guest "$a" ssh-add -L | cmp - "$root/public"
# shellcheck disable=SC2016
no_agent='test -z "$SSH_AUTH_SOCK" && test ! -S "$XDG_RUNTIME_DIR/nixarchy-ssh-agent.sock"'
guest "$b" sh -ec "$no_agent"
touch "$root/$a/work/release"
wait "$held"

phase="same-name restart without forwarding"
old=("$state/$a"/.launch-*/commands.json)
cp "${old[0]}" "$root/old.json"
refused() {
    local rc=0
    "$cli" exec "$a" --result-fd 9 -- touch /work/dispatched </dev/null 9>"$root/result" || rc=$?
    [[ $rc == 125 ]]
    jq -es '. == [{"kind":"transport","outcome":"not-started"}]' "$root/result"
    [[ ! -e $root/$a/work/dispatched && ! -e $root/$b/work/dispatched ]]
}
# Replace only the synthetic host credential. The guest has already loaded its key.
other=("$state/$b"/.launch-*/commands.json)
cp "${other[0]}" "${old[0]}"
refused
jq '{key: .secret}' "${old[0]%/*}/forwarding.json" > "${old[0]}"
refused
cp "$root/old.json" "${old[0]}"
guest "$a" true
stop "$a"
refused
echo replacement > "$root/$a/work/marker"
"$cli" run --detach "$a"
ready "$a"
new=("$state/$a"/.launch-*/commands.json)
jq -es 'length == 2 and (.[0].key != .[1].key)' "$root/old.json" "${new[0]}"
cp "${new[0]}" "$root/current.json"
cp "$root/old.json" "${new[0]}"
refused
cp "$root/current.json" "${new[0]}"
[[ $(guest "$a" cat /work/marker) == replacement ]]
[[ $(guest "$a" cat /work/count) == run ]]
guest "$a" sh -ec "$no_agent"

phase="readiness across serial logout"
console() { printf '%s\n' "$1" | dtach -p "$state/$a/console.sock"; }
login_probe() {
    [[ -s $root/$a/work/login ]] && return 0
    # shellcheck disable=SC2016 # Record the guest's actual console login.
    console 'echo "$$ ${XDG_SESSION_ID:?}" > /work/login' || return 1
    sleep 2
    return 1
}
wait_for 180 login_probe
read -r old_pid session < "$root/$a/work/login"
[[ $old_pid =~ ^[1-9][0-9]*$ && -n $session ]]
guest "$a" loginctl show-session "$session" -p Id
# Stop the guest serial getty so autologin cannot hide a dependency on a session.
console 'sudo systemctl --no-block stop serial-getty@ttyS0.service'
logged_out() {
    # shellcheck disable=SC2016 # Inspect the old console PID inside the guest.
    guest "$a" sh -ec 'test ! -e "/proc/$1"
        test "$(systemctl show -p ActiveState --value serial-getty@ttyS0.service)" = inactive
        loginctl list-sessions --no-legend >/dev/null
        ! loginctl show-session "$2" -p Id' _ "$old_pid" "$session"
}
wait_for 120 logged_out
"$cli" wait-ready "$a" --timeout 10
guest "$a" sh -ec "$no_agent"
phase=shutdown
stop "$a"
stop "$b"
echo "PASS $variant command live harness" >&3
