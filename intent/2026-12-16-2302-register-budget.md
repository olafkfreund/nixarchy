---
status: approved
issue: 2302
author: x
---

# Intent: the lessons register has a size budget, and a status command replaces the status prompt

## Problem

**The register is too long to read.** `CLAUDE.md` and the `AGENTS.md`
registers (`installer/`, `modules/`, `pkgs/`, `tests/`, `docs/`) total about
78,000 words, and grew about 9,000 in the month to 2026-12-16. The rule "write
back what cost you an hour" adds a lesson for every incident, and nothing
removes one. The same lesson ("check a carry under both pins") is written
three times (#1842, #1896, #2229). An agent cannot read 78,000 words before
working, so the register stops preventing the mistakes it records. The file's
own advice, "prefer a check to a paragraph", has no mechanism behind it.

**"status" costs a whole agent turn.** "status" was one of the owner's three
commonest prompts in the month. Each one has an agent gather the same facts
from scratch: open PRs and their checks, edge's state, runs in flight, what is
waiting for approval.

## Proposed outcome

- **O1.** The root `CLAUDE.md` states a word budget for itself and for each
  directory register, and a check fails when one exceeds it.
- **O2.** The "write back" rule says a new lesson replaces, merges with, or
  turns into a check for an existing one before it is appended. The
  register's own text is brought under the budget once, with lessons
  merged and duplicates removed, and every section number and anchor still
  referenced elsewhere keeps working.
- **O3.** A `status` command (a script in the repository) prints in one
  screen: open PRs with their check states, auto-merge and conflicts; the
  newest `omarchy-edge` run and whether edge is held; runs in flight on the
  self-hosted runners; and artifacts waiting for approval (draft intents,
  specs and plans on open branches).
- **O4.** The status command spends a fixed small number of GitHub API
  requests (the budget is shared by the whole account, #1948) and says so
  when the API does not answer instead of printing an empty state.

## Affected users and systems

- `CLAUDE.md` and the five `AGENTS.md` registers, the skill
  `.agents/skills/nixarchy-contribute/` (checked by `checks.contribute-skill`),
  and the references to section numbers from `build.yml`, `omarchy.yml`,
  `tests/bus-mcp.nix` and the PR template.
- Every agent session and the owner.

## Constraints

- Section numbers are cross-referenced (the file says so): a merge keeps them,
  or updates every reference in the same change.
- No lesson's *reason* is lost when its text is shortened. A removed lesson
  is either a duplicate or covered by a named check.
- Documentation and a script: no CI-gate change, except a new cheap check.

## Open questions

- **The budget's size.** Today: root 15,512 words, `tests/` 24,999,
  `modules/` 19,896, `pkgs/` 14,602, `installer/` 1,793, `docs/` 1,606. The
  recommendation is 12,000 for the root and 15,000 for each directory
  register: the root about a fifth smaller, `tests/` about 40% smaller, the
  small registers untouched. That is enough to force merging without deleting
  reasons.
  Decided by the owner (2026-12-16): 12,000 words for the root and 15,000 for each directory register. The owner also asked to split the registers further into on-demand files, linked from the root; the spec designs that split.
