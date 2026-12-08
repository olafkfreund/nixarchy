---
status: approved
issue: 2169
intent: intent/2026-12-08-2169-fork-trusted-install.md
---

# Spec: a fork PR's install check can see the maintainer's trusted run

## Design

`.github/scripts/fork-trusted-install.sh <sha>` asks the API for
`install-check.yml` runs of that commit and accepts one only if it concluded
`success`, came from this repository (`head_repository`), and its `install`
job's "Install onto a blank disk" step concluded `success`. Exit 0 names the
run, 1 says none, 2 means GitHub did not answer. The fork guard step in
`install-check.yml` checks out the script from the pull request's base commit
(a fork may edit it) and passes or fails on it; the failure message gives the
maintainer the two commands to run.

## Alternatives rejected

- Running fork code on the self-hosted pool after approval: the gate's whole point.
- `pull_request_target`: runs with secrets on the pool, the classic fork hole.
- A label a maintainer adds: says someone looked, not that it installed.

## Risks

A fork can edit the `pull_request` workflow itself, so the "approve fork
workflows" repository setting remains the real guard (already documented).

## Verification

`checks.fork-trusted-install`: the real script against a stub `gh`; a
passing install from here vouches, and a fork's run, a no-op green run, a
failed run, another commit and an API failure do not. Each filter removed
alone turns the check red.
