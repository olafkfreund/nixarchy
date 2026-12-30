# Choosing and removing Omarchy Dictation and Hex (#2468): the engine is selected
# only after everything before it worked, and a failed step keeps the old one.
{ pkgs, scripts }:
pkgs.runCommand "dictation-choice" { nativeBuildInputs = [ pkgs.gnugrep ]; } ''
  set -euo pipefail
  mkdir -p stubs
  cat > stubs/stub <<'EOF'
  #!${pkgs.runtimeShell}
  name=$(basename "$0")
  echo "$name $*" >> "$CALL_LOG"
  [ "$name $*" != "''${FAIL:-}" ] || exit 1
  case "$name $*" in
    omarchy-dictation-use*) echo "$1" > "$SELECTION" ;;
    'dictate status') echo "''${DICTATE_STATE:-idle}" ;;
    omarchy-hw-intel-ptl*) exit 1 ;;
  esac
  EOF
  chmod +x stubs/stub
  for name in nixarchy-app-enable nixarchy-app-disable nixarchy-apply hex dictate systemctl omarchy-dictation-use \
    omarchy-restart-hyprctl omarchy-notification-send omarchy-i18n omarchy-cmd-present omarchy-hw-intel-ptl; do
    ln -s stub "stubs/$name"
  done
  export PATH=$PWD/stubs:$PATH HOME=$PWD/home CALL_LOG=$PWD/calls
  export SELECTION=$HOME/.config/omarchy/defaults/dictation
  mkdir -p "$(dirname "$SELECTION")"
  apply='nixarchy-apply --yes --no-preview'
  fail() { echo "FAILED: $*" >&2; cat "$CALL_LOG" >&2; exit 1; }
  run() { : > "$CALL_LOG"; bash ${scripts}/omarchy-"$1"-dictation-"$2" > out 2>&1; }
  selected() { [ "$(cat "$SELECTION" 2> /dev/null || echo none)" = "$1" ]; }
  # The calls that change something, in order.
  steps() { grep -E '^(nixarchy-|hex |omarchy-dictation-use)' "$CALL_LOG" | paste -sd'|'; }

  for engine in dictate:omarchy-dictation hex:hex; do
    name=''${engine%:*} app=''${engine#*:}
    model=""; [ "$name" != hex ] || model='hex model install|hex start|'

    echo voxtype > "$SELECTION"
    run install "$name" || fail "installing $name: $(cat out)"
    selected "$name" || fail "installing $name did not select it"
    want="nixarchy-app-enable $app|$apply|''${model}omarchy-dictation-use $name"
    [ "$(steps)" = "$want" ] || fail "installing $name ran $(steps), not $want"

    broken=("nixarchy-app-enable $app" "$apply")
    [ "$name" != hex ] || broken+=('hex model install' 'hex start')
    for step in "''${broken[@]}"; do
      echo voxtype > "$SELECTION"
      if FAIL=$step run install "$name"; then fail "$name: '$step' failed and the install did not"; fi
      selected voxtype || fail "$name: '$step' failed and the saved engine changed"
    done

    echo "$name" > "$SELECTION"
    if FAIL=$apply run remove "$name"; then fail "$name: the rebuild failed and the removal did not"; fi
    selected "$name" || fail "$name: a failed removal cleared the selection"
    grep -q 'nixarchy-apply on the desktop' out || fail "$name: a failed removal did not say how to finish"
    ! grep -q '^systemctl' "$CALL_LOG" || fail "$name: a failed removal stopped the service"

    run remove "$name" || fail "removing $name: $(cat out)"
    selected none || fail "removing $name kept the selection"
    [ "$(steps)" = "nixarchy-app-disable $app|$apply" ] || fail "removing $name ran $(steps)"
    echo voxtype > "$SELECTION"
    run remove "$name" || fail "removing $name with another engine selected: $(cat out)"
    selected voxtype || fail "removing $name cleared another engine"
  done

  echo dictate > "$SELECTION"
  if DICTATE_STATE=recording run remove dictate; then fail 'removed Omarchy Dictation while it records'; fi
  ! grep -q '^nixarchy-' "$CALL_LOG" || fail 'a removal while recording changed the apps'
  touch $out
''
