---
status: approved
issue: 2169
author: x
---

# Intent: a fork PR's install check can see the maintainer's trusted run

## Problem

An install-relevant fork pull request gets a failing required `install`
check, by design: fork code must not run on p620's self-hosted runners. The
documented route is a maintainer testing the commit from a branch of this
repository, but nothing connects that run back to the pull request, so its
required check stays red and it can only merge with an admin bypass. Seen on
#2166, #2167 and #2168.

## Proposed outcome

The fork's `install` check passes once the same commit has passed a real
install from a branch here, and only then. Otherwise it fails and says how a
maintainer starts one.

## Affected users and systems

Fork contributors and the maintainer. `.github/workflows/install-check.yml`,
a new script under `.github/scripts/`, `docs/internals/workflows.md`.

## Constraints

- Fork code still never reaches the self-hosted pool unless a maintainer pushes it.
- A green run that installed nothing (an irrelevant change) must not count.
- A CI-gate change: the owner merges (§11).

## Open questions

None.
