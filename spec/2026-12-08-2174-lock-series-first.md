---
status: approved
issue: 2174
intent: intent/2026-12-08-2174-lock-series-first.md
---

# Spec: lock series first

## Design

Move the owed `locked` poll from before `shot_series("owe-lock")` to after the `holds_still` assertion. owed's `locked` is OR'd from logind and Hyprland, and both still read locked after DPMS turns the display off, so reading it later loses nothing.

## Alternatives rejected

- A shorter interval or fewer readings: weakens `holds_still`, which must span more than one colour of the video.
- Raising the lock screen's DPMS timeout in the test: changes the product under test to suit the probe.

## Risks

None outside the check. If owed stopped seeing the lock, the assertion still fails, a few seconds later.

## Verification

A local `session` run with a 3 s sleep injected before the moved poll passes (the poll no longer sits in the window); the same sleep before the series fails with "blanked before one video loop".
