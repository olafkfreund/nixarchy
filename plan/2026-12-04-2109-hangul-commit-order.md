---
status: approved
issue: 2109
spec: spec/2026-12-04-2109-hangul-commit-order.md
tiers:
  1: light — two test lines and a comment in one file, with checks.session as the check
reviewers:
  - codex: diff review (agent-team mode)
---

# Plan: the Hangul subtest stops asserting an order fcitx5 does not guarantee

Both Hangul `type_keys` cases in `tests/session.nix` type `dkssud` and expect `안녕`. Return commits the preedit and its newline is dropped, so nothing is asserted about the order of committed text and a raw key (#2109). No other case changes: mozc, pinyin and cangjie5 consume their space as a candidate choice, and chewing has none.

## Steps

1. `tests/session.nix`: in the engines tuple, `("hangul", "dkssud ", "안녕 ")` becomes `("hangul", "dkssud", "안녕")`, and its comment says Return commits the syllable. `type_keys("dkssud ", "안녕 ", "Hangul with profile alignment", "hangul")` becomes `type_keys("dkssud", "안녕", ...)`. Verify with `checks.session`.
   Traps: §6 VM tier (no busy self-hosted runner). §5: `nix fmt` after editing a `.nix` file. §1: the break must land, so check with `git diff` before trusting a red.

## Tests

- Break: the alignment case expects `안녕x`. `checks.session` fails on that assertion.
- Green: `checks.session` passes.

## Rollback

Revert the commit.
