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
  4: "standard — remove timing-sensitive test DHCP while retaining live TCP SSH"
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
4. In `tests/microvm-dev-twin-boot.nix`, report the guest link state beside its addresses. Configure `systemd.network.networks."10-dev-twin-slirp"` only in `mkRunner`'s disposable profile module. Match the existing `02:00:00:00:00:01` MAC, disable DHCP for that interface and give it `10.0.2.15/24`, the pinned QEMU default forwarding destination. Preserve the SLiRP gateway `10.0.2.2` and DNS `10.0.2.3`. Keep the declared DHCP case, guest port 22, host port 2222, test key, and all original assertions and deadlines. Record when the included guest first reports a usable IPv4 address and reaches SSH. In scratch only, disable DHCP in the default networkd file for the disposable guest and run the included case twice. Without the new profile it should show a live non-loopback link but no usable IPv4 and fail SSH. With the profile it must report the fixed address in its first complete network report and reach actual SSH while DHCP is still disabled. Require the four-guest suite and existing static checks to pass, and run the final candidate on p620 when the production Edge verifier has released the runner host.
   Deps: 2, 3
   Traps: QEMU's forwarding still needs a live TCP server and authenticated session. The networkd file must match before the default `99-ethernet-default-dhcp.network`. Missing IPv4 was observed in a live guest, but the first nightly did not record the state needed to identify why it was missing. The comparison proves that forwarded SSH works without DHCP in this fixture.

## Tests

- `nix fmt -- --ci`, pinned statix and deadnix
- `nix build .#checks.x86_64-linux.microvm-dev-twin-boot --no-link --print-build-logs`
- Confirm the expected failure with a loopback-only guest sshd using a disposable scratch tree.

## Rollback

Revert the fixture network profile to restore DHCP. The diagnostics can remain independently. The production guest, CLI and workflows are unchanged.

## Deviations

None yet.

## Evidence

- 1: `gh run view 47256764793 --job 144803261830 --log` → multi-user reached in both guests, only the declared guest returned an SSH banner.
- 1: `nix eval --raw .#checks.x86_64-linux.microvm-dev-twin-boot.drvPath` on baseline `d3d571f9` → the same `4wiknh37bannnjfrj92r9yc8cjfp3pxz` derivation as the nightly.
- 1: `nix build .#checks.x86_64-linux.microvm-dev-twin-boot --no-link` on exact baseline on razer → all four cases passed in 1,867 seconds, with a 507-second wait before the first disposable SSH session.
- 2: `nix fmt -- --ci` and pinned statix and deadnix on the fixture → passed.
- 2: `nix build .#checks.x86_64-linux.microvm-dev-twin-boot.driver --no-link --print-build-logs` → the pinned Python driver lint and type check passed.
- 3: `nix build .#checks.x86_64-linux.microvm-dev-twin-boot --no-link` with forced loopback-only sshd in an isolated copy → QEMU listened on 2222, the guest reported `127.0.0.1:22`, and the original SSH banner timeout remained the failing assertion.
- 4: Partial instrumented unmodified network fixture on razer → the included guest reported only `127.0.0.1/8` at guest uptime 253 seconds while sshd was listening on all addresses and forwarded banner attempts were timing out.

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
- claude r2 F1 [blocker] An IPv4-only listing cannot establish which network startup condition is delayed => fixed (step 4 now measures link state and limits the causal claim)
- claude r2 F2 [blocker] A successful static run alone cannot prove it removes the DHCP dependency => fixed (step 4 compares both variants with DHCP disabled)
- claude r2 F3 Mark the incomplete replay as partial => fixed (Evidence 4)
- claude r2 F4 Preserve the routes delivered by the test's DHCP server => fixed (step 4 keeps the SLiRP gateway and DNS)
