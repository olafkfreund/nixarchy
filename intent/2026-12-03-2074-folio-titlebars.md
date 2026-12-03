---
status: approved
issue: 2074
author: x
---

# Intent: Refresh Folio and the titlebars plugin

## Problem

The review on the verified RC3 main found Folio 0.8.2 and Titlebars 0.7.4 newer than the installed package versions.

## Proposed outcome

Ship those two upstream releases, keep Folio's real launcher working, and confirm the plugin loads against the Hyprland package Nixarchy ships.

## Affected users and systems

Users of the Folio file manager and Omarchy's floating workspace mode. Nightly package reporting.

## Constraints

Use the upstream release tags and content hashes. Preserve Folio's plugin and D-Bus locations and the titlebars plugin's ABI and installed file path. Do package and disposable launch checks before merging.

## Open questions

None.
