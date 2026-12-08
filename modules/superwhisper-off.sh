# shellcheck shell=bash
# #2182: Superwhisper is off on this nixarchy machine. Why: modules/AGENTS.md#superwhisper-off
# Usage: superwhisper-off.sh retire|select <config-home> [voxtype 0|1] [session-path]
set -u
verb=${1:-} config=${2:-} voxtype=${3:-0} session_path=${4:-}
[[ -n $config ]] || { echo "usage: $0 retire|select <config-home> [0|1] [path]" >&2; exit 2; }
# A superwhisper the user installed themselves keeps its integration. Activation's PATH
# is narrow, so look in the profiles a session's PATH would have too.
PATH=$PATH:${session_path:+$session_path:}/run/current-system/sw/bin:/etc/profiles/per-user/${USER:-}/bin:${HOME:-}/.nix-profile/bin \
  command -v superwhisper > /dev/null 2>&1 && exit 0

selection=$config/omarchy/defaults/dictation
choice=; [[ $voxtype == 1 ]] && choice=voxtype

# Upstream's loader runs superwhisper/shortcuts.lua only for this selection, and the seed
# writes it into a home that has none. Empty is upstream's "no backend", which the seed keeps.
# Like the loader, only the first line counts.
selected() { local first=; [[ -f $selection ]] && IFS= read -r first < "$selection"; [[ $first == superwhisper ]]; }
select_none() { # $1: what to write, empty or voxtype
  [[ -f $selection && ! -L $selection ]] && selected || return 0
  local tmp
  tmp=$(mktemp "$selection.XXXXXX") || return 1
  if [[ -n $1 ]]; then printf '%s\n' "$1" > "$tmp" || { rm -f "$tmp"; return 1; }; fi
  chmod --reference="$selection" "$tmp" 2> /dev/null || true
  mv -f "$tmp" "$selection"
}

case $verb in
  retire)
    lua=$config/superwhisper/shortcuts.lua
    # Only when the loader would run it: selected, or no selection for the seed to fill.
    if [[ -f $lua && ! -L $lua ]] && { [[ ! -e $selection ]] || selected; }; then
      mv --backup=numbered "$lua" "$lua.nixarchy-off"
    fi
    select_none "$choice" || exit 1
    # A bridge Hyprland already popen'd blocks its next reload until it exits (#2179).
    for pid in $(pgrep -f shortcut-bridge || true); do
      mapfile -d '' -t argv < "/proc/$pid/cmdline" 2> /dev/null || continue
      [[ ${argv[0]:-} == */share/superwhisper/app/bin/superwhisper && ${argv[1]:-} == shortcut-bridge ]] || continue
      parent=$(awk '{ print $4 }' "/proc/$pid/stat" 2> /dev/null) || continue
      case "$(readlink "/proc/$parent/exe" 2> /dev/null)" in
        *[Hh]yprland*) kill -KILL "$pid" 2> /dev/null || true ;;
      esac
    done
    ;;
  select) select_none "$choice" ;;
  *)
    echo "unknown verb: $verb" >&2
    exit 2
    ;;
esac
