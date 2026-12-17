---
status: approved
issue: 2326
tiers:
  1: "light — one visible = false on an internal option, with a check"
  2: "light — a strict options doc and the check that builds it, three files"
reviewers:
  - "codex (diff) — agent-team diff review by another provider"
files:
  - plan/2026-12-17-2326-option-descriptions.md
  - modules/home.nix
  - modules/nixos.nix
  - flake.nix
dependencies: []
---

# Plan: every nixarchy option in options.json has a description

## Why

#2326 reported `programs.nixarchy.flatsnap.snaps.*.name has no description`
from the options.json build. That one is fixed in nixarchy-flatsnap
(b47817c), which main pins since #2329. The same build still warns six times
for `defaultPluginSet.<name>.*`: the option is `internal`, but the doc
generator still lists a submodule's children. Nothing checks for these
warnings, because the shipped build sets `warningsAreErrors = false` so a
stray warning cannot break a user's system.

## Proposed outcome

- The shipped options.json builds with no "has no description" warning.
- A check fails when any nixarchy option lacks a description.

## Design

`visible = false` on `defaultPluginSet` keeps its children out of the
catalogue, as `internal` alone does not. `modules/nixos.nix` builds the
options doc through `optionsDoc strict`: the shipped file stays
`strict = false`, and `system.build.nixarchyOptionsStrict` is the same
catalogue with `warningsAreErrors = true`, built only by
`checks.option-descriptions`.

## Steps

1. modules/home.nix: `visible = false` on `defaultPluginSet`
   → verify by the strict build passing
   Deps: none
2. modules/nixos.nix, flake.nix: `optionsDoc`, `build.nixarchyOptionsStrict`,
   `checks.option-descriptions`
   → verify by the check failing with step 1 reverted
   Deps: none

## Tests

`checks.option-descriptions`, `nixarchy-options`, `options-shards`,
`test-registration`, fmt, statix, deadnix.

## Rollback

Revert the PR.

## Deviations

- `visible = "shallow"`, not `false`: CI's `checks.doc-options` reads `visible = false` as a removed option, and `docs/internals/tests/boxes-and-plugins.md:117` quotes `programs.nixarchy.defaultPluginSet` (run 50045924722: "programs.nixarchy.defaultPluginSet is not an option"). "shallow" hides only the sub-options (nixpkgs `lib/options.nix:119`).

## Evidence

- 1: `nix build .#checks.x86_64-linux.option-descriptions` → rc 0, 0 warnings
- 2: `checks.option-descriptions` with step 1 reverted → rc 1: `error: option home-manager.users.<name>.programs.nixarchy.defaultPluginSet.<name>.gate has no description` (and id, packages, placement, renamedFrom, src)
- 2: `nixarchy-options`, `options-shards`, `test-registration`, fmt, statix, deadnix → rc 0

- after the deviation: option-descriptions, doc-options, nixarchy-options, options-shards rc 0; red (visible line removed): option-descriptions rc 1, 6 "has no description"; doc-options red is CI run 50045924722 with `visible = false`

## Review triage
