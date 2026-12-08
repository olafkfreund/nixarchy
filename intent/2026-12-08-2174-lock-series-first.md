---
status: approved
issue: 2174
author: x
---

# Intent: the lock-screen series starts before the display blanks

## Problem

`checks.session`'s owe lock probe polls owed's `locked` field between locking and the screenshot series. On a slow hosted runner that poll took 2.4 s of the roughly 5 s before the lock screen turns the display off, leaving four readings where `holds_still` needs five. #2167 went red on it with no change to the session.

## Proposed outcome

The series runs straight after the lock is confirmed, so a slow status poll cannot eat its window. The check still asserts both properties.

## Affected users and systems

`tests/session.nix` only. No shipped code.

## Constraints

Keep the 0.4 s interval and five readings: they are what makes `holds_still` longer than one colour of the video.

## Open questions

None. Preapproved by the owner, 2026-12-08.
