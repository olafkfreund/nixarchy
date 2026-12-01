---
status: draft
issue: 1985
author: olafkfreund
---

# Restore Quattro integration and notification builds on edge

## Problem

The package-ledger fix for #1985 is on `main`. The current Quattro revision,
`2e7816829b015f6fdde1d4a683b14552a560673d`, fails earlier in the Omarchy
build. In an isolated copy of published edge merged with current `main`, hunk
4 of `pkgs/omarchy/903-notification-delegate.patch` failed in
`shell/plugins/notifications/Service.qml`. Upstream commit `08e42f4f` added an
urgency-timer reset inside the function the patch matches.

After rc2 merged, simulating the scheduled edge merge against `main` at
`2a2afa9a` also reported conflicts in `README.md`, `data/apps.nix`,
`data/menu-exceptions.nix`, `data/user-migrations.nix`,
`pkgs/omarchy/default.nix`, and `tests/session.nix`. The workflow's automatic
README resolution only applies when README is the sole conflict. The next
run would therefore stop before it could try the current Quattro package.

## Proposed outcome

Published edge can absorb current `main` while preserving stable and edge
behavior. The package builds on the current Quattro revision while notification
activation still works for Nixi's delegated live rows. On pins that have
upstream's urgency-timer reset, activating a notification still resets it.
The stable pin and published edge fallback keep their existing behavior.

## Affected users and systems

Nixarchy edge users, desktop notification activation, and the scheduled
Omarchy edge build. Stable and fallback packages are regression checks.

## Constraints

Use the existing edge merge and publication workflow, preserving its
fast-forward history. Keep zero-fuzz patch checks and test all three pins.
Verify both notification behavior and the remaining publication checks.
Leave the published fallback in place until the edge workflow verifies and
publishes the candidate.

## Open questions

None.
