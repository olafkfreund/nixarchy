---
status: approved
issue: 2194
author: x
---

# Intent: a contribute skill carries the process to every contributor's agent

## Problem

More people contribute now, most with an AI agent. The repository holds the lessons
(`AGENTS.md` and the directory registers, about 12,000 lines). The working process does not
live in the repository: the intent, spec and plan gates, the check tiers and their cost,
proving a check fails, edge carries under both pins, a diff review by a second model, and
what agents must never do. It lives in the maintainer's private agent configuration, so a
contributor's agent reads the lessons and skips the process.

## Proposed outcome

An agent working in this repository finds one skill, `nixarchy-contribute`, that tells it how
to work here: the gates and why they exist, how to test at each cost tier (including VM and
MicroVM checks), how to use agents well, how to file and answer feedback, and where each
past lesson is written. It loads in stages, so a small task reads one short file.

## Affected users and systems

Contributors and their agents (Claude Code, Codex and others), maintainers reviewing their
pull requests. No shipped package or module changes.

## Constraints

- Point to existing lessons rather than copy them, so nothing drifts.
- Public repository: no host names, private paths, tokens or internal infrastructure.
- A check keeps every reference valid (§4: a hand-maintained list fails open).
- Outside contributors cannot approve their own gates: a maintainer approves in a comment,
  and the approval is recorded as its own commit.

## Open questions

None. The approval route was decided by the owner on 2026-12-09.
