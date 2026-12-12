---
status: draft
issue: none
author: TheDave94
---

# Intent: a stale screensaver cannot survive the lock, because it is killed by its nix store path

## Problem

The vendored screensaver is packaged under `/nix/store`, while Omarchy's lock kills it with a
pattern rooted at `/usr/lib`. On nixarchy the pattern never matches: a screensaver that was
already running when the lock engaged survives it, keeps a black overlay over the lock screen,
and reads to the person as the display waking and going dark again. Measured on real hardware,
2026-12-06.

## Proposed outcome

Locking ends any running screensaver whichever store path it came from, and the pkill pattern
still cannot match its own argv.

## Affected users and systems

`pkgs/omarchy/default.nix` (the `omarchy-system-lock` substitution) and whatever ships alongside it.

## Constraints

The replacement must work for `/usr/lib` and `/nix/store` alike, and must keep the bracket that
keeps `pkill`'s own command line out of the match.

## Open questions

Whether upstream (`omacom/omarchy`) would rather take a path-agnostic pattern itself — if so this
patch retires at the next bump instead of being carried.
