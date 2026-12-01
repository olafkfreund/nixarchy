---
status: approved
issue: 1962
intent: intent/2026-12-01-1962-nightly-update-blockers.md
---

# Clear the current nightly update blockers

## Design

Refresh the rc2 draft on current `main`. Select the patch from the actual `isEdge` and `hasAccountDispatch` values. Rebase the rejected hunk while preserving upstream’s title handling and Nix dispatch PATH. Verify the menu rows against the same candidate and classify any missing entries. Restore the upstream Home Manager input in an independent change once its release metadata and evaluation agree. Keep the existing app-bump PR in its own lane.

## Alternatives rejected

Combining the release and Home Manager updates makes either harder to test and revert.

## Risks

The agent patch is shared across supported pins. Home Manager and nixpkgs need compatible release metadata.

## Verification

Run the Omarchy package, patch, and menu checks at rc2 and the retained edge pin. Evaluate the reference configuration after changing only Home Manager. Reconcile the nightly issue against fresh runs.
