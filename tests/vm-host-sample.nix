{ pkgs, ... }:
pkgs.runCommand "nixarchy-vm-host-sample"
  {
    nativeBuildInputs = with pkgs; [
      bash
      coreutils
      gnugrep
    ];
  }
  ''
    script=${../.github/scripts/vm-host-sample.sh}
    fail() { echo "FAIL: $*" >&2; exit 1; }
    mkdir -p empty bin
    export GITHUB_JOB=sample-test
    export GITHUB_STEP_SUMMARY=$PWD/summary

    # A /proc of known values: the runner cannot see qemu (ProtectProc=invisible), so the
    # sample carries host pressure instead (#1858), and this pins every field.
    mkdir -p fake/pressure
    echo '9.50 8.25 7.00 3/1989 4242' > fake/loadavg
    printf '%s\n' 'MemTotal: 263000000 kB' 'MemAvailable: 204800 kB' > fake/meminfo
    printf '%s\n' 'some avg10=12.34 avg60=1.00 avg300=0.50 total=1' 'full avg10=1.00 avg60=0.00 avg300=0.00 total=1' > fake/pressure/cpu
    printf '%s\n' 'some avg10=5.67 avg60=1.00 avg300=0.50 total=1' 'full avg10=2.00 avg60=0.00 avg300=0.00 total=1' > fake/pressure/io
    VM_HOST_PROC=$PWD/fake bash "$script" 1000 -- true > case1
    [ "$(grep -c '^vm-host:' case1)" = 2 ] || fail 'case 1: expected first and last samples'
    [ "$(grep -c '^vm-host:' summary)" = 2 ] || fail 'case 1: summary samples missing'
    [ "$(grep -Ec '^vm-host: t=[0-9]+ load=9.50 8.25 7.00 mem_avail=200M cpu=12.34 io=5.67 job=sample-test$' case1)" = 2 ] || fail "case 1: wrong sample: $(cat case1)"

    rc=0
    bash "$script" 1000 -- bash -c 'exit 7' > case2 || rc=$?
    [ "$rc" = 7 ] || fail 'wrapper swallowed exit status'

    rc=0
    VM_HOST_PROC=$PWD/empty bash "$script" 1000 -- bash -c 'exit 7' > case3 || rc=$?
    [ "$rc" = 7 ] || fail 'case 3: wrapper changed exit status'
    [ "$(grep -Fc 'load=? mem_avail=?M cpu=? io=? job=sample-test' case3)" = 2 ] || fail 'case 3: missing-field fallback absent'

    unset GITHUB_STEP_SUMMARY
    bash "$script" 1000 -- true > case4 || fail 'case 4: unset summary failed'

    printf '%s\n' '#!${pkgs.bash}/bin/bash' 'echo "$$" >> "$sleep_pids"' 'exec ${pkgs.coreutils}/bin/sleep "$@"' > bin/sleep
    chmod +x bin/sleep
    export sleep_pids=$PWD/sleep-pids
    PATH="$PWD/bin:$PATH" bash "$script" 1 -- ${pkgs.coreutils}/bin/sleep 2 > case5
    [ -s "$sleep_pids" ] || fail 'case 5: sampler sleep did not start'
    while read -r pid; do
      if kill -0 "$pid" 2>/dev/null; then fail "orphaned sleep $pid"; fi
    done < "$sleep_pids"

    bash "$script" 1000 -- true > case6
    count=$(grep -c '^vm-host:' case6) || :
    [ "$count" = 2 ] || fail "expected 2 vm-host lines, got $count"

    printf '%s\n' '#!${pkgs.bash}/bin/bash' \
      'if [[ "$*" != "-ww -e -o pid=,etimes=,comm=,args=" ]]; then exit 2; fi' \
      'read -r _ _ _ _ group _ < /proc/self/stat' \
      'printf "%s\n" "$group" >> "$watcher_groups"' \
      'case "$VM_SAMPLE_PS" in' \
      '  hidden) echo "103 8100 nix-daemon [nix-daemon] PRIVATE_HIDDEN" ;;' \
      '  error) echo PRIVATE_PS_ERROR >&2; exit 1 ;;' \
      '  stop) kill -TERM "$group" ;;' \
      '  *) printf "%s\n" "101 7200 nix-daemon nix-daemon 201" "102 7199 nix-daemon nix-daemon 202" "103 8100 nix-daemon nix-daemon 203 PRIVATE_ARG" "104 8200 other nix-daemon 204" ;;' \
      'esac' > bin/ps
    printf '%s\n' '#!${pkgs.bash}/bin/bash' 'printf "%s\n" "$$" >> "$helper_pids"' \
      'exec ${pkgs.coreutils}/bin/tee "$@"' > bin/tee
    printf '%s\n' '#!${pkgs.bash}/bin/bash' 'printf "%s\n" "$$" >> "$helper_pids"' \
      'exec ${pkgs.coreutils}/bin/cat "$@"' > bin/cat
    printf '%s\n' '#!${pkgs.bash}/bin/bash' \
      'if [[ "$VM_SAMPLE_FIFO" == fail ]]; then echo PRIVATE_FIFO_ERROR >&2; exit 1; fi' \
      'exec ${pkgs.coreutils}/bin/mkfifo "$@"' > bin/mkfifo
    chmod +x bin/{ps,tee,cat,mkfifo}
    mkdir quiet-tmp
    export TMPDIR=$PWD/quiet-tmp
    export watcher_groups=$PWD/watcher-groups helper_pids=$PWD/helper-pids
    export GITHUB_STEP_SUMMARY=$PWD/quiet-summary VM_HOST_PROC=$PWD/fake
    # Keep the periodic sampler's sleep stub out of the quiet fixtures.
    rm bin/sleep
    export PATH="$PWD/bin:$PATH"
    quiet() { bash "$script" --quiet 1 --label "$@"; }

    first=/nix/store/00000000000000000000000000000000-first
    latest=/nix/store/11111111111111111111111111111111-latest
    quiet lock -- bash -c '
      printf "waiting for lock on %s\n" "$1"
      printf "waiting for lock on %s, %s...\n" "$1" "$2" >&2
      printf "waiting for lock on %s\n" "$3"
      sleep 1.5
    ' _ "'$first'" "'$latest'" "'/home/private'" > quiet-lock 2>&1
    grep -Fxq "vm-host-quiet: check=lock quiet_seconds=1 load=9.50 8.25 7.00 mem_avail=200M cpu=12.34 io=5.67 last_observed_lock_wait=$latest" quiet-lock || fail 'last recognized lock or host pressure missing'
    grep -Fxq 'vm-host-quiet: lead worker=101 client=201 elapsed_seconds=7200 executable=nix-daemon' quiet-lock || fail 'old worker fields missing'
    if grep -Eq 'worker=(102|103|104)|client=(202|203|204)|PRIVATE_|^vm-host:' quiet-lock; then
      fail 'quiet mode emitted private metadata or a periodic sample'
    fi

    for process_view in hidden error; do
      VM_SAMPLE_PS=$process_view quiet unknown -- sleep 1.5 > "quiet-$process_view" 2>&1
      grep -Eq '^vm-host-quiet: check=unknown .* cause=unknown$' "quiet-$process_view" || fail 'unknown cause missing'
      grep -Fq 'limited process visibility' "quiet-$process_view" || fail 'limited visibility missing'
      if grep -Eq 'lead worker=|PRIVATE_' "quiet-$process_view"; then fail 'unavailable process metadata leaked'; fi
    done

    quiet chatty -- bash -c 'for word in early one two three; do sleep 0.45; printf "%s " "$word" >&2; done' > quiet-chatty 2>&1
    [ "$(<quiet-chatty)" = 'early one two three ' ] || fail 'early or partial output was lost or treated as silence'

    rc=0
    quiet resumed -- bash -c 'sleep 1.5; echo resumed; sleep 1.5; exit 7' > quiet-resumed 2>&1 || rc=$?
    [ "$rc" = 7 ] || fail 'quiet wrapper changed build status'
    [ "$(grep -Ec '^vm-host-quiet: check=resumed ' quiet-resumed)" = 2 ] || fail 'quiet diagnostic did not rearm exactly once'
    grep -qx resumed quiet-resumed || fail 'resumed output missing'

    rc=0
    VM_SAMPLE_FIFO=fail quiet no-fifo -- bash -c 'echo fallback; exit 8' > quiet-fallback 2>&1 || rc=$?
    [ "$rc" = 8 ] || fail 'FIFO setup failure changed build status'
    grep -Fxq 'vm-host-quiet: diagnostics unavailable' quiet-fallback || fail 'FIFO setup failure missing'
    grep -Fxq fallback quiet-fallback || fail 'command missing after FIFO setup failure'
    if grep -Fq PRIVATE_ quiet-fallback; then fail 'private setup error leaked'; fi

    rc=0
    VM_SAMPLE_PS=stop watcher_groups=$PWD/dead-watcher-group quiet dead-watcher -- bash -c '
      for ((attempt = 0; attempt < 100; attempt++)); do
        if [[ -s $watcher_groups ]] && read -r group < "$watcher_groups" && ! kill -0 "$group" 2>/dev/null; then
          echo forwarded
          exit 9
        fi
        sleep 0.05
      done
      exit 10
    ' > quiet-dead 2>&1 || rc=$?
    [ "$rc" = 9 ] || fail 'watcher failure changed build status'
    grep -Fxq forwarded quiet-dead || fail 'tee stopped forwarding after watcher failure'

    for signal in INT TERM child-TERM; do
      coproc BUILD { exec env --default-signal=INT bash "$script" --quiet 1 --label cancelled -- bash -c 'echo "$$"; exec sleep 30'; }
      wrapper=$BUILD_PID
      read -r -t 5 -u "''${BUILD[0]}" child || fail 'build output did not stream'
      read -r -t 5 -u "''${BUILD[0]}" diagnostic || fail 'live watcher did not report'
      read -r -t 5 -u "''${BUILD[0]}" lead || fail 'live process query did not report'
      [[ $diagnostic == 'vm-host-quiet: check=cancelled '* && $lead == 'vm-host-quiet: lead '* ]] || fail 'unexpected cancellation fixture output'
      expected=143
      case $signal in
        INT) expected=130; kill -INT "$wrapper" ;;
        TERM) kill -TERM "$wrapper" ;;
        child-TERM) kill -TERM "$child" ;;
      esac
      rc=0
      wait "$wrapper" || rc=$?
      [ "$rc" = "$expected" ] || fail "$signal: unexpected status $rc"
      if kill -0 "$child" 2>/dev/null; then fail "$signal: orphaned build process $child"; fi
    done

    [ -s "$helper_pids" ] && [ -s "$watcher_groups" ] || fail 'quiet helper fixtures never ran'
    while read -r pid; do
      if kill -0 "$pid" 2>/dev/null; then fail "orphaned pipe helper $pid"; fi
    done < "$helper_pids"
    while read -r group; do
      if kill -0 -- "-$group" 2>/dev/null; then fail "orphaned watcher group $group"; fi
    done < <(cat "$watcher_groups" dead-watcher-group)
    shopt -s nullglob
    private_dirs=("$TMPDIR"/*)
    [ "''${#private_dirs[@]}" = 0 ] || fail 'private FIFO directory leaked'
    [ ! -e "$GITHUB_STEP_SUMMARY" ] || fail 'quiet mode wrote a step summary'
    touch "$out"
  ''
