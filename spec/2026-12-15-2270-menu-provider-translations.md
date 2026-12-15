---
status: approved
issue: 2270
intent: intent/2026-12-15-2270-menu-provider-translations.md
---

# Spec: nixarchy-menu shows the menu in the desktop's language

## Design

Three changes: copy the stock menu's translation into the provider, add a
check in nixarchy-menu that drives the provider, then bump the pin in
nixarchy and run that same check against what nixarchy ships.

### 1. The provider translates the way the stock menu does

In olafkfreund/nixarchy-menu, `providers/OmarchyMenu.qml`, copy what Omarchy
v4.6.1's `shell/plugins/menu/Menu.qml` does (lines 67-69, 324-338, 348-353
and 1403-1423 there):

- Add three properties:
  - `property string language: "en"`;
  - `property var menuCatalog: ({})`;
  - `readonly property string languagePath`, with the stock expression:
    `OMARCHY_LANGUAGE_FILE`, else `$XDG_CONFIG_HOME/omarchy/language`, else
    `$HOME/.config/omarchy/language`.
- Add `parseCatalog(raw)` and `setLanguage(raw)`, copied as they are.
  `setLanguage` keeps the `^[a-z]{2,3}(-[A-Za-z]{2})?$` check, which falls
  back to `en`. It leaves out the stock menu's keybinding timers, because the
  provider has no keybindings.
- Change `rebuildItemsFromSources(skipGuards)` to
  `MenuModel.applyTranslations(root.defaultMenuItems, root.menuCatalog)`, then
  `MenuModel.mergeMenuSources(translated, root.userMenuItems, root.menuCatalog.root && root.menuCatalog.root.label)`.
  A rebuild caused only by the catalog passes `skipGuards` and does not run
  `evaluateGuards()` again, the same as the stock menu: a new title cannot
  change any `when` or `checked` answer.
- Add two `FileView`s:
  - `languageFile` watches `languagePath`. `onLoaded` calls
    `setLanguage(text())` and `onLoadFailed` calls `setLanguage("")`.
  - `menuCatalogFile` watches
    `omarchyPath + "/default/i18n/" + language + "/menu.json"`. When it
    loads, the catalog is parsed and the rows are rebuilt. When the load
    fails, the catalog becomes `{}` and the rows are rebuilt.

  Both use `printErrors: false`, and `onFileChanged: reload()`.
- `reload()` also reloads both new files, as the stock `refresh()` does.

The user's extension rows are merged after translation, so they are never
translated. A user's retitle of a default row still wins.

### 2. A check in nixarchy-menu that drives the provider

Add `tests/translation_check.py`, in the same shape as `catalog_check.py`:
- It starts a quickshell `shell.qml` that instantiates `OmarchyMenu`.
- It sets `OMARCHY_PATH`, `HOME` and `OMARCHY_LANGUAGE_FILE` to temporary
  paths.
- It writes one user extension row of its own and a retitle of one default
  row.

It changes the language file while the shell runs. In each phase it waits a
bounded time for the rows to settle, then compares them:

| Phase | Language file | Every default row the catalog labels | User rows |
|---|---|---|---|
| a | absent | the English label from the default `omarchy-menu.jsonc` | their own labels |
| b | `de` | the `de/menu.json` label; `root` is the catalog's `root.label` | their own labels |
| c | `xx` (valid code, no catalog) | English again | their own labels |
| d | `de` again | `de` labels again, with no restart | their own labels |

The expected labels are read from the `OMARCHY_PATH` tree the check is given,
not written into the test. So the same script checks any Omarchy tree. A
`PLUGIN_DIR` variable picks the provider to load: by default this repo's
source; nixarchy passes its built plugin.

The `quickshell` check in nixarchy-menu's `flake.nix` adds the script to its
list. That check already runs with `OMARCHY_PATH` set to the pinned Omarchy,
which ships `de/menu.json`.

### 3. nixarchy: bump the pin, and add `checks.menu-translations`

- Move `flake.nix`'s `nixarchy-menu` url to the merged commit, and update
  `flake.lock`.
- Add `tests/menu-translations.nix`, a `runCommand` that runs
  `${inputs.nixarchy-menu}/tests/translation_check.py` with:
  - `PLUGIN_DIR` set to the built plugin (`defaultPluginSet.menu.src`, as
    `menu-model-merge` uses it);
  - `OMARCHY_PATH` set to nixarchy's own `omarchy` package.

  That package's default menu holds nixarchy's rows, and its catalogs hold
  their translations (#2260). So the check proves O1 for both sets of rows,
  in the provider that ships.
- Wire it as `checks.menu-translations`. `generated-checks.sh` runs it on pull
  requests, with no workflow edit (§4).

nixi's search has the same gap. It is #2282, not part of this task.

## Alternatives rejected

- **Patch the provider in nixarchy** (a `substituteInPlace` or patch file).
  The intent rules this out, and a patch is re-applied at every bump.
- **Translate inside `mergeMenuSources`**, or in a helper shared with nixi.
  `MenuModel.js` is Omarchy's file. Changing it is an upstream change, and
  the stock menu already shows the call order to copy.
- **A grep for `applyTranslations` in the built QML.** That is a content
  test (§1): it passes if the call exists but is never reached, for example
  if the `FileView` points at the wrong path.
- **A fixture catalog written into the test.** It can drift from the real
  catalog layout. Reading the tree under test keeps the check honest under
  both pins (main's tag and edge's quattro commit).
- **Comparing against the stock menu running beside it.** It is heavier, and
  it adds nothing, because both menus call the same `applyTranslations` on
  the same catalog. Matching the catalog label is the same claim.

## Risks

- **An Omarchy whose `MenuModel.js` lacks `applyTranslations`** (before the
  i18n tags) would make every rebuild throw, and the menu would come up
  empty. Both pins nixarchy builds have it: v4.6.1 (checked) and edge's
  quattro commit (edge's `verify` runs the new check). No guard is added.
  Supporting an older Omarchy is not a goal of the provider.
- **File watching in the build sandbox.** Phases b to d depend on
  `FileView`'s watcher. If inotify does not fire there, the check fails;
  it cannot pass falsely, because each phase has a timeout. The fallback is
  to make the shell call `reload()` through the harness between phases, and
  that would be recorded as a deviation.
- **Users on nixarchy-menu** see translated labels after the pin moves. Search
  matches both the translated label and the English one (`applyTranslations`
  keeps the old label in `searchTerms`), so English search terms keep
  working.
- **p620 and razer** get it on the next deploy after the merge. The usual p620
  rules apply: check the queue, announce on the bus.

## Verification

- **O1:** phase b of `translation_check.py`, in nixarchy-menu's `quickshell`
  check and in nixarchy's `checks.menu-translations` against the built plugin
  and nixarchy's own tree (which includes `setup.security.sshd`). After the
  deploy, on p620: with `de` set, open nixarchy-menu and look at it.
- **O2:** phases b and d: the language file changes while the same shell
  process runs.
- **O3:** phase a (no file) and phase c (`xx`, which has no catalog).
- **O4:** `checks.menu-translations`. To prove it fails (§1): in a scratch
  tree, point `PLUGIN_DIR` at a copy of the plugin with the
  `applyTranslations` line reverted, and watch phase b fail with the row
  named. Then restore it and watch it pass. Do the same for the nixarchy-menu
  check against its own source.
