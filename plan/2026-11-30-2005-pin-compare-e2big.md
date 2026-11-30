---
status: approved
issue: 2005
spec: spec/2026-11-30-2005-pin-compare-e2big.md
coders:
  1: claude  # three lines; a handoff costs more than the edit
  2: claude  # the fixture change, made first to prove the check fails
reviewers:
  - codex  # diff review by a provider other than the implementer
---

# Plan: the pin proposal survives a large compare reply

Write the compare reply to a file and read it with jq --slurpfile; make the
fixture reply larger than 128 KiB.

## Steps

1. .github/workflows/flake-update.yml, the compare call in "Try one stale commit
   pin": redirect upstream_api to $RUNNER_TEMP/pin-compare.json, test it with
   -s, pass it with --slurpfile and use $compare[0]. Verify: checks.pin-fix.
   Traps: AGENTS.md §5 (an exported-like variable and E2BIG); keep the
   unreadable branch.
2. tests/pin-fix.nix, the */compare/* stub: add
   files:[range(0;3000)|{patch:("x"*60)}]. Verify: checks.pin-fix fails on the
   old workflow, passes on the new.
   Traps: §1, prove the break landed.

## Tests

checks.pin-fix, grep-q-pipefail, schedule-watchdog; nix fmt -- --ci; actionlint;
statix and deadnix on the test.

## Rollback

Revert the commit.
