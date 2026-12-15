---
status: approved
issue: 2282
intent: intent/2026-12-15-2282-nixi-search-translations.md
---

# Spec: nixi's menu search shows the menu in the desktop's language

## Design

### In olafkfreund/nixi-nixarchy

**`MenuSearch.qml` translates the default rows the way nixarchy-menu does
since #2270**, which copied Omarchy v4.6.1's `shell/plugins/menu/Menu.qml`:

- New properties `language`, `menuCatalog` and `languagePath`. The path is
  `OMARCHY_LANGUAGE_FILE`, else `$XDG_CONFIG_HOME/omarchy/language`, else
  `$HOME/.config/omarchy/language`, the order Menu.qml uses.
- Two watched `FileView`s beside the existing two
  (`MenuSearch.qml:520-536`):
  - `languageFile` reads the code, trims it, and on change loads the catalog;
    a missing file means English.
  - `menuCatalogFile` reads `$OMARCHY_PATH/default/i18n/<code>/menu.json`. A
    missing or unparsable catalog means no translation. `OMARCHY_PATH` is
    already the only data source (`MenuSearch.qml:46-49`), so the catalog
    comes from the same tree as the rows.
- `rebuild()` (`MenuSearch.qml:103-109`) becomes
  `mergeMenuSources(MenuModel.applyTranslations(defaultMenuItems,
  menuCatalog), userMenuItems)`. The user's rows are merged after translation
  and stay as written. Each FileView's `onLoaded`/`onFileChanged` ends in
  `rebuild()`, so a language change retitles the results with no restart
  (O3).
- **O2 needs no code of its own.** `applyTranslations` keeps the English
  label in the row's `searchTerms`, and Omarchy v4.6.1's `matchesQuery` and
  `searchScore` already read `searchTerms` (`MenuModel.js:373`), so the
  English word still finds the row. #2270 had to add `entry.searchTerms` to
  nixarchy-menu's own keyword line because that provider ranks with its own
  code; nixi uses `MenuModel`'s.

**nixi's own Omarchy pin moves from v4.0.4 to v4.6.1** (`flake.nix:7` and
`flake.lock`). v4.0.4's `MenuModel.js` has no `applyTranslations`, and nixi's
own checks build against that pin. nixarchy already passes its own Omarchy
(`inputs.omarchy.follows = "omarchy"`, `flake.nix:133`), so what users get
changes only through the QML.

**A new check in nixi, `checks.menu-translations`,** runs `MenuSearch.qml`
under headless quickshell against a fixture tree:
- an `OMARCHY_PATH` with two default rows and a `de/menu.json` catalog, and a
  language file under a private `XDG_CONFIG_HOME`;
- phases: English (no file), `de` (German labels; found by the German and the
  English word), back to a code with no catalog (English), and a user row
  that stays as written.
`MenuSearch.qml` imports `qs.Commons` but uses nothing from it (no
`Settings.`, `Style.` or `Logger.` reference), so the check puts a stub
`qs/Commons/qmldir` on the import path. It is modelled on nixarchy-menu's
`tests/translation_check.py` (#2270): the driver writes the files and reads
the rows the component prints.

### In nixarchy

- The `nixi` input moves to the merged nixi commit (`flake.lock`).
- **`checks.nixi-search-translations`** (`tests/nixi-search-translations.nix`,
  next to #2270's `tests/menu-provider-translations.nix`) runs nixi's check
  script against the `nixi` package nixarchy builds and the Omarchy this flake
  ships, requiring a real row nixarchy adds (`setup.security.passwordless-login`)
  and a stock one (`install.package`), as #2270's check does (O4).
- A line in `tests/AGENTS.md`, beside #2270's.

## Alternatives rejected

- **A patch over `MenuSearch.qml` in nixarchy.** The intent requires the fix
  upstream in nixi with a pin bump; a carried patch is re-applied at every
  nixi move.
- **Sharing nixarchy-menu's provider code with nixi.** They are separate
  repositories with separate releases; the shared part is `MenuModel.js`,
  which both already import from the same Omarchy.
- **Translating in nixi's Python search** (`tools/`). The menu rows are
  built in QML; translating them elsewhere would make a second copy of the
  catalog logic.
- **Only a static check** (grep `applyTranslations` in the QML). It passes
  with the call in the wrong place or a wrong path; #2270's check found a
  phase that passed broken only because it ran the component.

## Risks

- **The stub `qs.Commons`.** If `MenuSearch.qml` later uses something from
  it, the check fails to load the component, which is loud, not silent.
- **nixi's Omarchy bump.** Other nixi checks may assume v4.0.4's menu file;
  they are run on the bump and fixed in the same nixi PR, as #2270 did for
  nixarchy-menu.
- **Hosts.** p620 and razer get the new nixi at their next deploy after the
  pin moves. A broken catalog leaves English rows (the stock behaviour), not
  an empty search.

## Coexistence

Not applicable: no option, and no file outside nixi's own package changes on
a user's system. The language file and catalogs are Omarchy's, read only.

## Verification

- **O1, O2:** nixi's `checks.menu-translations`, phase `de`: rows carry the
  catalog's labels, and a query for the English word and one for the German
  word both return the row. Break: drop the `applyTranslations` call; the
  phase fails.
- **O3:** the same check's later phases (change of language without a
  restart; a code with no catalog; no file).
- **O4:** `checks.nixi-search-translations` in nixarchy against the shipped
  nixi and Omarchy. Break: a scratch derivation that runs it against the
  pinned pre-fix nixi (39af9e38); it fails on the first translated row.
