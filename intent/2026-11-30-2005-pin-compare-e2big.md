---
status: approved
issue: 2005
author: x
---

# Intent: the pin proposal survives a large compare reply

## Problem

flake-update.yml's pin-proposal job passes the whole GitHub compare reply to jq
as one argument. Over 128 KiB that fails with E2BIG, and the job has failed on
2026-11-29 and 2026-11-30, so no pin proposal can open.

## Proposed outcome

The job reads any size of reply, and tests/pin-fix.nix fails if the reply goes
back into an argument.

## Affected users and systems

The scheduled flake-update workflow on hosted runners.

## Constraints

Verdicts stay the same: an unreadable comparison is still skipped. Approved
under the owner standing pre-approval of all intents, specs and plans
(2026-11-29).

## Open questions

None.
