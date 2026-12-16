# shellcheck shell=bash
# #2182: Superwhisper is off on this nixarchy machine. Why: docs/internals/modules/lessons.md#superwhisper-off
# Usage: retire-dictation-bridge.sh <config-home> [session-path]
set -u
config=${1:-} session_path=${2:-}
[[ -n $config ]] || { echo "usage: $0 <config-home> [session-path]" >&2; exit 2; }
# A superwhisper the user installed themselves keeps its integration. Activation's PATH
# is narrow, so look where a session's PATH would too.
PATH=$PATH:${session_path:+$session_path:}/run/current-system/sw/bin:/etc/profiles/per-user/${USER:-}/bin:${HOME:-}/.nix-profile/bin \
  command -v superwhisper > /dev/null 2>&1 && exit 0

# The selection stays: `superwhisper` while it is not installed is #1613's "ready to
# choose". Upstream's loader skips a missing shortcuts.lua, so moving the file is enough.
selection=$config/omarchy/defaults/dictation
lua=$config/superwhisper/shortcuts.lua
first=
[[ -f $selection ]] && IFS= read -r first < "$selection"
# Only when the loader would run it: selected (it reads the first line), or no selection
# yet, which the seed fills with `superwhisper`.
if [[ -f $lua && ! -L $lua ]] && { [[ ! -e $selection ]] || [[ $first == superwhisper ]]; }; then
  mv --backup=numbered "$lua" "$lua.nixarchy-off" || exit 1
fi
# A bridge Hyprland already popen'd blocks its next reload until it exits (#2179).
for pid in $(pgrep -f shortcut-bridge || true); do
  mapfile -d '' -t argv < "/proc/$pid/cmdline" 2> /dev/null || continue
  [[ ${argv[0]:-} == */share/superwhisper/app/bin/superwhisper && ${argv[1]:-} == shortcut-bridge ]] || continue
  parent=$(awk '{ print $4 }' "/proc/$pid/stat" 2> /dev/null) || continue
  case "$(readlink "/proc/$parent/exe" 2> /dev/null)" in
    *[Hh]yprland*) kill -KILL "$pid" 2> /dev/null || true ;;
  esac
done
