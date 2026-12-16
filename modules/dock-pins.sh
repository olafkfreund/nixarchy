# Sourced after a shebang and PATH line from modules/home.nix (dock-pins), and
# run with stubs by tests/dock-pins.nix. Why: docs/internals/modules/lessons.md#dock-pins-2068
# The path omarchy-dock writes and the shell loads, whatever XDG_CONFIG_HOME says.
config=$HOME/.config/omarchy/shell.json
[[ -s $config ]] || exit 0 # a fresh home: the shell seeds its own pins
export OMARCHY_SHELL_IPC_TIMEOUT=${OMARCHY_SHELL_IPC_TIMEOUT:-30s}

log() { printf 'dock-pins: %s\n' "$*" | systemd-cat -t nixarchy-dock-pins; }

has_entry() {
  local d
  IFS=: read -ra dirs <<<"${XDG_DATA_HOME:-$HOME/.local/share}:${XDG_DATA_DIRS:-}"
  for d in "${dirs[@]}"; do
    [[ -n $d && -e $d/applications/$1.desktop ]] && return 0
  done
  return 1
}

# Prints the pins with each id that has no desktop entry swapped for the name
# nixarchy installs it under; fails when nothing needed swapping.
repaired() {
  local pin other changed=
  while IFS= read -r pin; do
    [[ -n $pin ]] || continue
    if ! has_entry "$pin"; then
      for other in "omarchy-$pin" "${pin}-browser"; do
        if has_entry "$other"; then
          pin=$other changed=1
          break
        fi
      done
    fi
    printf '%s\n' "$pin"
  done <<<"$1"
  [[ -n $changed ]]
}

# The shell rewrites shell.json from memory, so a repair holds only once the
# running shell's own copy carries it: the live pins need no repair, and the
# file says the same. Prints what it found when it does not hold.
settled() {
  local live disk
  live=$(omarchy-shell shell listShellConfig 2>/dev/null | jq -ec '.dock.pinned | arrays') || {
    echo "the shell did not report its pins"
    return 1
  }
  disk=$(jq -ec '.dock.pinned | arrays' "$config" 2>/dev/null) || disk=none
  if [[ $live != "$disk" ]] || repaired "$(jq -r '.[]' <<<"$live")" >/dev/null; then
    echo "shell $live, file $disk"
    return 1
  fi
  echo "shell $live"
}

# The shell may still be starting; a restart refuses one that is not running.
wait_ready() {
  local end=$((SECONDS + 30))
  until OMARCHY_SHELL_IPC_TIMEOUT=2s omarchy-shell shell ping >/dev/null 2>&1; do
    ((SECONDS < end)) || return 0
    sleep 1
  done
}

# Each restart can take minutes on a slow machine (readiness, then the
# notification restore), and post-boot waits on this hook. No new attempt
# starts after two minutes.
start=$SECONDS
for attempt in 1 2 3; do
  if ((attempt > 1 && SECONDS - start > 120)); then
    break
  fi
  current=$(omarchy-dock pinned) || {
    log "attempt $attempt: could not read the pins"
    exit 0
  }
  if fixed=$(repaired "$current"); then
    mapfile -t pins <<<"$fixed"
    ((attempt > 1)) || wait_ready
    omarchy-dock pinned "${pins[@]}" >/dev/null || {
      log "could not write the repaired pins"
      exit 0
    }
  elif ((attempt == 1)); then
    exit 0 # nothing stale: leave the shell alone, and the journal quiet
  elif found=$(settled); then
    log "attempt $attempt: held: $found"
    exit 0
  fi
  # A write beneath the running shell leaves IPC targets dead until a restart
  # (#847), and the replacement loads the file fresh.
  if ! why=$(omarchy-restart-shell 2>&1 >/dev/null); then
    # Refused while locked or still starting: the next attempt waits and retries.
    found="the shell did not restart: ${why:-no reason given}"
    log "attempt $attempt: $found"
    wait_ready
    continue
  fi
  if found=$(settled); then
    log "attempt $attempt: repaired: $found"
    exit 0
  fi
done
log "gave up after $attempt attempts: $found"
exit 0
