---
status: approved
issue: 2272
author: x
---

# Intent: a host that enables uwsm builds again on edge

## Problem

Edge 3b4e5d24 carries Omarchy quattro's native systemd user session (#2258).
The omarchy package installs that session's units through `systemd.packages`,
including `app-graphical.slice`. uwsm 0.27.2 ships a unit with the same name.
A host that turns uwsm on in its own configuration (`programs.uwsm.enable`,
or Hyprland's `withUWSM`) puts both packages in `systemd.packages`. NixOS
links every package's user units into one directory, so the build of
`user-units` fails with `ln: … app-graphical.slice: File exists`. p620 and
razer both fail this way. Running systems are untouched, because nothing
switches.

The two files differ. Omarchy's stops the slice at
`omarchy-session-shutdown.target`, and uwsm's at
`wayland-session-shutdown.target`. Whichever slice survives, the session
that owns the other shutdown target would leave its apps running at logout.

`checks.coexistence` has a `hyprland-own-uwsm` fixture for exactly this
host, and it was green. It asserts on evaluated options and never builds
`user-units`, so it could not see a collision between two files (§1, §14).

## Proposed outcome

- **O1.** A configuration that enables uwsm beside nixarchy's native session
  builds its system, `user-units` included, on edge.
- **O2.** On such a host, `app-graphical.slice` stops at logout from either
  session: the omarchy session's shutdown target and uwsm's both stop it.
- **O3.** A configuration without uwsm keeps today's slice, unchanged.
- **O4.** `checks.coexistence` builds the user units of the
  `hyprland-own-uwsm` fixture, and fails when the two slices collide.
- **O5.** p620 and razer deploy on the fixed edge.

## Affected users and systems

- Edge users whose own configuration enables uwsm, p620 and razer among them.
- `main` is not affected: the native session is edge-only.
- `data/etc-overlay.nix` and the omarchy package's session units, the
  coexistence check, and the native session's VM subtest in `tests/session.nix`.

## Constraints

- Mode A: a host that does not enable uwsm must see no change (O3).
- An edge carry is checked under both pins (§8). The fix must hold under
  `main`'s tag pin, which has no session manifest.
- Do not disable or override the user's uwsm: they turned it on.
- Builds follow the §6 tiers. Deploying p620 needs the queue check and a bus
  announcement first.

## Open questions

None.
