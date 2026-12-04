---
status: approved
issue: 2117
author: x
---

# Restore reliable nightly dev-twin verification

## Problem

Nightly run 47256764793 booted the declared dev twin and reached SSH. Its
first disposable dev twin reached multi-user and started sshd, but the
forwarded port never returned an SSH banner before the test timed out.
That left the included and excluded disposable cases unverified.

## Proposed outcome

The nightly reaches all dev-twin assertions. If a guest stalls again, the
failure shows whether it reached userspace, brought its network up, and
answered through the host forwarding path.

## Affected users and systems

The nested TCG dev-twin verification and the disposable MicroVM launch
path it exercises.

## Constraints

- Preserve the declared and disposable cases, the included control, and all
  existing Home Manager, share, secret, and launch-isolation assertions.
- Keep the SSH deadline meaningful and preserve the KVM and TCG paths users
  run unless the failure is traced to shipped behavior.
- Verify the original failure mechanism and the fix with the packaged runner
  on the nightly test path.

## Open questions

None.
