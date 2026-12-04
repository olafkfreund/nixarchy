---
status: approved
issue: 2117
intent: intent/2026-12-04-2117-dev-twin-tcg-boot.md
---

# Distinguish dev-twin boot from forwarded SSH readiness

## Design

Keep the existing declared and disposable guests, their real SSH sessions,
and their assertions. Instrument the shared Q35 test fixture to report
whether guest userspace keeps running, the guest has an IPv4 address, and
sshd listens after startup. Capture the outer test VM's listening socket,
resource pressure, and exact launch unit on an SSH timeout. Keep that timeout
a failure.

The first scheduled run of the check reached multi-user and started sshd in
the included disposable guest. No SSH banner came back over QEMU's forwarded
port. An earlier complete pass spent more than five minutes in that same
post-multi-user interval. The current evidence cannot identify whether the
guest went quiet, DHCP failed, or QEMU's forwarding failed. Use the measured
boundary to scope the corrective change.

## Alternatives rejected

Raising the SSH deadline leaves the same failure ambiguous. Replacing SSH
before measuring the fault risks removing evidence from a working path and
changing how the test starts the guest's user service manager.

## Risks

Keep guest probes brief and infrequent so they do not slow the emulated guest.
Diagnostics print system state and socket endpoints only. They must not read
fixture credentials, forwarding records, or command lines that can contain
private launch data.

## Verification

Replay the exact original nightly derivation. Verify guest and outer-VM
observations for a failed forwarded connection, and verify all four guests
and existing isolation assertions on the corrected test.
