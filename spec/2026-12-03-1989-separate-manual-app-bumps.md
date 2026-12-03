---
status: approved
issue: 1989
intent: intent/2026-12-03-1989-separate-manual-app-bumps.md
---

# Separate manual app review from scheduled auto-merge

## Design

### Validate the batch and split it by probe type

Run the updater and existing package builds once against the triggering
`main` SHA. In the publisher, use the existing artifact, base, run and
attempt checks. Apply the patch to the index and validate the complete
surviving diff with `update-launch.py` before publishing either part.

Read `data/update-launch.json` from that trusted base. Route `cli` and
`gui` paths to the protected candidate and `manual` paths to a separate
draft. Refuse missing or unknown probe kinds before publishing. Construct
both trees from the validated blobs against the same base. Their path sets
must be disjoint, cover the full surviving diff, and retain the validated
modes and blobs. Skip publication for an empty subset.

Keep cleanliness tied to the original batch. A failed updater, reverted
build, or unsuccessful bump job makes all survivors ineligible to arm.
Record the failures and any surviving drafts. A manual-only run leaves
the protected ref free. A clean mixed run can exercise the protected
candidate while the manual batch awaits review.

### Hold each draft on its own ref

Keep at most one draft for manual-only updates on
`refs/heads/update/pinned-packages-manual`. Publish it with the existing
updater App and record its head, source run, changed apps and manual
reasons. While its PR is open, hold that head and report any newly deferred
manual paths in the run summary. Repeated runs reuse the open draft.
Later manual updates are discovered again once that draft is resolved.

Keep the current hold on `refs/heads/update/pinned-packages` while a PR
from that ref is open. An open manual draft has no bearing on that hold
or the protected candidate's eligibility. Keep the workflow serialized,
recheck the PR and ref before writing, and use an exact head lease. If a
push or PR creation has an ambiguous result, read back the ref and PR.
Reuse a matching publication only after verifying its head, parent, scope
and run provenance. Record partial publication and preserve a successful
publication if the other path fails. A retry needs fresh evidence bound
to its authorized run and attempt before it can arm.

### Retain the existing arming gates

Only the protected ref feeds automated launch and arming. Retain the
sole-App writer rules, existing production environment, short-lived App
tokens, and read-only launch permissions. Run each selected probe on
the published SHA. Arming still requires the authorized trigger and
rollout switch, a clean original batch, the current App-authored
candidate, successful launch and `PASS` for every changed path. The
verdict must match the PR, base, SHA, run and attempt. Recheck live writer
policy, required contexts and their configured producers before arming
against the exact SHA. GitHub enforces passing required checks. A failed
launch holds the protected candidate in draft with its failure evidence.

### Resolve the current occupant of the protected ref

Read back #2073's current candidate before rollout. If its manual review
finishes, the maintainer can merge or decline it through the normal path.
If review needs to continue on the new manual ref, preserve its exact
candidate SHA under a separate ref and link the original PR, tested SHA,
source run and evidence from the successor draft. Verify that the pending
pins and evidence are accessible before closing #2073 unmerged with
maintainer disposition. Until then, retain its current protected hold.

## Alternatives rejected

Two independent updater runs could observe different releases. Skipping
manual results at arming would leave unprobed files on the automatic
candidate. Automatically refreshing an open manual draft could invalidate
review already performed against its head.

## Risks

Required checks and hosted launch must exercise the split SHA because a
build of the combined patch can conceal a dependency between changes.
Report partial publication and deferred work in the run summary. On
rollback, preserve open PRs and their evidence and retain the protected
ref rules.

## Verification

- Exercise empty, manual-only, automated-only and mixed batches. Compare
  paths, blobs and modes. Show an out-of-scope edit and an invalid probe
  kind fail before publication.
- Exercise updater failure, a reverted build, a failed launch and stale
  or incomplete evidence. Each stays draft or fails closed. Recheck the
  existing candidate, writer-policy and required-provider fixtures.
- Replay mixed runs with a manual draft open, a protected draft open,
  a changed ref and an interrupted publication. Verify an unchanged
  held head, a recoverable result and no duplicate PR or stale arming.
- Keep pending manual review open while observing an ordinary production
  schedule and a genuine watchdog catch-up. Record the run, protected
  candidate SHA, launch verdict, required checks and merge SHA for each.
  Confirm plain dispatch defaults to disarmed. Reconcile #1941 and the
  README after both production proofs are recorded in #1989.
