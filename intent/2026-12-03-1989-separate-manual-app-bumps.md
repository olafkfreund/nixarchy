---
status: approved
issue: 1989
author: "x"
---

# Keep automatic app bumps moving during manual review

## Problem

The pinned-app updater holds the entire protected updater branch while an open
draft awaits manual validation. It also batches manual-only apps with apps
that have an automated probe. Either case stops an otherwise eligible bump
from reaching auto-merge. The December 3 run left #2073 in draft with manual
results for Folio and Local AI, so later runs hold that PR.

## Proposed outcome

An app that needs manual review remains visible in a draft and can be resolved
independently of an eligible app bump. Ordinary schedules and genuine watchdog
catch-ups can publish and auto-merge a verified bump while those manual items
remain open. The existing protected branch still holds its exact tested head
while an automatically eligible candidate is pending.

## Affected users and systems

Scheduled and watchdog-triggered pinned-app updates, hosted launch checks,
the updater GitHub App, and maintainers reviewing manual-only bumps.

## Constraints

Keep the scope, exact-head, required-check, and sole-writer guarantees of
#1989. Never arm a manual, failed, missing, stale, or incomplete candidate.
Keep manual and failed updates visible. Preserve #2073 and its evidence.
Verify the two real production trigger paths before reconciling #1941.

## Open questions

None.

[December 3 run](https://github.com/olafkfreund/nixarchy/actions/runs/47040234145)
· [Draft #2073](https://github.com/olafkfreund/nixarchy/pull/2073)
