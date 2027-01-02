# Activates a system, and goes back to the one before unless somebody confirms in time (#2513).
# Why each step is as it is: docs/internals/modules/apps.md#an-apply-that-undoes-itself-2513
#
# nixarchy-confirm.service is the only writer of the state and the only one that changes the system.
# `start`, `confirm` and `undo` ask it; `service`, `finish` and `settle` are what it runs.

profile=/nix/var/nix/profiles/system
link=/run/current-system
dir=/var/lib/nixarchy/confirm
# Keeps the new system when the caller, and the link it built, are gone.
root=/nix/var/nix/gcroots/nixarchy-confirm
run=/run/nixarchy-confirm
unit=nixarchy-confirm.service
efi_default=/sys/firmware/efi/efivars/LoaderEntryDefault-4a67b082-0a4c-41cf-b6c7-440b29bb8c4f
self=$(readlink -f "$0")
# Everyone may read the state, whatever the caller's umask.
umask 022

id="" old="" new="" deadline=0 reason="" not_restored=""

say() { echo "nixarchy-confirm: $*" >&2; }
die() { say "$*"; exit 1; }
need_root() { [ "$(id -u)" = 0 ] || die "this needs root"; }

# Seconds since boot, time asleep included; a changed clock does not move it.
now() { local up; read -r up _ </proc/uptime; echo "${up%%.*}"; }
boot_id() { cat /proc/sys/kernel/random/boot_id; }
current() { readlink -f "$link"; }

# Is the service there, its ExecStopPost included?
busy() {
  case "$(systemctl show -P ActiveState "$unit" 2>/dev/null || true)" in
    active | activating | reloading | deactivating) return 0 ;;
  esac
  return 1
}

# For the tests: a limit, or a step to stop at. Only root can write here.
limit() { cat "$run/test/$1" 2>/dev/null || echo "$2"; }
hold() {
  while [ -e "$run/test/hold-$1" ]; do
    : >"$run/test/reached-$1"
    sleep 0.2
  done
}

get() { jq -r --arg k "$1" '.[$k] // ""' "$dir/state.json" 2>/dev/null || true; }

load() {
  old=$(get old) new=$(get new) deadline=$(get deadline) reason=$(get reason) not_restored=$(get notRestored)
  id=$(get id)
}

# One move, on the disk before the next step: a power cut finds this state or the one before.
put() {
  local tmp=$dir/.state.$$
  jq -n --arg id "$id" --arg state "$1" --arg reason "$reason" --arg old "$old" --arg new "$new" \
    --argjson deadline "${deadline:-0}" --arg boot "$(boot_id)" --arg nr "$not_restored" \
    '{id: $id, state: $state, reason: $reason, old: $old, new: $new, deadline: $deadline, boot: $boot, notRestored: $nr}' >"$tmp"
  chmod 0644 "$tmp"
  sync "$tmp"
  mv "$tmp" "$dir/state.json"
  sync "$dir"
  case "$1" in confirmed | undone | refused | superseded) rm -f "$root" ;; esac
  say "$1${reason:+ ($reason)}"
  hold "$1"
}

# nix-env leaves the new link in memory; a power cut would bring the old one back.
set_profile() {
  nix-env --profile "$profile" --set "$1" && sync "$(dirname "$profile")"
}

stop_last() {
  local last
  last=$(cat "$run/$id/last" 2>/dev/null) || return 0
  systemctl stop "$last" 2>/dev/null || true
  systemctl reset-failed "$last" 2>/dev/null || true
}

# switch-to-configuration in a unit of its own, so that a hang ends with its children and its lock.
switch() {
  local n
  stop_last
  n=$(($(cat "$run/$id/n" 2>/dev/null || echo 0) + 1))
  echo "$n" >"$run/$id/n"
  echo "nixarchy-confirm-$id-$n.service" >"$run/$id/last"
  systemd-run --quiet --wait --collect --unit="nixarchy-confirm-$id-$n.service" \
    --property=Type=exec --property=KillMode=control-group --property=TimeoutStopSec=10s \
    --property=RuntimeMaxSec="$(limit activation 15min)" --setenv=NIXARCHY_CONFIRM_ID="$id" \
    -- "$1/bin/switch-to-configuration" "$2"
}

# What an undo starts again. Not what belongs to a login: its user may have left (#2274).
running_units() {
  # A unit that reloads at this moment runs too.
  systemctl list-units --state=active,reloading,refreshing --type=service,socket,timer,path,mount --plain --no-legend --full |
    while read -r name _; do
      case "$name" in
        nixarchy-confirm* | user@* | user-runtime-dir@* | run-* | sshd@*) ;;
        *) echo "$name" ;;
      esac
    done | sort
}

# Status 4 of a switch also tells of units that failed before and fail again, and of a user whose session just ended.
failing_units() {
  systemctl list-units --state=failed,auto-restart --plain --no-legend --full |
    while read -r name _; do
      case "$name" in nixarchy-confirm* | run-* | user@*) ;; *) echo "$name" ;; esac
    done | sort
}

jobs_done() {
  local end left
  end=$(($(now) + $(limit jobs 120)))
  while [ "$(now)" -lt "$end" ]; do
    left=$(systemctl list-jobs --no-legend --plain | awk -v me="$unit" '$2 != me' | wc -l)
    [ "$left" -gt 0 ] || return 0
    sleep 1
  done
}

restore_units() {
  local -a missing=()
  mapfile -t missing < <(comm -23 "$run/$id/units" <(running_units))
  [ "${#missing[@]}" -gt 0 ] || return 0
  timeout 300 systemctl start -- "${missing[@]}" || true
  not_restored=$(comm -23 "$run/$id/units" <(running_units) | tr '\n' ' ')
  not_restored=${not_restored% }
}

# Somebody switched past the check, to a system that is not ours to undo.
elsewhere() {
  local at
  at=$(current)
  [ "$at" != "$old" ] && [ "$at" != "$new" ]
}

undo() {
  local try rc back=""
  reason=$1
  if elsewhere; then put superseded; return 0; fi
  put undoing
  for try in 1 2 3; do
    rc=0
    switch "$old" test || rc=$?
    # 4: it ran to its end, and a unit has failed. The link alone proves nothing: it may never have moved.
    case "$rc" in 0 | 4) if [ "$(current)" = "$old" ]; then back=1; break; fi ;; esac
    say "going back, try $try: status $rc"
    sleep "$(limit pause 5)"
    if elsewhere; then put superseded; return 0; fi
  done
  if [ -z "$back" ]; then
    # The boot entry names the old system: `prepare` made sure of it.
    say "cannot go back while running; restarting into $old"
    set_profile "$old" || true
    # Not through logind: a program that holds off a restart must not hold off this one.
    systemctl start --no-block --job-mode=replace-irreversibly reboot.target
    exit 0
  fi
  jobs_done
  restore_units
  set_profile "$old"
  put undone
}

keep() {
  local _
  reason=""
  put confirming
  set_profile "$new"
  hold profile
  for _ in 1 2 3; do
    if switch "$new" boot; then
      hold boot-entry
      put confirmed
      return 0
    fi
    sleep "$(limit pause 5)"
  done
  reason="the boot entry could not be written"
  put interrupted
}

refuse() { reason=$1; put refused; exit 0; }

valid_system() {
  [[ $1 =~ ^/nix/store/[^/]+$ ]] && [ "$(readlink -f "$1")" = "$1" ] && [ -x "$1/bin/switch-to-configuration" ]
}

final() { case "$1" in confirmed | undone | refused | superseded | interrupted) return 0 ;; esac; return 1; }

# Prints the state as it is now. A state that nobody works on any more is not repeated.
# One read of the file for each answer, so that an id never goes with another change's state.
status() {
  local snap state left=null why
  snap=$(cat "$dir/state.json" 2>/dev/null || echo '{}')
  state=$(jq -r '.state // "none"' <<<"$snap")
  if [ "$state" != none ] && ! final "$state" && ! busy; then
    # The service may have ended between the two questions.
    snap=$(cat "$dir/state.json")
    state=$(jq -r .state <<<"$snap")
    if ! final "$state"; then
      why=interrupted
      case "$state" in
        preparing | activating | waiting | undoing)
          if [ "$(jq -r .boot <<<"$snap")" != "$(boot_id)" ] && [ "$(current)" = "$(jq -r .old <<<"$snap")" ]; then
            why=restarted
          fi
          ;;
      esac
      state=interrupted
      [ "$why" != restarted ] || state=undone
      snap=$(jq -c --arg r "$why" '.reason = $r' <<<"$snap")
    fi
  fi
  if [ "$state" = waiting ]; then
    left=$(($(jq -r .deadline <<<"$snap") - $(now)))
    [ "$left" -ge 0 ] || left=0
  fi
  jq -c --arg state "$state" --argjson left "$left" --arg running "$(current)" --arg profile "$(readlink -f "$profile")" '
    def text: if . == null or . == "" then null else . end;
    {id: (.id | text), state: $state, secondsLeft: $left, old: (.old | text), new: (.new | text),
     running: ($running | text), profile: ($profile | text), reason: (.reason | text),
     notRestored: ((.notRestored // "") | split(" ") | map(select(. != "")))}' <<<"$snap"
}

# $1: what the service runs; the rest are its arguments.
# No default dependencies: with After=basic.target, a stop of this unit holds back the start of that target,
# which the undo in its ExecStopPost waits for.
launch() {
  systemd-run --quiet --collect --unit="$unit" --description="A system change that waits for a confirmation" \
    --property=DefaultDependencies=no --property=Conflicts=shutdown.target --property=Before=shutdown.target \
    --property=Type=exec --property=Restart=no --property=TimeoutStopSec=2h --property=OOMScoreAdjust=-900 \
    --property=ExecStopPost="$self settle $id" -- "$self" "$@"
}

# Waits for the service to get to $1 or to an end, and prints where it is.
wait_for() {
  local snap state gone=""
  while :; do
    snap=$(status)
    state=$(jq -r .state <<<"$snap")
    if [ "$(jq -r .id <<<"$snap")" = "$id" ]; then
      if [ "$state" = "$1" ] || final "$state"; then break; fi
    elif [ -n "$gone" ]; then
      die "the service did not start; see: journalctl -u $unit"
    elif ! busy; then
      # Once more: it may have written its state and ended since.
      gone=1
      continue
    fi
    sleep 0.5
  done
  echo "$snap"
}

cmd=${1:-}
[ $# -eq 0 ] || shift
case "$cmd" in
  status) status ;;

  # Exit 0 while a change is under way.
  busy) busy ;;

  # The pre-switch check. Only while the service is there, so that it never stands in the way of a repair.
  check)
    busy || exit 0
    [ -z "${NIXARCHY_CONFIRM_ID:-}" ] || [ "$NIXARCHY_CONFIRM_ID" != "$(get id)" ] || exit 0
    say "a system change waits for its confirmation; nothing else may switch until then."
    echo "  Keep it: nixarchy-apply --confirm    Go back: nixarchy-apply --undo" >&2
    exit 1
    ;;

  start)
    need_root
    new=${1:-} seconds=${2:-} connection=${3:-}
    valid_system "$new" || die "not a NixOS system in the store: $new"
    [[ $seconds =~ ^[1-9][0-9]{0,5}$ ]] && [ "$seconds" -ge 30 ] && [ "$seconds" -le 86400 ] ||
      die "the time limit must be from 30 seconds to 24 hours"
    [[ $connection =~ ^[0-9A-Za-z.:%\ _-]{0,200}$ ]] || die "not an ssh connection: $connection"
    ! busy || die "another change already waits for its confirmation"
    id=$(cat /proc/sys/kernel/random/uuid)
    # Its record is all that can finish an interrupted change, unless somebody moved on to another system.
    if status | jq -e '.state == "interrupted" and (.running == .old or .running == .new)' >/dev/null; then
      die "an earlier change was cut off. Finish it first: nixarchy-apply --confirm or --undo"
    fi
    mkdir -p "$dir" "$run/$id"
    ln -sfn "$new" "$root"
    chmod 0700 "$run"
    printf '%s' "$connection" >"$run/$id/connection"
    launch service "$id" "$new" "$seconds"
    wait_for waiting
    ;;

  confirm | undo)
    need_root
    connection=${1:-}
    load
    state=$(status | jq -r .state)
    case "$state" in
      waiting)
        if [ "$cmd" = confirm ] && [ -n "$connection" ] && [ "$connection" = "$(cat "$run/$id/connection" 2>/dev/null)" ]; then
          die "this ssh connection is older than the change, so it does not prove that the machine can be reached. Open a new ssh login and confirm there."
        fi
        : >"$run/$id/$cmd"
        ;;
      interrupted)
        [ "$cmd" = undo ] || [ "$(current)" = "$new" ] || die "the new system does not run any more; use --undo"
        ! busy || die "the service still works on it; try again in a moment"
        # /run is new after a restart.
        mkdir -p "$run/$id"
        chmod 0700 "$run"
        launch finish "$id" "$cmd"
        # Until it has taken over, the state still says interrupted.
        while busy; do sleep 0.5; done
        ;;
      *) die "no change waits for a confirmation (state: $state)" ;;
    esac
    wait_for none
    ;;

  service)
    id=$1 new=$2 seconds=$3
    # Restarted by hand: its own state is there already, and it must not activate twice.
    [ "$(get id)" != "$id" ] || exit 0
    old=$(current)
    put preparing
    [ "$old" != "$new" ] || refuse "this system runs already"
    [ "$old" = "$(readlink -f "$profile")" ] ||
      refuse "the running system is not the one that boots. Restart into that one, or keep this one with 'nixarchy rollback' or an ordinary apply"
    # It wins over the entry that `boot` writes, and is somebody's own choice.
    [ ! -e "$efi_default" ] || refuse "the boot loader has a default that somebody set; clear it with: bootctl set-default ''"
    # As the newest generation: an older one may have no boot entry any more, and the loader then starts another.
    set_profile "$old"
    switch "$old" boot || refuse "the boot entry of the running system could not be written"
    if grep -qF "$old" /boot/grub/grub.cfg 2>/dev/null && ! grep -qE '^ *set default=0$' /boot/grub/grub.cfg; then
      refuse "GRUB does not start its first entry by default (boot.loader.grub.default)"
    fi
    running_units >"$run/$id/units"
    failing_units >"$run/$id/failed"
    put activating
    rc=0
    switch "$new" test || rc=$?
    if [ "$rc" = 4 ]; then
      broken=$(comm -13 "$run/$id/failed" <(failing_units) | tr '\n' ' ')
      if [ -n "$broken" ]; then say "these units fail now: $broken"; else rc=0; fi
    fi
    [ "$rc" != 100 ] || refuse "the new system cannot take over while the old one runs; it needs a restart"
    if [ "$rc" != 0 ] || [ "$(current)" != "$new" ]; then undo activation-failed; exit 0; fi
    deadline=$(($(now) + seconds))
    put waiting
    while :; do
      if [ "$(now)" -ge "$deadline" ]; then undo timeout; exit 0; fi
      if [ -e "$run/$id/undo" ]; then undo asked; exit 0; fi
      if [ "$(current)" != "$new" ]; then undo superseded; exit 0; fi
      if [ -e "$run/$id/confirm" ]; then hold request; keep; exit 0; fi
      sleep 1
    done
    ;;

  # An interrupted change, brought to an end by hand.
  finish)
    load
    [ "$id" = "$1" ] || exit 1
    if elsewhere; then
      # Somebody moved on to a third system; its boot entry stays.
      reason=""
      put superseded
    elif [ "$2" = confirm ]; then
      keep
    else
      touch "$run/$id/units"
      set_profile "$old"
      if ! switch "$old" boot; then
        reason="the boot entry could not be written"
        put interrupted
        exit 0
      fi
      undo asked
    fi
    ;;

  # ExecStopPost: whatever ended the service, a change that nobody confirmed ends here.
  settle)
    [ "$(systemctl is-system-running 2>/dev/null || true)" != stopping ] || exit 0
    load
    [ "$id" = "$1" ] || exit 0
    case "$(get state)" in
      preparing) stop_last; reason=interrupted; put refused ;;
      activating | waiting | undoing) undo "${reason:-interrupted}" ;;
      confirming) stop_last; reason=interrupted; put interrupted ;;
    esac
    ;;

  *)
    echo "usage: nixarchy-confirm start <system> <seconds> [<ssh connection>] | confirm [<ssh connection>] | undo | status | busy | check" >&2
    exit 2
    ;;
esac
