{ pkgs, script }:
# #2182: Superwhisper is off, so a reload must not be able to start its bridge.
# A copy of bash named Hyprland waits on a fake bridge, as Hyprland's pclose() does.
pkgs.runCommand "superwhisper-off"
  {
    nativeBuildInputs = [
      pkgs.bash
      pkgs.coreutils
      pkgs.procps
      pkgs.gawk
    ];
  }
  ''
    set -euo pipefail
    fail() { echo "FAILED: $*" >&2; exit 1; }
    retire() { bash ${script} "$@"; }
    cfg=$PWD/config
    lua=$cfg/superwhisper/shortcuts.lua
    sel=$cfg/omarchy/defaults/dictation
    mkdir -p "$cfg/superwhisper" "$cfg/omarchy/defaults" fake/x/share/superwhisper/app/bin

    # -- no selection yet (the seed will write superwhisper): the file moves, bytes intact.
    printf '%s\n' 'io.popen("/nix/store/old-superwhisper/run.sh shortcut-bridge", "w")' > "$lua"
    cp "$lua" want.lua
    retire "$cfg"
    test ! -e "$lua" || fail 'retire left shortcuts.lua in place'
    cmp want.lua "$lua.nixarchy-off" || fail 'the moved file lost its bytes'

    # -- superwhisper selected: moved again, the first backup kept, the selection untouched.
    echo superwhisper > "$sel"
    echo second > "$lua"
    retire "$cfg"
    test ! -e "$lua" || fail 'retire left shortcuts.lua with superwhisper selected'
    cmp want.lua "$lua.nixarchy-off.~1~" || fail 'a second retire overwrote the first backup'
    [ "$(cat "$sel")" = superwhisper ] || fail "retire changed the selection (#1613's ready-to-choose)"

    # -- only the first line counts, as in the loader.
    printf '%s\n' superwhisper extra > "$sel"
    echo third > "$lua"
    retire "$cfg"
    test ! -e "$lua" || fail 'retire kept shortcuts.lua under a superwhisper first line'

    # -- another backend selected: the loader would not run it, so it stays.
    echo hex > "$sel"
    echo keep > "$lua"
    retire "$cfg"
    [ "$(cat "$lua")" = keep ] || fail 'retire moved shortcuts.lua with another backend selected'
    rm "$lua"

    # -- a symlink is the user's.
    echo superwhisper > "$sel"
    echo theirs > "$cfg/elsewhere.lua"
    ln -s ../elsewhere.lua "$lua"
    retire "$cfg"
    test -L "$lua" || fail 'retire moved a symlink'
    rm "$lua"

    # -- a bridge Hyprland waits on ends; an unrelated shortcut-bridge child does not.
    # Hyprland outlives the kill, so the parent rule cannot cover for the argv rule.
    cp "$(command -v bash)" fake/Hyprland
    cp "$(command -v bash)" fake/x/share/superwhisper/app/bin/superwhisper
    printf '%s\n' 'while :; do sleep 1; done' > shortcut-bridge
    mkdir -p other && printf '%s\n' 'while :; do sleep 1; done' > other/shortcut-bridge
    bridge=$PWD/fake/x/share/superwhisper/app/bin/superwhisper
    fake/Hyprland -c "$bridge shortcut-bridge & b=\$!; bash other/shortcut-bridge & echo \$! > other.pid; echo \$b > bridge.pid; wait \$b; echo returned > waited; wait" &
    hypr=$!
    for _ in $(seq 50); do [ -s bridge.pid ] && [ -s other.pid ] && break; sleep 0.1; done
    [ -s bridge.pid ] || fail 'the fake bridge never started'
    retire "$cfg"
    for _ in $(seq 100); do [ -e waited ] && break; sleep 0.1; done
    [ -e waited ] || fail "Hyprland's wait on the bridge did not return"
    kill -0 "$(cat other.pid)" 2> /dev/null || fail "retire ended Hyprland's other child"
    kill "$(cat other.pid)" "$hypr" 2> /dev/null || true

    # -- the same bridge under a parent that is not Hyprland is not ours to end.
    cp "$(command -v bash)" fake/notcompositor
    fake/notcompositor -c "$bridge shortcut-bridge & echo \$! > lone.pid; wait" &
    for _ in $(seq 50); do [ -s lone.pid ] && break; sleep 0.1; done
    retire "$cfg"
    sleep 0.3
    kill -0 "$(cat lone.pid)" 2> /dev/null || fail 'retire ended a bridge whose parent is not Hyprland'
    kill "$(cat lone.pid)" 2> /dev/null || true

    # -- a superwhisper of the user's own, on PATH or only on home.sessionPath: nothing moves.
    mkdir -p own && ln -s ${pkgs.coreutils}/bin/true own/superwhisper
    echo mine > "$lua"
    PATH=$PWD/own:$PATH retire "$cfg"
    [ "$(cat "$lua")" = mine ] || fail "retire moved a user's own superwhisper's file"
    retire "$cfg" "$PWD/own"
    [ "$(cat "$lua")" = mine ] || fail "retire moved the file of a sessionPath superwhisper"

    echo "superwhisper-off: all cases passed"
    touch $out
  ''
