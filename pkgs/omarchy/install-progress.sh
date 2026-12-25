#!/usr/bin/env bash

# omarchy:summary=Show what an install needs on NixOS, in a window that can be read
# omarchy:args=[--foreground] [--quiet] [--open <desktop-id>] [--] <display-name> <command> [args...]
# omarchy:hidden=true

# Upstream follows pacman from a notification. Here an install names the option
# to enable, so it needs a terminal the person can read (#2281).
foreground=false quiet=false
[[ ${1:-} == "--foreground" ]] && { foreground=true; shift; }
[[ ${1:-} == "--quiet" ]] && { quiet=true; shift; }
if [[ ${1:-} == "--open" ]]; then shift; shift; fi
[[ ${1:-} == "--" ]] && shift

if (( $# < 2 )) || [[ -z $1 || -z $2 ]]; then
  echo "Usage: omarchy-install-progress [--open <desktop-id>] [--] <display-name> <command> [args...]" >&2
  exit 2
fi
shift

# --quiet callers show the output themselves; a terminal already does.
if [[ $quiet == "true" || -t 1 ]]; then
  exec "$@"
fi

printf -v command '%q ' "$@"
if [[ $foreground == "true" ]]; then
  omarchy-launch-floating-terminal-with-presentation "${command% }"
  # Nothing was installed, so the caller must not go on to open it.
  exit 1
fi
exec omarchy-launch-floating-terminal-with-presentation "${command% }"
