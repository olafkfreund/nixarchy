---
status: approved
issue: 2085
author: olafkfreund
---

# Intent: Preserve model launcher icons managed by the user

## Problem

The shipped `omarchy-models-launchers` helper can overwrite or prune an existing custom SVG or a Home Manager link. RC2 writes the tile directly. RC3 links to a generated fallback. RC3 also introduces migration `1796124612`, which can invoke the helper at login for existing users. Other model-management commands can call the helper independently of that migration.

## Proposed outcome

Model launcher changes and the RC3 login migration preserve user-drawn and Home Manager icons, including files reached through managed ancestors. Eligible generated icons still refresh and stale generated artifacts can be cleaned up. Fixtures exercise the shipped helper and the migration routes with user-owned, generated, and managed paths on RC2 and RC3, plus retained Quattro compatibility.

## Affected users and systems

Nixarchy users with local-model launchers, custom icon files, or icon paths managed by Home Manager. Coordinate the RC3 login path with the promotion PR, which can reuse the already tested guarded migration or defer its execution.

## Constraints

Keep the selected icon set and existing model launch behavior. Preserve any icon whose provenance is ambiguous. Stage tests under isolated user directories. The plain-file overwrite in upstream Omarchy is a separate upstream contribution.

## Open questions

None. The spec will define which existing generated files can be recognized safely on each pin.
