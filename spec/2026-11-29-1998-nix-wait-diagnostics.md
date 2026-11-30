---
status: approved
issue: 1998
intent: intent/2026-11-29-1998-nix-wait-diagnostics.md
---

# Spec for diagnosing stalled Nix builds in CI

## Design

Add an in-step diagnostic to the Nix build commands that stopped making progress in edge verification and the nightly MicroVM and network ISO jobs. Apply it also to the PR installer build, which uses the same store. Limit the change to those build invocations. Keep the existing job deadlines, host coordination, per-check grouping, and failure reporting.

After 20 consecutive minutes without output from the build, log the check name, time since its last output, and the existing host pressure measurements. Count build stdout and stderr as progress. Sampler output and CI annotations do not reset the quiet interval. Emit one diagnostic per quiet interval and reset after build output resumes. Stream the original logs as they arrive. Preserve the command's exit status and clean up the diagnostic when the build exits or the step is cancelled.

Use Nix's own output-lock activity as the source for a contested store path. During validation, reproduce contention in an isolated store and establish which logging mode exposes it in a noninteractive job. Preserve readable build logs and the edge failure digest when forwarding that activity. A quiet build with no lock activity is reported as quiet with an unknown cause. [Nix 2.35.6 build lock activity](https://github.com/NixOS/nix/blob/2.35.6/src/libstore/build/derivation-building-goal.cc#L470-L482)

When visible, report long-lived Nix daemon workers as candidates using numeric worker and client PIDs, elapsed time, and an allowlisted executable label. Omit command arguments, environments, and working directories. p620's runners use `ProtectProc=invisible`, which can hide root-owned daemon workers and other clients. An empty or inaccessible process view must say the runner could not identify a candidate. The diagnostic must still report the stalled check and any Nix lock activity in that case. Leave the runner's process isolation in place.

Reuse the load, memory, and pressure readings from `.github/scripts/vm-host-sample.sh`. Keep the diagnostic outside the build's output used as data. The ISO size probes that capture store paths are outside this change.

## Alternatives rejected

- A failure-digest-only diagnostic can miss the incident when the job times out before cleanup.
- Process listing alone cannot reliably see other users' workers on p620. Listing arbitrary command lines would also expose private arguments in public logs.
- Raising timeouts or killing workers would change shared-host behavior without locating the cause of the next stall.

## Risks

Some healthy builds may run silently for more than 20 minutes. The diagnostic describes the observed silence and reports possible candidates without treating either as a failure. Jobs with a restricted process view may need a host operator to correlate the logged store path and time. Any wrapper must preserve output, build status, and cancellation behavior so a failed build cannot pass or leave a helper running.

## Verification

- Use a short test threshold. A quiet command reports an old worker from a stub process list, and a fixture with hidden workers reports limited visibility. Add a canary secret to the stub arguments and verify it never appears in the logs. Temporarily disable candidate reporting and show the stale-worker test fails before restoring it.
- A chatty command avoids the diagnostic. A command that resumes output and falls quiet again produces two diagnostics. The wrapper forwards output as it arrives, preserves success and a forced failure, and leaves no helper on failure or cancellation.
- Hold an output lock in a disposable store and run a second build in noninteractive mode. Verify CI can see the lock path even with no worker metadata. Repeat without the competing build. Check that logs and exit status are usable in both cases.
- Run the affected workflow syntax and fixture checks. On an owner-approved hosted run, verify the same required checks report their real build outcomes and that no extra host privileges are needed.
