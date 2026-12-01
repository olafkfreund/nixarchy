---
status: approved
issue: 1985
author: olafkfreund
---

# Restore the Omarchy edge update

## Problem

The edge updater is holding the previous pin. In candidate `5a0f266`, the package ledger flags `aurora-bless` as unclassified and `asahi-bless` as stale.

## Proposed outcome

Classify the current upstream package list, then show the failing ledger check and the normal edge gates pass for the candidate that advances edge.

## Affected users and systems

The Omarchy edge channel and hosts that follow it.

## Constraints

Preserve package intent and install behavior for the stable pin. Require the usual edge checks before publishing.

## Open questions

None.
