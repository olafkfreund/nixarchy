---
status: approved
issue: 2260
author: x
---

# Intent: the menu rows nixarchy adds are translated like Omarchy's own

## Problem

With the desktop in Chinese, Omarchy's own menu rows appear in Chinese, but
every row nixarchy adds stays in English. The reporter's screenshots (#2260)
show four of them:

- **Backup and recovery**, under System;
- the **Nixarchy** submenu, with **Nixi** and **Sandbox**;
- **Local AI** and **Remote desktop**, under Setup.

Omarchy translates its menu by row id. `default/i18n/<code>/menu.json` maps an
id to a label, title and description (`shell/plugins/menu/MenuModel.js`,
`applyTranslations`). Omarchy ships those catalogs for 51 locales and applies
them to its default rows only, before user rows merge. nixarchy's rows reach the
menu in two ways, and neither gets a translation:

- **Rows in the default menu file with ids the catalogs lack.** 14 of the 515
  ids in the shipped `default/omarchy/omarchy-menu.jsonc` have no `zh-CN`
  entry: `setup.local-ai`, `setup.remote*` and `trigger.ask*`.
- **Rows that are not in the default menu file at all.** `system.recovery`,
  the `nixarchy` submenu and Sandbox reach the menu through another layer.
  `modules/apps.nix` places the merged menu at `nixarchy/omarchy-menu.jsonc` in
  the user's config. Rows there never pass through the translation step, which
  runs on default rows only.

So nixarchy's own features are the only part of the menu a non-English user
reads in English.

## Proposed outcome

- **O1.** With the desktop language set to a locale Omarchy ships, every menu
  row nixarchy adds shows a label in that language, as Omarchy's rows do.
- **O2.** A check fails when a nixarchy menu row has no catalog entry in a
  locale Omarchy ships, and names the row and the locale.
- **O3.** A user's own rows in `~/.config/omarchy/extensions/omarchy-menu.jsonc`
  still win over every translation, as upstream intends.

## Affected users and systems

- Everyone using a desktop language other than English: 51 locales ship.
- `modules/apps.nix` (where the rows are defined), the build of the tree's
  `default/i18n`, and a new or extended check.
- Edge and `main` both: the rows and the catalog format are the same on both
  pins.

## Constraints

- The catalogs stay upstream's files, with our entries merged in at build. A
  hand-edited copy would drift at every Omarchy bump.
- A missing entry falls back to English row by row, as upstream's does. A
  missing catalog entry must never break the menu.
- No change to Omarchy's translation code. If the second path (rows outside the
  default file) cannot be translated without one, that is a finding for the
  spec, not a patch to carry.

## Open questions

- **Who writes the translations?** 14 or more rows times 51 locales is several
  hundred strings. Options:
  - I write them all, machine-translated with care, and the PR invites native
    speakers to correct them;
  - only the locales someone has asked for (`zh-CN`, `zh-TW`) now, with the
    check listing the rest as known gaps.

  My recommendation is all 51 now. Upstream's catalogs are themselves largely
  machine-written, and a passable label beats English for every reader.
- Names stay as they are in every locale: **Nixi**, **Nixarchy**, **Git**,
  **gliff**. Is that right?
