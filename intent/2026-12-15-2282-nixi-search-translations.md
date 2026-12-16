---
status: approved
issue: 2282
author: x
---

# Intent: nixi's menu search shows the menu in the desktop's language

## Problem

On a desktop set to a language other than English, nixi's menu search lists
the Omarchy menu rows with their English labels, and finds them only by their
English words. The stock menu and, since #2270, nixarchy-menu both show the
same rows translated.

nixi's `MenuSearch.qml` (olafkfreund/nixi-nixarchy, pinned here through the
`nixi` flake input) loads the default and user menu files and builds its rows
with `MenuModel.mergeMenuSources(root.defaultMenuItems, root.userMenuItems)`
(line 104). It never reads `~/.config/omarchy/language`, never loads
`default/i18n/<code>/menu.json`, and never calls
`MenuModel.applyTranslations`, which the stock `Menu.qml` does before merging.

Split out of #2270 so that task stayed one change in one repository.

## Proposed outcome

- **O1.** With `~/.config/omarchy/language` set to a language that has a
  catalog, nixi's menu search shows the catalog's labels for the default rows
  (Omarchy's and nixarchy's), the same labels the stock menu shows.
- **O2.** A translated row is found by its translated label and by its English
  one, as in the stock menu and nixarchy-menu.
- **O3.** Changing the language retitles the search results without a shell
  restart; a missing language file, or a language with no catalog, leaves the
  rows in English.
- **O4.** A check in this repository drives nixi's own load path with a
  catalog and fails if it stops translating.

## Affected users and systems

- Users of nixi on a desktop in a language other than English.
- olafkfreund/nixi-nixarchy (`MenuSearch.qml`), and nixarchy's `nixi` input
  pin in `flake.nix` and `flake.lock`.
- The owner's machines (p620, razer) after the pin moves.

## Constraints

- Translate the way the stock menu and nixarchy-menu do: the same language
  file, the same catalog path, the same `MenuModel` functions, so one catalog
  serves all three menus.
- A user's own rows (`extensions/omarchy-menu.jsonc`) are merged after
  translation and stay as written.
- The fix lands in olafkfreund/nixi-nixarchy and reaches nixarchy through a pin
  bump; nixarchy carries no patch over it.

## Open questions

None.
