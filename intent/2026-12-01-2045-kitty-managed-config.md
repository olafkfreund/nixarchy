---
status: approved
issue: 2045
author: x
---

# Intent: Preserve managed Kitty configuration

## Problem

The reporter manages `kitty/kitty.conf` with Home Manager. During activation,
the pinned `nixarchy-omatheme` terminal bridge copies the linked config,
adds the runtime theme include, and replaces the link with the copy. On the
next NixOS rebuild, Home Manager reports a collision at its managed path.
[Pinned activation source](https://github.com/olafkfreund/nixarchy-omatheme/blob/51fb12943b66389da778af42926e06e80691dd53/modules/nixos.nix#L462-L526)

## Proposed outcome

First and repeat activation preserve Home Manager-owned and user-owned
terminal links and leave their targets intact. An existing regular config
stays intact. A missing config can still receive the default runtime theme
include. Users who already hit the collision have a recovery path that
preserves the replacement file and any edits they made.

## Affected users and systems

Nixarchy users with Kitty theme integration, and users of Foot or Ghostty
where the same terminal bridge handles their config.

## Constraints

Use disposable homes to exercise first and repeat activation against a
managed link, a user-owned link, an existing regular file, and a missing
config. Confirm the next Home Manager activation can retain its managed link.
Keep real user config and settings outside the test.

## Open questions

The spec will define how managed terminal configs opt into the runtime theme
while keeping their links intact.
