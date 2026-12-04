---
status: approved
issue: 2124
spec: spec/2026-12-04-2124-profile-webapp-removal.md
coders:
  2: "codex — independent regression fixture follows the agreed command behavior"
tiers:
  1: "standard — shared launcher discovery and a user-local marker"
  2: "standard — packaged command coverage and profile precedence"
  3: "light — exact stable and Edge verification"
reviewers:
  - "claude — check the plan and diff against the existing launcher precedence"
  - "agy — independently review the packaged behavior after implementation"
files:
  - pkgs/omarchy/2096-launcher-aliases.sh
  - pkgs/omarchy/2113-webapp-remove.patch
  - tests/provision-launchers.nix
  - plan/2026-12-04-2124-profile-webapp-removal.md
dependencies: []
---

# Plan: Remove web apps supplied by a desktop profile

The shipped stable and Edge removers already hide packaged web apps.
The new path hides an effective profile web app under its actual desktop
ID through an atomic user marker. Profile sources and existing user
entries remain intact.

## Steps

1. In `pkgs/omarchy/2096-launcher-aliases.sh` near the existing desktop
   data home and marker helpers, enumerate effective desktop IDs across
   the launcher roots. Keep first-source precedence, deterministic
   nested ID flattening and no writes to profile entries. Let a native,
   hidden or managed higher-priority entry block lower sources. Extract
   existing no-overwrite marker publication so bundled cleanup and
   profile hiding share it. In `pkgs/omarchy/2113-webapp-remove.patch`,
   use profile results in the menu/single and default bulk commands,
   keep exact stock behavior, and pass the selected ID from Quick
   Launcher. Match a real raw profile ID before falling back to a
   bundled raw alias. Preserve explicit-directory bulk and local
   icon cleanup. Verify with `bash -n`, a zero-fuzz patch application
   and the existing packaged checks.
   Deps: none.
   Traps: A profile symlink is readable for discovery, while local
   removal still rejects managed links. A marker never replaces a
   different file or a dangling link. Keep path discovery NUL-safe.
2. In `tests/provision-launchers.nix` around the shipped menu and
   Quick Launcher checks, reproduce removal after deleting a user copy
   of a profile web app. Cover a profile symlink and nested ID, an
   earlier native or managed entry with the same ID, a raw profile
   name matching a bundled alias, and default bulk. Exercise the
   actual menu guard and Quick Launcher child program. Preserve source
   bytes, links, icons, other accounts and explicit bulk isolation.
   Verify the first case fails on the old package and passes with step 1.
   Deps: none to write the fixture; step 1 for the passing run.
   Traps: Use an isolated effective XDG data directory and exact
   package PATH. Assert the marker and launcher scan, not just exit 0.
3. Run `nix build --no-link .#checks.x86_64-linux.provision-launchers`
   for stable RC3 and the retained Edge pin in separate trees. Run
   formatter/syntax and the launcher-dependent checks that current CI
   assigns. Review the exact diff and report both runtime results.
   Deps: 1, 2.
   Traps: Stage or commit new files before flake evaluation. Code patch
   must apply with zero fuzz on both pins. Use exact released inputs.

## Tests

The existing fixture keeps the stock-only and explicit-directory
regressions. The new fixture fails on an absent marker or a visible
profile ID, then passes without changing the provider's file.

## Rollback

Revert the package and fixture change. Existing user markers retain
their meaning and can still be cleared through the normal launcher path.

## Deviations

None yet.

## Evidence

- 1: Isolated packaged baseline at Edge c82aef5 writes the bundled
  YouTube marker, while Quick Launcher reports the missing profile
  entry and its menu and bulk paths skip it.
