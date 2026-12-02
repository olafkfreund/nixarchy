---
status: approved
issue: 2056
intent: intent/2026-12-02-2056-cursor-zoom-reset.md
---

# Spec — Reproduce cursor zoom independently of monitor scaling

## Design

Use a disposable NixOS VM with the pinned Hyprland and the packaged Omarchy defaults. Observe the active user session's `hyprctl binds -j`, `hyprctl getoption cursor:zoom_factor -j` and focused monitor scale before injecting keys through the VM driver. Use the stock modifier combinations and check the actual setting and its independent counterpart after each key sequence.

Start at cursor factor 1. Super+Ctrl+Z must increase that factor without changing monitor scale. Super+Ctrl+Alt+Z must restore factor 1 without changing monitor scale. Starting from a monitor mode with room for a scale step, Super+Slash and Super+Alt+Slash must change monitor scale in their respective directions without changing cursor factor. Poll the actual state with a short bounded deadline rather than sleeping for animation time.

If the stock sequence passes, summarize the measured distinction for the issue and ask for the reporter's pin and active bindings if their cursor reset still fails. If the stock cursor reset fails, retain the evidence and scope a code fix to the demonstrated failing layer before changing the shipped binding. Preserve user overrides and persisted monitor scale.

## Alternatives rejected

Binding listings alone do not demonstrate that a shortcut fires. Directly setting a Hyprland option would bypass the keyboard path. Resetting monitor scale from the cursor binding would alter a separate persisted preference.

## Risks

A guest without a usable graphical session or keyboard injection can produce no result. A monitor already at the end of its allowed range cannot validate the scaling command.

## Verification

Capture the exact installed pins, loaded bindings, guest input and before/after values for both settings. Prove the probe fails when the reset binding is removed from the disposable configuration. Run the positive sequence with the stock package. Use a user-facing explanation if the stock sequence passes, or require red and green evidence for a scoped fix if it reproduces.
