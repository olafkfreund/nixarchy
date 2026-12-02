---
status: approved
issue: 2057
spec: spec/2026-12-02-2057-hyprland-launch-readiness.md
coders:
  1: "codex — implement and exercise the same readiness routine in the existing Python helper and fixture."
  2: "codex — wire that routine into the VM at its first baseline read."
tiers:
  1: "standard — bounded retries and deadline handling have deterministic regression cases."
  2: "standard — the baseline choice affects multi-app probes and has a live VM check."
reviewers:
  - "claude — review the plan against the approved spec, especially the deadline and the first baseline."
  - "claude — review the final diff against the plan and trace dispatch, later reads and verdict publication."
files:
  - .github/scripts/update-launch.py
  - tests/update-launch-fixture.py
  - tests/update-launch-vm.nix
  - plan/2026-12-02-2057-hyprland-launch-readiness.md
dependencies: []
---

# Plan — Wait for a usable Hyprland client list

On hosted runs for #2054 and #2055, the socket check passed and the first `hyprctl clients -j` exited 6 before Omacut was dispatched. The first successful JSON list, including `[]`, must become the first app’s baseline. If IPC stays unavailable, the VM must fail before dispatch and report the last readiness failure.

## Steps

1. **Implement and test the startup read.** In `.github/scripts/update-launch.py` beside `observed` (lines 102–111), add one function taking a query callback that accepts a time limit and returns the guest command’s exit status and output. Use a monotonic deadline 90 seconds from entry. Query immediately, allowing at most five seconds per call and one second between attempts. Cap both by the remaining time, accounting for time spent in the call. Accept only status zero with a decoded JSON list received within budget. Return the list itself. On a nonzero exit, retain the status and a bounded first line of output. Emit bounded status or decode/type diagnostics for failed attempts and the number of attempts on success. Distinguish exit 124 as a timed-out request. On invalid JSON or a different JSON type, retain the decode error or observed type. On expiry raise an assertion naming Hyprland readiness, `hyprctl clients -j`, the budget and the last failure, including a timed-out request where applicable.

   In `tests/update-launch-fixture.py`, use the existing module import, mutation table (lines 18–57) and `Fixture` class beside the window test (lines 292–298). Call the production function with scripted replies and a fake monotonic clock and sleep. Run the same recovery case against a named `readiness-once` mutation that stops after the first unsuccessful request. Use the fixture’s existing temporary-source mutation mechanism. Acceptance is the red/green evidence below.

2. **Use the sample exactly once.** In `tests/update-launch-vm.nix` (lines 119–146), keep the login, user-service, session and socket waits. Use the already imported `launch` module and existing `desktop(...)` wrapper. Issue the startup query with `machine.execute` so exit 6 and its output reach the helper. Enforce the supplied per-request time limit on the guest command, including a stuck `hyprctl`. Pass a positive `datetime.timedelta` to the driver. If the remaining budget cannot be expressed as a positive driver timeout, stop and report expiry. Keep the desktop user, runtime directory, bus and instance selection used for ordinary probes.

   At the loop’s baseline assignment, use the readiness function for app index zero and the existing strict `clients()` for each subsequent app. Branch on the index so an empty list cannot trigger a second query. Review the call site directly: readiness produces the complete first baseline, the first iteration cannot call the strict accessor again, and later iterations must use it. The fake-clock check proves the readiness result and retry behavior; the simple index wiring is checked by review and the live app proof. Review lines 144–179 for one dispatch per app, a new address, case-insensitive class match, the launched child’s PID, the 45-second window wait, and the same window and live process after the 10-second settle. All post-dispatch reads, failure reporting, cleanup and `verdicts.json` retain their current behavior. Acceptance requires the final-revision VM and hosted evidence below.

## Tests

| Deterministic input | Required observation |
| --- | --- |
| Exit 6 with IPC error text, then exit 124, then status zero with truncated JSON, then `{}`, then `[]` | Exactly five calls. Exit 124 is logged as a request timeout. The result is `[]` and the function returns immediately after the fifth call. |
| Status zero with a list containing an existing window on the first call | Return that list intact after one call, without sleeping. Its address is available to the existing baseline comparison. |
| Repeated exit 6, with distinct final error text and calls that consume their allotted time | Every call limit is positive, at most five seconds and within the remaining budget. Sleeps also fit. The fake clock reaches the deadline, querying stops, and the exception identifies readiness, the command, exit 6 and the final error text. |

**Red/green.** From the repo root, run the following in Bash. The first invocation must exit 1 because the recovery test encounters the first exit 6. Save its failing test name and diagnostic for the PR. Exit 2 means the mutation missed its target. The second invocation must exit 0 with all existing app and workflow assertions active.

```bash
export UPDATE_WORKFLOW=.github/workflows/update.yml UPDATE_VM_TEST=tests/update-launch-vm.nix
python3 -B tests/update-launch-fixture.py .github/scripts/update-launch.py readiness-once
python3 -B tests/update-launch-fixture.py .github/scripts/update-launch.py
```

**Integration.** The manager runs `flock /mnt/data/vmtest/codex-build.lock nix build -L --no-link .#checks.x86_64-linux.update-launch` to exercise the full mutation list, including the new case. Follow the local VM scheduling rules in AGENTS.md §6. On the final revision run the default Omacut check and verify the output:

```bash
vm_out=$(nix build -L --no-link --print-out-paths .#checks.x86_64-linux.update-launch-vm) || exit 1
jq -e '. == {"omacut":"PASS"}' "$vm_out/verdicts.json"
```

Record the revision, the live run’s `launch-verdict omacut PASS` and the output verdict. A cache hit supplies the verdict file but cannot establish a fresh VM boot. For the same final change, record the hosted `build.yml` run URL and tested SHA, the result of “Run the KVM checks for box” for `update-launch-vm`, and the conclusion of the required `box` job. Identify any reused proof. Require the app-launch verdict itself on the hosted revision. Record the readiness attempt count and any transient errors. If hosted IPC answers on the first attempt, the fake-clock mutation is the evidence for recovery and the hosted run is the integration check. A separate box-suite failure remains a merge blocker and must be reported by its own failing check. The existing flake check, workflows, required statuses and updater verdict contract need no edits.

## Rollback

Revert the VM call site, Python helper and fixture additions together. Run `checks.x86_64-linux.update-launch` on the revert. This restores the original one-shot baseline read, including its susceptibility to hosted exit 6.

## Deviations

None.
