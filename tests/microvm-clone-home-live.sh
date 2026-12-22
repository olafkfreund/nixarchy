#!/usr/bin/env bash
# nixarchy-clone (#2377) end to end, with dummy logins and prebuilt runners. The CLI
# is the fixtureCli, whose copy program writes the dummies and reads no real login.
# Run on an idle host, by the owner or with the owner's OK at that time.
# See docs/internals/tests/boxes-and-plugins.md.
# shellcheck disable=SC2016,SC2174,SC2329 # Guest probes expand in the guest; umask 077 covers the parents; traps and check call these.
set -euo pipefail
umask 077
if [[ ${1:-} != --isolated ]]; then
    exec env -i PATH="$PATH" TERM=xterm LC_ALL=C \
        DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$(id -u)/bus}" \
        bash "$0" --isolated "$@"
fi
shift
[[ $# == 4 && $1 == kvm ]] || {
    echo "usage: $0 kvm FIXTURE-CLI LIVE-RUNNER DESKTOP-RUNNER" >&2; exit 2
}
variant=$1
cli=$(realpath -e "$2/bin/nixarchy-vm")
live_runner=$(realpath -e "$3")
desktop_runner=$(realpath -e "$4")
[[ -x $cli && -x $live_runner/bin/microvm-run && -x $desktop_runner/bin/microvm-run ]]
[[ -w /dev/kvm ]] || { echo "OUTSTANDING kvm: /dev/kvm unavailable"; exit 77; }
for tool in dtach python3 jq flock gpg gpgconf ssh-agent ssh-add ssh-keygen systemctl sha256sum script pgrep strace; do
    command -v "$tool" >/dev/null || { echo "missing $tool"; exit 2; }
done
if ! python3 -I - <<'PY'
import os, socket
os.close(os.open("/dev/vhost-vsock", os.O_RDWR))
with socket.socket(socket.AF_VSOCK, socket.SOCK_STREAM) as s:
    s.bind((socket.VMADDR_CID_ANY, socket.VMADDR_PORT_ANY))
PY
then
    echo "OUTSTANDING $variant: host vsock unavailable"; exit 77
fi

manager_socket=/run/user/$(id -u)/systemd/private
[[ -S $manager_socket ]] || { echo "missing user systemd manager socket" >&2; exit 2; }
root=$(mktemp -d /mnt/data/vmtest/clone.XXXXXX)
unset SSH_AGENT_PID SSH_AUTH_SOCK GPG_AGENT_INFO
export HOME="$root/h" XDG_RUNTIME_DIR="$root/r" XDG_CONFIG_HOME="$root/h/.config"
export XDG_STATE_HOME="$root/h/.local/state" XDG_DATA_HOME="$root/h/.local/share" XDG_CACHE_HOME="$root/k"
export GNUPGHOME="$root/g" TMPDIR="$root/t" NIXARCHY_VM_DETACH_TIMEOUT=600
export NIXARCHY_VM_CLONE_OWNER_HOME=/home/fixture CLONE_FIXTURE=logins
mkdir -p -m700 "$HOME" "$XDG_RUNTIME_DIR/systemd" "$XDG_STATE_HOME" "$XDG_CACHE_HOME" "$GNUPGHOME" "$TMPDIR" "$root/proj" "$root/shared"
ln -s "$manager_socket" "$XDG_RUNTIME_DIR/systemd/private"
state=$XDG_STATE_HOME/nixarchy/microvm
tag=${root##*.}
c=cl${tag}c   # the clone
e=cl${tag}e   # the clone booted on an empty copy
d=cl${tag}d   # a desktop VM
failed=0
phase=setup
exec 3>&1
exec >"$root/log" 2>&1
pass() { echo "PASS $1" >&3; }
fail() { echo "FAIL $1: $2" >&3; failed=1; }
die() { echo "FAIL $phase: $1" >&3; exit 1; }
# check NAME CMD...: PASS when CMD succeeds; the reason is whatever CMD left in $reason.
reason=
check() { local name=$1; shift; reason=; if "$@"; then pass "$name"; else fail "$name" "${reason:-assertion failed}"; fi; }
wait_for() {
    local deadline=$((SECONDS + $1)); shift
    until "$@"; do (( SECONDS < deadline )) || return 1; sleep 1; done
}
idle() {
    flock -n "$state/$1/.lock" true && ! systemctl --user is-active --quiet "nixarchy-vm-$1" &&
        [[ ! -S $root/$1.dtach ]]
}
cleanup() {
    local rc=$? name retain=0
    trap - EXIT INT TERM HUP
    set +e
    for name in "$c" "$e" "$d"; do
        [[ -d $state/$name ]] || continue
        if ! idle "$name"; then
            timeout 30 "$cli" stop "$name"
            wait_for 180 idle "$name" || retain=1
        fi
        (( retain )) || "$cli" rm "$name"
    done
    [[ -z ${SSH_AGENT_PID:-} ]] || kill "$SSH_AGENT_PID"
    gpgconf --kill gpg-agent
    if (( retain )); then echo "FAIL $variant: shutdown unconfirmed, private state retained at $root" >&3; exit 1; fi
    rm -rf -- "$root"
    (( rc == 0 )) || echo "exit $rc during $phase" >&3
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

# ---- the fixture home ----------------------------------------------------
phase=fixture
mark() { printf 'clonemark-%s-%s\n' "$tag" "$1"; }
mkdir -p "$HOME/.config/ai-mirror" "$HOME/.config/hypr" "$HOME/Documents" "$HOME/.ssh" "$state"
# Text that must not reach the guest: only the copy program's files may.
markers=(docs hypr ssh-private)
mark docs > "$HOME/Documents/x"
mark hypr > "$HOME/.config/hypr/bindings.lua"
mark ssh-private > "$HOME/.ssh/github_work"
mark project > "$root/proj/visible"
mark shared > "$root/shared/visible"
# The home's checksum, with only the CLI's state directory pruned.
home_sum() {
    (cd "$HOME" && find . -path ./.local/state/nixarchy/microvm -prune -o -print0 | LC_ALL=C sort -z |
        xargs -0 -r sh -c 'for f; do if [ -L "$f" ]; then printf "L %s %s\n" "$f" "$(readlink "$f")";
            elif [ -f "$f" ]; then printf "F %s %s\n" "$f" "$(sha256sum < "$f")"; else printf "D %s\n" "$f"; fi; done' sh) |
        sha256sum
}
copy=$state/.snapshots/$c/clone
copy_sum() { (cd "$copy" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum | sha256sum); }

# ---- launching and probing -----------------------------------------------
# An attached `run --prebuilt`, kept on a dtach console whose output is logged.
# --foreground: a background process group is stopped at its first tty access.
pre=()
launch() {
    local name=$1 cmd; shift
    printf -v cmd '%q ' "${pre[@]}" timeout --foreground -k 10 900 "$cli" run --prebuilt "$@" "$name"
    rm -f "$root/$name.log"
    dtach -n "$root/$name.dtach" env SHELL="$BASH" script --quiet --flush --return --command "$cmd" "$root/$name.log"
}
link_runner() { ln -sfnT "$2" "$state/$1/current"; }
# The serial console's dev shell, as tests/microvm-agent-forwarding-live.sh drives it.
console_input() { printf '%s\n' "$2" | dtach -p "$root/$1.dtach"; }
ready() {
    [[ -f $state/$1/share/ready ]] && return 0
    if (( SECONDS >= next_probe )); then
        next_probe=$((SECONDS + 15))
        console_input "$1" 'bash /mnt/host/ready-check' || true
    fi
    return 1
}
wait_ready() {
    local share=$state/$1/share
    next_probe=0
    mkdir -p "$share" && chmod 755 "$share" && rm -f "$share/ready"
    printf '%s\n' 'set -eu' 'test "$(id -un)" = dev' 'mountpoint -q /mnt/host' 'sudo touch /mnt/host/ready' > "$share/ready-check"
    chmod 644 "$share/ready-check"
    wait_for 900 ready "$1"
}
started() {
    [[ -e $state/$1/share/started ]] && return 0
    if (( SECONDS >= next_probe )); then
        next_probe=$((SECONDS + 5))
        console_input "$1" 'bash /mnt/host/run-probe' || true
    fi
    return 1
}
# A probe on the guest console. Every assertion fails closed: need and refuse
# exit with a message; -e and pipefail catch the rest.
guest() {
    local share=$state/$1/share
    rm -f "$share/result" "$share/out" "$share/started"
    {
        printf '%s\n' 'set -euo pipefail'
        printf '%s\n' 'need() { "$@" || { echo "failed: $*"; exit 1; }; }'
        printf '%s\n' 'refuse() { if "$@"; then echo "unexpectedly true: $*"; exit 1; fi; }'
        # Only grep's 1 (no match) clears a search; 2 is an error, not a clean result.
        printf '%s\n' 'absent_in() { local rc=0; sudo grep -qF "$@" || rc=$?; [ "$rc" = 1 ] || { echo "found or unreadable ($rc): $*"; exit 1; }; }'
        printf '%s\n' "$2"
    } > "$share/probe"
    # A sudo still finishing can flush typed input, so the line is typed again
    # until the guest marks its start; result is written last, by rename.
    printf '%s\n' '[ ! -e /mnt/host/started ] || exit 0' 'sudo touch /mnt/host/started' \
        'bash /mnt/host/probe > /tmp/probe.out 2>&1; echo $? > /tmp/probe.rc' 'sudo cp /tmp/probe.out /mnt/host/out' \
        'sudo cp /tmp/probe.rc /mnt/host/result.new' 'sudo mv /mnt/host/result.new /mnt/host/result' > "$share/run-probe"
    chmod 644 "$share/probe" "$share/run-probe"
    next_probe=0
    wait_for 60 started "$1" || { reason="probe never started"; return 1; }
    wait_for 420 test -s "$share/result" || { reason="probe timed out"; return 1; }
    reason=$(tail -3 "$share/out" 2>/dev/null | tr '\n' ' ')
    [[ $(cat "$share/result") == 0 ]]
}
lanes_are() {
    "$cli" list --json | jq -e --arg n "$1" --argjson l "$2" '[.[] | select(.name==$n)] | length==1 and ((.[0].forwarding // []) == $l)' >/dev/null ||
        { reason="lanes: $("$cli" list --json | jq -c --arg n "$1" '.[] | select(.name==$n) | .forwarding')"; return 1; }
}
gone() {
    local p
    [[ ! -e $copy ]] || { reason="the copied logins still exist"; return 1; }
    for p; do [[ ! -e $state/$c/$p ]] || { reason="$p still exists"; return 1; }; done
}
stop_vm() { "$cli" stop "$1"; wait_for 240 idle "$1" || die "$1 did not stop"; }
supervisor_of() {
    local p
    for p in $(pgrep -f microvm-agent-forwarding); do
        if [[ $(readlink "/proc/$p/cwd" 2>/dev/null) == "$state/$1" ]] && grep -qz '^attached$' "/proc/$p/cmdline"; then
            echo "$p"; return 0
        fi
    done
    return 1
}
# One AF_VSOCK connection that sends its first line and an MCP initialize in
# one write; prints answered, silent or unexpected.
vsock_try() {
    python3 -I - "$(cat "$state/$1/vsock-cid")" "$state/$1/mcp-token" "$2" <<'PY'
import json, socket, sys
cid, token_file, mode = int(sys.argv[1]), sys.argv[2], sys.argv[3]
init = json.dumps({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
    "protocolVersion": "2025-11-25", "capabilities": {}, "clientInfo": {"name": "clone-live", "version": "0"}}}).encode() + b"\n"
token = open(token_file, "rb").read().strip()
first = {"right": token + b"\n" + init, "wrong": b"0" * 64 + b"\n" + init, "none": b""}[mode]
with socket.socket(socket.AF_VSOCK, socket.SOCK_STREAM) as s:
    s.settimeout(15)
    try:
        s.connect((cid, 7000))
        s.sendall(first)
        data = b""
        while b"\n" not in data and len(data) < 65536:
            chunk = s.recv(65536)
            if not chunk:
                break
            data += chunk
    except (socket.timeout, ConnectionError):
        data = b""
if not data:
    print("silent")
else:
    try:
        msg = json.loads(data.split(b"\n", 1)[0].decode())
    except (UnicodeDecodeError, json.JSONDecodeError):
        msg = None
    print("answered" if isinstance(msg, dict) and "result" in msg and "error" not in msg else "unexpected")
PY
}
# mcp-connect, under strace: initialize, then a second request 7 s later, past
# the gate's 5 s alarm, on the same connection.
mcp_session() {
    python3 -I - "$(command -v strace)" "$root/strace-mcp.log" "$cli" "$1" <<'PY'
import json, select, subprocess, sys, time
strace, log, cli, name = sys.argv[1:]
p = subprocess.Popen([strace, "-f", "-o", log, "-e", "trace=execve", "-s", "4096", cli, "mcp-connect", name],
                     stdin=subprocess.PIPE, stdout=subprocess.PIPE)
def ask(i, method, params):
    p.stdin.write((json.dumps({"jsonrpc": "2.0", "id": i, "method": method, "params": params}) + "\n").encode())
    p.stdin.flush()
    if not select.select([p.stdout], [], [], 30)[0]:
        sys.exit(f"no answer to {method}")
    answer = json.loads(p.stdout.readline())
    if not isinstance(answer, dict) or answer.get("id") != i or "error" in answer or not isinstance(answer.get("result"), dict):
        sys.exit(f"wrong answer to {method}: {answer}")
    return answer["result"]
try:
    init = ask(1, "initialize", {"protocolVersion": "2025-11-25", "capabilities": {}, "clientInfo": {"name": "clone-live", "version": "0"}})
    if not init.get("serverInfo"):
        sys.exit(f"missing serverInfo in initialize: {init}")
    p.stdin.write(b'{"jsonrpc":"2.0","method":"notifications/initialized"}\n')
    p.stdin.flush()
    time.sleep(7)
    tools = ask(2, "tools/list", {})
    if not isinstance(tools.get("tools"), list):
        sys.exit(f"missing tools list in tools/list: {tools}")
finally:
    p.kill()
    p.wait()
PY
}
# Absent from host files, the needle read from a file and never from argv.
not_in_files() { local rc=0 needle=$1; shift; grep -qFf "$needle" "$@" || rc=$?; [[ $rc == 1 ]] || { reason="found in $* (grep $rc)"; return 1; }; }
fresh_token() {
    local a=$1 b=$2 tok rc=0
    [[ -f $b ]] || { reason="missing $b"; return 1; }
    tok=$(cat "$b" && printf x) || { reason="unreadable $b"; return 1; }
    tok=${tok%x}
    tok=${tok%$'\n'}
    [[ $tok =~ ^[0-9a-fA-F]{64}$ ]] || { reason="bad token in $b"; return 1; }
    cmp -s "$a" "$b" || rc=$?
    [[ $rc == 1 ]] || { reason="cmp exited $rc"; return 1; }
}

phase=agents
eval "$(ssh-agent -s -a "$root/ssh")"
ssh-keygen -q -t ed25519 -N '' -f "$root/key"
ssh-add "$root/key"
gpgconf --launch gpg-agent

# ---- creation --------------------------------------------------------------
phase=create
refused() { ! "$cli" create "x$tag" --template nixarchy-clone > "$root/off.out" 2>&1 && grep -q testDesktop.enable "$root/off.out"; }
check "O12: refused while the setting is off" refused
unlisted() { "$cli" templates > "$root/templates" && ! grep -q nixarchy-clone "$root/templates"; }
check "O12: not listed while the setting is off" unlisted
echo '{"chromeProfile":"Default","extraLogins":[]}' > "$HOME/.config/ai-mirror/test-desktop.json"
before=$(home_sum)
"$cli" create "$c" --template nixarchy-clone \
    --share "$root/proj:/home/dev/project:ro" --share "$root/shared:/home/shared/project:ro" > "$root/create.out"
for target in /home /home/fixture/x; do
    check "a share at $target is refused" sh -c "! '$cli' create x$tag --template nixarchy-clone --share '$root/proj:$target:ro' >/dev/null 2>&1"
done
link_runner "$c" "$live_runner"

# ---- boot A: default lanes, the launch under strace ------------------------
phase="boot A"
# --seccomp-bpf: plain -f stops QEMU on every system call, too slow for the session to start in 30 s.
pre=(strace --seccomp-bpf -f -o "$root/strace-run.log" -e trace=execve -s 4096)
launch "$c"
pre=()
wait_ready "$c" || die "clone A never reached a dev console"
copy_a=$(copy_sum)
cp "$state/$c/mcp-token" "$root/token-a"
"$cli" list --json > "$root/list.json"
check "O7: both lanes forward by default" lanes_are "$c" '["ssh","gpg"]'
check "the token is 0600 on the host" test "$(stat -c %a "$state/$c/mcp-token")" = 600
check "the token is absent from vm list --json" not_in_files "$root/token-a" "$root/list.json"
check "every clone unit and dev entry point started" guest "$c" '
    for _ in $(seq 60); do
        sudo journalctl -b -o cat -u nixarchy-clone-report > /tmp/report
        grep -q "CLONE-REPORT done" /tmp/report && break
        sleep 2
    done
    need grep -q "CLONE-REPORT done" /tmp/report
    refuse grep -Eq "CLONE-REPORT state .* (failed|inactive)$" /tmp/report
    need test "$(grep -c "CLONE-REPORT start .* rc=0 state=\(active\|reloading\)" /tmp/report)" = 6'
check "the home is the overlay and the owner alias resolves" guest "$c" '
    need test "$(findmnt -no FSTYPE /home/dev)" = overlay
    need touch /home/dev/t
    need test "$(readlink -f /home/fixture)" = /home/dev'
check "the ro shares are visible below /home/dev and at /home/shared" guest "$c" "
    need grep -q $(mark project) /home/dev/project/visible
    need grep -q $(mark shared) /home/shared/project/visible"

session_env='export XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus'
first_lookup() {
    [[ $("$cli" exec "$c" -- env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus \
        secret-tool lookup service gh:example username dummy </dev/null) == dummy-value ]]
}
check "O7: a first host command finds the dummy keyring entry" first_lookup
no_value() {
    "$cli" exec "$c" -- "$@" </dev/null > "$root/env.out" && grep -q '^PATH=' "$root/env.out" && ! grep -q dummy-value "$root/env.out"
}
check "the keyring entry is not in a host command's environment" no_value env
check "the keyring entry is not in a login shell's environment" no_value bash -lc env
check "O1: the dummy logins are there, private to dev" guest "$c" '
    for f in .config/gh/hosts.yml .claude/.credentials.json .codex/auth.json; do
        need grep -q "clone-[f]ixture-login" "/home/dev/$f"  # the audit log keeps argv
        need test "$(stat -c %a:%U "/home/dev/$f")" = 600:dev
    done'
# 240 s: the first-login hook turns the plugins on one by one.
check "O4: every shipped plugin is installed and on" guest "$c" "$session_env"'
    for _ in $(seq 80); do
        for d in "$XDG_RUNTIME_DIR"/hypr/*; do export HYPRLAND_INSTANCE_SIGNATURE=${d##*/}; done
        for w in "$XDG_RUNTIME_DIR"/wayland-?; do export WAYLAND_DISPLAY=${w##*/}; done
        off=$(comm -23 <({ cat /etc/clone-plugin-ids; ls /home/dev/.config/omarchy/plugins; } | sort -u) \
            <(omarchy-plugin-list --json 2>/dev/null | jq -r ".[] | select(.enabled) | .id" | sort))
        [ -n "$off" ] || break
        sleep 3
    done
    need test "$(wc -l < /etc/clone-plugin-ids)" -gt 10
    need test -z "$(comm -23 <(sort /etc/clone-plugin-ids) <(ls /home/dev/.config/omarchy/plugins | sort))"
    need test -z "$off"
    need test "$(omarchy-default-browser)" = chrome'

phase="token A"
check "mcp-connect answers, and again after the gate's alarm" mcp_session "$c"
# One run saw no answer for 30 s with a live session: say what the listener was doing.
if (( failed )); then
    "$cli" exec "$c" -- sh -c 'cat /proc/uptime /proc/loadavg; ls -l /run/user/1000/hypr
        ps -eo pid,ppid,etimes,stat,wchan:24,args | grep -E "[s]ocat|[t]oken-gate|[a]i-mirror|[h]yprctl|[H]yprland"
        journalctl --user -b --no-pager -u ai-mirror-vsock -u ai-mirror-autoconfirm | tail -30' </dev/null >&2 || true
fi
check "the right token and an initialize in one write are answered" test "$(vsock_try "$c" right)" = answered
check "a wrong token gets no answer" test "$(vsock_try "$c" wrong)" = silent
check "no token gets no answer" test "$(vsock_try "$c" none)" = silent
guest "$c" 'sudo mv /run/nixarchy-clone/mcp-token /run/nixarchy-clone/mcp-token.aside' || die "could not move the guest token"
check "a deleted guest token file gets no answer" test "$(vsock_try "$c" right)" = silent
guest "$c" 'sudo mv /run/nixarchy-clone/mcp-token.aside /run/nixarchy-clone/mcp-token' || die "could not restore the guest token"
check "the token is in no guest argv or journal, the logins in no journal" guest "$c" '
    sudo journalctl -b -o cat > /tmp/journal
    sudo ausearch -m EXECVE -i > /tmp/audit
    need test -s /tmp/audit
    sudo cat /run/nixarchy-clone/mcp-token > /tmp/needle-token
    # Split, so that this probe is not its own hit.
    printf "%s%s\n" clone-fixture- login > /tmp/needle-login
    need test -s /tmp/needle-token
    absent_in -f /tmp/needle-token /tmp/journal /tmp/audit
    absent_in -f /tmp/needle-login /tmp/journal
    rm -f /tmp/needle-token /tmp/needle-login'

phase=copy
check "O9: a root write to the lower fails with EROFS" guest "$c" '
    refuse sudo sh -c "echo x >> /mnt/.clone-lower/manifest" 2>/tmp/erofs
    need grep -qi "read-only" /tmp/erofs'
probe=''
for m in "${markers[@]}"; do probe+="absent_in -r $(mark "$m") /mnt/.clone-lower /home/dev"$'\n'; done
check "O8: nothing else of the home is in the lower or the guest home" guest "$c" "$probe"'
    need test -f /home/dev/.config/gh/hosts.yml'

phase="stop A"
check "O9: the copy is unchanged by the guest" test "$(copy_sum)" = "$copy_a"
stop_vm "$c"
check "O7: no lanes after stop" lanes_are "$c" '[]'
check "O7: token and copied logins gone after stop" gone mcp-token
check "the token is in no host execve (launch and mcp-connect)" not_in_files "$root/token-a" "$root/strace-run.log" "$root/strace-mcp.log"
printf dummy-value > "$root/keyring-secret"
check "the keyring entry is in no host execve" not_in_files "$root/keyring-secret" "$root/strace-run.log"
check "mcp-connect on a stopped clone refuses" sh -c "! '$cli' mcp-connect '$c' </dev/null >/dev/null 2>&1"

# ---- boot B: one lane, a new token, then SIGTERM to the supervisor ---------
phase="boot B"
launch "$c" --no-ssh-agent
wait_ready "$c" || die "clone B never reached a dev console"
check "O7: --no-ssh-agent forwards only gpg" lanes_are "$c" '["gpg"]'
check "each launch has its own token" fresh_token "$root/token-a" "$state/$c/mcp-token"
sup=$(supervisor_of "$c") || die "no supervisor for $c"
kill -TERM "$sup"
wait_for 240 idle "$c" || die "$c did not stop after SIGTERM"
check "token and copied logins gone after SIGTERM to the supervisor" gone mcp-token

# ---- a runner that starts and fails ----------------------------------------
phase="failing runner"
mkdir -p "$root/fail-runner"
cp -as "$live_runner/." "$root/fail-runner/"
find "$root/fail-runner" -type d -exec chmod u+w {} +
rm "$root/fail-runner/bin/microvm-run"
awk -v marker="$root/fail-marker" '{ line[NR] = $0 } /^exec / { last = NR }
    END { for (i = 1; i < last; i++) print line[i]; print "touch " marker; print "exit 1" }' \
    "$live_runner/bin/microvm-run" > "$root/fail-runner/bin/microvm-run"
chmod 755 "$root/fail-runner/bin/microvm-run"
link_runner "$c" "$root/fail-runner"
if timeout -k 10 300 "$cli" run --prebuilt "$c" < /dev/null > "$root/fail.log" 2>&1; then die "the failing runner launch succeeded"; fi
check "the failing runner really ran" test -e "$root/fail-marker"
check "token and copied logins gone after a failed start" gone mcp-token
link_runner "$c" "$live_runner"

phase="no ssh agent"
if SSH_AUTH_SOCK='' timeout -k 10 300 "$cli" run --prebuilt "$c" < /dev/null > "$root/noagent.log" 2>&1; then die "launched without an ssh agent"; fi
check "a missing agent names --no-ssh-agent" grep -q -- '--no-ssh-agent' "$root/noagent.log"
check "token and copied logins gone after a pinning failure" gone mcp-token

# ---- an empty copy: every dev entry point fails on its dependency --------
phase="empty copy"
"$cli" create "$e" --template nixarchy-clone > /dev/null
link_runner "$e" "$live_runner"
export CLONE_FIXTURE=empty NIXARCHY_VM_DETACH_TIMEOUT=300
launch "$e" --ssh-agent --gpg-agent
reported() { grep -q 'CLONE-REPORT done' "$root/$e.log"; }
wait_for 900 reported || die "no report from the empty-copy boot"
export CLONE_FIXTURE=logins
port_refused() {
    python3 -I - "$(cat "$state/$e/vsock-cid")" <<'PY'
import socket, sys
with socket.socket(socket.AF_VSOCK, socket.SOCK_STREAM) as s:
    s.settimeout(10)
    try:
        s.connect((int(sys.argv[1]), 7000))
    except (ConnectionRefusedError, ConnectionResetError):
        sys.exit(0)
    except OSError:
        sys.exit(1)
sys.exit(1)
PY
}
check "port 7000 refuses on an empty copy" port_refused
tr -d '\r' < "$root/$e.log" > "$root/$e.report"
check "nixarchy-clone-home failed" grep -q 'CLONE-REPORT state nixarchy-clone-home failed' "$root/$e.report"
for unit in user@1000 display-manager serial-getty@ttyS0 getty@tty1 getty@tty2 nixarchy-commands; do
    check "$unit failed on its dependency" grep -Eq "CLONE-REPORT start $unit rc=[1-9][0-9]* state=(inactive|failed) job=dependency" "$root/$e.report"
done
check "agent forwarding is inactive though its record exists" grep -q 'CLONE-REPORT forwarding inactive record=present' "$root/$e.report"
wait_for 960 idle "$e" || die "the empty-copy launch did not end"
check "the empty-copy launch ends with the readiness timeout" grep -q 'guest agent readiness timed out' "$root/$e.log"

# ---- a desktop VM ------------------------------------------------------------
phase=desktop
export NIXARCHY_VM_DETACH_TIMEOUT=600
"$cli" create "$d" --template nixarchy-desktop > /dev/null
link_runner "$d" "$desktop_runner"
launch "$d"
wait_ready "$d" || die "desktop never reached a dev console"
check "O1: a desktop run forwards no lanes" lanes_are "$d" '[]'
check "O1: a desktop run has no clone-home socket or copy" test ! -e "$state/$d/clone-home.sock" -a ! -e "$state/.snapshots/$d/clone"
stop_vm "$d"
"$cli" set-template "$d" nixarchy-clone > /dev/null
check "a desktop runner under the clone template refuses --prebuilt" sh -c "
    ! '$cli' run --prebuilt '$d' </dev/null >'$root/settemplate.log' 2>&1 && grep -q 'runner built for another template' '$root/settemplate.log'"

phase=home
check "O9: the owner's home is unchanged" test "$(home_sum)" = "$before"

exit "$failed"
