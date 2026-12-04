---
status: approved
issue: 2113
author: x
---

# Intent: Remove installed web apps from the launcher

## Problem

A web app shipped by Nixarchy can stay in the launcher after a user
removes it and runs `nixarchy apply`. The reported remove-all command
clears user-local launchers while system launchers remain discoverable.
Issue #2096 fixed duplicate rows, so it should be possible to remove the
single remaining row through a supported workflow.

## Proposed outcome

The user can remove a web app installed through Nixarchy, apply the
change when it affects their declarative selection, and see the launcher
row disappear. The workflow explains the treatment of system-managed
and user-installed entries and can be repeated without surprises.

## Affected users and systems

Nixarchy users with default or custom web apps, the quick launcher and
application removal menu, the Omarchy web-app commands and the NixOS
app selection.

## Constraints

Preserve explicit user selections, browser data, unrelated desktop
entries, and the duplicate-visibility behavior fixed in #2096. Use the
existing NixOS configuration path for system-managed entries. Keep
failure messages actionable if user configuration cannot be changed.

## Open questions

None. The spec will record which removal entry points own each kind of
launcher after tracing the packaged commands.
