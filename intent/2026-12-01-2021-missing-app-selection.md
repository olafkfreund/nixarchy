---
status: approved
issue: 2021
author: x
---

# Intent: Recover a missing app selection file

## Problem

Selecting OpenCode from the desktop menu can fail because the user's
`nixarchy/apps.nix` file is missing. The notification tells the user to log in
again to create it. The current seed runs during Home Manager activation, so a
new desktop session can repeat the same error. The reporter reproduced that
loop. The reason their file was initially absent remains unknown.

## Proposed outcome

Selecting a valid curated app succeeds when the per-user selection is
genuinely absent and the system's app template is available. If the selection
cannot be recovered, the notification identifies the prerequisite and tells
the user how to restore it. The desktop action keeps preparing the selection
for the user's normal NixOS apply step.

## Affected users and systems

Nixarchy desktop users who invoke a curated app from the launcher or app
menu with a missing selection in their active XDG configuration directory.
OpenCode is the reported example. Users with a custom configuration directory
must get the right path and recovery behavior.

## Constraints

Preserve existing selections, explicit settings, ownership, and linked files.
Reject invalid app IDs before creating or changing user configuration. Keep
the current writer lock and atomic write guarantees when concurrent selections
target the same file. Cover recovery and the actionable error with a test that
can distinguish an absent selection from an existing one.

## Open questions

None for the scope. Record any evidence about the initial absence if the
reporter supplies their install method or configuration paths.
