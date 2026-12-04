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
port. In a live replay, sshd listened on IPv4 while the included guest had
only a loopback address, and the test was still timing out on the banner.

Make address assignment deterministic in the disposable fixture. Give its
existing QEMU user-mode NIC the address that the pinned runners already
forward to, `10.0.2.15/24`. Keep the declared guest's existing DHCP path as
a control. Leave guest production network configuration and real SSH
authentication unchanged. Verify the fixed-address comparison before
publishing the change.

## Alternatives rejected

Raising the SSH deadline leaves address assignment on the critical path.
Using a different guest command transport changes how the test starts the
guest's user service manager.

## Risks

Keep guest probes brief and infrequent so they do not slow the emulated guest.
Diagnostics print system state and socket endpoints only. They must not read
fixture credentials, forwarding records, or command lines that can contain
private launch data.

## Verification

Replay the exact original nightly derivation. Verify the guest and outer-VM
observations for a failed forwarded connection. Compare the time to IPv4
and SSH in the included case and verify all four guests and isolation
assertions. Confirm the corrected test on p620 after Edge verification.
