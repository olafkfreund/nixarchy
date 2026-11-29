---
status: approved
issue: 1998
author: x
---

# Intent for diagnosing stalled Nix builds in CI

## Problem

Long-running Nix builds on p620 can fall silent while waiting for another local client. Edge verification and the nightly network ISO install reached their job deadlines without logging evidence of the wait. The affected jobs recovered after the old client left. The runner logs alone did not identify the blocked build or the client to investigate.

[Edge incident](https://github.com/olafkfreund/nixarchy/issues/1996) · [Nightly incident](https://github.com/olafkfreund/nixarchy/issues/1994)

## Proposed outcome

If an affected build goes quiet for a sustained period, its CI log records enough diagnostic information before the job times out to correlate the build with possible long-lived local Nix clients. The diagnostic makes clear which processes are candidates and whether it can identify an actual lock holder.

## Affected users and systems

Maintainers diagnosing edge verification, nightly VM builds, and PR installer jobs on the shared p620 runner.

## Constraints

Keep the current build outcomes, required checks, and job deadlines. Leave other clients running. Public CI logs must omit credentials and private command arguments. Verify that the diagnostic reports a known stale-client fixture and that normal builds retain their original exit status.

## Open questions

What process information can the runner safely read and publish? Which signal reliably distinguishes a quiet build from one still making progress?
