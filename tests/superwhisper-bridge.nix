# Superwhisper's shortcut bridge must never be a process Hyprland waits on (#2179).
# A Python parent plays Hyprland: it starts the shim the way io.popen does, lets a
# sibling inherit the pipe's write end (Hyprland's later children do), closes its
# own end and waits. Without the shim that wait never returns.
{ pkgs, shim }:

pkgs.runCommand "superwhisper-bridge"
  {
    nativeBuildInputs = [
      pkgs.bash
      pkgs.coreutils
      pkgs.util-linux
      pkgs.python3
    ];
  }
  ''
    set -euo pipefail
    mkdir -p bin runtime
    export OUT_LOG="$PWD/bridge.log"
    printf '%s\n' \
      '#!${pkgs.runtimeShell}' \
      '[ "$1" = shortcut-bridge ] || exit 2' \
      'while IFS= read -r line; do printf "%s\n" "$line" >> "$OUT_LOG"; done' > bin/superwhisper
    chmod +x bin/superwhisper

    printf '%s\n' \
      'import os, subprocess, sys, time' \
      'shim, binary, runtime = sys.argv[1:4]' \
      'def fail(msg):' \
      '    print("FAILED:", msg, file=sys.stderr); sys.exit(1)' \
      'def start():' \
      '    p = subprocess.Popen(["bash", shim, binary, runtime], stdin=subprocess.PIPE)' \
      '    sib = subprocess.Popen(["sleep", "300"], pass_fds=[p.stdin.fileno()])' \
      '    return p, sib' \
      'def bridge_pid():' \
      '    for _ in range(50):' \
      '        try:' \
      '            pid = int(open(os.path.join(runtime, "shortcut-bridge.pid")).read())' \
      '            if os.path.exists(f"/proc/{pid}"): return pid' \
      '        except (OSError, ValueError): pass' \
      '        time.sleep(0.1)' \
      '    fail("no bridge pid was recorded")' \
      'p1, sib1 = start()' \
      'p1.stdin.write(b"{\"edge\":\"down\"}\n"); p1.stdin.flush()' \
      'first = bridge_pid()' \
      'p1.stdin.close()' \
      'try:' \
      '    p1.wait(timeout=5)' \
      'except subprocess.TimeoutExpired:' \
      '    fail("the wait did not return: Hyprland would hang on reload")' \
      'for _ in range(50):' \
      '    if os.path.exists(os.environ["OUT_LOG"]) and "down" in open(os.environ["OUT_LOG"]).read(): break' \
      '    time.sleep(0.1)' \
      'else:' \
      '    fail("the event never reached the bridge")' \
      'p2, sib2 = start()' \
      'for _ in range(50):' \
      '    second = bridge_pid()' \
      '    if second != first: break' \
      '    time.sleep(0.1)' \
      'else:' \
      '    fail("the second start did not record a new bridge")' \
      'for _ in range(50):' \
      '    if not os.path.exists(f"/proc/{first}") or open(f"/proc/{first}/stat").read().split()[2] == "Z": break' \
      '    time.sleep(0.1)' \
      'else:' \
      '    fail(f"the next reload left the old bridge {first} running")' \
      'p2.stdin.close(); p2.wait(timeout=5)' \
      'for proc in (sib1, sib2): proc.kill()' \
      'try:' \
      '    os.kill(second, 9)' \
      'except ProcessLookupError: pass' \
      'print("superwhisper-bridge: all cases pass")' > drive.py
    python3 drive.py ${shim} "$PWD/bin/superwhisper" "$PWD/runtime"
    touch "$out"
  ''
