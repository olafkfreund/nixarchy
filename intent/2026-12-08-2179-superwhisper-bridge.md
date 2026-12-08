---
status: approved
issue: 2179
author: x
---

# Intent: Superwhisper's shortcut bridge must not freeze Hyprland on reload

## Problem

Superwhisper writes Lua that starts `run.sh shortcut-bridge` with `io.popen(..., 'w')`
inside Hyprland. On a config reload, Hyprland's `pclose()` waits for that process on
its main thread. The bridge exits only on EOF, and EOF never comes, because every
process Hyprland has spawned since then inherited the pipe's write end. The desktop
freezes until the bridge is killed by hand.

`omarchy-remove-dictation-superwhisper` makes it worse in three ways:
- it reloads while the bridge is alive;
- it leaves Superwhisper's BEGIN/END block in `bindings.lua`;
- without a polkit agent (over SSH) the rebuild fails under `set -e` after the
  app was already disabled.

## Proposed outcome

- A Hyprland reload never waits on the bridge, and shortcuts keep working.
- Removing Superwhisper leaves no block behind and never freezes the session.
- A failed removal rebuild changes nothing beyond the app selection and says how to finish.

## Affected users and systems

Users with `apps.superwhisper` enabled on Hyprland; razer and p620 if enabled.

## Constraints

Superwhisper is closed source and rewrites its Lua itself, so the fix cannot edit
that Lua. Mode A: nothing changes for users without the app.

## Open questions

None (owner preapproved).
