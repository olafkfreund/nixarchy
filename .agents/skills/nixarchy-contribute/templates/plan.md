---
status: draft
issue: <number>
spec: spec/<slug>.md
tiers:
  1: light — <one-line reason>
# coders:     # only for steps handed to another implementer, each with its reason
#   2: <agent> — <reason>
reviewers:
  - <reviewer>: diff review (a reviewer other than the implementer)
---

# Plan: <title>

Every approved spec decision, restated so this file is enough to implement from.

## Steps

1. <file>:<lines>: <change>
   → verify: <check command, and how it is first seen failing>
   Traps: <the AGENTS.md sections that apply, or "none">

## Tests

The commands to run and the expected result.

## Rollback

How to undo it.

## Deviations

Empty until implementation has to differ from a step. Each entry says what changed and why,
and lands in the same commit as the code.
