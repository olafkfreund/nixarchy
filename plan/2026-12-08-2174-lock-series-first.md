---
status: approved
issue: 2174
spec: spec/2026-12-08-2174-lock-series-first.md
tiers:
  1: light  # one block moved in one test file, with its own VM check
reviewers:
  - codex  # diff review, a different provider from the implementer (Claude)
---

# Plan: lock series first

Move owed's `locked` poll after the lock-screen series so it cannot use the series' window before the display blanks.

## Steps

1. `tests/session.nix`, the owe lock probe (~line 3594): move the `for _ in range(15): status = owe_status()` block and its assert from before `lock_readings = [... shot_series("owe-lock") ...]` to after the `holds_still` assertion; update its comment to say why (#2174). Verify: `checks.session` passes; with `machine.sleep(3)` before the moved block it still passes; that sleep before the series fails.
   Traps: the series filters near-black readings, so a break must delay the series rather than shorten it (CLAUDE.md §1: prove the break landed with git diff).

## Tests

`checks.session` locally (VM tier), and the generated cheap suite.

## Rollback

Revert the commit.
