---
status: approved
issue: 1985
author: x
---

# Intent: Classify the next Quattro user migrations

## Problem

Quattro revision `2e7816829b015f6fdde1d4a683b14552a560673d` adds
migrations `1796124612`, `1796126326`, and `1796128215`. The first
removes obsolete local-model icons and refreshes the launcher. The second
redraws theme icons. The third invokes a new agy installer and updates
Antigravity settings in the user's home. The new scripts lack Nixarchy
decisions. [Upstream changes](https://github.com/omacom/omarchy/compare/8d1feb9b57303c0de171f20b5880fe45fe627fd1...2e7816829b015f6fdde1d4a683b14552a560673d)

## Proposed outcome

Each new migration and any command it invokes has an explicit NixOS
decision. Eligible icon updates reach users. Existing managed files,
user settings, and user choices about the agent remain protected. Edge
can verify the current Quattro head with the earlier launcher work and
the Apple package decisions from #2040.

## Affected users and systems

Edge users with local model launchers, theme icons, or Antigravity
configuration.

## Constraints

- Keep declarative agent installation and activation under their existing
  ownership. Preserve existing user settings and managed links.
- Use disposable fixtures to verify user-file and command behavior.
- Check the actual current upstream pin and retain the ordinary Edge
  verification and promotion requirements.

## Open questions

None. The spec will record which effects belong in a NixOS migration.
