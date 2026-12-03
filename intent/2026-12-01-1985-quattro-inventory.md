---
status: approved
issue: 1985
author: x
---

# Clear the Quattro package and migration checks

## Problem

Omarchy Quattro replaces `asahi-bless` with `aurora-bless` in its Apple Silicon install list. Nixarchy checks every shipped Omarchy package list on x86_64. Its ledger expects the old name and has no decision for the new one. That failure held Quattro at the last good pin. [Upstream package-list change](https://github.com/omacom/omarchy/commit/f03edf86) · [Edge verification](https://github.com/olafkfreund/nixarchy/actions/runs/46611727726)

Newer Quattro revision `8d1feb9b57303c0de171f20b5880fe45fe627fd1` also adds two unclassified user migrations. They update titlebar icons in the Foot and Activity Monitor launchers. The upstream writes can follow symlinks in the user's applications directory. [Foot migration](https://github.com/omacom/omarchy/blob/8d1feb9b57303c0de171f20b5880fe45fe627fd1/migrations/1796121281.sh) · [Activity Monitor migration](https://github.com/omacom/omarchy/blob/8d1feb9b57303c0de171f20b5880fe45fe627fd1/migrations/1796123140.sh)

## Proposed outcome

The package and migration ledgers cover the candidate and the supported main and fallback inventories. The launcher updates preserve managed links and user customizations. The ordinary Edge workflow can verify and publish the Quattro candidate when all checks pass. [Issue #1985](https://github.com/olafkfreund/nixarchy/issues/1985)

## Affected users and systems

Edge subscribers, especially users with managed or customized desktop launchers. The package rename applies to Omarchy's Apple Silicon installation path.

## Constraints

- Preserve Nixarchy’s current supported platform and boot behavior.
- Check the current Quattro, main tag, and last-good fallback inventories.
- Verify migration behavior with managed links, customized launchers, and the launchers eligible for the icon update.
- Require Edge verification and its promotion artifact before fleet rollout.

## Open questions

None.
