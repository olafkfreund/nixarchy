---
status: approved
issue: 2130
---

# Show the stock Game Vibes launcher once

## Problem

An older unprefixed Game Vibes desktop file survives alongside Nixarchy's prefixed launcher. The scanner only recognizes copies of the current upstream file, so Quick Launcher shows two entries for the same stock app.

## Proposed outcome

Quick Launcher shows one stock Game Vibes entry when an older default file coexists with the effective, current package launcher.

## Constraints

Keep the legacy file on disk. Preserve edited entries, symlinks and explicitly overridden package entries. Avoid deduplication by display name.
