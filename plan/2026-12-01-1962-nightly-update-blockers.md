---
status: draft
issue: 1962
spec: spec/2026-12-01-1962-nightly-update-blockers.md
coders:
  1: codex # Verify the existing entry point and make the scoped first edit
  2: codex # Carry the behavior through its normal entry points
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
  - plan/2026-12-01-1962-nightly-update-blockers.md
dependencies:
  - flake.nix
  - flake.lock
---

# Plan — Clear the current nightly update blockers

## Steps

1. Record the failing rc2 candidate and exact source pin from #2017. Reproduce the rejected `bin/omarchy-agent` hunk. Check `isEdge` and `hasAccountDispatch` in `pkgs/omarchy/default.nix`, then rebase the selected hunk without dropping upstream title handling or the `@omarchyDispatch@` substitution.

2. Run `.github/scripts/check-menu-mapping.py` on the exact rc2 sources. Classify the remaining rows in `data/apps.nix` or `data/menu-exceptions.nix` using their intended action. Re-run the package, `patched-files`, menu, and count checks for rc2 and the retained edge pin. Move #2017 through its existing stable update gates.

3. In a separate commit or PR, restore the upstream Home Manager URL in `flake.nix` and update only that input in `flake.lock`. Verify its source reports release 27.05, evaluate the reference host, and run `checks.x86_64-linux.stable-eval`. Keep #2019 under its existing App-owned publisher and preserve manual launch evidence for its tested commit.

4. After the workflow passes, compare its fresh report with #1962. Close the report only when the nightly has no outstanding findings.

## Tests

Capture the rejected patch and missing menu rows first. Build the stable candidate plus `patched-files`, verify menu coverage and derived counts, and check Home Manager and reference evaluations.

## Rollback

Revert the rc2 and Home Manager changes independently. Keep the last known-good stable pin if either regresses.

## Deviations

None yet.
