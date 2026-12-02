---
status: approved
issue: 2059
author: x
---

# Intent — Restore serial login on slowly booting disposable TCG MicroVMs

## Problem

On unchanged main, the packaged TCG shell guest reaches multi-user but serial getty fails after systemd times out waiting for `ttyS0`. A separate diagnostic confirmed that the kernel registered the UART and that udev's device event can arrive after getty's dependency has failed. This also blocks the real TCG acceptance of agent forwarding in #2027.

## Proposed outcome

A disposable software-emulated guest with a serial console can reach and use the normal `dev` session when serial-device initialization is delayed. The verification exercises the packaged runner and real login, and captures why login fails if the console never becomes ready.

## Affected users and systems

Disposable MicroVM templates that use the TCG serial console and the MicroVM forwarding acceptance checks.

## Constraints

- Scope the change to the disposable serial console where the delay occurs.
- Preserve the existing login account, runner lifecycle and KVM behavior.
- Prove the failing case on the original runner and a working login on the corrected runner. Check a KVM control and rerun the actual TCG forwarding qualification once integrated.

## Open questions

None.
