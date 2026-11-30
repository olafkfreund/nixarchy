---
status: draft
issue: 1998
spec: spec/2026-11-29-1998-nix-wait-diagnostics.md
coders:
  2: codex # keep the wrapper's logging, status, and cancellation behavior together
  3: codex # extend the existing sampler fixture for quiet output and process visibility
  4: agy # apply the same narrow wrapper to the affected workflow commands
reviewers:
  - agy # review the plan against the runner's actual process visibility and Nix logging
  - claude # independently review the implementation's output, lifecycle, and workflow behavior
---

# Plan for diagnosing stalled Nix builds in CI

After 20 consecutive minutes without build output, log one diagnostic with the check name, elapsed silence, host pressure, and any visible old Nix daemon workers. Use the build's own Nix output to identify a contested store path. Preserve the job deadline and build outcome. Keep the runner's existing process isolation and publish only sanitized metadata.

## Steps

1. **Establish the logging mode before editing workflows.** In a disposable store under `/mnt/data/vmtest/`, use the installed Nix version and a tiny derivation to reproduce contention for its output lock. Run the second invocation without a TTY. Compare existing logging with `--log-format raw` if needed. Check that the wait message with the contested path appears before release, then let both commands finish. Run the same build without contention and verify ordinary logs and status. Record the exact commands and results. If neither mode exposes the wait on the daemon path used by CI, bring that evidence back before wiring the workflow so the plan can be revised. Never take a test lock in p620's shared store or disrupt another client.

2. **Extend `.github/scripts/vm-host-sample.sh` near its argument handling and sampling loop.** Keep `<interval> -- <command>` intact. Add a quiet-only invocation with a threshold and label. Stream the command's combined output through a progress log in a private temporary directory and measure silence from writes to that log. Use a monotonic elapsed timer for intervals. Start the timer when the build starts, report once after the threshold, and rearm after output resumes. Collect only the wrapped command's output as progress. Keep periodic samples and diagnostics outside that stream. Keep the existing host pressure fields. Use numeric worker/client PIDs, elapsed time and a fixed Nix label for visible daemon workers at least two hours old. Reject unparseable records and keep arbitrary arguments out of output. Report unavailable or limited visibility without claiming a lock owner. If the progress log cannot be set up, report the diagnostic failure and run the original command. Forward the build output without buffering it until exit, take the build status from the command side of the pipeline, and reap only processes started by the wrapper. Verify the wrapper has no effect on the existing sampler invocation.

3. **Extend `tests/vm-host-sample.nix` beside the existing exit status and orphan tests.** Use a short threshold and a stub process listing with an old worker, a fresh worker, hidden metadata, and private arguments. Assert the old worker's permitted fields appear, the fresh worker and private arguments are absent, and hidden metadata produces the visibility diagnostic. Test quiet, chatty, and quiet-after-resume builds, early output, nonzero status, cancellation, and helper cleanup. Demonstrate a red result with the candidate reporting disabled in an isolated worktree, then restore it and capture the pass. Use `bash -n`, the existing `checks.x86_64-linux.vm-host-sample` check and `git diff --check`. The generated PR checks already claim this coverage via the existing attribute.

4. **Wrap only the affected build invocations.** In `.github/workflows/omarchy-edge.yml`, wrap the per-check Nix build in the `verify` loop and pass the existing check variable as the label. Keep the outer group, log capture, host gate, and failure digest. In `.github/workflows/nightly.yml`, wrap the MicroVM TCG build inside its existing periodic sampler and wrap the network ISO build under “Build the ISO”. For the final network ISO install VM use the existing sampler around the same diagnostic. Leave ISO size commands that capture store paths alone. In `.github/workflows/install-check.yml`, wrap “Install onto a blank disk, and into free space beside a neighbour” without changing its Nix arguments or conditions. Select the Nix logging mode proved in step 1. Use `actionlint` on the three workflows and recheck that an intentionally failing command still fails its fixture. Preserve triggers, required contexts, timeout values, and runner configuration.

5. **Validate and submit.** Follow AGENTS.md §6 for p620 load, build lock and local validation. Obtain the fresh read-only Claude diff review and include the deliberate red and restored pass in the PR. Link the intent, spec and plan, and use `Closes #1998`. Record the controlled real Nix contention evidence and verify a hosted run on the exact PR head under the normal required checks. Use any owner-approved hosted exception only within its scope. No host permissions, process isolation, or branch protection changes are needed.

## Tests

Run `bash -n .github/scripts/vm-host-sample.sh`, `actionlint` for the affected workflows, `nix fmt -- --ci`, `git diff --check`, and `nix build --no-link .#checks.x86_64-linux.vm-host-sample` under the shared lock. The isolated real lock test must show a visible path before release. The fixture must go red with detection disabled and green with it restored. Normal CI must keep its original required checks and real build outcomes.

## Rollback

Revert the implementation PR if logging leaks private metadata, the helper outlives the build, or any required check changes its outcome. The original build commands and periodic sampler behavior resume after the revert. No host state or settings require rollback.
