---
status: approved
issue: 1962
author: olafkfreund
---

# Clear the current nightly update blockers

## Problem

The rolling nightly report still flags the stable Omarchy rc2 build and a Home Manager fork that was pinned pending upstream’s 27.05 preparation. The rc2 build log points to a rejected `omarchy-agent` patch, and the menu inventory also reports unmapped rows.

## Proposed outcome

Build and check the current stable Omarchy release candidate, and return Home Manager to its upstream branch once the version and host evaluations agree. Use each result to reconcile the nightly report.

## Affected users and systems

The stable Omarchy update draft, the Home Manager input, and the nightly update report.

## Constraints

Keep each update independently verifiable. Keep the rolling issue open while it still tracks outstanding checks or updates.

## Open questions

None.
