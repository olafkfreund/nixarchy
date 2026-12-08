---
status: approved
issue: 2170
intent: intent/2026-12-08-2170-rename-previous-filename.md
---

# Spec: a rename counts its old path

## Design

Both `gh api` calls in `.github/scripts/pr-touches-build.sh` (the push compare and the pull-request file list) change their `--jq` from `.filename` to `.filename, (.previous_filename // empty)`. Every later step reads the list unchanged, so the old path is judged by the same denylist.

## Alternatives rejected

- Treat every rename as relevant: a docs-only rename would then run a 26-46 minute install for nothing.
- A separate rename pass: two places to keep in step with the denylist.

## Risks

A rename out of an excluded path into another excluded path stays a skip, which is correct. None on any host.

## Verification

`checks.install-gate` drives both gh paths through a stub `gh` that applies the script's own `--jq` to a fixture: a pull request and a push moving `modules/nixos.nix` to `docs/` answer `true`, and a rename inside `docs/` answers `false`. Reverting the script turns both rename cases red.
