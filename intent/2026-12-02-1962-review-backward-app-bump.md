---
status: approved
issue: 1962
author: x
---

# Intent: Stop nightly review from asking for older app versions

## Problem

The review on main at `7b575cd9` reports a single finding. It treats Local AI pinned at `0.20.4` as needing a bump to GitHub's latest published release `0.20.3`. Upstream already has the `v0.20.4` tag at `a9bcccf1`, two commits ahead of `v0.20.3`, without a published release entry at that tag. The app review currently treats any unequal versions as a bump finding.

## Proposed outcome

The review recognizes the verified newer tag and does not recommend moving backwards. It still flags a genuine newer eligible upstream version and reports an unavailable or indeterminate upstream version accurately. A fresh run on the tested merged revision can close #1962 if the report has no remaining findings.

## Affected users and systems

The nightly review and its #1962 tracker. The scheduled app updater and package selection keep their current policy.

## Constraints

Keep the pinned Local AI package at `0.20.4` or later as determined by the existing updater policy. Preserve exact-match and genuinely behind cases. Prove the misleading row fails the existing behavior and passes the corrected comparison. Record the successful installer run and fresh review for the exact merged revision.

## Open questions

None.
