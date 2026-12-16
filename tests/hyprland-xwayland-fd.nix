{ pkgs, package }:
# #2284: Hyprland before hyprwm/Hyprland#17029 keeps the child ends of
# Xwayland's socketpairs open in the compositor, so an Xwayland crash never
# reaches EOF and the next X11 clipboard write wedges the session. No VM here
# crashes Xwayland, so this reads the source the installed compositor is built
# from, after its patches, without compiling it. Both resets must sit on the
# parent's path: after the forked child's _exit(0), before start() returns.
pkgs.runCommand "nixarchy-hyprland-xwayland-fd" { } ''
  awk '/bool CXWaylandServer::start\(\)/,/^}/' ${pkgs.srcOnly package}/src/xwayland/Server.cpp > start.cpp
  # stdenv sets pipefail: no match must read as an empty line number, not abort.
  line() { grep -nF "$1" start.cpp | tail -1 | cut -d: -f1 || true; }
  exit_at=$(line '_exit(0);') ret=$(line 'return true;')
  for fd in 'm_waylandFDs[1].reset();' 'm_xwmFDs[1].reset();'; do
    at=$(line "$fd")
    if [ -z "$at" ] || [ -z "$exit_at" ] || [ -z "$ret" ] || [ "$at" -le "$exit_at" ] || [ "$at" -ge "$ret" ]; then
      echo "the installed Hyprland does not run $fd in the compositor after forking Xwayland: an Xwayland crash freezes the desktop (#2284)" >&2
      exit 1
    fi
  done
  touch $out
''
