---
status: approved
issue: 1985
author: x
---

# Intent: Classify the Quattro delta at `f0dc841c` for NixOS

## Problem

The Quattro candidate `f0dc841c` is 29 commits beyond the previously inspected candidate `31e1a0c`. Published Edge remains at `885482ad`. Three new migrations and the Epic menu actions need a NixOS safety classification.

| Migration ID | Upstream behavior |
| --- | --- |
| `1795986613` | Rewrites Arch GPU and boot configuration on MacBookPro16,1. |
| `1796163594` | Seeds Cliamp’s first-launch user defaults only when its config directory is missing. |
| `1796165559` | Replaces Arch NVIDIA 580xx DKMS packages with prebuilt packages and rebuilds the boot configuration. |

The new Epic install and remove actions use `pacman`. Removal also deletes local XDG data and Wine prefixes that can contain game saves. The notification source is unchanged at `f0dc841c`, so the known patch failure still blocks promotion.

## Proposed outcome

Maintainers can identify the safe NixOS disposition of each migration and each Epic menu action. Users retain control of their boot configuration, drivers, and Epic data. Cliamp users receive compatible first-launch defaults when the config directory is missing, and existing configurations, managed links, and dangling links remain intact.

## Affected users and systems

The assessment covers NixOS users tracking Quattro, particularly MacBookPro16,1 owners, NVIDIA 580xx users, Cliamp users, and Epic users with local Wine prefixes or game saves. It also informs maintainers deciding whether the candidate can advance to Edge.

## Constraints

- Use isolated tests against the exact candidate `f0dc841c9926b495d07fe6abfa725425179f903f` and published Edge pin `885482ad`.
- Keep system boot configuration and drivers untouched. Preserve user content, including local XDG data, Wine prefixes, and game saves.
- Preserve managed and dangling links, including a dangling link at Cliamp’s expected config directory.
- Treat the notification patch failure as a promotion blocker regardless of the migration and menu classifications.
- Keep this assessment independent of #2048 recovery on the published Edge pin and of prior bootloader and migration intents.

## Open questions

None.
