---
status: draft
issue: 2096
spec: spec/2026-12-03-2096-launcher-duplicates.md
tiers:
  1: "standard — XDG discovery and effective app aliases need compatibility fixtures"
  2: "standard — shipped refresh and launcher scan need a fail-first regression"
coders:
  1: codex # Source paths and alias behavior can be implemented independently of verification.
reviewers:
  - claude # Review the exact XDG precedence and compatibility scope.
  - claude (diff) # Compare the shipped change and the failing regression.
files:
  - pkgs/omarchy/default.nix
  - pkgs/omarchy/nix-bin/omarchy-refresh-applications
  - pkgs/omarchy/2096-launcher-aliases.sh
  - tests/provision-launchers.nix
  - plan/2026-12-03-2096-launcher-duplicates.md
dependencies: []
---

# Plan: Use one canonical launcher for each packaged app

Both exact RC3 and held Edge use `shell/services/desktop-entries.sh` to report hidden entries to the shared AppLibrary. The system package uses `omarchy-<original ID>` for unprefixed stock entries, with a few existing native exceptions. Preserve those IDs for dock and MIME callers.

## Steps

1. In `pkgs/omarchy/nix-bin/omarchy-refresh-applications`, use `XDG_DATA_HOME` with its existing home default. For each stock source, skip the original user alias when the same canonical packaged entry is available through the existing desktop data search paths. Keep the current non-clobber behavior, Alacritty compatibility and standalone fallback. In `pkgs/omarchy/default.nix`, patch the packaged `shell/services/desktop-entries.sh` at its existing collection loop and before its awk pass. Track exact effective IDs with the already-collected files, use redirected data home and permit regular-file targets at read-only symlinks so handled desktop metadata respects XDG precedence. Add `2096-launcher-aliases.sh` only as the scan's alias classifier. Emit the existing `hidden<TAB><id>` record for an exact stock user copy with an available canonical replacement, excluding links and differently named or modified copies. Iterate bundled source names, not display labels. The classifier only reads files. Do not hide a lower-priority native action when the user alias is absent. Deps: none. Traps: old copies are not proof of ownership, user-selected same-name apps have separate actions, and scanner output is a shared protocol.

2. Extend `tests/provision-launchers.nix` to exercise the packaged refresh and the exact scanner. Test redirected XDG home, relative or absent data dirs, valid same-ID user desktop precedence, an actual packaged canonical YouTube desktop, a pristine legacy alias, an edited alias, a user-managed symlink to the same stock content, and distinct native/terminal IDs. Prove the canonical ID remains present and the alias remains unchanged on disk. Confirm that no duplicate is created on a clean installed profile, standalone fallback still creates the required entry, and repeated refresh is quiet. Break the skip and classifier independently and require both regressions to fail before restoring them. Build the exact package and provision fixture on RC3 and held Edge, then the generated checks and hosted session on the release head. Deps: 1. Traps: no name-based comparison or deletion, and the install check must not be replaced by a standalone script test.

## Rollback

Revert the classifier and refresh change together. Existing aliases and managed files remain on disk and will be visible again under the previous scan rules.

## Evidence

- 1: The packaged RC3 AppLibrary scanner and retained Edge scanner both expose the same hidden-entry protocol and collection anchor.
- 2 red: An isolated AppSearch probe on the current package found both YouTube desktop IDs. The existing provisioning test also requires the duplicate raw file on a clean home.
