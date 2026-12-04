---
status: approved
issue: 2132
---

# Carry the new Quattro sleep-lock helper safely

## Problem

Quattro `9d4db78` cannot be packaged with the current sleep-lock substitution. Its new user migration is unclassified. The release verified its previous pin while retaining the Nixarchy fixes.

## Proposed outcome

The exact upstream candidate builds and its compatibility ledgers pass. The installed full desktop still secures the session across shell generations and keeps the current service lifetime.

## Constraints

Keep Tiny unavailable on Nixarchy. Preserve user units, managed files, and the selected display manager. Do not add unconditional ROCm packages or run Arch installers. Leave the active fallback release on its verified candidate.
