---
status: approved
issue: 2130
intent: intent/2026-12-04-2130-game-vibes-alias.md
---

# Recognize the historical Game Vibes desktop file

## Design

Extend the existing exact-copy alias check for `Game Vibes.desktop` to accept the verified SHA-256 of the first upstream copy. Keep the current exact stock check and the effective canonical desktop check. Use the absolute Nix coreutils path for the hash command. The scanner reports the existing alias record and does not modify either launcher.

## Verification

Reconstruct the historical fixture from the current stock file by removing the one field upstream added, and confirm its digest against the historical upstream blob. Test the emitted alias, file preservation, an edited copy, a symlink, and a hidden canonical entry. Run the packaged launcher check on stable and public Edge.
