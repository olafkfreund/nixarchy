---
status: approved
issue: 2057
author: x
---

# Intent — Wait for working Hyprland IPC before testing app launches

## Problem

Hosted `update-launch-vm` finds the Hyprland socket, but the first client-list command can time out before any app is dispatched. It happened on #2054 with the updated OmaTheme pin and on #2055 with the previous pin. Fresh local runs reached the Omacut assertions on `c4af7ec8` and `960b6ebf`. The hosted failure records an IPC startup problem without reaching an app verdict.

## Proposed outcome

The hosted check takes its first window baseline after Hyprland answers a client-list request. A persistent startup failure reports which readiness check timed out. Once ready, the fixture still verifies the expected class, process, new window, and survival through the existing settle period.

## Affected users and systems

The shared app-launch fixture and the hosted build jobs that use it. This currently affects the merge evidence on #2054 and #2055.

## Constraints

- Preserve the required CI statuses and the application assertions.
- Keep the readiness check bounded and require usable client-list data.
- Prove both recovery after a transient failure and a clear failure when IPC stays unavailable. Run the live app-launch VM on the final revision.

## Open questions

None.
