---
status: approved
issue: 1985
author: x
---

# Intent: quattro 15a2294 builds again

## Problem

Edge refused quattro `15a2294` (run 47172068680): hunk 4 of
`1625-no-mise-edge.patch` failed on `default/bash/init`, because quattro added
`_omarchy_transform_zoxide_init` to the `unset -f` line the hunk edits. Edge stays
on its older pin, so #1985 cannot close.

## Proposed outcome

`omarchy` builds on quattro `15a2294`, on `main`'s rc3 tag and on edge's
`885482a`, with `default/bash/init` naming no mise function on any of them.

## Affected users and systems

Edge and every host that follows it (p620, razer). `main`'s build is unchanged.

## Constraints

`checks.mise-free` must keep passing on every pin. No change outside the 1625 patch path.

## Open questions

None.
