---
status: approved
issue: 1985
intent: intent/2026-12-01-1985-quattro-migration-follow-up.md
---

# Spec: Classify the next Quattro user migrations

## Design

Record Edge-only decisions for `1796124612`, `1796126326`, and
`1796128215` in `data/user-migrations.nix`. Use
`data/user-migration-commands.nix` to account for the indirect icon
refresh and both agent installer commands. The icon refresh follows the
existing migration mechanism. The agent installer commands are excluded
with an explanation.

Port the local-model icon migration as an edited script. Remove only
user-owned regular SVGs in the local-model namespace that match a
known output of the previous Omarchy fallback renderer. The single
rectangle fragment in upstream is insufficient evidence of ownership.
Preserve links, unknown icon content, and managed directories. Refresh
icons through the existing theme command. Add the missing titlebar key
to recognized fallback launchers and leave managed, linked, or
customized launchers alone. The bulk regeneration command
replaces and prunes entries by filename, so it is unsuitable for
unclassified files in the user's home.

Port the theme-only migration using the same theme command. Respect
Nixarchy's managed paths and keep the existing icon set selection.
Verify both paths against the packaged command so an invocation of a
stub alone cannot establish that links survive.

Decline the Antigravity installer migration on NixOS. The declarative
agent installation and the user's current Antigravity settings own that
state. The migration must leave an absent installation absent and must
leave settings and links untouched when agy is present. Keep the Arch
OpenRazer dependency check under its existing exclusion.

## Alternatives rejected

- A filename or SVG fragment alone could misclassify a user-drawn icon.
- Unconditional launcher regeneration can overwrite customized files.
- Running the installer just to set one preference would couple a
  user settings write to Arch activation.

## Risks

Generated icons and third-party icons share the same directories.
Moving or deleting the wrong entry could hide a launcher or change a
custom theme. A later Quattro commit may change the renderer, migration
scripts, or command inventory before promotion.

## Verification

- Build the migration and package ledgers for the exact Edge candidate,
  retained Edge, and supported main pin.
- In disposable home fixtures, show that a known legacy fallback icon
  is refreshed, a custom SVG with the same rectangle is preserved,
  and links and managed paths remain intact. Exercise both icon
  migrations, existing launcher customizations, and a second run.
- Prove the installer migration is excluded using installed and absent
  agy fixtures with a managed settings file and a user-owned settings
  file. Verify that the commands and settings writes stay absent.
- Demonstrate a failing ownership regression check and a passing
  restored run. Require normal Edge verification and exact promotion
  readback before fleet rollout.
