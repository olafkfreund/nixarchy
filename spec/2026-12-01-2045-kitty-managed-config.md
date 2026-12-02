---
status: approved
issue: 2045
intent: intent/2026-12-01-2045-kitty-managed-config.md
---

# Spec: Preserve managed terminal configs during activation

## Design

Fix `bridge_terminal_config` in `nixarchy-omatheme`, which owns the `nixarchyThemeEngineTerminals` Home Manager activation. Keep the activation after `linkGeneration`. For Kitty, Foot and Ghostty, preserve every existing config path, including dangling symlinks and regular files. Create a default only when the terminal is enabled and installed and its config path is absent. Users can opt into runtime theming by declaring the theme include in their managed config.

Pin the corrected `nixarchy-omatheme` revision in the consuming flake. Document recovery for an already replaced config. Move the regular file to an unused backup path without overwriting an existing backup, then use the normal NixOS rebuild to restore the declared link.

## Alternatives rejected

Copying a symlink target and renaming the copy over the link breaks Home Manager ownership even when the bytes match. Moving activation earlier leaves the destructive behavior in the shared helper.

## Risks

A dangling symlink fails a target-existence check. Check the link itself before treating a path as absent. An existing regular file may contain user edits, so recovery must be explicit.

## Verification

Run the real Home Manager activation in an isolated fixture for each terminal. With the old input, capture the failure when activation replaces a link created by `linkGeneration`. With the corrected pin, verify that the same link and its target content survive, a dangling link retains its destination, and a regular file retains its contents.

Start with absent configs and verify that only enabled, installed terminals receive defaults. Run activation again to confirm it preserves those files. Use disposable homes throughout.
