{ pkgs, package }:
# #2284: Hyprland before hyprwm/Hyprland#17029 keeps the child ends of
# Xwayland's socketpairs open in the compositor, so an Xwayland crash never
# reaches EOF and the next X11 clipboard write wedges the session. No VM here
# crashes Xwayland, so this reads the source the installed compositor is built
# from, after its patches, without compiling it.
pkgs.runCommand "nixarchy-hyprland-xwayland-fd" { } ''
  f=${pkgs.srcOnly package}/src/xwayland/Server.cpp
  if ! grep -q 'm_xwmFDs\[1\]\.reset()' "$f" || ! grep -q 'm_waylandFDs\[1\]\.reset()' "$f"; then
    echo "the installed Hyprland keeps Xwayland's child sockets open: an Xwayland crash freezes the desktop (#2284)" >&2
    exit 1
  fi
  touch $out
''
