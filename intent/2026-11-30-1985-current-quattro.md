---
status: approved
issue: 1985
author: x
---

# Intent: Resume promotion of current Omarchy quattro

## Problem

Nixarchy edge is held on Omarchy `745271c`. The approved catch-up carry targets `5f40bae`, but current quattro has moved to `885482ad`. Source comparisons found new packages, system files and user migrations beyond the approved carry. The edge workflow leaves the held issue open until it verifies and promotes current quattro.

## Proposed outcome

Publish a verified current quattro revision on edge and let the promotion workflow resolve #1985. Razer and p620 can build and activate the resulting configuration, reach the expected display manager, and retain their rollback generations.

## Affected users and systems

Edge consumers, the p620 CI runner, and the razer and p620 desktops.

## Constraints

Use the established edge verification and promotion workflow. Classify new upstream behavior explicitly, including the Chromium extension installer that ships a sudoers rule. Preserve declarative user settings and keep the published edge revision available until the candidate passes.

## Open questions

None.
