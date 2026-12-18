---
status: approved
issue: 2347
tiers:
  1: "light — one test case's timing in one file, about 4 lines; checks.writer-lock"
reviewers:
  - "codex (diff) — agent-team diff review"
files:
  - plan/2026-12-18-2347-writer-lock-nesting-ms.md
  - tests/writer-lock.nix
dependencies: []
---

# Plan: checks.writer-lock's nesting case measures milliseconds

## Why

`tests/writer-lock.nix` case 2 times `nx_lock` with whole-second `date +%s`
and requires `took -lt 1`. A call of a few milliseconds that crosses a second
boundary reads as `took=1`, so the case fails at random, and more often under
load. It failed on 2026-12-18 under v4.6.1 while the #2281 carry was being
checked (`FAIL  2 nesting: rc=0 took=1`), with the code under test unchanged.
The #2281 carry's O1 needs this check honest under main's tag.

## Proposed outcome

- **O1.** Case 2 passes whenever nesting returns at once, whatever second
  the call starts in.
- **O2.** Case 2 still fails when nesting waits for the lock.

## Design

Case 2 measures in milliseconds (`date +%s%N`, divided by 1000000) and
passes when `rc = 0` and the call took under 2000 ms. Case 1 shows that a
contended `nx_lock` waits five seconds (`flock -w 5`), so 2000 ms still
tells "did not wait" from "waited", with room for a loaded builder.

Case 1 stays as is: its 5 to 7 second window already absorbs a one-second
boundary.

Rejected: retrying the case. That hides the measurement error instead of
removing it (§10).

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 case 2 passes whenever nesting returns at once | `nix build .#checks.x86_64-linux.writer-lock` green; the case's message carries the measured ms | pre-merge |
| O2 case 2 still fails when nesting waits | with `pkgs/writer-lock.sh` line 7 (the handshake) removed in the worktree, case 2 is red with rc=75 and about 5000 ms | pre-merge |

## Steps

1. `tests/writer-lock.nix` lines 53-57: case 2 in milliseconds, under
   2000 ms, with `took_ms` in the failure message
   → verify by `nix build .#checks.x86_64-linux.writer-lock --print-build-logs`.
   Deps: none
   Traps: §1 break first and prove that the break landed; never name a
   variable `out`; `''${` in a Nix string (none needed here).
   Skills: none

## Post-merge

1. Cite this fix in the #2281 carry plan's evidence, and rerun
   `checks.writer-lock` under v4.6.1 there.

## Tests

- `nix build .#checks.x86_64-linux.writer-lock` → green.
- Break: delete the handshake line (`[ "${NIXARCHY_LOCK_HELD:-}" = 1 ] && return 0`)
  from `pkgs/writer-lock.sh` in the worktree only → case 2 red. Restore → green.

## Rollback

Revert the commit.

## Deviations

None yet.

## Evidence

- 1: `nix build .#checks.x86_64-linux.writer-lock --print-build-logs` → `PASS  2 nesting (3 ms)`
- 1 red: the same with the handshake line deleted from `pkgs/writer-lock.sh` → `FAIL  2 nesting: rc=75 took_ms=5008`
- O1: `nix build .#checks.x86_64-linux.writer-lock --print-build-logs` → `PASS  2 nesting (3 ms)`
- O2: handshake deleted → `FAIL  2 nesting: rc=75 took_ms=5008`; restored → green

## Review triage
- codex-diff r1: 0 findings
