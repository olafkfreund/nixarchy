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

1. In `pkgs/omarchy/2113-webapp-remove.patch`, extend the existing
   desktop entries scanner with an internal profile-web-app output.
   Reuse its root order, first-source precedence, nested ID flattening
   and Hidden/NoDisplay/desktop visibility rules. Follow resolved
   profile directory and file links only for this read-only discovery.
   The legacy home directory remains a local removal compatibility
   source. Use the batched scanner results in the menu guard, single
   removal and default bulk. In `pkgs/omarchy/2096-launcher-aliases.sh`,
   share existing no-overwrite marker publication and report inability
   to write it. Route exact package stock copies through the bundled
   cleanup. Match a real raw profile ID before the raw stock alias.
   Quick Launcher resolves nested profile IDs through the same scanner,
   passes the selected ID to its packaged sibling, and propagates
   failure if the selected profile ID does not have a written marker.
   Preserve the local basename compatibility path, the standalone
   missing-name behavior, explicit bulk and local icon cleanup.
   Verify with `bash -n`, zero-fuzz patch application and packaged checks.
   Deps: none.
   Traps: A profile symlink is readable for discovery, while local
   removal still rejects managed links. A marker never replaces a
   different file or a dangling link. Keep path discovery NUL-safe.
2. In `tests/provision-launchers.nix` around the shipped menu and
   Quick Launcher checks, reproduce removal after deleting a user copy
   of a profile web app. Cover symlinked application directories and
   desktop files, a nested ID, an earlier native or hidden entry with
   the same ID, a raw profile ID matching a bundled alias, and default
   bulk. Exercise the menu and actual Quick Launcher program, including
   strict failure for an unresolved profile ID. Preserve source bytes,
   links, icons, other accounts and explicit bulk isolation.
   The manager runs both the baseline red and fixed green builds.
   Deps: none to write the fixture; step 1 for the passing run.
   Traps: Use an isolated effective XDG data directory and exact
   package PATH. Assert the marker and launcher scan, not just exit 0.
3. Run `nix build --no-link .#checks.x86_64-linux.provision-launchers`
   for stable RC3 and the retained Edge pin in separate trees. Run
   `nix fmt -- --ci`, shell syntax, and the related
   `grep-q-pipefail`, `patched-files`, `bin-ledger` and `menu-actions`
   checks where exposed. Review the exact diff and report both results.
   Deps: 1, 2.
   Traps: Stage or commit new files before flake evaluation. Code patch
   must apply with zero fuzz on both pins. Use exact released inputs.

## Tests

The existing fixture keeps the stock-only and explicit-directory
regressions. The new fixture fails on an absent marker or a visible
profile ID, then passes without changing the provider's file.

## Rollback

Revert the package and fixture change. Existing user markers still hide
their entries. Deleting the matching user marker restores visibility.

## Deviations

The follow-up keeps a dangling launcher ID reserved, continues bulk
removal after reporting a profile write failure, and handles an
Omarchy web app invoked through `env`. The packaged fixture covers
the reserved link and the wrapped command.

## Evidence

- 1: Isolated packaged baseline at Edge c82aef5 writes the bundled
  YouTube marker, while Quick Launcher reports the missing profile
  entry and its menu and bulk paths skip it.
- 2: The old RC3 package failed `profile-quick-after` with a missing
  regular marker and a still-visible profile entry.
- 3: The first implementation at `ca9c0c12` passed the packaged
  launcher and four related checks on stable RC3 and Edge
  `3d91d15f`. The pinned formatter reported zero changes.

## Review triage

- Claude found gaps in nested routing, strict failure, symlinked
  directories, local basename compatibility, stock precedence,
  visibility, scan cost, marker errors and verification. The revised
  steps cover those cases. The review ended with `head_moved` because
  the manager recorded plan approval while it was running. The
  reviewer made no edits.
- Claude's diff review found an unguarded bulk marker error, missing
  dangling-link coverage and narrower handling of commands wrapped in
  `env`. The follow-up addresses all three. The reviewer also requested
  the build results that were still running at review time.
- agy diff review returned `timed_out` with no verdict.
