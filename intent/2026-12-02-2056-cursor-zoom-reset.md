---
status: approved
issue: 2056
author: x
---

# Intent — Verify the Hyprland cursor zoom reset

## Problem

The report says Super+Ctrl+Alt+Z fails to reset zoom on main, while the two Slash shortcuts work. On the shipped configuration, Z changes cursor zoom and the Slash bindings change monitor scale. The report does not yet show which value changed before the reset.

## Proposed outcome

Reproduce the reported shortcuts with cursor zoom and monitor scale measured independently. If the cursor reset fails, correct it and verify that it restores cursor zoom to 1. If the reset works, explain which shortcuts control each setting.

## Affected users and systems

Nixarchy Hyprland users who use the stock cursor zoom and monitor scaling shortcuts.

## Constraints

- Preserve user keybindings and monitor settings.
- Verify the loaded bindings and actual setting values in a disposable session before changing shipped behavior.

## Open questions

None.
