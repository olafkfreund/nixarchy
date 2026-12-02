---
status: approved
issue: 1962
spec: spec/2026-12-01-1962-nightly-update-blockers.md
coders:
  1: codex # Rebase the shared agent patch against rc2
  2: codex # Classify candidate-specific menu, package and migration rows
  3: codex # Verify the Home Manager input change against its actual consumers
reviewers:
  - claude # Independent review of the Codex manager’s draft
  - claude # Fresh review of the Codex worker diff
files:
  - flake.nix
  - flake.lock
  - pkgs/omarchy/1625-no-mise-edge.patch
  - data/apps.nix
  - data/menu-exceptions.nix
  - README.md
  - docs/index.md
  - docs/llms.txt
  - docs/manual/ai.md
  - docs/manual/getting-started.md
  - docs/manual/other-channels.md
  - installer/README.md
  - data/omarchy-packages.nix
  - data/bin-ledger.nix
  - data/user-migrations.nix
  - plan/2026-12-01-1962-nightly-update-blockers.md
dependencies:
  - flake.nix
  - flake.lock
---

# Plan — Clear the current nightly update blockers

## Dependencies

Refresh #2017 on current `main` using an isolated candidate branch. Preserve the automation branch and its issue relationship. Handle the Home Manager pin in a separate PR. The manual-only app candidate stays in its App-owned #2019 lane.

## Steps

1. Reproduce the rejected `bin/omarchy-agent` hunk at the exact #2017 rc2 source. `isEdge` is true for rc2. Confirm `hasAccountDispatch` in rc2’s `default/bash/init` and rebase the selected patch while retaining title handling, `@omarchyDispatch@`, and the existing real-PATH substitution in `pkgs/omarchy/default.nix`.

2. Run `.github/scripts/check-menu-mapping.py` against exact rc2 and classify confirmed rows in `data/apps.nix` or `data/menu-exceptions.nix`. Cover actual changes to package, binary or migration ledgers. Update only counts derived by `.github/scripts/readme-counts.sh --fix` from the built candidate. Build `omarchy` and `patched-files` at rc2 and at the retained edge pin using the repo’s detached edge scratch tree method. Then run the stable publish gates from `.github/workflows/omarchy.yml` and preserve release-candidate status while any fail.

3. Restore the upstream Home Manager URL in `flake.nix`, update only that input in `flake.lock`, and read `release.json` from the resolved input to check 27.05. Build `reference-toplevel` or `vm-toplevel` and `config-warnings` which use the input. Capture any mismatch caught by the latter and keep the carry if compatibility fails.

4. Use fresh `nightly.yml` findings and publication evidence to reconcile #1962. Let the rolling issue close when the report has no remaining work.

## Tests

Run exact candidate checks locally before push by CI tier. Save the old patch and inventory failures, rerun them after the fixes, and run the generated PR checks. Verify the Home Manager warning check against the input that actually changed.

## Rollback

Revert the rc2 and Home Manager changes independently. Keep the last known-good stable pin if either regresses.

## Deviations

- **Step 1:** The Codex patch handoff timed out. The manager reused the
  published edge dispatch rewrite and cover-aware power patch in
  `pkgs/omarchy/default.nix` and `pkgs/omarchy/1659-system-authorise-first-cover.patch`.
  The candidate carries the reviewed edge Plymouth hash and reuses edge's
  name detection in `pkgs/omarchy/greetd-script-ports.sh` to port both the
  old login-theme commands and their rc2 splash-theme replacements.
- **Step 2:** Reuse the released edge guards for the Arch edition switch and
  browser prewarming, and its migration ports and tests in
  `pkgs/omarchy/user-migrations.nix`, `tests/user-migrations/run`, and
  `tests/home-links-quattro.nix`. Give `tests/user-migrations.nix` the
  same `flock` dependency as the packaged runtime. Record newly tracked commands in
  `data/user-migration-commands.nix`. The count generator also updates
  `docs/manual/other-packages.md` and `docs/manual/the-iso.md`.
  Carry edge's two reviewed fallback exceptions into `tests/session.nix`.
  Keep each dock pin on its own line and quote desktop IDs when the
  session fixture injects and restores pins, including `Game Vibes`.
- **Step 2 generated checks:** Reuse the published edge menu decisions
  and Ladybird guidance in `modules/apps.nix`, `data/menu-actions.nix`,
  `tests/menu-actions.nix`, and `tests/app-selection.nix`. Classify the four actual rc2 additions in
  `data/etc-overlay.nix` without shipping the Arch host settings.
