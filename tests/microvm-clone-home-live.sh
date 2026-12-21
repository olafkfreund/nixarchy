#!/usr/bin/env bash
# nixarchy-clone (#2369) end to end, on a fixture home. Run on an idle host
# with prebuilt outputs, with the owner's OK. See docs/internals/tests/boxes-and-plugins.md.
# shellcheck disable=SC2016,SC2174,SC2329 # Guest probes expand in the guest; umask 077 covers the parents; trap and check call these.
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
[[ -x $fixture_profile/bin/clone-fixture-program ]]
[[ -w /dev/kvm ]] || { echo "OUTSTANDING kvm: /dev/kvm unavailable"; exit 77; }
for tool in dtach python3 jq flock gpg gpgconf ssh-agent ssh-add ssh-keygen systemctl sha256sum socat; do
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
export GNUPGHOME="$root/g" TMPDIR="$root/t" NIXARCHY_VM_DETACH_TIMEOUT=1200
export NIXARCHY_VM_CLONE_OWNER_HOME=/home/fixture NIXARCHY_VM_CLONE_USER_PROFILE=$fixture_profile
mkdir -p -m700 "$HOME" "$XDG_RUNTIME_DIR/systemd" "$XDG_STATE_HOME" "$XDG_CACHE_HOME" "$GNUPGHOME" "$TMPDIR" "$root/bin"
ln -s "$manager_socket" "$XDG_RUNTIME_DIR/systemd/private"
state=$XDG_STATE_HOME/nixarchy/microvm
c=cl${root##*.}c
d=cl${root##*.}d
failed=0
phase=setup
exec 3>&1
exec >"$root/log" 2>&1
pass() { echo "PASS $1" >&3; }
fail() { echo "FAIL $1: $2" >&3; failed=1; }
die() { echo "FAIL $phase: $1" >&3; exit 1; }
check() { local name=$1; shift; if "$@"; then pass "$name"; else fail "$name" "${reason:-assertion failed}"; fi; reason=; }
wait_for() {
    local deadline=$((SECONDS + $1)); shift
    until "$@"; do (( SECONDS < deadline )) || return 1; sleep 1; done
}
idle() {
    flock -n "$state/$1/.lock" true && ! systemctl --user is-active --quiet "nixarchy-vm-$1" &&
        [[ ! -S $state/$1/console.sock ]]
}
cleanup() {
    local rc=$? name retain=0
    trap - EXIT INT TERM HUP
    set +e
    for name in "$c" "$d"; do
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

# Only the build boundary is substituted: each template gets its prebuilt runner.
export live_runner desktop_runner
cat > "$root/bin/nix" <<'EOF'
#!/usr/bin/env bash
set -eu
[[ $# == 4 && $1 == build && $3 == --out-link && $4 == "$XDG_STATE_HOME"/nixarchy/microvm/*/current ]]
case ${2##*#} in
    microvm-nixarchy-clone) ln -sfnT "$live_runner" "$4" ;;
    microvm-nixarchy-desktop) ln -sfnT "$desktop_runner" "$4" ;;
    *) exit 1 ;;
esac
EOF
chmod 700 "$root/bin/nix"
export PATH="$root/bin:$PATH"

phase=fixture
tag=${root##*.}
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
printf '/.ssh/github_work\n' > "$HOME/.config/nixarchy/clone-exclude"
ln -s Documents "$HOME/notes"
mark gh-token > "$HOME/.config/gh/hosts.yml"
mark keep > "$HOME/keep.txt"
markers=(docs llm-index state ssh-private)

# The home's checksum, with only the CLI's state directory pruned.
home_sum() {
    (cd "$HOME" && find . -path ./.local/state/nixarchy -prune -o -print0 | LC_ALL=C sort -z |
        xargs -0 -r sh -c 'for f; do if [ -L "$f" ]; then printf "L %s %s\n" "$f" "$(readlink "$f")";
            elif [ -f "$f" ]; then printf "F %s %s\n" "$f" "$(sha256sum < "$f")"; else printf "D %s\n" "$f"; fi; done' sh) |
        sha256sum
}
before=$(home_sum)

phase="agents off"
"$cli" create "$c" --template nixarchy-clone > "$root/create.out"
check "create prints the clone notice" grep -q 'clone-exclude' "$root/create.out"
if "$cli" run --detach "$c" > "$root/refusal" 2>&1; then die "launched with no ssh agent"; fi
reason="$(tail -1 "$root/refusal")" check "a missing agent names --no-ssh-agent" grep -q -- '--no-ssh-agent' "$root/refusal"

phase="agents"
eval "$(ssh-agent -s -a "$root/ssh")"
ssh-keygen -q -t ed25519 -N '' -f "$root/key"
ssh-add "$root/key"
gpgconf --launch gpg-agent

phase=launch
console=$state/$c/console.sock
share=$state/$c/share
"$cli" run --detach "$c" || die "clone launch failed"
"$cli" wait-ready "$c" --timeout 1200 || die "clone never accepted commands"
mirror_sum=$(cd "$state/$c/home" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum | sha256sum)
check "the clone forwards both agents by default" \
    sh -c "'$cli' list --json | jq -e --arg n '$c' '.[] | select(.name==\$n) | .forwarding == [\"ssh\",\"gpg\"]' >/dev/null"

# A root probe on the serial console's dev shell, as the forwarding script does.
guest() {
    rm -f "$share/result" "$share/out"
    { printf 'set -u\n'; printf '%s\n' "$1"; } > "$share/probe"
    printf 'bash /mnt/host/probe > /tmp/probe.out 2>&1; echo $? | sudo tee /mnt/host/result >/dev/null; sudo cp /tmp/probe.out /mnt/host/out\n' > "$share/run-probe"
    chmod 644 "$share/probe" "$share/run-probe"
    printf 'bash /mnt/host/run-probe\n' | dtach -p "$console"
    wait_for 120 test -s "$share/result" || { reason="probe timed out"; return 1; }
    reason=$(tail -3 "$share/out" 2>/dev/null | tr '\n' ' ')
    [[ $(cat "$share/result") == 0 ]]
}

phase="gating"
check "every clone unit and dev entry point started" guest '
    out=$(sudo journalctl -b -o cat -u nixarchy-clone-report)
    grep -q "CLONE-REPORT done" <<<"$out"
    ! grep "CLONE-REPORT state" <<<"$out" | grep -v " active$"
    ! grep "CLONE-REPORT start" <<<"$out" | grep -v "rc=0 state=active"'
check "the token is dev's, 0400, and in no argv" guest '
    test "$(stat -c %U:%a /run/nixarchy-clone/mcp-token)" = dev:400
    tok=$(cat /run/nixarchy-clone/mcp-token)
    ! sudo ausearch -m EXECVE -i 2>/dev/null | grep -qF "$tok"'

phase=O2
check "O2: the owner bind, theme value and profile reach the session" guest '
    export XDG_RUNTIME_DIR=/run/user/1000
    for _ in $(seq 180); do sig=$(ls "$XDG_RUNTIME_DIR/hypr" 2>/dev/null | head -1); [ -n "$sig" ] && break; sleep 1; done
    export HYPRLAND_INSTANCE_SIGNATURE=$sig
    sleep 45
    hyprctl binds -j | grep -q "Clone fixture bind"
    hyprctl getoption general:border_size -j | grep -q "\"int\": *7"
    printf "command -v clone-fixture-program > /tmp/session-path\n" > /tmp/session-probe
    hyprctl dispatch "hl.dsp.exec_cmd(\"sh /tmp/session-probe\")"
    for _ in $(seq 20); do [ -s /tmp/session-path ] && break; sleep 1; done
    grep -q "^/run/nixarchy-clone/profile/bin/clone-fixture-program$\|clone-fixture-profile" /tmp/session-path'

phase="mcp-connect"
check "mcp-connect reaches ai-mirror with this launch's token" sh -c "
    printf '%s\n' '{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"2025-11-25\",\"capabilities\":{},\"clientInfo\":{\"name\":\"t\",\"version\":\"0\"}}}' |
        timeout 20 '$cli' mcp-connect '$c' | head -1 | jq -e '.result.serverInfo' >/dev/null"
check "a wrong token gets nothing" sh -c "
    cid=\$(cat '$state/$c/vsock-cid')
    ! printf 'wrong\n{}\n' | timeout 10 socat - VSOCK-CONNECT:\$cid:7000 | grep -q ."

phase=O5
check "O5: dev writes, changes and deletes in /home/dev" guest '
    echo one > /home/dev/new.txt && echo two >> /home/dev/keep.txt && rm /home/dev/new.txt
    test ! -e /home/dev/new.txt && grep -q two /home/dev/keep.txt'
check "O5: the lower is read-only to root" guest '
    ! sudo sh -c "echo x >> /mnt/.clone-lower/keep.txt" 2>/tmp/erofs && grep -qi "read-only" /tmp/erofs'

phase=O6
probe='for m in'
for m in "${markers[@]}"; do probe+=" $(mark "$m")"; done
probe+='; do ! sudo grep -rqF "$m" /mnt/.clone-lower /home/dev; done
    test -f /home/dev/keep.txt && test -f /home/dev/.ssh/github_work.pub && test -f /home/dev/.config/gh/hosts.yml'
check "O6: no private marker in the mirror or home; controls present" guest "$probe"

phase=stop
"$cli" stop "$c"
wait_for 180 idle "$c" || die "clone did not stop"
check "the token and GC roots leave with the run" test ! -e "$state/$c/mcp-token" -a ! -e "$state/$c/clone-gcroots"
check "O5: the owner's home is unchanged" test "$(home_sum)" = "$before"
check "O5: the mirror is unchanged by the guest" test \
    "$(cd "$state/$c/home" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum | sha256sum)" = "$mirror_sum"

check "O7: no lanes are listed after stop" \
    sh -c "'$cli' list --json | jq -e --arg n '$c' '.[] | select(.name==\$n) | (.forwarding // []) == []' >/dev/null"
if SSH_AUTH_SOCK=$root/absent "$cli" run --detach "$c"; then die "launched with a missing ssh agent"; fi
wait_for 180 idle "$c" || die "the failed start did not settle"
check "O7: no token after a failed start" test ! -e "$state/$c/mcp-token"

phase="desktop"
"$cli" create "$d" --template nixarchy-desktop
"$cli" run --detach "$d" || die "desktop launch failed"
"$cli" wait-ready "$d" --timeout 1200 || die "desktop never accepted commands"
check "O1: a desktop VM run has no clone-home socket or mirror" test ! -e "$state/$d/clone-home.sock" -a ! -e "$state/$d/home"
"$cli" stop "$d"
wait_for 180 idle "$d" || die "desktop did not stop"

exit "$failed"
