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
for tool in dtach python3 jq flock gpg gpgconf ssh-agent ssh-add ssh-keygen systemctl script; do
    command -v "$tool" >/dev/null || { echo "missing $tool"; exit 2; }
done

# systemctl and systemd-run use this manager socket before the session bus.
manager_socket=/run/user/$(id -u)/systemd/private
[[ -S $manager_socket ]] || { echo "missing user systemd manager socket" >&2; exit 2; }
root=$(mktemp -d /mnt/data/vmtest/af.XXXXXX)
unset SSH_AGENT_PID SSH_AUTH_SOCK GPG_AGENT_INFO NIXPKGS_ALLOW_UNFREE
export HOME="$root/h" XDG_RUNTIME_DIR="$root/r" XDG_STATE_HOME="$root/s"
export XDG_CONFIG_HOME="$root/c" XDG_DATA_HOME="$root/d" XDG_CACHE_HOME="$root/k"
export GNUPGHOME="$root/g" TMPDIR="$root/t" NIXARCHY_VM_DETACH_TIMEOUT=1200
mkdir -m700 "$HOME" "$XDG_RUNTIME_DIR" "$XDG_STATE_HOME" "$XDG_CONFIG_HOME" \
    "$XDG_DATA_HOME" "$XDG_CACHE_HOME" "$GNUPGHOME" "$TMPDIR" "$root/bin"
mkdir -m700 "$XDG_RUNTIME_DIR/systemd"
ln -s "$manager_socket" "$XDG_RUNTIME_DIR/systemd/private"
state=$XDG_STATE_HOME/nixarchy/microvm
a=af${root##*.}a
b=af${root##*.}b
phase=setup
exec 3>&2
exec >/dev/null 2>&1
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
responders=()
cleanup() {
    local rc=$? name retain=0
    trap - EXIT INT TERM HUP
    set +e
    for name in "$a" "$b"; do
        [[ -d $state/$name ]] || continue
        touch "$state/$name/release"
        if ! idle "$name"; then
            timeout 30 "$cli" stop "$name"
            wait_for 180 idle "$name" || retain=1
        fi
    done
    if [[ -n ${SSH_AGENT_PID:-} ]]; then kill "$SSH_AGENT_PID"; fi
    for pid in "${responders[@]}"; do kill "$pid"; done
    gpgconf --kill gpg-agent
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
gpg --batch --pinentry-mode loopback --passphrase '' --quick-generate-key \
    'Disposable Test <test@example.invalid>' ed25519 sign 0
fingerprint=$(gpg --batch --with-colons --list-keys | awk -F: '$1=="fpr" {print $10; exit}')
[[ -n $fingerprint ]]
gpg --batch --export "$fingerprint" > "$root/public.gpg"
printf 'dev %s\n' "$(cat "$root/key.pub")" > "$root/allowed"

"$cli" create "$a"
"$cli" create "$b"
phase="host vsock capability"
if ! python3 -I - <<'PY'
import os, socket
os.close(os.open("/dev/vhost-vsock", os.O_RDWR))
with socket.socket(socket.AF_VSOCK, socket.SOCK_STREAM) as s:
    s.bind((socket.VMADDR_CID_ANY, socket.VMADDR_PORT_ANY))
    s.listen()
PY
then
    if "$cli" run --ssh-agent "$a" >"$root/refusal" 2>&1; then die "accepted forwarding"; fi
    grep -Eiq 'vhost-vsock|vsock listener' "$root/refusal" || die "missing capability diagnostic"
    echo "OUTSTANDING $variant: host vsock unavailable (refusal confirmed)" >&3
    exit 77
fi

listing() {
    "$cli" list --json | jq -e --arg n "$1" --arg lanes "$2" --argjson on "$3" \
        'map(select(.name==$n)) | length==1 and (.[0] | .running==$on and
         .forwarding==($lanes|split(",")) and .template=="shell")' >/dev/null
}
text_lanes() {
    "$cli" list | awk -v n="$1" -v lanes="$2" '$1==n {
        found++; actual=""; for(i=2;i<=NF;i++) if($i~/^forwarding=/) actual=substr($i,12);
        if(actual!=lanes) bad=1 } END { exit (found!=1 || bad) }'
}
console_input() { printf '%s\n' "$2" | dtach -p "$1"; }
ready() {
    [[ -S $console ]] || return 1
    [[ ! -f $share/ready ]] || return 0
    if (( SECONDS >= next_ready_probe )); then
        # A TCG serial console can take several seconds to process one probe.
        next_ready_probe=$((SECONDS + 15))
        console_input "$console" 'bash /mnt/host/ready-check' || return 1
    fi
    return 1
}
select_vm() {
    name=$1 dir=$state/$1 share=$state/$1/share console=$state/$1/console.sock
    [[ $2 == detached ]] || console=$dir/attached
}
start() {
    local mode=$2 lanes=$3 launch_command opts=() envs=() next_ready_probe=0
    select_vm "$1" "$mode"
    mkdir -p "$share"
    chmod 755 "$share"
    rm -f "$share/ready"
    # Keep the console input short while TCG is still booting.
    cat > "$share/ready-check" <<'GUEST'
set -euo pipefail
test "$(id -un)" = dev
mountpoint -q /mnt/host
# The dev shell can run before logind listens for the guest power button.
sudo journalctl -b -u systemd-logind --no-pager -q -o cat |
    grep -F "Watching system buttons" | grep -F "(Power Button)" >/dev/null
sudo touch /mnt/host/ready
GUEST
    chmod 644 "$share/ready-check"
    if [[ $lanes == *ssh* ]]; then opts+=(--ssh-agent); else envs+=(SSH_AUTH_SOCK="$root/absent"); fi
    if [[ $lanes == *gpg* ]]; then opts+=(--gpg-agent); else envs+=(GNUPGHOME="$root/absent"); fi
    if [[ $mode == detached ]]; then
        env "${envs[@]}" "$cli" run --detach "${opts[@]}" "$name"
    else
        printf -v launch_command '%q ' "$cli" run "${opts[@]}" "$name"
        dtach -n "$console" env "${envs[@]}" SHELL="$BASH" \
            script --quiet --flush --return --command "$launch_command" "$root/attached.log"
    fi
    wait_for 1200 ready || die "dev login, workspace or power button unavailable"
    wait_for 30 listing "$name" "$lanes" true || die "active lanes (JSON)"
    text_lanes "$name" "$lanes" || die "active lanes (text)"
    "$cli" list --json | jq -e --arg n "$name" --arg mode "$mode" '
        .[] | select(.name == $n) | .timing |
        .source == "flake" and (.build_ms | numbers >= 0) and
        (if $mode == "attached" then .start_ms == null else (.start_ms | numbers >= 0) end)
    ' >/dev/null || die "launch timing"
    [[ $(realpath -e "$dir/current") == "$runner" ]]
    if [[ -n $lanes ]]; then
        private_delivery "$mode"
    else
        # shellcheck disable=SC2016 # Runtime directory inside the guest.
        guest 'sudo test ! -e /run/nixarchy-private/launch/forwarding.json; test ! -S "$XDG_RUNTIME_DIR/nixarchy-ssh-agent.sock"'
    fi
}
guest() {
    local result_timeout=60
    [[ $variant != tcg ]] || result_timeout=180
    rm -f "$share/result" "$share/failure-line"
    cat > "$share/run-probe" <<'GUEST'
set +e
bash /mnt/host/probe >/dev/null 2>&1
printf '%s\n' "$?" | sudo tee /mnt/host/result >/dev/null
GUEST
    {
        cat <<'GUEST'
set -eu -o pipefail
trap 'echo "$LINENO" | sudo tee /mnt/host/failure-line >/dev/null' ERR
GUEST
        printf '%s\n' "$1"
    } > "$share/probe"
    chmod 644 "$share/run-probe"
    chmod 644 "$share/probe"
    console_input "$console" 'bash /mnt/host/run-probe'
    wait_for "$result_timeout" test -s "$share/result" || die "guest probe timed out"
    [[ $(cat "$share/result") == 0 ]] ||
        die "guest assertion at line $(cat "$share/failure-line" 2>/dev/null || echo unknown)"
}
private_delivery() {
    local records=("$dir"/.launch-*/forwarding.json)
    [[ ${#records[@]} == 1 && -f ${records[0]} ]]
    local launch=${records[0]%/*}
    head -c32 /dev/urandom | base64 > "$launch/marker"
    # shellcheck disable=SC2016 # The path and permission checks are guest-side.
    guest 'p=/run/nixarchy-private/launch
        if test -r "$p/forwarding.json"; then exit 1; fi
        if sudo sh -c "echo changed >> $p/marker"; then exit 1; fi
        sudo sha256sum "$p/marker" | cut -d" " -f1 | sudo tee /mnt/host/digest >/dev/null'
    [[ $(cut -d' ' -f1 < <(sha256sum "$launch/marker")) == "$(cat "$share/digest")" ]]
    jq -er .secret "${records[0]}" > "$root/patterns"
    cat "$launch/marker" >> "$root/patterns"
    printf '%s\n' "$SSH_AUTH_SOCK" "$(gpgconf --list-dirs agent-extra-socket)" >> "$root/patterns"
    "$cli" list > "$root/observed"
    "$cli" list --json >> "$root/observed"
    if [[ $1 == detached ]]; then
        systemctl --user show "nixarchy-vm-$name" -p ExecStart >> "$root/observed"
        journalctl --user -q -u "nixarchy-vm-$name" >> "$root/observed"
    fi
    python3 -I - "$dir" "$root" <<'PY'
from pathlib import Path
import sys
vm, root = map(Path, sys.argv[1:])
patterns = (root / "patterns").read_bytes().splitlines()
assert all(patterns)
def clean(data):
    assert not any(p in data for p in patterns)
clean((root / "observed").read_bytes())
for file in (vm / "share").rglob("*"):
    if not file.is_symlink() and file.is_file():
        clean(file.read_bytes())
devices = []
pids = []
for proc in Path("/proc").glob("[0-9]*"):
    try:
        if (proc / "cwd").readlink() != vm:
            continue
        args = (proc / "cmdline").read_bytes()
        executable = (proc / "exe").readlink().name
    except (FileNotFoundError, PermissionError, ProcessLookupError):
        continue
    clean(args)
    pids.append(proc.name)
    # The MicroVM runner deliberately replaces QEMU's argv[0].
    if executable.lstrip(".").startswith("qemu-system-"):
        devices.extend(x for x in args.split(b"\0") if x.startswith(b"vhost-vsock-"))
cid = (vm / "vsock-cid").read_bytes().strip()
assert devices == [b"vhost-vsock-pci,guest-cid=" + cid], "expected exactly one device with the VM CID"
(vm / "test-pids").write_text("\n".join(pids))
PY
}
stop() {
    local records=("$state/$1"/.launch-*/forwarding.json)
    : > "$root/ports"
    if [[ -f ${records[0]} ]]; then jq -r '.ports[]' "${records[0]}" > "$root/ports"; fi
    timeout 180 "$cli" stop "$1" || die "VM stop failed or exceeded 180 seconds"
    wait_for 180 idle "$1" || die "VM lock, unit or console still active"
    if [[ -f $state/$1/test-pids ]]; then
        while read -r pid || [[ -n $pid ]]; do
            wait_for 10 test ! -e "/proc/$pid/cwd" || die "launch process survived"
        done < "$state/$1/test-pids"
        rm "$state/$1/test-pids"
    fi
    listing "$1" '' false || die "stale JSON listing"
    text_lanes "$1" '' || die "stale text listing"
    ! compgen -G "$state/$1/.launch-*" >/dev/null || die "launch data remains"
    ! compgen -G "$XDG_RUNTIME_DIR/nxaf-*" >/dev/null || die "handoff remains"
    python3 -I - "$root/ports" <<'PY'
import socket, sys
from contextlib import ExitStack
with ExitStack() as stack:
    for port in open(sys.argv[1]):
        s = stack.enter_context(socket.socket(socket.AF_VSOCK, socket.SOCK_STREAM))
        s.bind((socket.VMADDR_CID_ANY, int(port)))
        s.listen()
PY
}
signatures() {
    local lanes=$1
    install -m644 "$root/key.pub" "$root/public.gpg" "$share/"
    head -c32 /dev/urandom > "$share/challenge"
    chmod 644 "$share/challenge"
    rm -f "$share/ssh.sig" "$share/gpg.sig"
    guest "
        cd /mnt/host
        test \"\$(id -un)\" = dev
        gpg --batch --import public.gpg
        if [[ '$lanes' == *ssh* ]]; then
            test -S \"\$SSH_AUTH_SOCK\"
            test -O \"\$SSH_AUTH_SOCK\"
            if sudo -u nobody test -w \"\$SSH_AUTH_SOCK\"; then exit 1; fi
            ssh-keygen -Y sign -n nxaf -f key.pub < challenge | sudo tee ssh.sig >/dev/null
        else
            test -z \"\${SSH_AUTH_SOCK:-}\"
        fi
        if [[ '$lanes' == *gpg* ]]; then
            socket=\$(gpgconf --list-dirs agent-socket)
            test -S \"\$socket\"
            test -O \"\$socket\"
            if sudo -u nobody test -w \"\$socket\"; then exit 1; fi
            gpg --batch -u '$fingerprint' --detach-sign -o - challenge | sudo tee gpg.sig >/dev/null
        else
            if gpg --batch --yes -u '$fingerprint' --detach-sign -o /dev/null challenge; then exit 1; fi
        fi
        test -z \"\$(find ~/.gnupg/private-keys-v1.d -type f -name '*.key' 2>/dev/null)\"
        if [[ -d ~/.ssh ]] && grep -rqs -- 'BEGIN OPENSSH PRIVATE KEY' ~/.ssh; then exit 1; fi
    "
}
verify_signatures() {
    local lanes=$1
    if [[ $lanes == *ssh* ]]; then
        ssh-keygen -Y verify -f "$root/allowed" -I dev -n nxaf -s "$share/ssh.sig" < "$share/challenge"
    fi
    if [[ $lanes == *gpg* ]]; then
        gpg --batch --verify "$share/gpg.sig" "$share/challenge"
    fi
}
for mode in attached detached; do
    phase="$mode partial rollback"
    flags=()
    [[ $mode != detached ]] || flags+=(--detach)
    for missing in SSH_AUTH_SOCK GNUPGHOME; do
        rc=0
        env "$missing=$root/absent" timeout 30 "$cli" run "${flags[@]}" --ssh-agent --gpg-agent "$a" \
            > "$root/refusal" 2>&1 || rc=$?
        if [[ $rc != 1 ]] || ! grep -q 'FileNotFoundError' "$root/refusal"; then
            die "missing endpoint refusal"
        fi
        idle "$a" || die "partial launch held lock or unit"
        listing "$a" '' false || die "partial launch retained lanes"
        ! compgen -G "$state/$a/.launch-*" >/dev/null || die "partial launch retained private data"
    done
    for lanes in ssh gpg ssh,gpg ''; do
        phase="$mode ${lanes:-ordinary}"
        start "$a" "$mode" "$lanes"
        signatures "$lanes"
        stop "$a"
        verify_signatures "$lanes"
        if [[ $mode == attached && -n $lanes ]]; then
            rc=0
            grep -aFqf "$root/patterns" "$root/attached.log" || rc=$?
            [[ $rc == 1 ]] || die "attached log exposed private data or could not be read"
        fi
        echo "PASS $variant $phase" >&3
    done
done

# Two distinguishable Unix responders count accepts before reading any data.
# The guest client and host fixtures share only synthetic one-byte messages.
phase="concurrent guests"
py=$(realpath -e "$(command -v python3)")
[[ $py == /nix/store/* ]] || die "guest needs store-backed Python"
cat > "$root/responder.py" <<'PY'
import socket, sys, threading

path, counter, label = sys.argv[1:]
def answer(conn):
    with conn:
        while conn.recv(1):
            conn.sendall(label.encode())

with socket.socket(socket.AF_UNIX) as listener:
    listener.bind(path)
    listener.listen()
    while True:
        conn, _ = listener.accept()
        with open(counter, "ab") as counts:
            counts.write(b"1")
        threading.Thread(target=answer, args=(conn,), daemon=True).start()
PY
responder() {
    : > "$root/count-$2"
    python3 -I "$root/responder.py" "$1" "$root/count-$2" "$2" &
    responders+=("$!")
    wait_for 5 test -S "$1"
}
cat > "$root/client.py" <<'PY'
import json, socket, sys, time
from pathlib import Path

mode, endpoint, label = sys.argv[1:]
share = Path("/mnt/host")
private = Path("/run/nixarchy-private/launch")
if mode in ("echo", "hold", "closed"):
    with socket.socket(socket.AF_UNIX) as s:
        s.settimeout(10)
        s.connect(endpoint)
        try:
            s.sendall(b"?")
            reply = s.recv(1)
        except (ConnectionResetError, BrokenPipeError):
            reply = b""
        if mode == "closed":
            assert reply == b""
        else:
            assert reply == label.encode()
        if mode == "hold":
            (share / "held").touch()
            deadline = time.monotonic() + 90
            while not (share / "detached").exists():
                assert time.monotonic() < deadline
                time.sleep(.1)
            s.sendall(b"?")
            assert s.recv(1) == reply
            (share / "exchanged").touch()
            s.settimeout(90)
            assert not s.recv(1)
            (share / "eof").touch()
else:
    # The host supplies synthetic negative-control records through private 9p.
    record = json.loads((private / "control.json").read_bytes())
    port = record["ports"]["ssh"]
    suffix = " " + (private / "path").read_text() if label == "path" else label
    frame = f"NXAF1 {endpoint} {record['secret']}{suffix}\n".encode()
    with socket.socket(socket.AF_VSOCK, socket.SOCK_STREAM) as s:
        s.settimeout(8)
        s.connect((socket.VMADDR_CID_HOST, port))
        try:
            s.sendall(frame + b"?")
            assert s.recv(1) == b""
        except (ConnectionResetError, BrokenPipeError):
            pass
PY
for vm in "$a" "$b"; do install -m644 "$root/client.py" "$state/$vm/share/client.py"; done
responder "$root/one" A
responder "$root/two" B
export SSH_AUTH_SOCK="$root/one"
start "$a" detached ssh
record_a=("$dir"/.launch-*/forwarding.json)
cp "${record_a[0]}" "$root/old.json"
cid=$(cat "$dir/vsock-cid")
export SSH_AUTH_SOCK="$root/two"
start "$b" detached ssh
[[ $(cat "$dir/vsock-cid") != "$cid" ]]
record_b=("$dir"/.launch-*/forwarding.json)
echo_probe() { guest "sudo '$py' -I /mnt/host/client.py echo \"\$SSH_AUTH_SOCK\" '$1'"; }
echo_probe B
select_vm "$a" detached
echo_probe A
controls() {
    local before after
    before=$(wc -c < "$root/count-$4")
    cp "$1" "${record_a[0]%/*}/control.json"
    guest "sudo '$py' -I /mnt/host/client.py reject '$2' '$3'"
    after=$(wc -c < "$root/count-$4")
    [[ $before == "$after" ]] || die "rejected request reached responder"
}
controls "${record_b[0]}" ssh '' B
controls "${record_a[0]}" gpg '' A
printf %s "$root/two" > "${record_a[0]%/*}/path"
other_count=$(wc -c < "$root/count-B")
controls "${record_a[0]}" ssh path A
[[ $(wc -c < "$root/count-B") == "$other_count" ]] || die "guest selected another host endpoint"

phase="detach and revoke"
guest "sudo '$py' -I /mnt/host/client.py hold \"\$SSH_AUTH_SOCK\" A </dev/null >/dev/null 2>&1 &"
wait_for 15 test -f "$share/held"
# Attach through the real console command and wait for a guest-side witness
# before sending dtach's detach character.
{ printf 'sudo touch /mnt/host/attached\n'; wait_for 30 test -f "$share/attached" || exit 1
  printf '\035'; sleep 1; } | timeout 45 script -qec "$cli console $a" /dev/null
touch "$share/detached"
wait_for 15 test -f "$share/exchanged"
mv "$root/one" "$root/old-one"
responder "$root/one" C
guest "sudo '$py' -I /mnt/host/client.py echo \"\$SSH_AUTH_SOCK\" A"
[[ ! -s $root/count-C ]] || die "used replacement without fresh opt-in"

# Interpose only the shutdown command after startup to keep the guest alive
# while observing revocation. Release delegates to the real shutdown binary.
mkdir -p "$root/gated/bin"
ln -s "$runner/share" "$root/gated/share"
for binary in "$runner"/bin/*; do ln -s "$binary" "$root/gated/bin/"; done
rm "$root/gated/bin/microvm-shutdown"
cat > "$root/gated/bin/microvm-shutdown" <<EOF
#!/usr/bin/env bash
touch shutdown-called
for ((i=0; i<180; i++)); do [[ ! -f release ]] || exec '$runner/bin/microvm-shutdown'; sleep 1; done
exec '$runner/bin/microvm-shutdown'
EOF
chmod 700 "$root/gated/bin/microvm-shutdown"
ln -sfnT "$root/gated" "$dir/current"
stop "$a" &
stop_pid=$!
wait_for 30 test -f "$dir/shutdown-called"
listing "$a" '' true || die "stale authority in JSON during shutdown"
text_lanes "$a" '' || die "stale authority in text during shutdown"
wait_for 15 test -f "$share/eof"
guest "sudo '$py' -I /mnt/host/client.py closed \"\$SSH_AUTH_SOCK\" A"
select_vm "$b" detached
echo_probe B
touch "$state/$a/release"
wait "$stop_pid"
phase="same-name relaunch"
export SSH_AUTH_SOCK="$root/one"
start "$a" detached ssh
[[ $(cat "$dir/vsock-cid") == "$cid" ]]
record_a=("$dir"/.launch-*/forwarding.json)
jq -s '.[0].ports=.[1].ports | .[0]' "$root/old.json" "${record_a[0]}" > "$root/stale.json"
controls "$root/stale.json" ssh '' C
echo_probe C
stop "$a"
select_vm "$b" detached
echo_probe B
stop "$b"
echo "PASS $variant concurrent guests, revocation and same-name relaunch" >&3
