{ pkgs, omarchy }:
# Omi's own voice and hearing are not packaged (#2468). Without them its code must use the
# voice server the person set up, or find none, and never raise. A pin whose voice code has
# no such parts (before quattro 3592a45) has nothing to check, and says so.
pkgs.runCommand "nixarchy-voice-fallback" { nativeBuildInputs = [ pkgs.python3 ]; } ''
  voice=${omarchy}/share/omarchy/default/voice
  if [ ! -e "$voice/omarchy_voice/hearing.py" ]; then
    echo "voice-fallback: this Omarchy pin has no voice of its own; nothing to check"
    touch $out
    exit 0
  fi
  export HOME=$PWD/home
  unset XDG_CONFIG_HOME XDG_STATE_HOME
  mkdir -p "$HOME"
  PYTHONDONTWRITEBYTECODE=1 PYTHONPATH=$voice python3 ${./voice-fallback.py}
  touch $out
''
