{ pkgs, lock }:
# #2284: Hyprland before hyprwm/Hyprland#17029 (d497c66, merged 2026-11-19) keeps
# the child ends of Xwayland's socketpairs open in the compositor, so an
# Xwayland crash never reaches EOF and the next X11 clipboard write wedges the
# whole session. No VM here crashes Xwayland, so this pins the one thing that
# can be read offline: the locked Hyprland commit is not older than the fix.
# shortcut: a commit date is a proxy for "contains the fix"; it holds because
# the input tracks hyprwm's main branch, and cannot see a pin to another branch.
pkgs.runCommand "nixarchy-hyprland-xwayland-fd" { nativeBuildInputs = [ pkgs.jq ]; } ''
  fix=1795106230 # 2026-11-19T16:37:10Z, d497c666c1cf
  have=$(jq -r '.nodes.hyprland.locked.lastModified' ${lock})
  echo "locked hyprland lastModified=$have, fix merged at $fix"
  [ "$have" -ge "$fix" ] || {
    echo "flake.lock pins Hyprland from before #17029: an Xwayland crash freezes the desktop (#2284)" >&2
    exit 1
  }
  touch $out
''
