---
status: approved
issue: 2338
tiers:
  1: "light — moves one comment block verbatim into docs behind a Why: pointer; install-phase-budget and why-pointers are the checks"
reviewers:
  - "codex (diff) — agent-team diff review by another provider"
files:
  - plan/2026-12-17-2338-install-phase-budget.md
  - pkgs/omarchy/default.nix
  - docs/internals/pkgs/patching.md
dependencies: []
---

# Plan: the #2312 comment moves to docs, so edge fits its install-phase budget

## Why

`omarchy-edge` run 50074411200 merged main 0db87111 into edge, then failed
`checks.install-phase-budget` under quattro: 123,089 of 123,000 bytes. #2312
added a three-line comment to the install phase. The comment is shared with
`main`, so the cut belongs on `main`, and edge's next merge takes it without a
conflict (as #2317 did).

## Proposed outcome

- Edge's merged install phase fits its budget, and `omarchy-edge` publishes.

## Design

Move the #2312 comment from `pkgs/omarchy/default.nix`'s install phase, word for
word, into `docs/internals/pkgs/patching.md` under
`## The elsewhen probe guard (#2312)`, leaving
`# Why: docs/internals/pkgs/patching.md#the-elsewhen-probe-guard-2312`
(AGENTS.md section 7). No shell line changes.

## Steps

1. pkgs/omarchy/default.nix, docs/internals/pkgs/patching.md: the move
   → verify by `checks.install-phase-budget`, `checks.why-pointers`, and
   `git diff -U0` of default.nix changing only comment lines
   Deps: none
   Traps: nix fmt (section 5)
   Skills: none

## Tests

`nix build .#checks.x86_64-linux.{install-phase-budget,why-pointers}`; then
`omarchy-edge` merges main and publishes.

## Rollback

Revert the commit.

## Deviations

None yet.

## Evidence

- 1: `checks.install-phase-budget` on main → rc 0, 120736 bytes; `checks.why-pointers` → rc 0; `nix fmt -- --ci` → rc 0
- 1: `git diff -U0 origin/main -- pkgs/omarchy/default.nix | grep -E '^[-+] ' | grep -vcE '^[-+]\s*#'` → 0
- 1: edge-candidate 508a44d4 merged with this branch, `checks.install-phase-budget` (quattro) → rc 0, 122872 bytes, 128 to spare
- 1 red: `omarchy-edge` run 50074411200 without it → 123089 bytes, -89

## Review triage

- codex-diff r1: 0 findings
