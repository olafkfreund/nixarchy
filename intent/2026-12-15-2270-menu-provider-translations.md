---
status: approved
issue: 2270
author: x
---

# Intent: nixarchy-menu shows the menu in the desktop's language

## Problem

With nixarchy-menu as the menu (`programs.nixarchy.menu.default =
"nixarchy"`, or Setup > Defaults > Menu), every row stays in English on a
desktop set to another language. Omarchy's rows and nixarchy's own are both
untranslated, although the catalogs exist and the stock menu uses them.

The stock menu (`shell/plugins/menu/Menu.qml`) watches
`~/.config/omarchy/language`, loads `default/i18n/<code>/menu.json`, and runs
`MenuModel.applyTranslations` on the default rows before
`mergeMenuSources(translated, user, rootLabel)`. nixarchy-menu's provider
(`providers/OmarchyMenu.qml` in olafkfreund/nixarchy-menu, pinned here at
cfb4fc1e) calls `mergeMenuSources(defaultMenuItems, userMenuItems)` directly:
it never reads the language, never loads a catalog and never translates.

Both of nixarchy's Omarchy pins have what the provider needs: main's v4.6.1
`MenuModel.js` defines `applyTranslations` and the three-argument
`mergeMenuSources`, and ships `default/i18n/<code>/menu.json` (for example
`de/menu.json`). #2260 put nixarchy's own rows in those catalogs.

Found by Codex's diff review of #2269.

## Proposed outcome

- **O1.** With nixarchy-menu as the menu and `~/.config/omarchy/language` set
  to a language that has a catalog, the menu's rows (Omarchy's and
  nixarchy's) carry the catalog's labels, the same as the stock menu shows for
  the same rows.
- **O2.** Changing the language under Setup retitles nixarchy-menu without a
  shell restart, as it does the stock menu.
- **O3.** A missing language file, or a language with no catalog, leaves the
  rows in English, as the stock menu does.
- **O4.** A check in this repository drives the provider's own load path with
  a catalog and fails if the provider stops translating.

## Affected users and systems

- Users who choose nixarchy-menu on a desktop in a language other than
  English.
- olafkfreund/nixarchy-menu (the provider), and nixarchy's pin of it in
  `flake.nix`.
- The owner's machines (p620, razer) after the pin moves.

## Constraints

- Translate the way the stock menu does (same file, same catalog path, same
  `MenuModel` functions), so one catalog serves both menus and nothing is
  duplicated.
- A user's own rows in `extensions/omarchy-menu.jsonc` are never translated:
  they are merged after translation, as in the stock menu.
- The fix lands in olafkfreund/nixarchy-menu and reaches nixarchy through a
  pin bump; nixarchy carries no patch over it.

## Open questions

None. nixi's `MenuSearch.qml` has the same gap (it merges the default rows
with no catalog); the owner chose a separate issue for it, #2282, so this task
stays one change in nixarchy-menu plus its pin bump and check here.
