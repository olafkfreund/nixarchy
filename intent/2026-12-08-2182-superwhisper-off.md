---
status: approved
issue: 2182
author: x
---

# Intent: turning Superwhisper off cannot leave Hyprland starting its bridge

## Problem

After #2180, a host that turns `apps.superwhisper` off in config (rather than
through `omarchy-remove-dictation-superwhisper`) still freezes on a Hyprland
reload. Upstream's `dictation-backend.lua` runs `~/.config/superwhisper/shortcuts.lua`
whenever `defaults/dictation` says `superwhisper` and the wrapper is on PATH, and
the wrapper always is. That file starts the old, unpatched bridge by store path.
#2180's repair activation only exists while the app is on, and the seed puts a
deleted selection back as `superwhisper`. p620 froze this way on 2026-12-08.

## Proposed outcome

On a nixarchy-managed home with Superwhisper off and no `superwhisper` on PATH,
a switch leaves no way for a reload to start a Superwhisper bridge, ends a bridge
Hyprland is already waiting on, and keeps the user's file. Hosts with the app on
behave as today.

## Affected users and systems

Every nixarchy machine that ever had Superwhisper selected (upstream's default
selection) and has the app off. `modules/home.nix`, the removal script's users.

## Constraints

- Mode A and standalone Home Manager are untouched.
- No patch on upstream's loader; nothing deleted, only moved aside.
- A user's own `superwhisper` install is left alone.

## Open questions

None. Pre-approved by the owner (2026-12-08).
