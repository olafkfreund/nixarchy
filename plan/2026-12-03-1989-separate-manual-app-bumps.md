---
status: approved
issue: 1989
spec: spec/2026-12-03-1989-separate-manual-app-bumps.md
coders:
  1: codex # implement the existing Git-based parser boundary and its fixture
  2: codex # implement publication and retry handling under the App writer
reviewers:
  - agy # read-only plan review against the approved spec and current workflow
  - claude # independent diff review against the approved plan
tiers:
  1: "heavy — trusted artifact scope and probe classification determine which changes may arm"
  2: "heavy — privileged publication, concurrency and retry recovery"
  3: "heavy — manager verifies live policy, hosted behavior and production evidence"
files:
  - .github/scripts/update-launch.py
  - .github/workflows/update.yml
  - tests/update-launch-fixture.py
  - tests/update-launch.nix
  - plan/2026-12-03-1989-separate-manual-app-bumps.md
dependencies: []
---

# Plan for separate manual app publication

Work in `/mnt/data/vmtest/codex-1989-separate-manual` on
`ci/1989-separate-manual-app-bumps`. Keep the existing App, environment,
protected ref, rollout switch and trigger semantics. The manual ref is
`refs/heads/update/pinned-packages-manual`. Its PR is draft, holds its
head while open, and never supplies launch or arming outputs.

## Steps

1. **Validate and split the entire artifact.** In
   `.github/scripts/update-launch.py`, reuse the existing `scope_git`
   path, blob and mode validation. Add one publisher entry point that
   takes the trusted base and staged tree, validates the full diff,
   classifies using the trusted checkout's `data/update-launch.json`,
   and builds the nonempty subset trees against the same base. Use
   temporary indexes independent of the checked-out index. Refuse a
   missing or unknown probe kind. Compare the resulting path sets,
   modes and blob bytes with the validated diff before emitting trees,
   the manual paths and their probe reasons. Emit no result on failure.
   In the fixture, exercise actual small Git trees with CLI, GUI and
   manual paths, empty subsets, bad probe mapping, file-mode changes
   and an invalid edit alongside a valid pin. An empty real bump emits
   no artifact. An unexpected empty uploaded diff is rejected by scope.
   Add the existing Nixpkgs Git package to the fixture's native inputs.
   Prove a scope or routing mutation turns the relevant check red.

2. **Publish independently and keep one open draft per ref.** In
   `.github/workflows/update.yml`, use the split output only after the
   existing artifact ID, producing attempt, trusted base and outcome
   validation. Preserve the global clean flag from the entire bump and
   build. Do not infer cleanliness from a survivor subset. Keep the
   protected open-PR preflight and the workflow concurrency group.
   The preflight holds when a protected PR is open and ignores manual
   PRs. Repeat the protected hold at publication to cover a race. An open
   manual draft defers newly discovered manual paths and does not stop a
   clean automated subset. A manual-only or empty subset leaves the
   protected ref untouched. Preserve current behavior for an incomplete
   bump with no survivors and publish validated survivors as disarmed
   drafts with the original failure details.

   Reuse the existing App token and limit writes to the two named refs.
   Before writing, check for a same-repository open PR and read the
   ref. A held draft receives no head update. For a new publication
   use the expected ref SHA in the lease, including the absent-ref case.
   On ambiguous push or PR creation, read both back. Resume only when
   the observed object and any open PR match the expected repo, ref,
   App, draft state, head, parent, pin scope and run provenance. For a
   retry, require the same producer artifact and fresh launch evidence
   from the attempt permitted by the existing guard. A mismatch leaves
   the observed state intact and reports the conflict. Summarize each
   successful publication with its PR, SHA and producer attempt, along
   with held or failed publication details. Preserve a successful first
   publication if a later operation fails. An ordinary manual hold is
   a successful deferral. A publication error leaves the job failed,
   with any new protected draft disarmed. Manual outputs never enter
   the protected SHA or PR outputs. Preserve the protected candidate,
   exact-head launch, live writer and required-provider checks,
   ready/arm recovery, default-disarmed dispatch and fail-closed gate.

   In `tests/update-launch-fixture.py` and its Nix harness as needed,
   exercise the real production publication path with fake GitHub
   responses and local refs. Cover manual-only, clean mixed with an
   open manual draft, protected hold, incomplete mixed, matching repeat,
   lost response after push and after PR creation, ref race, wrong App
   and unrelated orphan. Assert no moved held head, duplicate PR,
   arming output on a manual or failed candidate, or stale retry
   verdict. Prove a deliberate dispatch or recovery guard removal fails
   the fixture. Use the existing Python and shell tooling.

3. **Validate, resolve the legacy hold, and observe production.** The
   manager runs the baseline and new fixtures, their red/green
   mutations, `nix build --no-link .#checks.x86_64-linux.update-launch`,
   the existing workflow lint and the independent diff review. Exercise
   the hosted mixed-batch routing plus interrupted publication without
   changing production refs. Present the workflow PR for a maintainer
   merge under AGENTS.md §11. Follow the approved spec for #2073:
   record its exact live head and either follow normal maintainer
   disposition after manual review or archive the exact commit and
   verify a linked manual successor before its owner-authorized
   closure. Record evidence before releasing the hold. No direct
   rewrite of the existing open candidate.

   Observe one actual scheduled run and one real watchdog catch-up
   with manual review still pending. Record run links, protected tested
   SHAs, exact launch verdicts, required contexts and producer IDs, and
   merge SHAs on #1989. Confirm an ordinary manual dispatch defaults
   to disarmed. Reconcile #1941 and the README only after both verified
   production paths.

## Rollback

If rollback is needed after rollout, use the existing authorized
rollout and disarm procedure before reverting the workflow. Preserve
both drafts, tested heads and run evidence. Keep the exact protected-ref
policy and the updater App's existing permission boundary.

## Deviations

None yet.

## Review triage

- agy r1: not obtained (denied_actions)
- claude r1: 4 findings
- claude r1 F1 A later run refuses an orphan from a failed push-and-create sequence => fixed (documented and tested rerun of the original failed job using its producer artifact).
- claude r1 F2 A real rerun increments the attempt number => fixed (the retry fixture uses attempt 2 and confirms the earlier draft stays disarmed).
- claude r1 F3 Recovery checks lacked direct mutation coverage => fixed (`publish-orphan` and `publish-readback` mutations).
- claude r1 F4 The lost push response exercised an unread return code => fixed (an unsuccessful push reports that it is checking the remote, and the fixture verifies that path).

The observed orphan is held on later runs. To reconcile an updater-owned
orphan, read its commit marker and rerun the **failed jobs of the original
run** while its bump artifact is still available. That rerun reuses the
artifact and preserves the candidate SHA. If the original attempt
created or pushed a protected candidate, a later attempt can restore its
draft publication. The maintainer then reviews that draft or closes it
unmerged to release the protected hold. An unrelated ref or an unavailable
original artifact needs maintainer investigation before any ref action.
