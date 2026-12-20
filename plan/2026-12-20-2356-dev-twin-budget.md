---
status: approved
issue: 2356
tiers:
  1: "light — one list in a test and one docs sentence, with the check itself as the proof"
reviewers:
  - "codex (diff) — agent-team diff review"
files:
  - plan/2026-12-20-2356-dev-twin-budget.md
  - tests/microvm-dev-twin-boot.nix
  - docs/internals/tests/boxes-and-plugins.md
dependencies: []
---

# Plan: the nightly dev-twin check fits its budget again

## Why

Nightly 50573765763's "Boot a declared and disposable Home Manager dev twin"
step hit its `timeout-minutes: 50` (#2356). This is not flakiness. The step
has had almost no headroom for days:

| night | step | sandbox SSH | included | twin | project-twin |
|---|---|---|---|---|---|
| 12-18 | 48.5 min | 371 s | 700 s | 688 s | 676 s |
| 12-19 | 48.9 min | 369 s | 695 s | 689 s | 729 s |
| 12-20 | killed at 50 | 384 s | 754 s | 762 s | (cut) |

Each disposable launch is a full TCG boot of about 12 minutes. 12-20's boots
ran about 10% slower. Host load matched 12-19's (mean 9.4 against 9.2, on
128 cores). Between the two nights, main changed only nixi, ai-mirror and
nixi-companion and the elsewhen panel, which the twin guest does not carry.
So this is ordinary TCG variance against a budget with no margin.

## Proposed outcome

- **O1.** The dev-twin step finishes well inside its 50 minutes, with
  every property the check covered still asserted.
- **O2.** The nightly's tcg job passes.

## Design

Drop the plain `twin` launch from the disposable loop. It adds no assertion
of its own:
- `included` takes the same non-shared path (`test ! -e /workspace`, the
  four empty work slots in `check_isolation`).
- `project-twin` boots the same `portable` profile with the host-only
  module excluded (`check_twin(False)`), plus the read-only share.

Two launches remain, one per profile. That saves one 12-minute TCG boot,
leaving the step at about 36 minutes.

Rejected:
- Raising `timeout-minutes`. It changes a CI gate, which a human owns (§11),
  and it would only postpone the squeeze.
- Speeding up each boot (the guest's 4-minute SUID-wrapper start job under
  TCG). That is worth a look, but it is a larger change than this budget
  needs.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the step fits with coverage kept | local `checks.microvm-dev-twin-boot` green with its duration; the portable exclusion broken goes red at `project-twin` | pre-merge |
| O2 the nightly tcg job passes | the next nightly run | post-merge |

## Steps

1. `tests/microvm-dev-twin-boot.nix:389`: the loop becomes
   `["included", "project-twin"]`.
   `docs/internals/tests/boxes-and-plugins.md:93` says two launches and
   which property each one carries.
   → verify by `nix build .#checks.x86_64-linux.microvm-dev-twin-boot`.
   It should be green, and its duration gets recorded. Then break
   `profiles.portable.tcg` to include the host-only module and confirm red
   at `project-twin` (§1).
   Deps: none
   Traps: §6 VM tier (no busy runner, no p620 build). §1 prove the break
   landed.
   Skills: none

## Post-merge

1. Read the next nightly's tcg job, then close #2356.

## Tests

- `checks.microvm-dev-twin-boot`, green, and red under the break.

## Rollback

Revert. That puts the third boot back, along with the timeout risk.

## Deviations

None yet.

## Evidence

- 1: d1298bf5
- 1: `nix build .#checks.x86_64-linux.microvm-dev-twin-boot` → green in 35 min; SSH 402 s, included 692 s, project-twin 696 s
- 1 red: `nix build .#checks.x86_64-linux.microvm-dev-twin-boot` with `profiles.portable.tcg = mkRunner (twinFixture.guestModule [ ])` (diff --stat: 1 file, 1+ 1-) → AssertionError: host-only file, unit, closure marker: ('yes', 'loaded', True) at project-twin
- O1: `nix build .#checks.x86_64-linux.microvm-dev-twin-boot` → green in 35 min, about 15 min under the 50; red at project-twin when the portable exclusion is broken

## Review triage

- codex-diff r1: 0 findings
