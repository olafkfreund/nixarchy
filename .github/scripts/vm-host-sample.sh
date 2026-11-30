#!/usr/bin/env bash
set -uo pipefail

proc=${VM_HOST_PROC:-/proc}
start=$SECONDS

avg10() { # "some avg10=" from /proc/pressure/$1, or ?
  local kind v
  { while read -r kind v _; do
    if [ "$kind" = some ]; then printf '%s' "${v#avg10=}"; return; fi
  done < "$proc/pressure/$1"; } 2>/dev/null
  printf '?'
}

pressure() {
  load=$( { read -r a b c _ < "$proc/loadavg" && printf '%s %s %s' "$a" "$b" "$c"; } 2>/dev/null) || load='?'
  mem=$( { while read -r key value _; do
    if [ "$key" = MemAvailable: ]; then printf '%s' "$((value / 1024))"; break; fi
  done < "$proc/meminfo"; } 2>/dev/null) || mem='?'
  [ -n "$mem" ] || mem='?'
  # Not a qemu count: the runner's ProtectProc=invisible hides other users' processes, so it
  # read ? every night (#1858). Host-wide pressure is visible, and is what starves a guest.
  cpu=$(avg10 cpu) io=$(avg10 io)
  fields="load=$load mem_avail=${mem}M cpu=$cpu io=$io"
}

sample() {
  pressure
  line="vm-host: t=$((SECONDS - start)) $fields job=${GITHUB_JOB:-?}"
  printf '%s\n' "$line"
  printf '%s\n' "$line" >> "${GITHUB_STEP_SUMMARY:-/dev/null}" 2>/dev/null || :
}

quiet_report() {
  local elapsed=$1 path=$2 reason=cause=unknown listing pid age comm args found=
  local title='^nix-daemon ([1-9][0-9]*)$'
  pressure
  if [[ -n $path ]]; then reason="last_observed_lock_wait=$path"; fi
  printf 'vm-host-quiet: check=%s quiet_seconds=%s %s %s\n' "$label" "$elapsed" "$fields" "$reason"
  if listing=$(timeout --foreground -k 1s 1s ps -ww -e -o pid=,etimes=,comm=,args= </dev/null 2>/dev/null); then
    while read -r pid age comm args; do
      if [[ $comm == nix-daemon && $pid =~ ^[1-9][0-9]*$ && $age =~ ^[0-9]{1,10}$ && $args =~ $title ]] &&
        (( 10#$age >= 7200 )); then
        printf 'vm-host-quiet: lead worker=%s client=%s elapsed_seconds=%s executable=nix-daemon\n' \
          "$pid" "${BASH_REMATCH[1]}" "$age"
        found=1
      fi
    done <<< "$listing"
  fi
  if [[ -z $found ]]; then
    printf 'vm-host-quiet: limited process visibility (no Nix daemon worker candidate identified)\n'
  fi
}

diagnostics_unavailable() {
  printf 'vm-host-quiet: diagnostics unavailable\n' >&2
}

monotonic_time() {
  local uptime
  read -r uptime _ < /proc/uptime && [[ $uptime =~ ^[0-9]+\.[0-9]{2}$ ]] || return 1
  now=$((10#${uptime/./}))
}

watch_output() {
  local LC_ALL=C now last chunk read_status elapsed path='' partial='' discard='' reported=''
  local store="'(/nix/store/[0123456789abcdfghijklmnpqrsvwxyz]{32}-[A-Za-z0-9+._?=-]+)'"
  local lock="^(warning: )?waiting for lock on ($store, )*$store([.][.][.])?$"
  last=$started_at
  while :; do
    read_status=0
    IFS= read -r -n 4096 -t 0.1 chunk || read_status=$?
    (( read_status == 0 || read_status > 128 )) || return 0
    monotonic_time 2>/dev/null || { diagnostics_unavailable; return 1; }
    if (( read_status == 0 )) || [[ -n $chunk ]]; then
      last=$now
      reported=
      if [[ -z $discard ]]; then
        partial+=$chunk
        # shortcut: overlong lines count as progress only, revisit if Nix emits longer lock messages
        if (( ${#partial} >= 4096 )); then
          discard=1
          partial=
        fi
      fi
      if (( read_status == 0 && ${#chunk} < 4096 )); then
        if [[ -z $discard && $partial =~ $lock ]]; then path=${BASH_REMATCH[4]}; fi
        partial=
        discard=
      fi
    fi
    elapsed=$(((now - last) / 100))
    if [[ -z $reported ]] && (( elapsed >= threshold )); then
      quiet_report "$elapsed" "$path"
      reported=1
    fi
  done
}

quiet_cleanup() {
  local group
  for group in "$pipeline" "$watcher"; do
    if [[ -n $group ]]; then kill -TERM -- "-$group" 2>/dev/null || :; fi
  done
  for group in "$pipeline" "$watcher"; do
    if [[ -n $group ]]; then wait "$group" 2>/dev/null || :; fi
  done
  if [[ -n $private ]]; then rm -rf -- "$private" 2>/dev/null || diagnostics_unavailable; fi
}

run_quiet() {
  local pipeline='' watcher='' private='' anchor watch_in watch_out now started_at rc
  # Separate process groups let cancellation reach the pipeline without signalling the CI shell.
  set -m
  trap quiet_cleanup EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  # Open both FIFO ends without blocking while the watcher and pipeline start.
  # shellcheck disable=SC2094
  if { command -v tee >/dev/null && command -v cat >/dev/null && [[ -d /proc/self/fd ]] && monotonic_time &&
    private=$(mktemp -d) && mkfifo "$private/output" &&
    exec {anchor}<>"$private/output" {watch_in}<"$private/output" {watch_out}>"$private/output"; } 2>/dev/null; then
    exec {anchor}>&-
    monotonic_time 2>/dev/null || :
    started_at=$now
    (
      set +m
      trap 'exit 0' TERM
      exec {watch_out}>&-
      watch_output <&"$watch_in"
    ) &
    watcher=$!
    exec {watch_in}<&-
    (
      set +m
      trap ':' TERM
      # Pre-open the FIFO so a dead watcher cannot block tee's open. The last pipe carries the step log.
      {
        "$@" {watch_out}>&- 2>&1 | tee -p /proc/self/fd/3 3>&1 >&"$watch_out" {watch_out}>&- |
          cat {watch_out}>&-
        exit "${PIPESTATUS[0]}"
      } 2>/dev/null
    ) &
  else
    diagnostics_unavailable
    ( "$@" ) &
  fi
  pipeline=$!
  wait "$pipeline" 2>/dev/null
  rc=$?
  pipeline=
  if [[ -n $watcher ]]; then
    exec {watch_out}>&-
    wait "$watcher" 2>/dev/null || :
    watcher=
  fi
  quiet_cleanup
  trap - EXIT INT TERM
  return "$rc"
}

if [[ ${1:-} == --quiet && $# -ge 6 && $2 =~ ^[1-9][0-9]{0,8}$ &&
  $3 == --label && $4 =~ ^[A-Za-z0-9._-]+$ && $5 == -- ]]; then
  threshold=$2 label=$4
  shift 5
  run_quiet "$@"
  exit $?
fi
if [ "$#" -lt 3 ] || [ "$2" != -- ] || [ "$1" = --quiet ]; then
  echo 'usage: vm-host-sample.sh <interval> -- <command...> | --quiet <seconds> --label <check> -- <command...>' >&2
  exit 2
fi
i=$1
shift 2

sample
(
  trap 'kill "$s" 2>/dev/null; wait "$s" 2>/dev/null; exit 0' TERM
  while :; do
    sleep "$i" & s=$!
    wait "$s"
    sample
  done
) 2>/dev/null &
sampler=$!
trap 'kill "$sampler" 2>/dev/null; wait "$sampler" 2>/dev/null' EXIT
"$@"
rc=$?
sample
exit "$rc"
