---
status: approved
issue: 2254
author: ryantm
---

# Intent: Send nixarchy-shell-session update reminders as transient notifications

## Problem

`pkgs/omarchy/nix-bin/nixarchy-shell-session` notifies a running desktop session when a NixOS switch moves the Omarchy store tree, invoking `omarchy-notification-send` without `--transient`. Because the reminder is not marked transient, every switch leaves a stale "Restart the shell to finish this update" entry in persistent notification history even after the shell has been restarted.

## Proposed outcome

`nixarchy-shell-session` passes `--transient` to `omarchy-notification-send` when delivering the restart reminder, so the live reminder still appears and replaces itself across repeated switches during the same shell process without accumulating stale entries in notification history. `tests/shell-session.sh` asserts `--transient` is passed, failing before the change and passing after.

## Affected users and systems

All Nixarchy desktop users who run `nixos-rebuild switch`, `nixarchy-apply`, or automated fleet updates while logged into a Wayland session. Touches `pkgs/omarchy/nix-bin/nixarchy-shell-session` and `tests/shell-session.sh`.

## Constraints

- Preserve replace-id (`-r`), print-id (`-p`), urgency (`-u normal`), and `--exec` click-to-restart behavior.
- Must hold on both `main` and `edge` Omarchy pins (both support `omarchy-notification-send --transient`).
- No change to upstream Omarchy itself (`nixarchy-shell-session` is `# nixarchy:new`).

## Open questions

None.
