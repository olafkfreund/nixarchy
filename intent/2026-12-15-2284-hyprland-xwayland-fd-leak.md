---
status: approved
issue: 2284
author: Ryan Mulligan
---

# Intent: Hyprland closes Xwayland's child socket FDs in the parent so an Xwayland crash cannot freeze the desktop

## Problem

Nixarchy pins `inputs.hyprland` at `v0.57.0` (`64bde62ee467d7fe56d15431e91eaa4bb47ddd14`, 2026-11-04), which predates upstream fix [hyprwm/Hyprland#17029](https://github.com/hyprwm/Hyprland/pull/17029) (`d497c666c1cf02cf40cb0a3e5258f591dded6ce4`, merged 2026-11-19).

In `CXWaylandServer::start()` (`src/xwayland/Server.cpp`), after `fork()`, the parent Hyprland process retains the child ends of both the Wayland and XWM socketpairs (`m_waylandFDs[1]` and `m_xwmFDs[1]`). When `Xwayland` crashes or exits unexpectedly, the retained XWM socket prevents the kernel from delivering EOF/peer closure to Hyprland's XWM side. Subsequent Wayland-to-X11 clipboard syncs or XWM writes (`xcb_flush()`) eventually fill the undrained socket buffer and block indefinitely on Hyprland's single-threaded main loop, freezing all native Wayland clients, input, IPC, clipboard (`wl-copy`), and DRM hotplug handling until a forced reboot.

This was observed on real hardware (Framework 13 AMD Ryzen AI with a Thunderbolt TS4 dock and external 4K displays): `Xwayland 24.1.15` crashed in `ProcXkbGetIndicatorMap`, and 44 minutes later taking a screenshot (`omasnap` → `wl-copy --type image/png`) triggered the `xcb_flush()` deadlock and wedged the entire desktop. The VM test suite does not kill or crash `Xwayland` mid-session, which is why the leaked FD stayed hidden.

## Proposed outcome

- **O1.** After `Hyprland` starts `Xwayland`, the parent `Hyprland` process no longer holds open the child ends of the Wayland or XWM socketpairs.
- **O2.** If `Xwayland` crashes or exits, Hyprland immediately observes peer closure on the XWM socket and recovers cleanly instead of deadlocking the compositor's main loop.

## Affected users and systems

- `modules/nixos.nix` and/or `flake.lock` (`inputs.hyprland`)
- Every Nixarchy host running Hyprland with `programs.hyprland.xwayland.enable = true` (the default)

## Constraints

- Mode A coexistence: users who override `programs.hyprland.package` with `lib.mkForce` remain unaffected.
- Both Omarchy pins (release and edge) must continue to build and pass Hyprland/plugin ABI compatibility checks (`hyprlandPlugins`, `xdg-desktop-portal-hyprland`, `omarchy-hyprland-titlebars`).
- Must include a check that fails against unpatched `v0.57.0` and passes with the fix.

## Open questions

1. Should Nixarchy backport the 3-line patch from `hyprwm/Hyprland#17029` onto the pinned `v0.57.0` Hyprland package, or bump `inputs.hyprland` past `d497c666c1cf02cf40cb0a3e5258f591dded6ce4` (and its matching plugin/portal pins)?
