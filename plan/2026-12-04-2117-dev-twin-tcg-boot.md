---
status: approved
issue: 2117
spec: spec/2026-12-04-2117-dev-twin-tcg-boot.md
coders:
  2: "codex — independent fixture edits and static verification while the manager monitors the exact baseline"
tiers:
  1: "standard — reproduce and localize a nested boot failure"
  2: "standard — test-only observations across both guest layers"
  3: "standard — verify the test's failure reporting and successful matrix"
  4: "standard — run the disposable probes through the shipped authenticated channel"
reviewers:
  - "claude — check the observations distinguish guest and forwarding failures"
  - "agy — independently check the scoped TCG diagnostic and failure handling"
files:
  - tests/microvm-dev-twin-boot.nix
  - plan/2026-12-04-2117-dev-twin-tcg-boot.md
dependencies: []
---

# Diagnose the disposable dev-twin SSH timeout

## Steps

1. Compare nightly job `144803261830` with the previous four-guest pass. Rebuild `checks.x86_64-linux.microvm-dev-twin-boot` from `d3d571f9` on razer. Record the exact derivation, guest boot boundaries, and result. A pass on razer leaves the failure on p620 unexplained.
   Deps: none
   Traps: Preserve the distinction between QEMU accepting TCP and sshd returning an SSH banner.
2. In `tests/microvm-dev-twin-boot.nix`, add an unprivileged `testTcg` service ordered after sshd without requiring sshd success. Print uptime, IPv4 interface addresses, firewall state and the port 22 listener to journal and console at one-minute intervals. Pass `microvm@sandbox.service` or the disposable launch's `{name}.service` explicitly to the existing SSH wait. On failure use `machine.execute` with bounded commands to report the unit's state, PID and aggregate CPU usage, port 2222's listening process and the outer VM's CPU pressure and steal counters. Guard the diagnostic call separately and re-raise the original exception. Keep the time limit, four launches and every assertion. Run the pinned formatter, Nix evaluation and test driver build.
   Deps: none
   Traps: Avoid environment, credentials, paths read from launch records and unrestricted unit logs. Keep the diagnostic service unprivileged and out of the production templates.
3. Use an isolated test copy to restrict the guest sshd to loopback, leaving QEMU's host forwarding active. In that copy only, wait for the first guest network report and shorten the remaining SSH wait. Require a guest port 22 listener bound to loopback, a host port 2222 listener, a forwarded banner timeout and the original assertion. Capture the failing output in the PR. Run the full boot check without the deliberate fault. If the replay localizes a reproducible fault in DHCP, forwarding or guest execution, record that evidence and the corrective choice in a plan amendment before modifying the relevant behavior.
   Deps: 1, 2
   Traps: A diagnostics-only result cannot close the failure report. Keep the real SSH checks and the included control in the checked-in test.
4. In `tests/microvm-dev-twin-boot.nix`, scope the SSH key, daemon diagnostics and port forward to the declared guest. In `mkRunner`, leave production networking as-is and enable lingering for `dev` in the disposable test profiles. After `systemd-run` starts the packaged runner, allow up to 120 seconds for that guest's `.generation` file to become nonempty. Give authenticated `nixarchy vm wait-ready` the remaining time from the existing 1,200-second readiness budget. Run the disposable guest probes through `nixarchy vm exec` with `bash -lc` and stdin from `/dev/null`. Use the pinned `findmnt --nocanonicalize` without `sudo` to query the read-only launch mount. Require the genuine authenticated command channel, real `dev` shell, user manager, roots, included control and mount checks to pass for all four cases on razer and on p620. For the p620 run, check the AGENTS.md §6 VM tier immediately before launch. Allow at most two VM jobs, require no p620 system build or busy self-hosted runner, and treat an unknown state as busy.
   Deps: 2, 3
   Traps: The L2 command service does not elevate privileges or create a PAM login. Preserve its `dev` identity, use the guest mount table directly, and leave the user-unit assertions in place. The outer backdoor is not guest stdin. A missing generation is a pre-launch error, so use a bounded `test -s` wait without reading the file or ignoring stopped/unsupported errors.

## Tests

- `nix fmt -- --ci`, pinned statix and deadnix
- `nix build .#checks.x86_64-linux.microvm-dev-twin-boot --no-link --print-build-logs`
- Confirm the expected failure with a loopback-only guest sshd using a disposable scratch tree.

## Rollback

Revert the disposable fixture transport separately from the declared SSH diagnostics. The production guest, CLI and workflows are unchanged.

## Deviations

Report a failed disposable readiness wait with the same bounded outer-unit
and CPU diagnostics as the declared guest. The SSH listener and guest SSH
reports remain limited to the declared fixture. Check that `XDG_RUNTIME_DIR`
is a directory, since the guest command service always sets the variable.
The disposable fixture uses the same outer-systemd shutdown boundary as the
declared guest. Before the next case it checks that the service has no main
process and that the launcher has released the VM lock. Its supervised
runner exits with status 1 when the test service is stopped. Both the early
CLI stop and waiting for the guest power-button subscription stalled in nested Q35.
`tests/microvm-commands-live.sh` continues to exercise the shipped graceful
CLI stop after logind has subscribed.

## Evidence

- 1: `gh run view 47256764793 --job 144803261830 --log` → multi-user reached in both guests, only the declared guest returned an SSH banner.
- 1: `nix eval --raw .#checks.x86_64-linux.microvm-dev-twin-boot.drvPath` on baseline `d3d571f9` → the same `4wiknh37bannnjfrj92r9yc8cjfp3pxz` derivation as the nightly.
- 1: `nix build .#checks.x86_64-linux.microvm-dev-twin-boot --no-link` on exact baseline on razer → all four cases passed in 1,867 seconds, with a 507-second wait before the first disposable SSH session.
- 2: `nix fmt -- --ci` and pinned statix and deadnix on the fixture → passed.
- 2: `nix build .#checks.x86_64-linux.microvm-dev-twin-boot.driver --no-link --print-build-logs` → the pinned Python driver lint and type check passed.
- 3: `nix build .#checks.x86_64-linux.microvm-dev-twin-boot --no-link` with forced loopback-only sshd in an isolated copy → QEMU listened on 2222, the guest reported `127.0.0.1:22`, and the original SSH banner timeout remained the failing assertion.
- 4: Instrumented unmodified network fixture on razer → the included guest reported only `127.0.0.1/8` at guest uptime 253 seconds, then acquired `10.0.2.15/24` at 972 seconds and reached SSH at 986 seconds from launch.
- 4: Static-address comparison on razer → only loopback was reported through at least 590 seconds of guest uptime, despite a live sshd listener. Stopped the experiment after it missed the readiness criterion and returned the machine to the command-channel test.
- 4 red: `nix build .#checks.x86_64-linux.microvm-dev-twin-boot --no-link` in the unsynchronized command-channel scratch tree → `wait-ready` failed with `VM is stopped` and exit 125 immediately after `systemd-run` returned, before the launch was available to the client.
- 4: Synchronized command-channel fixture on razer → the first disposable launch published its generation within one second and answered the authenticated readiness probe in 372.2 seconds, then passed its Home Manager and isolation probes.
- 4 red: Synchronized command-channel comparison before the logind wait → the included guest passed its probes and the CLI stop request returned, but the launch unit did not become inactive within 180 seconds.
- 4 red: `nix build .#checks.x86_64-linux.microvm-dev-twin-boot --no-link` on `5cbd04b3` → the included guest passed the command, Home Manager and isolation checks, then the nested guest still did not report a power-button subscription within 180 seconds.
- 4 red: The host-owned teardown on `88e36293` stopped the included unit in 0.26 seconds. Its main process ended with status 1, so the strict `ActiveState=inactive` test did not observe the stopped runner.
- 4: `nix fmt -- --ci`, pinned statix and deadnix and `nix eval --raw .#checks.x86_64-linux.microvm-dev-twin-boot.driver.drvPath` → passed on the corrected implementation.

## Review triage

- claude r1: 6 findings
- claude r1 F1 [blocker] A closed host port does not exercise accepted TCP without a banner => fixed (step 3)
- claude r1 F2 [blocker] Timeout reporting can obscure the original failure => fixed (step 2)
- claude r1 F3 Name both launch-unit forms and avoid process arguments and journal tails => fixed (step 2)
- claude r1 F4 A pass on razer is inconclusive for p620 and outer-VM counters need context => fixed (steps 1 and 2)
- claude r1 F5 Include firewall state and avoid requiring successful sshd startup => fixed (step 2)
- claude r1 F6 Require lint and capture the deliberate failure in the PR => fixed (step 3 and Tests)
- agy r1: not obtained (timed_out)
- claude-diff r1: 1 finding
- claude-diff r1 F1 [blocker] A journal prefix can mask the guest report from an anchored filter => fixed (tests/microvm-dev-twin-boot.nix)
- claude r2: 4 findings
- claude r2 F1 [blocker] An IPv4-only listing cannot establish which network startup condition is delayed => fixed (Evidence 4 and scope limited to the test transport)
- claude r2 F2 [blocker] A successful static run alone cannot prove it removes the DHCP dependency => fixed (the failed static comparison led to the shipped command channel)
- claude r2 F3 Mark the incomplete replay as partial => fixed (the included guest's observed result is now recorded)
- claude r2 F4 Preserve the routes delivered by the test's DHCP server => fixed (step 4 leaves production guest networking intact)
- claude-diff r2: 1 finding
- claude-diff r2 F1 Explain why the static address matched the host forward => fixed (the static experiment was dropped)
- claude r3: 5 findings
- claude r3 F1 Apply the complete p620 VM-tier check => fixed (step 4)
- claude r3 F2 Require the full razer run before calling verification complete => fixed (step 4)
- claude r3 F3 Bound and explain the generation publication wait => fixed (step 4 keeps a bounded launch wait within the original budget)
- claude r3 F4 Stdin is `/dev/null` rather than a closed descriptor => fixed (step 4)
- claude r3 F5 Keep the combined readiness deadline and use typed timeout => fixed (step 4)
- claude-diff r3: 4 findings
- claude-diff r3 F1 Preserve useful diagnostics when the disposable command channel fails => fixed (tests/microvm-dev-twin-boot.nix)
- claude-diff r3 F2 Test the runtime directory exists, as the command service always sets the variable => fixed (tests/microvm-dev-twin-boot.nix)
- claude-diff r3 F3 The fixed command handshake timeout could cause another busy-host failure => rejected: no evidence of a handshake failure after readiness, and the exact p620 test exercises every probe
- claude-diff r3 F4 The readiness poll could add nested-VM load => rejected: no evidence yet and the test uses the shipped client at its normal polling rate
