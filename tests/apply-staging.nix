{ inputs, pkgs }:
# #720: nixarchy-apply writes the app selection into hosts/<hostname>/ when that
# directory exists, and staged paths relative to the flake ROOT. On a per-host
# layout the copies were never staged -- and a flake in a git repository sees
# only tracked or staged files, so the next rebuild dies on "path does not
# exist", with the staging failure hidden behind a note (CLAUDE.md §5).
#
# The layout is the variable that separates the two cases (§3), so both are run
# here: a root-only flake and a hosts/<hostname> one. Reported by a user against
# v4.0.3-1, who had patched it locally.
#
# A runCommand and not a VM: the whole bug is which directory git runs in.
# checks.session boots a desktop for minutes and has one flake layout, so it
# could not see the per-host case at all. The script comes out of the built
# system profile rather than being copied here, so it cannot drift from what the
# module actually ships.
let
  testLib = import ./lib.nix { inherit inputs; };
  # The script alone, not the system profile it ships in. Taking it from
  # `system.build.toplevel` pulled a whole desktop closure into build.yml's
  # hosted `omarchy` job, whose runner has ~14 GB of disk: the job went quiet
  # and the runner was killed with SIGTERM, which reads as nothing at all.
  # Evaluating the module is unavoidable (the script is built by
  # writeShellApplication inside it); BUILDING the system is not.
  apply = testLib.vmPackage "nixarchy-apply";
  # The rebuild panel's state mapping (#765 PR 5), taken the same way. It is a
  # command precisely so it can be run here: nothing in the suite drives QML,
  # so a state machine left in the panel would ship untested.
  rebuildState = testLib.vmPackage "nixarchy-rebuild-state";
  defaultInstall = testLib.vmPackage "nixarchy-default-install";
in
pkgs.runCommand "nixarchy-apply-staging"
  {
    nativeBuildInputs = [
      pkgs.git
      pkgs.nix
      pkgs.jq
    ];
  }
  ''
    export HOME=$PWD/home
    mkdir -p "$HOME"
    apply=${apply}/bin/nixarchy-apply
    [ -x "$apply" ] || { echo "nixarchy-apply is not where the module builds it" >&2; exit 1; }

    host=$(uname -n)
    fails=0
    ${testLib.okBad}

    # The selection nixarchy-apply reads.
    mkdir -p "$HOME/.config/nixarchy"
    cat > "$HOME/.config/nixarchy/apps.nix" <<'EOF'
    { programs.nixarchy.apps.ghostty.enable = true; }
    EOF

    # A fake nh: apply ends by rebuilding, which this check has no business
    # doing. An exported FUNCTION, not a file on PATH: writeShellApplication
    # prepends its runtimeInputs, so the real nh would shadow any stub file.
    # Bash resolves functions before PATH. It records each call and returns
    # $NH_STUB_RC, so the cases below can tell "switched" from "declined".
    nhcalls=$PWD/nh.calls
    nh() { echo "$*" >> "$nhcalls"; return "''${NH_STUB_RC:-0}"; }
    export nhcalls
    export -f nh

    # A flake with one tracked file of the user's own, so "did apply stage
    # anything it should not have" is answerable.
    newflake() { # newflake <dir> [hostdir]
      rm -rf "$1"; mkdir -p "$1"
      git -C "$1" init -q -b main
      git -C "$1" config user.email t@t; git -C "$1" config user.name t
      echo '{ }' > "$1/flake.nix"
      echo 'mine' > "$1/theirs.txt"
      git -C "$1" add -A; git -C "$1" -c commit.gpgsign=false commit -qm base
      [ -n "''${2:-}" ] && mkdir -p "$1/$2"
      # An unrelated edit, in the working tree and not staged. Apply must leave
      # it exactly like that.
      echo 'edited' > "$1/theirs.txt"
    }

    staged() { # staged <dir> <path> -> is it in the index?
      git -C "$1" status --porcelain -- "$2" | grep -qE '^[AM]'
    }

    # ---- per-host layout: the reported bug -------------------------------
    newflake "$PWD/per-host" "hosts/$host"
    NIXARCHY_FLAKE=$PWD/per-host $apply >/dev/null 2>&1 || true
    if [ -f "$PWD/per-host/hosts/$host/nixarchy-apps.nix" ]; then
      if staged "$PWD/per-host" "hosts/$host/nixarchy-apps.nix"; then
        ok "the per-host copy is staged"
      else
        bad "the per-host copy is NOT staged (#720): apply wrote hosts/$host/ and staged the flake root"
      fi
    else
      bad "apply did not write hosts/$host/nixarchy-apps.nix at all"
    fi

    # ---- root layout: today's behaviour, which must not regress ----------
    newflake "$PWD/root"
    NIXARCHY_FLAKE=$PWD/root $apply >/dev/null 2>&1 || true
    if staged "$PWD/root" nixarchy-apps.nix; then
      ok "the root copy is staged"
    else
      bad "the root copy is not staged"
    fi

    # ---- and nothing of the user's ---------------------------------------
    if git -C "$PWD/per-host" status --porcelain -- theirs.txt | grep -qE '^ M'; then
      ok "an unrelated edit is left unstaged"
    else
      bad "apply staged an unrelated edit: $(git -C "$PWD/per-host" status --porcelain -- theirs.txt)"
    fi

    # ---- twice is the same as once ---------------------------------------
    NIXARCHY_FLAKE=$PWD/per-host $apply >/dev/null 2>&1 || true
    if staged "$PWD/per-host" "hosts/$host/nixarchy-apps.nix"; then
      ok "a second apply leaves it staged"
    else
      bad "a second apply unstaged the copy"
    fi

    # ---- answers as flags (#765 PR 2) -----------------------------------
    # A panel or script has no terminal; it must be able to say "switch" and
    # "no preview" without feeding answers on stdin, and EOF must still decline.
    calls() { [ -s "$PWD/nh.calls" ]; }

    rm -f "$PWD/nh.calls"; rc=0
    NIXARCHY_FLAKE=$PWD/root $apply --yes --no-preview </dev/null >/dev/null 2>&1 || rc=$?
    if calls && [ "$rc" -eq 0 ]; then
      ok "--yes --no-preview switches with no stdin"
    else
      bad "--yes --no-preview did not switch (exit $rc, nh calls: $(cat "$PWD/nh.calls" 2>/dev/null))"
    fi
    # Without --confirm-within nothing about the switch changes (#2513).
    if [ "$(cat "$PWD/nh.calls" 2>/dev/null)" = "os switch --no-nom $PWD/root" ]; then
      ok "a plain apply calls nh exactly as before"
    else
      bad "a plain apply called: nh $(cat "$PWD/nh.calls" 2>/dev/null)"
    fi

    # ---- a change that goes back by itself (#2513) ------------------------
    # The undo itself is checks.apply-undo; here, what is said and refused.
    for args in "--confirm --undo" "--confirm --yes" "--confirm --json" "--undo --follow" "--confirm --invocation x" "--undo --detach --yes" "--confirm-within 5" "--confirm-within 5d --yes" "--yes --confirm-within=" "--status --confirm-within 5m"; do
      rm -f "$PWD/nh.calls"; rc=0
      NIXARCHY_FLAKE=$PWD/root $apply $args </dev/null >/dev/null 2>&1 || rc=$?
      if [ "$rc" -eq 2 ] && ! calls; then ok "refused: $args"; else bad "$args exited $rc (want 2)"; fi
    done
    rc=0
    NIXARCHY_FLAKE=$PWD/root $apply --yes --confirm-within 5s </dev/null >/dev/null 2>&1 || rc=$?
    if [ "$rc" -eq 2 ]; then ok "a limit under 30 seconds is refused"; else bad "a limit of 5 seconds exited $rc (want 2)"; fi

    # As PID 1 would answer while the service waits.
    systemctl() { case " $* " in *" nixarchy-confirm.service "*) echo active ;; esac; }
    export -f systemctl
    newflake "$PWD/waits"
    rm -f "$PWD/nh.calls"; rc=0
    NIXARCHY_FLAKE=$PWD/waits $apply --yes --no-preview </dev/null >"$PWD/waits.out" 2>&1 || rc=$?
    if [ "$rc" -eq 5 ] && ! calls && [ ! -e "$PWD/waits/nixarchy-apps.nix" ] && grep -qF -- "--confirm" "$PWD/waits.out"; then
      ok "an apply is refused while a change waits, before it writes"
    else
      bad "an apply while a change waits exited $rc (want 5): $(cat "$PWD/waits.out")"
    fi
    nixarchy-branch-guard() { :; }
    nixarchy-confirm() { [ "$1" = busy ]; }
    export -f nixarchy-branch-guard nixarchy-confirm
    rm -f "$PWD/nh.calls"; rc=0
    NIXARCHY_FLAKE=$PWD/waits USER=t bash ${../pkgs/omarchy/nix-bin/omarchy-update} </dev/null >"$PWD/update.out" 2>&1 || rc=$?
    if [ "$rc" -eq 1 ] && ! calls && grep -qF "Nothing was updated" "$PWD/update.out"; then
      ok "omarchy-update is refused while a change waits"
    else
      bad "omarchy-update while a change waits exited $rc: $(cat "$PWD/update.out")"
    fi
    unset -f systemctl nixarchy-branch-guard nixarchy-confirm

    rm -f "$PWD/nh.calls"; rc=0
    NIXARCHY_FLAKE=$PWD/root $apply </dev/null >/dev/null 2>&1 || rc=$?
    if calls; then
      bad "EOF on stdin switched; it must decline"
    else
      ok "EOF on stdin still declines"
    fi

    rm -f "$PWD/nh.calls"; rc=0
    NIXARCHY_FLAKE=$PWD/root $apply --frobnicate </dev/null >/dev/null 2>&1 || rc=$?
    if [ "$rc" -eq 2 ] && ! calls; then
      ok "an unknown flag exits 2 and never switches"
    else
      bad "an unknown flag exited $rc (want 2), nh calls: $(cat "$PWD/nh.calls" 2>/dev/null)"
    fi

    # A failed rebuild keeps nh's exit code and makes no claim about what
    # changed: nh activates before it sets the profile and the bootloader, so
    # it can fail with the live system already switched. It points at rollback.
    rm -f "$PWD/nh.calls"; rc=0
    NIXARCHY_FLAKE=$PWD/root NH_STUB_RC=3 $apply --yes --no-preview </dev/null >"$PWD/fail.out" 2>&1 || rc=$?
    if [ "$rc" -eq 3 ] && grep -q "nixarchy rollback" "$PWD/fail.out" && ! grep -q "Nothing changed" "$PWD/fail.out"; then
      ok "a failed rebuild exits with nh's code and points at rollback"
    else
      bad "a failed rebuild exited $rc (want 3), or claimed nothing changed, or named no rollback: $(tail -6 "$PWD/fail.out")"
    fi

    # ---- detached, as a supervised user unit (#765 PR 3) -------------------
    # Stubbed like nh, and for the same reason. `systemctl show` answers with
    # $UNIT_STATE as the unit's SubState; everything else is recorded.
    sdcalls=$PWD/sdrun.calls sccalls=$PWD/sctl.calls
    systemd-run() { echo "$*" >> "$sdcalls"; }
    systemctl() {
      case " $* " in
        *" show "*) echo "''${UNIT_STATE:-}" ;;
        *) echo "$*" >> "$sccalls" ;;
      esac
    }
    export sdcalls sccalls
    export -f systemd-run systemctl
    fresh() { rm -f "$PWD/nh.calls" "$sdcalls" "$sccalls"; rc=0; }

    fresh
    NIXARCHY_FLAKE=$PWD/root $apply --detach --yes </dev/null >/dev/null 2>&1 || rc=$?
    if [ "$rc" -eq 0 ] && ! calls \
      && grep -q -- "--unit=nixarchy-rebuild" "$sdcalls" 2>/dev/null \
      && grep -q -- "RemainAfterExit=yes" "$sdcalls" \
      && ! grep -q -- "--collect" "$sdcalls" \
      && grep -q -- "--yes --no-preview" "$sdcalls"; then
      ok "--detach --yes starts the nixarchy-rebuild unit and does not rebuild in-process"
    else
      bad "--detach --yes exited $rc; systemd-run: $(cat "$sdcalls" 2>/dev/null); nh: $(cat "$PWD/nh.calls" 2>/dev/null)"
    fi

    fresh
    XDG_STATE_HOME=$PWD/custom-state NIXARCHY_FLAKE=$PWD/root $apply --detach --yes </dev/null >/dev/null 2>&1 || rc=$?
    if [ "$rc" -eq 0 ] && grep -F -- "--setenv=XDG_STATE_HOME=$PWD/custom-state" "$sdcalls" >/dev/null; then
      ok "a detached rebuild keeps the caller's state home"
    else
      bad "a detached rebuild dropped XDG_STATE_HOME: $(cat "$sdcalls" 2>/dev/null)"
    fi

    fresh
    NIXARCHY_FLAKE=$PWD/root UNIT_STATE=running $apply --detach --yes </dev/null >"$PWD/busy.out" 2>&1 || rc=$?
    if [ "$rc" -eq 3 ] && grep -q "already running" "$PWD/busy.out" && [ ! -s "$sdcalls" ]; then
      ok "a detached start refuses while a rebuild is running"
    else
      bad "a detached start during a rebuild exited $rc (want 3): $(cat "$PWD/busy.out")"
    fi

    fresh
    NIXARCHY_FLAKE=$PWD/root UNIT_STATE=exited $apply --detach --yes </dev/null >/dev/null 2>&1 || rc=$?
    if [ "$rc" -eq 0 ] && [ -s "$sccalls" ] && [ -s "$sdcalls" ]; then
      ok "a finished unit is cleared before the next detached start"
    else
      bad "a finished unit was not cleared, or no start followed (exit $rc; systemctl: $(cat "$sccalls" 2>/dev/null))"
    fi

    fresh
    NIXARCHY_FLAKE=$PWD/root $apply --detach </dev/null >/dev/null 2>&1 || rc=$?
    if [ "$rc" -eq 2 ] && [ ! -s "$sdcalls" ]; then
      ok "--detach without --yes exits 2: a unit has no terminal to answer"
    else
      bad "--detach without --yes exited $rc (want 2)"
    fi

    fresh
    SSH_CONNECTION="192.0.2.1 5 192.0.2.2 22" NIXARCHY_FLAKE=$PWD/root $apply --detach --yes --confirm-within 5m </dev/null >/dev/null 2>&1 || rc=$?
    if [ "$rc" -eq 0 ] && grep -qF -- "--confirm-within=5m" "$sdcalls" &&
       grep -qF -- "--setenv=NIXARCHY_SSH_CONNECTION=192.0.2.1 5 192.0.2.2 22" "$sdcalls"; then
      ok "--detach keeps the limit and the ssh connection (#2513)"
    else
      bad "--detach dropped the limit or the connection (exit $rc): $(cat "$sdcalls" 2>/dev/null)"
    fi

    fresh
    NIXARCHY_FLAKE=$PWD/root $apply --yes --no-preview </dev/null >/dev/null 2>&1 || rc=$?
    if grep -q -- "--no-nom" "$PWD/nh.calls" 2>/dev/null; then
      ok "off a terminal, nh runs with --no-nom"
    else
      bad "off a terminal nh ran without --no-nom: $(cat "$PWD/nh.calls" 2>/dev/null)"
    fi

    # ---- what the rebuild panel reads (#765 PR 5) -------------------------
    # The stub above answers every `show` with $UNIT_STATE, which was enough
    # while nixarchy-apply asked for one property with --value. This command
    # asks for three at once, so the stub has to answer by key.
    state=${rebuildState}/bin/nixarchy-rebuild-state
    [ -x "$state" ] || { echo "nixarchy-rebuild-state is not where the module builds it" >&2; exit 1; }

    systemctl() {
      case " $* " in
        *" -p SubState "*)
          printf 'SubState=%s\n' "''${UNIT_STATE:-}"
          printf 'Result=%s\n' "''${UNIT_RESULT:-}"
          printf 'ExecMainStatus=%s\n' "''${UNIT_CODE-0}"
          printf 'ExecMainExitTimestampMonotonic=%s\n' "''${UNIT_FINISHED:-0}"
          case " $* " in *" -p InvocationID "*) printf 'InvocationID=%s\n' "''${UNIT_INVOCATION:-}" ;; esac
          ;;
        *" -p InactiveExitTimestamp "*) echo "''${UNIT_STARTED:-}" ;;
        *" show "*) echo "''${UNIT_STATE:-}" ;;
        *) echo "$*" >> "$sccalls" ;;
      esac
    }
    export -f systemctl

    rm -f "$PWD/property-pwned"
    hostile='$(touch property-pwned)'
    hostile_json=$(UNIT_STATE=exited UNIT_RESULT="$hostile" UNIT_CODE=3 $apply --status --json)
    if [ ! -e "$PWD/property-pwned" ] &&
       [ "$(printf '%s' "$hostile_json" | jq -r '.result')" = "$hostile" ] &&
       [ "$(printf '%s' "$hostile_json" | jq -r '.state')" = failed ]; then
      ok "systemd properties remain data and cannot run shell commands"
    else
      bad "systemd property executed shell syntax or changed status: $hostile_json"
    fi
    if [ "$(jq -c 'keys_unsorted' <<<"$hostile_json")" = '["state","result","exit","invocation","confirm"]' ] &&
       [ "$(jq -r .confirm.state <<<"$hostile_json")" = none ]; then
      ok "--status --json keeps its keys and adds confirm"
    else
      bad "the status contract changed: $hostile_json"
    fi

    # One field out of the JSON, by name. The panel reads it with JSON.parse;
    # this only has to be able to tell the fields apart.
    field() { printf '%s' "$1" | sed -n 's/.*"'"$2"'":\([^,}]*\).*/\1/p'; }

    # UNIT_FINISHED is systemd's monotonic microseconds. 1 is "a moment after
    # boot", which is always in this machine's past, so `ago` is computable and
    # non-negative without the test knowing the uptime.
    says() {
      got=$(UNIT_STATE="$2" UNIT_RESULT="$3" UNIT_CODE="$4" UNIT_FINISHED="''${6:-1}" $state)
      want_state=$(field "$1" state)
      want_exit=$(field "$1" exit)
      if [ "$(field "$got" state)" = "$want_state" ] && [ "$(field "$got" exit)" = "$want_exit" ]; then
        ok "$5"
      else
        bad "$5 -- said $got, wanted $1"
      fi
    }

    says '{"state":"running","exit":0}'   running ""        0 "a running unit reads as running"
    says '{"state":"succeeded","exit":0}' exited  success   0 "a finished unit that succeeded reads as succeeded"
    says '{"state":"failed","exit":3}'    exited  exit-code 3 "a unit that failed AFTER activating keeps nh's exit code"
    says '{"state":"failed","exit":1}'    failed  exit-code 1 "a failed unit reads as failed"
    says '{"state":"idle","exit":0}'      ""      ""        0 "no unit at all reads as idle"

    numeric_exit() {
      local got=$1 state=$2 exit_code=$3 label=$4
      if jq -e --arg st "$state" --argjson code "$exit_code" \
        '.state == $st and .exit == $code and (.exit | type) == "number"' <<< "$got" >/dev/null; then
        ok "$label"
      else
        bad "$label: $got"
      fi
    }
    for malformed in "" abc true 03; do
      for unit_state in running exited; do
        result=exit-code expected_state=failed expected_exit=1
        if [ "$unit_state" = running ]; then result=success expected_state=running expected_exit=0; fi
        if [ "$unit_state" = exited ] && [ "$malformed" = 03 ]; then expected_exit=3; fi
        apply_json=$(UNIT_STATE="$unit_state" UNIT_RESULT="$result" UNIT_CODE="$malformed" $apply --status --json 2>/dev/null) || apply_json=invalid
        panel_json=$(UNIT_STATE="$unit_state" UNIT_RESULT="$result" UNIT_CODE="$malformed" $state) || panel_json=invalid
        numeric_exit "$apply_json" "$expected_state" "$expected_exit" "apply JSON normalises '$malformed' in $unit_state"
        numeric_exit "$panel_json" "$expected_state" "$expected_exit" "panel JSON normalises '$malformed' in $unit_state"
      done
    done
    numeric_exit "$(UNIT_STATE=exited UNIT_RESULT=exit-code UNIT_CODE=3 $apply --status --json)" failed 3 "apply JSON keeps valid exit 3"
    numeric_exit "$(UNIT_STATE=exited UNIT_RESULT=exit-code UNIT_CODE=3 $state)" failed 3 "panel JSON keeps valid exit 3"

    # ---- which run a settled result describes (#919) -----------------------
    # The bar keeps a successful rebuild visible until it is acknowledged, and
    # keys "already seen" on finishedUsec. If that value moved with every poll
    # -- as finishedAgoSec does -- no result would ever be acknowledged and the
    # icon would never go away. So the two are asserted apart, deliberately.
    settled=$(UNIT_STATE=exited UNIT_RESULT=success UNIT_CODE=0 UNIT_FINISHED=1 $state)
    [ "$(field "$settled" finishedUsec)" = 1 ] &&
      ok "a settled result carries the unit's finish timestamp, unchanged" ||
      bad "finishedUsec was $(field "$settled" finishedUsec), wanted the stub's 1"

    ago=$(field "$settled" finishedAgoSec)
    case "$ago" in
      "" | -1 | *[!0-9]*) bad "a settled result should say how long ago; got '$ago'" ;;
      *) ok "and how long ago it finished, computed here rather than in QML" ;;
    esac

    running=$(UNIT_STATE=running UNIT_RESULT="" UNIT_CODE=0 UNIT_FINISHED=1 $state)
    [ "$(field "$running" finishedAgoSec)" = "-1" ] &&
      ok "a RUNNING unit says -1, so the panel cannot report a stale finish" ||
      bad "a running unit said finishedAgoSec=$(field "$running" finishedAgoSec), wanted -1"

    # A unit that never ran reports 0 for the timestamp, and 0 must not read as
    # "finished at boot" -- it means there is nothing to report.
    never=$(UNIT_STATE=exited UNIT_RESULT=success UNIT_CODE=0 UNIT_FINISHED=0 $state)
    [ "$(field "$never" finishedAgoSec)" = "-1" ] &&
      ok "a zero timestamp reads as 'cannot say', not as a finish at boot" ||
      bad "a zero timestamp said finishedAgoSec=$(field "$never" finishedAgoSec), wanted -1"

    journalctl() { printf '%s\n' "$*" > "$PWD/journal.calls"; }
    exec() { "$@"; exit "$?"; }
    export -f journalctl exec
    log_rc=0
    UNIT_STATE=exited UNIT_RESULT=success UNIT_CODE=0 UNIT_INVOCATION=abcd $apply --log > "$PWD/log.out" 2>&1 || log_rc=$?
    if [ "$log_rc" -eq 0 ] && grep -F -- '--invocation=abcd' "$PWD/journal.calls" >/dev/null; then
      ok "apply --log scopes the panel's log to the current invocation"
    else
      bad "apply --log exited $log_rc or read more than the current invocation: $(cat "$PWD/log.out"); $(cat "$PWD/journal.calls" 2>/dev/null)"
    fi
    # #1209: with a start time, the run is read by time and identity, to the
    # microsecond, and not by invocation (a fast exit can lose that field).
    log_rc=0
    UNIT_STATE=exited UNIT_RESULT=failed UNIT_CODE=1 UNIT_INVOCATION=abcd \
      UNIT_STARTED='Wed 2026-10-07 06:03:19.246227 UTC' $apply --log > "$PWD/log.out" 2>&1 || log_rc=$?
    calls=$(cat "$PWD/journal.calls" 2>/dev/null || true)
    if [ "$log_rc" -eq 0 ] &&
      grep -F -- '--since Wed 2026-10-07 06:03:19.246227 UTC' <<<"$calls" >/dev/null &&
      grep -F -- 'SYSLOG_IDENTIFIER=nixarchy-rebuild' <<<"$calls" >/dev/null &&
      ! grep -F -- '--invocation' <<<"$calls" >/dev/null; then
      ok "apply --log reads the current run by its start time and identifier"
    else
      bad "apply --log exited $log_rc or did not scope by start time and identifier: $calls"
    fi

    panel=${../pkgs/rebuild-panel/RebuildState.qml}
    follow_block=$(sed -n '/id: followProcess/,/^  }/p' "$panel")
    copy_block=$(sed -n '/id: copyProcess/,/^  }/p' "$panel")
    terminal_block=$(sed -n '/id: terminalProcess/,/^  }/p' "$panel")
    if [[ $follow_block == *'command: ["nixarchy-apply", "--log", "--follow"]'* ]] &&
       [[ $copy_block == *'command: ["sh", "-c", "nixarchy-apply --log | wl-copy"]'* ]] &&
       [[ $terminal_block == *'"nixarchy-apply", "--log", "--follow"]'* ]]; then
      ok "all three panel log actions use invocation-scoped apply --log"
    else
      bad "a panel log action still reads unscoped unit history"
    fi

    # ---- pending defaults settle after a switch (#1623) -------------------
    # The --log cases above stub exec; left exported, apply's `exec 9>` exits 0 here.
    unset -f exec
    export XDG_STATE_HOME=$HOME/.local/state
    defbin=$PWD/defbin
    mkdir -p "$defbin" "$XDG_STATE_HOME/nixarchy"
    ln -s ${defaultInstall}/bin/nixarchy-default-install "$defbin/nixarchy-default-install"
    printf '%s\n' '#!${pkgs.bash}/bin/bash' 'exit 0' > "$defbin/firefox"
    printf '%s\n' '#!${pkgs.bash}/bin/bash' \
      'echo "$*" >> "$SETTLE_CALLS"' \
      'if [ "''${SETTLE_FAIL:-0}" = 1 ]; then exit 1; fi' \
      'rm -f "''${XDG_STATE_HOME:-$HOME/.local/state}/nixarchy/pending-default-browser"' \
      > "$defbin/omarchy-default-browser"
    chmod +x "$defbin/firefox" "$defbin/omarchy-default-browser"
    export SETTLE_CALLS=$PWD/settle.calls
    pending=$XDG_STATE_HOME/nixarchy/pending-default-browser

    printf '%s\n' firefox firefox > "$pending"
    : > "$SETTLE_CALLS"; rc=0
    PATH=$defbin:$PATH NIXARCHY_FLAKE=$PWD/root $apply --yes --no-preview </dev/null >"$PWD/settle-ok.out" 2>&1 || rc=$?
    if [ "$rc" -eq 0 ] && [ ! -e "$pending" ] && grep -qFx firefox "$SETTLE_CALLS"; then
      ok "a successful switch settles a pending default"
    else
      bad "a successful switch did not settle the pending default (exit $rc): $(cat "$PWD/settle-ok.out")"
    fi

    printf '%s\n' firefox firefox > "$pending"
    : > "$SETTLE_CALLS"; rc=0
    PATH=$defbin:$PATH NIXARCHY_FLAKE=$PWD/root NH_STUB_RC=1 $apply --yes --no-preview </dev/null >/dev/null 2>&1 || rc=$?
    if [ "$rc" -eq 1 ] && [ -f "$pending" ] && [ ! -s "$SETTLE_CALLS" ]; then
      ok "a failed switch leaves a pending default in place"
    else
      bad "a failed switch settled or removed a pending default (exit $rc)"
    fi

    printf '%s\n' firefox firefox > "$pending"
    : > "$SETTLE_CALLS"; rc=0
    PATH=$defbin:$PATH NIXARCHY_FLAKE=$PWD/root $apply --no-preview <<< n >/dev/null 2>&1 || rc=$?
    if [ "$rc" -eq 0 ] && [ -f "$pending" ] && [ ! -s "$SETTLE_CALLS" ]; then
      ok "declining the switch leaves a pending default in place"
    else
      bad "declining the switch settled or removed a pending default (exit $rc)"
    fi

    printf '%s\n' firefox firefox > "$pending"
    : > "$SETTLE_CALLS"; rc=0
    SETTLE_FAIL=1 PATH=$defbin:$PATH NIXARCHY_FLAKE=$PWD/root $apply --yes --no-preview </dev/null >"$PWD/settle-fail.out" 2>&1 || rc=$?
    if [ "$rc" -eq 0 ] && [ -f "$pending" ] &&
       grep -qF "A default you chose is still pending; the next 'nixarchy apply' tries again." "$PWD/settle-fail.out"; then
      ok "a failing setter leaves apply exiting 0 and tells the user it stays pending"
    else
      bad "a failing setter broke apply or missed the pending line (exit $rc): $(cat "$PWD/settle-fail.out")"
    fi

    [ "$fails" -eq 0 ] || exit 1
    touch $out
  ''
