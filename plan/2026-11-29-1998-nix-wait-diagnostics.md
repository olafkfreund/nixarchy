---
status: approved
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

1. **Establish the logging mode before editing workflows.** In a disposable store under `/mnt/data/vmtest/`, start a disposable Nix daemon on a private Unix socket and use a tiny derivation to reproduce contention for its output lock. Confirm that both clients use that socket and isolated store. Run the second invocation without a TTY. Compare existing logging with `--log-format raw` if needed. Check that the wait message with the contested path appears before release, then let both commands finish. Run the same build without contention and verify ordinary logs and status. Record the exact commands and results. If neither mode exposes the wait on the daemon path used by CI, bring that evidence back before wiring the workflow so the plan can be revised. Never take a test lock in p620's shared store or disrupt another client.

2. **Extend `.github/scripts/vm-host-sample.sh` near its argument handling and sampling loop.** Keep `<interval> -- <command>` intact. Add `--quiet <seconds> --label <check> -- <command...>`. Forward build output through `tee` and send a second copy through a private FIFO to a watcher, without retaining a full duplicate build log. Watcher output goes directly to the step log. Use bounded reads and retain only the latest recognized Nix lock path for the quiet diagnostic. If none has been observed in this build, report an unknown cause. Treat a path already reported by Nix as the last observed lock wait, since its appearance alone cannot prove it is still held. Use a monotonic elapsed timer for intervals. Start the timer when the build starts, report once after the threshold, and rearm after output resumes. Collect only the wrapped command's output as progress. Keep periodic samples and diagnostics outside that stream. Reuse the existing host pressure fields. Quiet-only mode emits no periodic, start, or final samples and does not append to the step summary. In the diagnostic, use `ps -e -o pid=,etimes=,comm=,args=` where available, and accept client IDs only from the exact `nix-daemon <numeric PID>` worker title. Emit only numeric worker/client IDs, elapsed seconds and a fixed Nix label for workers at least two hours old. Report limited visibility if no candidate is visible or the process query fails. State that candidates are leads. If the FIFO or watcher cannot be set up, report the diagnostic failure and run the original command. Use tee's pipe-error handling so a watcher failure leaves normal log forwarding active. Preserve streaming and take the build status from the command side of the pipeline. Handle EXIT, INT, and TERM to reap only the wrapper's helpers and clean up its private FIFO. Test signals against the live wrapper and child pipeline. Verify the wrapper has no effect on the existing sampler invocation.

3. **Extend `tests/vm-host-sample.nix` beside the existing exit status and orphan tests.** Use a short threshold and a stub process listing with an old worker, a fresh worker, hidden metadata, and private arguments. Assert the old worker's permitted fields appear, the fresh worker and private arguments are absent, and hidden metadata produces the visibility diagnostic. Test quiet builds with and without visible Nix lock paths, chatty and quiet-after-resume builds, early output, nonzero status, watcher failure, cancellation, and helper cleanup. Demonstrate a red result with the candidate reporting disabled in an isolated worktree, then restore it and capture the pass. Use `bash -n`, the existing `checks.x86_64-linux.vm-host-sample` check and `git diff --check`. The existing attribute is built by the generated PR check loop. Confirm it appears in that loop's output.

4. **Wrap only the affected build invocations.** In `.github/workflows/omarchy-edge.yml`, wrap the per-check Nix build in the `verify` loop and pass the existing check variable as the label. Keep the outer group, log capture, host gate, and failure digest. In `.github/workflows/nightly.yml`, wrap the MicroVM TCG build inside its existing periodic sampler and wrap the network ISO build under “Build the ISO”. For the final network ISO install VM use the existing sampler around the same diagnostic. Leave ISO size commands that capture store paths alone. In `.github/workflows/install-check.yml`, wrap “Install onto a blank disk, and into free space beside a neighbour” without changing its Nix arguments or conditions. Select the Nix logging mode proved in step 1. Use `actionlint` on the three workflows. Feed a failed build log in the selected logging mode through the existing edge digest and verify the failing derivation still appears. Recheck that an intentionally failing command still fails its fixture. Preserve triggers, required contexts, timeout values, and runner configuration.

5. **Validate and submit.** Follow AGENTS.md §6 for p620 load, build lock and local validation. Obtain the fresh read-only Claude diff review and include the deliberate red and restored pass in the PR. Link the intent, spec and plan, and use `Closes #1998`. Record the controlled real Nix contention evidence and verify a hosted run on the exact PR head under the normal required checks. Use fixtures for the quiet interval and a controlled dry run for edge workflow coverage if needed. Check the edge and nightly concurrency groups before starting manual runs. Use any owner-approved hosted exception only within its scope. No host permissions, process isolation, or branch protection changes are needed.

## Logging proof

The manager started Nix 2.35.6 with an isolated local store and a private daemon socket. The proof held the build's output lock with `flock` in the isolated store, then submitted the derivation through that daemon. This provided an explicitly controlled release point. The default noninteractive client printed the planned derivation and then stayed quiet while the lock was held. With `--log-format raw`, a second probe printed `waiting for lock on '…-nix-wait-proof-raw'` before release. Both builds succeeded after release, and uncontended lookups emitted no wait. A raw-mode build that deliberately exited 37 was reported as failed by Nix and identified as `nix-wait-proof-failure` by the existing failure digest.

## Tests

Run `bash -n .github/scripts/vm-host-sample.sh`, `actionlint` for the affected workflows, `nix fmt -- --ci`, `git diff --check`, and `nix build --no-link .#checks.x86_64-linux.vm-host-sample` under the shared lock. The isolated real lock test must show a visible path before release. The fixture must go red with detection disabled and green with it restored. Normal CI must keep its original required checks and real build outcomes.

## Rollback

Revert the implementation PR if logging leaks private metadata, the helper outlives the build, or any required check changes its outcome. The original build commands and periodic sampler behavior resume after the revert. No host state or settings require rollback.
