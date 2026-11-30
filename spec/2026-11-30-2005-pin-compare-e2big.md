---
status: approved
issue: 2005
intent: intent/2026-11-30-2005-pin-compare-e2big.md
---

# Spec: the pin proposal survives a large compare reply

## Design

Write the compare reply to $RUNNER_TEMP/pin-compare.json and give it to jq with
--slurpfile, taking element 0. An empty file (the call failed) still means
comparison unreadable. The tests/pin-fix.nix stub reply gains a files list over
128 KiB.

## Alternatives rejected

- Trim the reply with --jq to status, ahead_by and the commit dates: smaller,
  but the next field pin-fix.sh reads would have to be added in two places, and
  a long range of commits could still grow it.

## Risks

None beyond the job itself; nothing else reads pin-facts.json.

## Verification

checks.pin-fix red on the old workflow with "Argument list too long", green with
the fix.
