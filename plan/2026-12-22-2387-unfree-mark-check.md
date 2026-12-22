---
status: approved
issue: 2387
tiers:
  1: "light — one evaluation-only check of about 45 lines, its flake entry and its register line"
reviewers:
  - "codex (diff) — agent-team diff review"
files:
  - plan/2026-12-22-2387-unfree-mark-check.md
  - tests/microvm-unfree-variants.nix
  - flake.nix
  - tests/AGENTS.md
dependencies: []
---

# Plan: a template that needs `probesUnfree` and lacks it fails a check

## Why

`plan/2026-12-22-2387-prebuild-variants.md` gives a template a second runner only when it
says `probesUnfree`. A template that forgets it starts an unfree run without its unfree
package, and nothing fails.

## Proposed outcome

- **O1.** A template unfree changes and that is not marked, or the reverse, fails a check.
  Not covered: a comparison for `nixarchy-desktop` and `nixarchy-clone`, each a whole
  desktop evaluation. For those the check asserts that the guest itself allows unfree,
  which is why they need no second runner.

## Design

`checks.microvm-unfree-variants` compares the `drvPath` of each runner with that of the
runner `modules/apps.nix` would make for an unfree run. Nothing is built.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a wrong mark fails | the check, red with the mark removed, with a probe added to `python`, and with `allowUnfree = false` in the desktop guest | pre-merge |

## Steps

1. `tests/microvm-unfree-variants.nix`, `flake.nix`, `tests/AGENTS.md` → verify by the
   three breaks
   Deps: none
   Traps: `NIXPKGS_ALLOW_UNFREE` in the shell under `--impure`
   Skills: none

## Tests

- The check itself, the generated checks, `nix fmt -- --ci`, statix, deadnix.

## Rollback

Revert the commit.

## Deviations

None yet.

## Evidence

- 1: `nix eval .#checks.x86_64-linux.microvm-unfree-variants.drvPath` → evaluates
- 1 red: the mark removed → `probesUnfree` is missing or wrong for agent-claude
- 1 red: a claude-code probe in `python` → `probesUnfree` is missing or wrong for python
- 1 red: `allowUnfree = false` in the desktop guest → a desktop template's guest no longer allows unfree
- 1 red: a mark on `nixarchy-desktop` → `probesUnfree` is missing or wrong for nixarchy-desktop
- O1: the breaks above → each red

## Review triage

- codex-diff r1: 1 finding
- codex-diff r1 F1 a needless mark on a desktop template passes => fixed (the same assertion covers it)
