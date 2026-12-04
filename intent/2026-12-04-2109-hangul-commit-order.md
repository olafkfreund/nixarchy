---
status: approved
issue: 2109
author: x
---

# Intent: the Hangul subtest stops asserting an order fcitx5 does not guarantee

## Problem

`checks.session` failed on #2107 with `expected '안녕 ', got '안 녕'`. The Hangul cases type a trailing space. That space commits the preedit `녕` and is also passed through as a raw key, and the two can reach the terminal in either order. `main` passes this check most of the time. A pull request that touches nothing near input methods can still fail it.

## Proposed outcome

The Hangul cases prove the same things (the engine composes, and the `us` layout holds on German keys) without depending on the order between committed text and a raw key.

## Affected users and systems

`tests/session.nix` only. No shipped behaviour changes.

## Constraints

The check must still fail when Hangul does not compose or when the layout is wrong (§1).

## Open questions

None.
