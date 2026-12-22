#!/usr/bin/env bash
# nixarchy-clone (#2369) end to end, on a fixture home, with prebuilt runners.
# Run on an idle host, by the owner or with the owner's OK at that time.
# See docs/internals/tests/boxes-and-plugins.md and plan steps 3-6.
# shellcheck disable=SC2016,SC2174,SC2329 # Guest probes expand in the guest; umask 077 covers the parents; traps and check call these.
set -euo pipefail
umask 077
if [[ ${1:-} != --isolated ]]; then
    exec env -i PATH="$PATH" TERM=xterm LC_ALL=C \
        DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$(id -u)/bus}" \
        bash "$0" --isolated "$@"
fi
shift
[[ $# == 5 && $1 == kvm ]] || {
    echo "usage: $0 kvm CLI-OUTPUT LIVE-RUNNER DESKTOP-RUNNER FIXTURE-PROFILE" >&2; exit 2
}
variant=$1
cli=$(realpath -e "$2/bin/nixarchy-vm")
live_runner=$(realpath -e "$3")
desktop_runner=$(realpath -e "$4")
fixture_profile=$(realpath -e "$5")
[[ -x $cli && -x $live_runner/bin/microvm-run && -x $desktop_runner/bin/microvm-run ]]
[[ -x $fixture_profile/bin/clone-fixture-program && -x $fixture_profile/bin/strace ]]
[[ -w /dev/kvm ]] || { echo "OUTSTANDING kvm: /dev/kvm unavailable"; exit 77; }
for tool in dtach python3 jq flock gpg gpgconf ssh-agent ssh-add ssh-keygen systemctl sha256sum script pgrep; do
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
# The host's /etc/profiles/per-user/$USER would win over the fixture profile.
export USER=clonefixture
[[ ! -e /etc/profiles/per-user/$USER ]] || { echo "/etc/profiles/per-user/$USER exists" >&2; exit 2; }
export HOME="$root/h" XDG_RUNTIME_DIR="$root/r" XDG_CONFIG_HOME="$root/h/.config"
# Inside the home, so the state directory is a copy candidate the CLI must leave out.
export XDG_STATE_HOME="$root/h/.local/state" XDG_DATA_HOME="$root/h/.local/share" XDG_CACHE_HOME="$root/k"
export GNUPGHOME="$root/g" TMPDIR="$root/t" NIXARCHY_VM_DETACH_TIMEOUT=600
export NIXARCHY_VM_CLONE_OWNER_HOME=/home/fixture NIXARCHY_VM_CLONE_USER_PROFILE=$fixture_profile
mkdir -p -m700 "$HOME" "$XDG_RUNTIME_DIR/systemd" "$XDG_STATE_HOME" "$XDG_CACHE_HOME" "$GNUPGHOME" "$TMPDIR" "$root/proj" "$root/shared"
ln -s "$manager_socket" "$XDG_RUNTIME_DIR/systemd/private"
fx=$fixture_profile/bin
state=$XDG_STATE_HOME/nixarchy/microvm
tag=${root##*.}
c=cl${tag}c   # the clone
e=cl${tag}e   # the clone booted on an empty mirror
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
mkdir -p "$HOME/.config/hypr" "$HOME/.local/state/omarchy/done" "$HOME/Documents" \
    "$HOME/.local/state/llm-index" "$HOME/.ssh" "$HOME/.config/gh" "$HOME/.config/nixarchy" "$state"
cat > "$HOME/.config/hypr/bindings.lua" <<'EOF'
o.bind("SUPER + ALT + F12", "Clone fixture bind", "true")
EOF
cat > "$HOME/.config/hypr/monitors.lua" <<'EOF'
hl.monitor({ output = "DP-1", mode = "preferred", position = "auto", scale = 1 })
EOF
cat > "$HOME/.config/hypr/looknfeel.lua" <<'EOF'
hl.config({ general = { border_size = 7 } })
EOF
: > "$HOME/.config/hypr/input.lua"
: > "$HOME/.config/hypr/autostart.lua"
: > "$HOME/.local/state/omarchy/done/first-run-user"
mark docs > "$HOME/Documents/x"
mark llm-index > "$HOME/.local/state/llm-index/private.db"
mark state > "$state/fixture-entry"
mark ssh-private > "$HOME/.ssh/github_work"
mark public > "$HOME/.ssh/github_work.pub"
owner_exclude='/.ssh/github_work'
printf '%s\n' "$owner_exclude" > "$HOME/.config/nixarchy/clone-exclude"
ln -s Documents "$HOME/notes"
mark gh-token > "$HOME/.config/gh/hosts.yml"
mark keep > "$HOME/keep.txt"
# A store link in the home, so the clone has a GC root to hold and drop.
ln -s "$fixture_profile" "$HOME/.fixture-profile"
markers=(docs llm-index state ssh-private)
mark project > "$root/proj/visible"
mark shared > "$root/shared/visible"

# A login keyring locked with a fixture password, holding one fixture secret.
keyring_password=clone-fixture-keyring-$tag
keyring_secret=clone-fixture-secret-$tag
printf '%s' "$keyring_password" > "$root/keyring-password"
printf '%s' "$keyring_secret" > "$root/keyring-secret"
"$fx/dbus-run-session" -- sh -c '
    "$1/gnome-keyring-daemon" --replace --daemonize --unlock --components=secrets < "$2" > /dev/null
    "$1/secret-tool" store --label="clone fixture" clonefixture key < "$3"
' sh "$fx" "$root/keyring-password" "$root/keyring-secret" || die "could not make the fixture keyring"
[[ -s $HOME/.local/share/keyrings/login.keyring ]] || die "no fixture login keyring"

# The home's checksum, with only the CLI's state directory pruned.
home_sum() {
    (cd "$HOME" && find . -path ./.local/state/nixarchy/microvm -prune -o -print0 | LC_ALL=C sort -z |
        xargs -0 -r sh -c 'for f; do if [ -L "$f" ]; then printf "L %s %s\n" "$f" "$(readlink "$f")";
            elif [ -f "$f" ]; then printf "F %s %s\n" "$f" "$(sha256sum < "$f")"; else printf "D %s\n" "$f"; fi; done' sh) |
        sha256sum
}
mirror_sum() { (cd "$state/$1/home" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum | sha256sum); }
before=$(home_sum)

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
gone() { local p; for p; do [[ ! -e $state/$c/$p ]] || { reason="$p still exists"; return 1; }; done; }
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
    python3 -I - "$fx/strace" "$root/strace-mcp.log" "$cli" "$1" <<'PY'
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
"$cli" create "$c" --template nixarchy-clone \
    --share "$root/proj:/home/dev/project:ro" --share "$root/shared:/home/shared/project:ro" > "$root/create.out"
check "O1: create prints the clone notice" grep -q 'clone-exclude' "$root/create.out"
for target in /home /home/fixture/x; do
    check "a share at $target is refused" sh -c "! '$cli' create x$tag --template nixarchy-clone --share '$root/proj:$target:ro' >/dev/null 2>&1"
done
link_runner "$c" "$live_runner"
"$cli" secret import "$c" KEYRING_PASSWORD --stdin < "$root/keyring-password"

# ---- boot A: default lanes, the launch under strace ------------------------
phase="boot A"
# --seccomp-bpf: plain -f stops QEMU on every system call, too slow for the session to start in 30 s.
pre=("$fx/strace" --seccomp-bpf -f -o "$root/strace-run.log" -e trace=execve -s 4096)
launch "$c"
pre=()
wait_ready "$c" || die "clone A never reached a dev console"
mirror_a=$(mirror_sum "$c")
cp "$state/$c/mcp-token" "$root/token-a"
"$cli" list --json > "$root/list.json"
check "O7: both lanes forward by default" lanes_are "$c" '["ssh","gpg"]'
check "the token is 0600 on the host" test "$(stat -c %a "$state/$c/mcp-token")" = 600
check "the token is absent from vm list --json" not_in_files "$root/token-a" "$root/list.json"
check "clone-gcroots holds a root while running" test -n "$(ls -A "$state/$c/clone-gcroots")"

check "every clone unit and dev entry point started" guest "$c" '
    for _ in $(seq 60); do
        sudo journalctl -b -o cat -u nixarchy-clone-report > /tmp/report
        grep -q "CLONE-REPORT done" /tmp/report && break
        sleep 2
    done
    need grep -q "CLONE-REPORT done" /tmp/report
    refuse grep -Eq "CLONE-REPORT state .* (failed|inactive)$" /tmp/report
    need test "$(grep -c "CLONE-REPORT start .* rc=0 state=active" /tmp/report)" = 6'
check "the home is the overlay; owner alias and profile resolve" guest "$c" '
    need test "$(findmnt -no FSTYPE /home/dev)" = overlay
    need touch /home/dev/t
    need test "$(readlink -f /home/fixture)" = /home/dev
    need test "$(command -v clone-fixture-program)" = /run/nixarchy-clone/profile/bin/clone-fixture-program
    need grep -q clone-fixture-profile <<<"$(readlink -f /run/nixarchy-clone/profile)"'
check "the ro shares are visible below /home/dev and at /home/shared" guest "$c" "
    need grep -q $(mark project) /home/dev/project/visible
    need grep -q $(mark shared) /home/shared/project/visible"

session_env='export XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus
    # The report restarts the display manager, so only an instance with the fixture bind loaded counts.
    sig=""
    for _ in $(seq 150); do
        for s in $(ls "$XDG_RUNTIME_DIR/hypr" 2>/dev/null || true); do
            export HYPRLAND_INSTANCE_SIGNATURE=$s
            if grep -q "Clone fixture bind" <<<"$(hyprctl binds -j 2>&1 || true)"; then sig=$s; break 2; fi
        done
        sleep 2
    done
    need test -n "$sig"'
check "O2: the owner bind, theme value and Virtual-1 reach the session" guest "$c" "$session_env"'
    sleep 45  # Omarchy first run, which must leave the owner config in place
    need grep -q "Clone fixture bind" <<<"$(hyprctl binds -j)"
    need grep -Eq "\"int\": *7" <<<"$(hyprctl getoption general:border_size -j)"
    need grep -q "Virtual-1" <<<"$(hyprctl monitors -j)"'
check "O2: the session has the profile on PATH and an unlocked keyring" guest "$c" "$session_env"'
    printf "%s\n" "command -v clone-fixture-program > /tmp/session-path" "secret-tool lookup clonefixture key > /tmp/session-secret" > /tmp/session-probe
    rm -f /tmp/session-path /tmp/session-secret
    hyprctl dispatch "hl.dsp.exec_cmd(\"sh /tmp/session-probe\")" > /dev/null
    for _ in $(seq 30); do [ -s /tmp/session-path ] && [ -s /tmp/session-secret ] && break; sleep 1; done
    need grep -qx /run/nixarchy-clone/profile/bin/clone-fixture-program /tmp/session-path
    need grep -qx '"$keyring_secret"' /tmp/session-secret'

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
check "the token and keyring password are in no guest argv or journal" guest "$c" '
    sudo journalctl -b -o cat > /tmp/journal
    sudo ausearch -m EXECVE -i > /tmp/audit
    need test -s /tmp/audit
    sudo cat /run/nixarchy-clone/mcp-token > /tmp/needle-token
    cat /run/nixarchy-secrets/KEYRING_PASSWORD > /tmp/needle-password
    need test -s /tmp/needle-token
    need test -s /tmp/needle-password
    absent_in -f /tmp/needle-token /tmp/journal /tmp/audit
    absent_in -f /tmp/needle-password /tmp/journal /tmp/audit
    rm -f /tmp/needle-token /tmp/needle-password'

phase=O5
check "O5: dev writes, changes and deletes in /home/dev" guest "$c" '
    echo one > /home/dev/new.txt
    echo two >> /home/dev/keep.txt
    rm /home/dev/new.txt
    refuse test -e /home/dev/new.txt
    need grep -q two /home/dev/keep.txt'
check "O5: a root write to the lower fails with EROFS" guest "$c" '
    refuse sudo sh -c "echo x >> /mnt/.clone-lower/keep.txt" 2>/tmp/erofs
    need grep -qi "read-only" /tmp/erofs'
probe=''
for m in "${markers[@]}"; do probe+="absent_in -r $(mark "$m") /mnt/.clone-lower /home/dev"$'\n'; done
check "O6: no private marker in the lower or the home; controls present" guest "$c" "$probe"'
    need test -f /home/dev/keep.txt
    need test -f /home/dev/.ssh/github_work.pub
    need test -f /home/dev/.config/gh/hosts.yml'

phase="stop A"
stop_vm "$c"
check "O7: no lanes after stop" lanes_are "$c" '[]'
check "O7: token and GC roots gone after stop" gone mcp-token clone-gcroots
check "O5: the mirror is unchanged by the guest" test "$(mirror_sum "$c")" = "$mirror_a"
check "the token is in no host execve (launch and mcp-connect)" not_in_files "$root/token-a" "$root/strace-run.log" "$root/strace-mcp.log"
check "the keyring password is in no host execve" not_in_files "$root/keyring-password" "$root/strace-run.log"
check "the keyring password is in no launch output" not_in_files "$root/keyring-password" "$root/$c.log"
not_in_closure() {
    nix-store -qR "$1" > "$root/closure" && [[ -s $root/closure ]] || { reason="cannot list the closure"; return 1; }
    # Only grep's 1 (no match) clears a batch; xargs reports any other as a failure.
    xargs -P 16 -n 8 sh -c 'rc=0; grep -rqFf "$0" -- "$@" || rc=$?; [ "$rc" = 1 ]' "$root/keyring-password" \
        < "$root/closure" || { reason="found in the closure, or a file was unreadable"; return 1; }
}
check "the keyring password is in no file of the runner closure" not_in_closure "$live_runner"
check "mcp-connect on a stopped clone refuses" sh -c "! '$cli' mcp-connect '$c' </dev/null >/dev/null 2>&1"

# ---- boot B: one lane, a new token, then SIGTERM to the supervisor ---------
phase="boot B"
# A wrong keyring password must not stop the clone, and it must say so (#2381).
printf 'wrong-%s' "$keyring_password" | "$cli" secret import "$c" KEYRING_PASSWORD --stdin
launch "$c" --no-ssh-agent
wait_ready "$c" || die "clone B never reached a dev console"
check "O7: --no-ssh-agent forwards only gpg" lanes_are "$c" '["gpg"]'
check "a wrong keyring password: desktop up, keyring locked, notice delivered" guest "$c" "$session_env"'
    need test "$(busctl --user get-property org.freedesktop.secrets /org/freedesktop/secrets/collection/login \
        org.freedesktop.Secret.Collection Locked)" = "b true"
    for _ in $(seq 60); do
        sent=$(systemctl --user show nixarchy-clone-keyring-notice -p ExecMainStatus -p ExecMainExitTimestampMonotonic)
        grep -qx ExecMainStatus=0 <<<"$sent" && ! grep -qx ExecMainExitTimestampMonotonic=0 <<<"$sent" && break
        sleep 2
    done
    need grep -qx ExecMainStatus=0 <<<"$sent"
    need sh -c "! grep -qx ExecMainExitTimestampMonotonic=0" <<<"$sent"
    need grep -q "keyring still locked" <<<"$(journalctl --user -b -o cat -u nixarchy-clone-keyring)"'
check "the wrong password is in no guest argv or journal" guest "$c" '
    sudo journalctl -b -o cat > /tmp/journal
    sudo ausearch -m EXECVE -i > /tmp/audit
    need grep -q notify-send /tmp/audit
    cat /run/nixarchy-secrets/KEYRING_PASSWORD > /tmp/needle-password
    need test -s /tmp/needle-password
    absent_in -f /tmp/needle-password /tmp/journal /tmp/audit'
# The wrong password ends in the right one, so the same needle finds it.
check "the wrong password is in no host execve or launch output" \
    not_in_files "$root/keyring-password" "$root/strace-run.log" "$root/$c.log"
check "each launch has its own token" fresh_token "$root/token-a" "$state/$c/mcp-token"
sup=$(supervisor_of "$c") || die "no supervisor for $c"
kill -TERM "$sup"
wait_for 240 idle "$c" || die "$c did not stop after SIGTERM"
check "token and GC roots gone after SIGTERM to the supervisor" gone mcp-token clone-gcroots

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
check "token and GC roots gone after a failed start" gone mcp-token clone-gcroots
link_runner "$c" "$live_runner"

phase="no ssh agent"
if SSH_AUTH_SOCK='' timeout -k 10 300 "$cli" run --prebuilt "$c" < /dev/null > "$root/noagent.log" 2>&1; then die "launched without an ssh agent"; fi
check "a missing agent names --no-ssh-agent" grep -q -- '--no-ssh-agent' "$root/noagent.log"
check "token and GC roots gone after a pinning failure" gone mcp-token clone-gcroots

# ---- an empty mirror: every dev entry point fails on its dependency --------
phase="empty mirror"
"$cli" create "$e" --template nixarchy-clone > /dev/null
# Its own password, so a host with cloneKeyringPasswordFile never lends the owner's.
"$cli" secret import "$e" KEYRING_PASSWORD --stdin < "$root/keyring-password"
link_runner "$e" "$live_runner"
printf '*\n' > "$HOME/.config/nixarchy/clone-exclude"
launch "$e" --ssh-agent --gpg-agent
reported() { grep -q 'CLONE-REPORT done' "$root/$e.log"; }
wait_for 900 reported || die "no report from the empty-mirror boot"
printf '%s\n' "$owner_exclude" > "$HOME/.config/nixarchy/clone-exclude"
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
check "port 7000 refuses on an empty mirror" port_refused
tr -d '\r' < "$root/$e.log" > "$root/$e.report"
check "nixarchy-clone-home failed" grep -q 'CLONE-REPORT state nixarchy-clone-home failed' "$root/$e.report"
for unit in user@1000 display-manager serial-getty@ttyS0 getty@tty1 getty@tty2 nixarchy-commands; do
    check "$unit failed on its dependency" grep -Eq "CLONE-REPORT start $unit rc=[1-9][0-9]* state=(inactive|failed) job=dependency" "$root/$e.report"
done
check "agent forwarding is inactive though its record exists" grep -q 'CLONE-REPORT forwarding inactive record=present' "$root/$e.report"
wait_for 960 idle "$e" || die "the empty-mirror launch did not end"
check "the empty-mirror launch ends with the readiness timeout" grep -q 'guest agent readiness timed out' "$root/$e.log"

# ---- a desktop VM ------------------------------------------------------------
phase=desktop
"$cli" create "$d" --template nixarchy-desktop > /dev/null
link_runner "$d" "$desktop_runner"
launch "$d"
wait_ready "$d" || die "desktop never reached a dev console"
check "O1: a desktop run forwards no lanes" lanes_are "$d" '[]'
check "O1: a desktop run has no clone-home socket or mirror" test ! -e "$state/$d/clone-home.sock" -a ! -e "$state/$d/home"
stop_vm "$d"
"$cli" set-template "$d" nixarchy-clone > /dev/null
check "a desktop runner under the clone template refuses --prebuilt" sh -c "
    ! '$cli' run --prebuilt '$d' </dev/null >'$root/settemplate.log' 2>&1 && grep -q 'runner built for another template' '$root/settemplate.log'"

phase=home
check "O5: the owner's home is unchanged" test "$(home_sum)" = "$before"

exit "$failed"
