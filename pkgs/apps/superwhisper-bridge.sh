#!/usr/bin/env bash
# usage: superwhisper-bridge <superwhisper binary> <runtime dir>
#
# Superwhisper's generated Hyprland Lua starts `run.sh shortcut-bridge` with
# io.popen and writes shortcut events to its stdin. On every config reload,
# Hyprland's pclose() waits for that process, and the bridge exits only on EOF,
# which never comes while a process Hyprland spawned holds an inherited copy of
# the pipe. So this process starts the real bridge in its own session on the
# same stdin and exits at once: pclose() then has nothing to wait for (#2179).
set -u
bin=$1 runtime=$2
pidfile=$runtime/shortcut-bridge.pid
mkdir -p "$runtime"
# Two quick reloads must not both read the same old pid.
exec 9> "$runtime/shortcut-bridge.lock"
flock 9

# A bridge is a Superwhisper binary (any generation, or this one) whose
# arguments include exactly `shortcut-bridge`: never a substring match.
is_bridge() {
  local -a argv
  mapfile -d '' -t argv < "/proc/$1/cmdline" 2> /dev/null || return 1
  local a found=
  for a in "${argv[@]:1}"; do [[ $a == shortcut-bridge ]] && found=1; done
  [[ -n $found ]] || return 1
  for a in "$(readlink "/proc/$1/exe" 2> /dev/null)" "${argv[@]}"; do
    [[ $a == "$bin" || $a == */share/superwhisper/app/bin/superwhisper ]] && return 0
  done
  return 1
}

# The previous bridge reads a pipe Hyprland has already closed. It blocks
# SIGTERM, so KILL.
if old=$(cat "$pidfile" 2> /dev/null) && is_bridge "$old"; then
  kill -KILL "$old" 2> /dev/null || true
fi

# Not the process group leader, so setsid execs in place and $! is the bridge.
# The explicit <&0 keeps the pipe: bash gives async commands /dev/null otherwise.
setsid "$bin" shortcut-bridge <&0 9>&- &
echo "$!" > "$pidfile"
