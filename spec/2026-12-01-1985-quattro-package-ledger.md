---
status: approved
issue: 1985
intent: intent/2026-12-01-1985-quattro-package-ledger.md
---

# Restore the Omarchy edge update

## Design

Classify `aurora-bless` in `data/omarchy-packages.nix` after comparing its upstream use with `asahi-bless`. Keep the old entry for supported pins that still use it. Re-run the normal edge advance.

## Alternatives rejected

Dropping a classification without checking stable can break its pin. Disabling the ledger would hide future upstream package changes.

## Risks

The upstream change may be more than a rename. Check both install lists.

## Verification

Reproduce the `5a0f266` ledger failure, then build the ledger for stable and the latest edge candidate. Close the issue once a green edge revision is published.
