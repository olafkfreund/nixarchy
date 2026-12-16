---
status: approved
issue: 2298
author: x
---

# Intent: an edge alert reopens its last issue instead of filing a new one

## Problem

`.github/scripts/edge-report.sh` files "The Omarchy edge channel is not
publishing" and "Omarchy quattro is held back" when edge fails or holds, and
closes them when edge recovers. It already reuses an issue that is still open
(`find_issue`, line 17). But edge fails and recovers often, usually within the
day, so each recovery closes the issue and the next failure files a fresh one.

In the month to 2026-12-16 that produced 24 "not publishing" issues and 14
"held back" issues, one after another (#1806, #1821, #1837 … #2267, #2274).
With the nightly review, three titles were a quarter of the 199 issues opened.
Each is a new notification, a new board item and a new close. The history of
one recurring condition is split across dozens of issues, so nobody can read
how often edge fails, or why, in one place.

## Proposed outcome

- **O1.** When edge fails or holds and no issue of that kind is open, the
  report reopens the most recent closed issue of that kind and comments the
  new failure on it, instead of creating an issue. A new issue is filed only
  when none of that kind exists.
- **O2.** Recovery still closes the issue, with a comment, as today.
- **O3.** Each comment still carries the failure digest and run link, so a
  reopened issue reads as a dated log of that condition.
- **O4.** A check drives the script against a stubbed `gh` with a closed
  issue of each kind, and fails if the script creates an issue instead of
  reopening it.

## Affected users and systems

- `.github/scripts/edge-report.sh`, and the `omarchy-edge.yml` job that runs
  it. The owner, who receives the notifications.
- The board and the nightly review's `board` row, which see fewer items.

## Constraints

- A changed workflow script is a CI change: the owner merges it.
- The held-back escalation comment (after 20 hours) and its timing stay.
- The script keeps its existing guards: `out=$(cmd) || return`, no
  `mapfile < <(cmd)` (§4, §5); a failed issue lookup must not read as "no
  issue" and create one.

## Open questions

None. The reopen window (reopen any earlier issue of the kind, or only one
closed within N days) is a design choice for the spec; the recommendation is
"always reopen the latest", since a long gap is still the same condition.
