---
status: draft
issue: 2117
spec: spec/2026-12-04-2117-dev-twin-tcg-boot.md
tiers:
  1: "standard — reproduce and localize a nested boot failure"
  2: "standard — test-only observations across both guest layers"
  3: "standard — verify the test's failure reporting and successful matrix"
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

1. Compare nightly job `144803261830` with the previous four-guest pass. Rebuild `checks.x86_64-linux.microvm-dev-twin-boot` from `d3d571f9` on razer. Record the exact derivation, guest boot boundaries, and result.
   Deps: none
   Traps: Preserve the distinction between QEMU accepting TCP and sshd returning an SSH banner.
2. In `tests/microvm-dev-twin-boot.nix`, add a test-only service to `testTcg` ordered after sshd. Print a timestamp, IPv4 interface addresses and the port 22 listener to journal and console at one-minute intervals. When the existing SSH wait fails, report the named outer launch unit, host port 2222 listener, QEMU CPU time and host CPU pressure, then re-raise the original exception. Keep the time limit, four launches and every assertion. Run the pinned formatter, Nix evaluation and test-script type check.
   Deps: none
   Traps: Avoid environment, credentials, paths read from launch records and unrestricted unit logs. Keep the diagnostic service unprivileged and out of the production templates.
3. Use an isolated test copy with an intentionally unreachable host SSH port to check the failure retains the original exception and prints the outer evidence. Run the full boot check without the deliberate fault. If the replay localizes a reproducible fault in DHCP, forwarding or guest execution, record that evidence and the corrective choice in a plan amendment before modifying the relevant behavior.
   Deps: 1, 2
   Traps: A diagnostics-only result cannot close the failure report. Keep the real SSH checks and the included control in the checked-in test.

## Tests

- `nix fmt -- --ci`
- `nix build .#checks.x86_64-linux.microvm-dev-twin-boot --no-link --print-build-logs`
- Confirm the expected failure on the intentionally unreachable port using a disposable scratch tree.

## Rollback

Revert the fixture diagnostics. The production guest, CLI and workflows are unchanged.

## Deviations

None yet.

## Evidence

- 1: `gh run view 47256764793 --job 144803261830 --log` → multi-user reached in both guests, only the declared guest returned an SSH banner.
