---
status: approved
issue: 2177
spec: spec/2026-12-08-2177-bus-onboarding.md
tiers:
  1: light  # two Markdown lines
---

# Plan: bus onboarding pointers

Point ONBOARDING.md at the moved opt-in text and add a CONTRIBUTING.md bullet for the bus.

## Steps

1. `share/agent-bus/ONBOARDING.md:6-7` and `CONTRIBUTING.md` after the AGENTS.md bullet, as in the spec. Verify: `grep -n "The room, in full" docs/internals/onboarding.md` matches; `test -f share/agent-bus/ONBOARDING.md`.
   Traps: none.

## Tests

The two greps above. No check reads these files.

## Rollback

Revert the commit.
