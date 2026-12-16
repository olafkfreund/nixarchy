---
status: approved
issue: 2317
tiers:
  1: "light — moves three comment blocks verbatim into docs behind Why: pointers; install-phase-budget and why-pointers are the checks"
reviewers:
  - "codex (diff) — agent-team diff review by another provider"
files:
  - plan/2026-12-16-2317-install-phase-budget.md
  - pkgs/omarchy/default.nix
  - docs/internals/pkgs/patching.md
dependencies: []
---

# Plan: three install-phase comments move to docs, so edge fits its byte budget

## Why

Merging today's `main` into edge puts edge's install phase 1,272 bytes over
`checks.install-phase-budget` (124,272 of 123,000) under quattro. Edge's growth
is code; the large comment blocks are shared with `main`, so the cut belongs on
`main`, where edge's next merge takes it without a conflict.

## Proposed outcome

- The phase on `main` shrinks by about 2 KB; edge's merged phase fits.

## Design

Move, word for word, the RetroArch data-path, `~/.XCompose` and web-app
prefix explanations from `pkgs/omarchy/default.nix`'s install phase into
`docs/internals/pkgs/patching.md`, each under its own anchor, leaving
`# Why: docs/internals/pkgs/patching.md#<anchor>` (AGENTS.md section 7). No
shell line changes, so the built tree is identical.

## Steps

1. pkgs/omarchy/default.nix, docs/internals/pkgs/patching.md: the three moves
   → verify by `checks.install-phase-budget`, `checks.why-pointers`, and
   `git diff -U0` of default.nix adding or removing no line but comments
   Deps: none
   Traps: nix fmt, not nixpkgs-fmt (section 5)
   Skills: none

## Tests

`nix build .#checks.x86_64-linux.{install-phase-budget,why-pointers}`; a
diff of default.nix that touches comments only (the out path changes, because
the phase text is part of the derivation); on edge's merged tree, the budget
passes.

## Rollback

Revert the commit.

## Deviations

None yet.

## Evidence

## Review triage
- 1: `checks.install-phase-budget` → rc 0, 119627 bytes; `checks.why-pointers` → rc 0
- 1: `git diff -U0 origin/main -- pkgs/omarchy/default.nix | grep -E '^[-+] ' | grep -vcE '^[-+]\s*#'` → 0
- codex-diff r1: 1 finding
- codex-diff r1 F1 the web-app section no longer says foot, imv and mpv are skipped before the prefix => fixed (docs/internals/pkgs/patching.md)
