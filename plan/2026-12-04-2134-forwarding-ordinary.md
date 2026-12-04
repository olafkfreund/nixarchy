---
status: approved
issue: 2134
spec: spec/2026-12-04-2134-forwarding-ordinary.md
tiers:
  1: "standard — repair a live test at the forwarding boundary"
files:
  - tests/microvm-agent-forwarding-live.sh
  - plan/2026-12-04-2134-forwarding-ordinary.md
dependencies: []
---

# Plan: Complete the live forwarding replay

## Steps

1. Update the ordinary-launch assertion and replay the exact published CLI and runner on an idle KVM host with disposable state and synthetic keys. Compare against the original failing assertion. Retain the separate ownerless shutdown evidence.
   Deps: none.
   Traps: The command channel can use the launch mount without enabling forwarding. Preserve the runtime and the remaining test assertions.

## Rollback

Revert the fixture change.

## Deviations

- Run both KVM and TCG as required for the standalone fixture, and record host, kernel, runner, and exit status. Add an ordinary-guest red control by pointing the absence predicate at the existing command-channel record. Mount presence and its own command-channel behavior remain covered by the separate command tests.

## Evidence

- 1: `bash -n tests/microvm-agent-forwarding-live.sh` and ShellCheck → passed.
- 1: Published f3d70319 ownerless KVM regression on razer → the first helper call found no QEMU socket, subsequent power requests reached QEMU, and stop returned after guest shutdown, unit stop and runner-lock release.
- 1: Original KVM attached ordinary test failed at the private directory assertion. The narrowed assertion passed against the same published CLI and runner on razer.

## Review triage

- claude-plan r1: 7 findings
- claude-plan r1 F1 Prove the narrowed check fails on a present file => fixed (add the command-channel record red control)
- claude-plan r1 F2 State the mount-presence scope => fixed (mount presence is covered by the command-channel tests)
- claude-plan r1 F3 Consider a host-side absence check => rejected: this assertion verifies the ordinary guest behavior; host delivery is exercised by the existing forwarding launch and cleanup checks.
- claude-plan r1 F4 State how GPG is checked => fixed (the existing ordinary-lane negative signing test is preserved)
- claude-plan r1 F5 Record both variants and invocation details => fixed (run KVM and TCG and record both)
- claude-plan r1 F6 Identify the ownerless evidence => fixed (published f3d70319 KVM test on razer)
- claude-plan r1 F7 Make the artifact self-contained => fixed (step, deviations and evidence record the affected path, probe and expected result)
- agy-diff r1: 0 findings
