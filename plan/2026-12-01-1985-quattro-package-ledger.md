---
status: draft
issue: 1985
spec: spec/2026-12-01-1985-quattro-package-ledger.md
coders:
  1: codex # Verify the existing entry point and make the scoped first edit
  2: codex # Carry the behavior through its normal entry points
reviewers:
  - claude # Independent review of the Codex manager’s draft
  - claude # Fresh review of the Codex worker diff
files:
  - data/omarchy-packages.nix
  - plan/2026-12-01-1985-quattro-package-ledger.md
dependencies: []
---

# Plan — Restore the Omarchy edge update

## Steps

1. Use the latest held candidate and published edge revision from #1985. Reproduce the issue’s package-ledger diagnostic for `5a0f266` and check the stable and latest edge lists and uses of `aurora-bless` and `asahi-bless`.

2. Classify `aurora-bless` in `data/omarchy-packages.nix` consistently with its actual Asahi bootstrap role. Keep `asahi-bless` while a supported pin lists it. Build `checks.x86_64-linux.omarchy-package-ledger` at each pin and verify either missing classification fails the check.

3. Pass the normal edge workflow at the intended revision. Confirm its published edge pin advanced before closing #1985.

## Tests

Build the stable and edge package-ledger checks and inspect the edge workflow’s final green publication.

## Rollback

Revert the ledger edit. The previous good edge revision remains the fallback.

## Deviations

None yet.
