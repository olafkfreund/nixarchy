---
status: approved
issue: 1989
author: x
---

# Intent for scheduled app-bump auto-merge

## Problem

The launch gate from #1943 can verify exact-head app startup and arm auto-merge when explicitly requested by a manual dispatch. The ordinary schedule and its watchdog catch-up dispatch cannot arm it even when every check passes. Before enabling those paths, the project still needs real hosted launch evidence and a way to keep an armed head tied to its verdict.

The current updater draft, #1983, has three manual-only app results. The run that opened it also reverted Folio and Plain after build failures. #1986 subsequently shipped the fixes for those two builds.

The arming step checks that four named PR contexts have started. The live main branch rules require six, including `omarchy` and `box`, which the arming step does not currently look for.

## Proposed outcome

The ordinary schedule and watchdog catch-up can arm a complete, version-and-hash-only bump once each changed app passes its launch probe on the exact PR head and the repository's required checks cover that candidate. Changing the head invalidates its eligibility until that head is verified. A manual-only, failed, missing, or incomplete result keeps the PR in draft.

The verification record includes warm and cold hosted GUI runs with timing and tested SHAs, plus a real hosted launch that fails when the app exits after opening a window and passes when restored. Once the scheduled path has shipped and been observed, reconcile the README roadmap with #1941.

## Affected users and systems

The pinned-app updater, its watchdog, hosted GitHub Actions launch probes, draft PRs from `update/pinned-packages`, and the maintainers who handle manual-only bumps.

## Constraints

- Preserve the complete-diff scope check, the existing required PR checks, and the explicit manual-dispatch safety control.
- Keep app probes on hosted runners and keep write credentials out of the guest and launch job.
- Retain explicit MANUAL results for apps that need an unverified startup signature, external services, credentials, or hardware.
- The existing updater draft and the failing hosted run are evidence for the current fail-closed behavior.

## Open questions

- Which deployable mechanism should protect the tested head after arming, and how will a head change be exercised in CI?
- Which current supported GUI bump can provide repeatable warm, cold, and early-exit evidence?

Sources [#1989](https://github.com/olafkfreund/nixarchy/issues/1989), [approved launch-gate spec](../spec/2026-11-26-1943-launch-test.md), [updater draft #1983](https://github.com/olafkfreund/nixarchy/pull/1983), [update run #98](https://github.com/olafkfreund/nixarchy/actions/runs/46110471855), and [Folio and Plain fix #1986](https://github.com/olafkfreund/nixarchy/pull/1986).
