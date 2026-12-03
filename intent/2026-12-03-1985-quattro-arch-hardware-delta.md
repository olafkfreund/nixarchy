---
status: approved
issue: 1985
author: Olaf
---

# Intent: Take the Quattro hardware update delta safely

## Problem

Quattro moved from `e52b69d3` to `c82aef5e` while Edge was in rehearsal.
The new upstream update chain carries Arch-only Apple graphics and package
changes, plus a Surface hardware installer.

## Proposed outcome

Edge can publish the reviewed Quattro revision with its translations and
normal command behavior. NixOS keeps control of system packages and
hardware configuration.

## Affected users and systems

Edge, the stable fallback, and the planned greetd rollout to razer and p620.

## Constraints

Preserve published Edge history. Exercise Arch-only dispositions with
recording fixtures and keep the established hosted publication gates.

## Open questions

None.
