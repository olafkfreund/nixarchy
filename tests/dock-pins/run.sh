#!/usr/bin/env bash
# Runs the dock-pins hook body ($1) against stub shells (#2068).
# Why: docs/internals/modules/lessons.md#dock-pins-2068
set -euo pipefail
hook=$1
here=$(cd "$(dirname "$0")" && pwd)
fail=0

# case_ <name> <settings> <restarts> <writes> <file pins|-> <log|-> <pin>...
# settings: comma-separated clobber=N, stale-load=N, list-clobber=N, refuse=N,
# write-fails, no-pins (shell.json names no pins; the defaults hold <pin>...).
case_() {
  local name=$1 settings=$2 restarts=$3 writes=$4 want=$5 wantlog=$6
  shift 6
  local d k v
  d=$(mktemp -d)
  mkdir -p "$d/.config/omarchy" "$d/xdg" "$d/data/applications" "$d/state"
  touch "$d/data/applications/folio.desktop" "$d/data/applications/omarchy-Game Vibes.desktop"
  local pins
  pins=$(printf '%s\n' "$@" | jq -R . | jq -s .)
  jq -n --argjson p "$pins" '{version: 1, dock: {pinned: $p}}' >"$d/state/defaults.json"
  jq -n --argjson p "$pins" '{version: 1, dock: {pinned: $p}}' >"$d/state/stale"
  cp "$d/state/stale" "$d/.config/omarchy/shell.json" # 847-allow: a fixture home, no shell runs
  for k in clobber stale-load list-clobber refuse; do echo 0 >"$d/state/$k"; done
  for k in ${settings//,/ }; do
    case $k in
      no-pins) echo '{"version": 1}' >"$d/.config/omarchy/shell.json" ;; # 847-allow: a fixture home
      write-fails) touch "$d/state/$k" ;;
      *=*) echo "${k#*=}" >"$d/state/${k%%=*}" ;;
    esac
  done
  cp "$d/.config/omarchy/shell.json" "$d/state/memory"
  : >"$d/state/calls"
  : >"$d/state/log"
  local status=0
  # XDG_CONFIG_HOME points elsewhere: the hook must follow the writer's path.
  env -i HOME="$d" PATH="$here/bin:$PATH" STATE="$d/state" \
    XDG_CONFIG_HOME="$d/xdg" XDG_DATA_HOME="$d/none" XDG_DATA_DIRS="$d/data" \
    timeout 10 bash -c 'source "$1"' _ "$hook" </dev/null || status=$?
  local got_restarts got_writes got_pins got_mem got_log bad=
  got_restarts=$(grep -c '^restart$' "$d/state/calls" || true)
  got_writes=$(grep -c '^write$' "$d/state/calls" || true)
  got_pins=$(jq -c '.dock.pinned' "$d/.config/omarchy/shell.json")
  got_mem=$(jq -c '.dock.pinned' "$d/state/memory")
  got_log=$(cat "$d/state/log")
  [ "$status" = 0 ] || bad="$bad exit=$status"
  [ "$got_restarts" = "$restarts" ] || bad="$bad restarts=$got_restarts(want $restarts)"
  [ "$got_writes" = "$writes" ] || bad="$bad writes=$got_writes(want $writes)"
  if [ "$want" != - ]; then
    [ "$got_pins" = "$want" ] || bad="$bad file=$got_pins(want $want)"
    [[ $settings == refuse=9 ]] || [ "$got_mem" = "$want" ] || bad="$bad shell=$got_mem(want $want)"
  fi
  case "$wantlog" in
    -) [ -z "$got_log" ] || bad="$bad log=[$got_log]" ;;
    *) grep -q -- "$wantlog" <<<"$got_log" || bad="$bad log=[$got_log](want $wantlog)" ;;
  esac
  if [ -n "$bad" ]; then
    echo "FAIL $name:$bad"
    fail=1
  else
    echo "ok   $name"
  fi
  rm -rf "$d"
}

fixed='["folio","omarchy-Game Vibes"]'
case_ plain        ""             1 1 "$fixed" "attempt 1: repaired" folio "Game Vibes"
case_ clobber-once clobber=1      2 2 "$fixed" "attempt 2: repaired" folio "Game Vibes"
case_ stale-load   stale-load=1   2 1 "$fixed" "attempt 2: repaired" folio "Game Vibes"
case_ list-clobber list-clobber=1 2 2 "$fixed" "attempt 2: repaired" folio "Game Vibes"
case_ duplicate    ""             1 1 "$fixed" "repaired" folio "Game Vibes" "omarchy-Game Vibes"
case_ no-pins      no-pins        1 1 "$fixed" "repaired" folio "Game Vibes"
case_ nothing      ""             0 0 "$fixed" - folio "omarchy-Game Vibes"
case_ always       clobber=9      3 3 - "gave up after 3 attempts" folio "Game Vibes"
case_ refused-once refuse=1       2 1 "$fixed" "Refusing to restart" folio "Game Vibes"
case_ refused      refuse=9       3 1 '["folio","omarchy-Game Vibes"]' "gave up after 3 attempts" folio "Game Vibes"
case_ write-fails  write-fails    0 0 '["folio","Game Vibes"]' "could not write" folio "Game Vibes"
exit "$fail"
