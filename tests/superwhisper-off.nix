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
    run_script() { bash ${script} "$@"; }
    cfg=$PWD/config
    mkdir -p "$cfg/superwhisper" "$cfg/omarchy/defaults" fake/x/share/superwhisper/app/bin

    # -- retire: the file moves aside with its bytes, twice, and a symlink stays.
    printf '%s\n' 'io.popen("/nix/store/old-superwhisper/run.sh shortcut-bridge", "w")' > "$cfg/superwhisper/shortcuts.lua"
    cp "$cfg/superwhisper/shortcuts.lua" want.lua
    run_script retire "$cfg"
    test ! -e "$cfg/superwhisper/shortcuts.lua" || fail 'retire left shortcuts.lua in place'
    cmp want.lua "$cfg/superwhisper/shortcuts.lua.nixarchy-off" || fail 'the moved file lost its bytes'
    echo second > "$cfg/superwhisper/shortcuts.lua"
    run_script retire "$cfg"
    cmp want.lua "$cfg/superwhisper/shortcuts.lua.nixarchy-off.~1~" || fail 'a second retire overwrote the first backup'
    echo theirs > "$cfg/elsewhere.lua"
    ln -s ../elsewhere.lua "$cfg/superwhisper/shortcuts.lua"
    run_script retire "$cfg"
    test -L "$cfg/superwhisper/shortcuts.lua" || fail 'retire moved a symlink'
    rm "$cfg/superwhisper/shortcuts.lua"
    echo hex > "$cfg/omarchy/defaults/dictation"
    echo keep > "$cfg/superwhisper/shortcuts.lua"
    run_script retire "$cfg"
    [ "$(cat "$cfg/superwhisper/shortcuts.lua")" = keep ] || fail 'retire moved shortcuts.lua with another backend selected'
    rm "$cfg/superwhisper/shortcuts.lua" "$cfg/omarchy/defaults/dictation"

    # -- retire: a bridge Hyprland waits on ends, and Hyprland's other child does not.
    cp "$(command -v bash)" fake/Hyprland
    cp "$(command -v bash)" fake/x/share/superwhisper/app/bin/superwhisper
    printf '%s\n' 'while :; do sleep 1; done' > shortcut-bridge
    mkdir -p other && printf '%s\n' 'while :; do sleep 1; done' > other/shortcut-bridge
    bridge=$PWD/fake/x/share/superwhisper/app/bin/superwhisper
    fake/Hyprland -c "$bridge shortcut-bridge & b=\$!; bash other/shortcut-bridge & echo \$! > other.pid; echo \$b > bridge.pid; wait \$b; echo returned > waited; wait" &
    hypr=$!
    for _ in $(seq 50); do [ -s bridge.pid ] && [ -s other.pid ] && break; sleep 0.1; done
    [ -s bridge.pid ] || fail 'the fake bridge never started'
    run_script retire "$cfg"
    for _ in $(seq 100); do [ -e waited ] && break; sleep 0.1; done
    [ -e waited ] || fail "Hyprland's wait on the bridge did not return"
    kill -0 "$(cat other.pid)" 2> /dev/null || fail "retire ended Hyprland's other child"
    kill "$(cat other.pid)" "$hypr" 2> /dev/null || true
    # The same bridge under a parent that is not Hyprland is not ours to end.
    cp "$(command -v bash)" fake/notcompositor
    fake/notcompositor -c "$bridge shortcut-bridge & echo \$! > lone.pid; wait" &
    for _ in $(seq 50); do [ -s lone.pid ] && break; sleep 0.1; done
    run_script retire "$cfg"
    sleep 0.3
    kill -0 "$(cat lone.pid)" 2> /dev/null || fail 'retire ended a bridge whose parent is not Hyprland'
    kill "$(cat lone.pid)" 2> /dev/null || true

    # -- select: superwhisper becomes empty or voxtype; other choices are kept.
    sel=$cfg/omarchy/defaults/dictation
    echo superwhisper > "$sel"
    run_script select "$cfg" 0
    [ -f "$sel" ] && [ ! -s "$sel" ] || fail "select did not empty a superwhisper selection: $(cat "$sel")"
    echo superwhisper > seed-default
    cp --update=none seed-default "$sel"
    [ ! -s "$sel" ] || fail 'the seed restored superwhisper over an empty selection'
    echo superwhisper > "$sel"
    run_script select "$cfg" 1
    [ "$(cat "$sel")" = voxtype ] || fail 'select did not pick voxtype with dictation on'
    echo hex > "$sel"
    run_script select "$cfg" 0
    [ "$(cat "$sel")" = hex ] || fail 'select changed a non-superwhisper selection'
    rm "$sel"; echo superwhisper > linked; ln -s "$PWD/linked" "$sel"
    run_script select "$cfg" 0
    [ -L "$sel" ] && [ "$(cat linked)" = superwhisper ] || fail 'select replaced a symlinked selection'
    rm "$sel"
    # retire empties the selection too, before the reload this switch causes can resume.
    echo superwhisper > "$sel"
    run_script retire "$cfg"
    [ -f "$sel" ] && [ ! -s "$sel" ] || fail 'retire left superwhisper selected'
    printf '%s\n' superwhisper extra > "$sel"
    run_script select "$cfg" 0
    [ -f "$sel" ] && [ ! -s "$sel" ] || fail 'select kept a superwhisper first line'
    echo superwhisper > "$sel"
    run_script retire "$cfg" 1
    [ "$(cat "$sel")" = voxtype ] || fail 'retire did not pick voxtype with its service on'
    rm "$sel"

    # -- a superwhisper the user installed themselves: nothing changes.
    mkdir -p own && ln -s ${pkgs.coreutils}/bin/true own/superwhisper
    echo superwhisper > "$sel"
    echo mine > "$cfg/superwhisper/shortcuts.lua"
    PATH=$PWD/own:$PATH run_script select "$cfg" 0
    PATH=$PWD/own:$PATH run_script retire "$cfg"
    [ "$(cat "$sel")" = superwhisper ] || fail "select changed the selection of a user's own superwhisper"
    [ "$(cat "$cfg/superwhisper/shortcuts.lua")" = mine ] || fail "retire moved a user's own superwhisper's file"

    # ...or reached only through home.sessionPath, passed in as the fourth argument.
    echo superwhisper > "$sel"
    run_script select "$cfg" 0 "$PWD/own"
    [ "$(cat "$sel")" = superwhisper ] || fail "select changed the selection of a sessionPath superwhisper"

    echo "superwhisper-off: all cases passed"
    touch $out
  ''
