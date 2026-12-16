# Working on CI, or reading a CI result

The rules live in [`.github/AGENTS.md`](../../../.github/AGENTS.md); read it
before editing anything under `.github/`. The history behind them is in
[§4](../../../docs/internals/lessons/04-checks-nothing-runs.md),
[§6](../../../docs/internals/lessons/06-running-the-checks.md) and
[§13](../../../docs/internals/lessons/13-reading-tools.md)'s lesson pages.

## A job went red or `cancelled`

1. Read the job, not the summary: `gh run view <id> --json jobs`.
   `gh pr checks` prints `cancelled` as `fail`.
2. For `cancelled`, read the annotations
   (`gh api repos/olafkfreund/nixarchy/check-runs/<job-id>/annotations`):
   eviction and timeout say so; neither means a p620 switch restarted the
   runners. A timed-out job can still hold a real failure in its log.
3. Confirm the result is for your head commit (`headRefOid`).
4. Is `main` red too? If the failure is unrelated, say so in the PR and link
   the run (root §10). Do not retry until green.

## Before a local build

Follow the root's tier table (§6). The runner check is
`gh api repos/olafkfreund/nixarchy/actions/runners -q '[.runners[]|select(.busy)]|length'`,
and the package tier also asks `.github/scripts/vm-host-free.sh` for both
`install` and `edge`.

## Changing a workflow

It is a CI-gate change: open the PR with the reasoning, and a human merges it.
Run `actionlint`, build every check `.github/scripts/generated-checks.sh`
prints, and grep `.github/` for every consumer of a script whose output you
change.
