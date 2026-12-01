---
status: approved
issue: 1985
spec: spec/2026-12-01-1985-quattro-package-ledger.md
coders:
  2: codex # Reconcile the two pin-specific package classifications
reviewers:
  - claude # Independent review of the Codex manager’s draft
  - claude # Fresh review of the Codex worker diff
files:
  - data/omarchy-packages.nix
  - plan/2026-12-01-1985-quattro-package-ledger.md
dependencies: []
---

# Plan — Restore the Omarchy edge update

## Dependencies

Apply through a normal PR to `main`. The next scheduled edge run consumes it. If another failure remains, keep #1985 open and record that next gate.

## Steps

1. Read #1985 and reproduce the `5a0f266` failure on a detached scratch worktree under `/mnt/data/vmtest`. Set both edge pin fields in `flake.nix` in that scratch tree and use `nix flake update omarchy` there. Leave the actual stable branch pin intact.

2. In `data/omarchy-packages.nix`, add `aurora-bless` as `edge = "only"` with the Apple Silicon exclusion once its role is confirmed. Set `retired = true` on `asahi-bless` so stable rc1 can still classify it and later Quattro pins can omit it. `edge = "absent"` would also drop it on stable rc1. Build `checks.x86_64-linux.omarchy-package-ledger` at both pins. Remove the new row from the scratch edge tree, capture its unclassified diagnostic, and restore it.

3. Build the stable and scratch edge packages before pushing. Use `env -u NIXPKGS_ALLOW_UNFREE` for the standard validation. Merge only after CI passes and confirm the next edge run publishes the intended revision before closing #1985.

## Tests

Keep the failing ledger output in the PR. Verify both pin-specific ledger and Omarchy package builds and confirm the published edge run.

## Rollback

Revert the ledger edit. The previous good edge revision remains the fallback.

## Deviations

None yet.
