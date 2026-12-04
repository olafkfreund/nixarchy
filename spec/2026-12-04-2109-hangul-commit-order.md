---
status: approved
issue: 2109
intent: intent/2026-12-04-2109-hangul-commit-order.md
---

# Spec: the Hangul subtest stops asserting an order fcitx5 does not guarantee

## Design

Both Hangul calls in `tests/session.nix` type `dkssud` and expect `안녕`: the engines loop and "Hangul with profile alignment". The Return that `finish_typing` already sends commits the preedit, and its newline is dropped, so no raw key has to land after a commit. The loop's comment about the space goes.

## Alternatives rejected

- Accepting either order: that hides a real reordering in the space case and makes the expected value vague.
- Waiting between the syllables and the space: a sleep narrows the race without closing it.

## Risks

If Return did not commit Hangul's preedit, `안녕` would read as `안` and the check would fail outright. That is a visible failure, not a silent pass, and it is answered by running the check.

## Verification

`checks.session` passes. Break: expect `안녕x` on the alignment case and watch that assertion fail.
