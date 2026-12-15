---
status: approved
issue: 2270
intent: intent/2026-12-15-2270-menu-provider-translations.md
---

# Spec: nixarchy-menu shows the menu in the desktop's language

## Design

Four changes:
- copy the stock menu's translation into the provider;
- keep English search working the way the stock menu does;
- move nixarchy-menu's own Omarchy pin to one that has catalogs, and add a
  check there that drives the provider;
- bump the pin in nixarchy and run that same check against what nixarchy
  ships.

### 1. The provider translates the way the stock menu does

In olafkfreund/nixarchy-menu, `providers/OmarchyMenu.qml`, copy what Omarchy
v4.6.1's `shell/plugins/menu/Menu.qml` does (lines 67-69, 324-338, 348-353
and 1403-1423 there):

- **Three new properties:**
  - `property string language: "en"`;
  - `property var menuCatalog: ({})`;
  - `readonly property string languagePath`, with the stock expression:
    `OMARCHY_LANGUAGE_FILE`, else `$XDG_CONFIG_HOME/omarchy/language`, else
    `$HOME/.config/omarchy/language`.
- **`parseCatalog(raw)` and `setLanguage(raw)`**, copied as they are.
  `setLanguage` keeps the `^[a-z]{2,3}(-[A-Za-z]{2})?$` check, which falls
  back to `en`, and leaves out the stock menu's keybinding timers: the
  provider has no keybindings.
- **`rebuildItemsFromSources(skipGuards)`** becomes
  `MenuModel.applyTranslations(root.defaultMenuItems, root.menuCatalog)`, then
  `MenuModel.mergeMenuSources(translated, root.userMenuItems, root.menuCatalog.root && root.menuCatalog.root.label)`.
  A rebuild caused only by the catalog passes `skipGuards` and does not run
  `evaluateGuards()` again, the same as the stock menu: a new title cannot
  change any `when` or `checked` answer.
- **Two new `FileView`s:**
  - `languageFile` watches `languagePath`. `onLoaded` calls
    `setLanguage(text())`; `onLoadFailed` calls `setLanguage("")`.
  - `menuCatalogFile` watches
    `omarchyPath + "/default/i18n/" + language + "/menu.json"`. It parses the
    catalog and rebuilds the rows when the file loads; when the load fails, it
    sets an empty catalog and rebuilds.

  Both use `printErrors: false` and `onFileChanged: reload()`.
- **`reload()`** also reloads both new files, as the stock `refresh()` does.

The user's extension rows are merged after translation, so they are never
translated, and a user's retitle of a default row still wins.

### 2. English search keeps working

`applyTranslations` moves a row's English label into `searchTerms`. The stock
menu matches on aliases plus `searchTerms` (`MenuModel.js:373`). The
provider builds its search keywords from aliases and the leaf id only
(`OmarchyMenu.qml:291`), and never reads `searchTerms`. Without a change, an
English query such as "passwordless" would stop finding a translated row.
`searchInfo`'s keywords therefore also include `entry.searchTerms`.

### 3. nixarchy-menu's own Omarchy pin, and a check that drives the provider

nixarchy-menu's flake pins Omarchy v4.0.4 (`flake.nix:13`), and only
nixarchy overrides it. v4.0.4 is older than the catalogs, so the repo's own
checks could not exercise translation, and the provider would call a
function that tree may not have. The pin moves to v4.6.1, the tag nixarchy's
`main` builds, in `flake.nix` and `flake.lock`. All of nixarchy-menu's
checks are rerun under it.

Add `tests/translation_check.py`, in the shape of `catalog_check.py`:

- **The environment is explicit.** The shell runs with:
  - `HOME`, `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_STATE_HOME`,
    `XDG_CACHE_HOME` and `XDG_RUNTIME_DIR` all set to temporary
    directories, so the real `~/.config/omarchy/language` is never read;
  - `OMARCHY_PATH` set to the tree under test.
- **The user's fixture** goes where the provider reads it,
  `$HOME/.config/omarchy/extensions/omarchy-menu.jsonc`. It adds a row
  `test.mine` labelled `Mine` and retitles `system.shutdown` to
  `My shutdown`.
- **The expected labels come from the inputs, not from the provider's
  output.**
  - The ids are every id in the tree's default `omarchy-menu.jsonc`, plus the
    injected `root`. A provider that drops a row then fails with that id
    named.
  - In English, each id's label is the one in the JSONC (`root` is `Go`).
  - In German, an id with a `label` in `de/menu.json` takes that label, and
    the rest keep the English one.
  - In every phase, the two user rows are then laid over the top.
- **The phases change the language file while one shell runs**, and wait up
  to 10 seconds for the rows to match:

  | Phase | Language source | Expected |
  |---|---|---|
  | a | no file anywhere | English |
  | b | `$XDG_CONFIG_HOME/omarchy/language` = `de` (the Setup path; `OMARCHY_LANGUAGE_FILE` unset) | German |
  | c | the same file = `xx` (valid, no catalog) | English |
  | d | the same file = `de` again | German, with no restart |
  | e | in German, the query `passwordless` | finds `setup.security.passwordless-login` through its English `searchTerms` |

  Phase e runs the provider's own `query()`, as `catalog_check.py` does.
- **Required rows.** The script takes optional required ids whose German label
  must differ from the English one. When the check runs against nixarchy's
  tree, nixarchy passes `install.package` (`Paket`), one of nixarchy's rows,
  and `setup.security.passwordless-login` (`Passwortlose Anmeldung`), one of
  Omarchy's. That also catches passing the wrong tree.
- **No reload fallback.** If `FileView` does not see the file change in the
  build sandbox, the check stays red, and O2 needs a new plan rather than a
  harness that calls `reload()` for the watcher.
- **Choosing the provider.** `PLUGIN_DIR` picks which provider the script
  loads. By default it is this repository's source.

### 4. nixarchy: bump the pin, and add `checks.menu-translations`

- Move `flake.nix`'s `nixarchy-menu` url to the merged commit, and update
  `flake.lock`. nixarchy's `inputs.omarchy.follows` stays as it is.
- Add `tests/menu-translations.nix`, a `runCommand` that runs
  `${inputs.nixarchy-menu}/tests/translation_check.py` with:
  - `PLUGIN_DIR` set to the built plugin (`defaultPluginSet.menu.src`);
  - `OMARCHY_PATH` set to nixarchy's own `omarchy` package;
  - the two required rows above.
- Wire it as `checks.menu-translations`. `generated-checks.sh` runs it on
  pull requests (§4).
- The break proof is a scratch derivation:
  - it copies `${menuPlugin}` to `$TMPDIR`;
  - it replaces the `applyTranslations(...)` call with
    `root.defaultMenuItems`;
  - it greps the copy to prove the edit landed;
  - it runs the script against the copy.

  It must fail on a non-root default row.

nixi's search has the same gap. It is #2282, not part of this task.

## Alternatives rejected

- **Patch the provider in nixarchy.** The intent rules it out, and a patch is
  re-applied at every bump.
- **Translate inside `mergeMenuSources`.** `MenuModel.js` is Omarchy's file.
- **A grep for `applyTranslations` in the built QML.** That is a content test
  (§1).
- **A fixture catalog written into the test.** It can drift from the real
  catalog layout. Reading the tree under test keeps the check honest under
  both pins.
- **Comparing against the stock menu running beside it.** Both call the same
  `applyTranslations` on the same catalog, so it adds nothing.
- **Guarding `applyTranslations` with `typeof` instead of moving the pin.**
  The repo's own checks would then test the untranslated path only, and
  would never see translation.
- **Calling `reload()` from the harness when the watcher is silent.** A
  broken watcher would then pass O2.

## Risks

- **Moving nixarchy-menu's Omarchy pin** from v4.0.4 to v4.6.1 can turn its
  other checks red where they assumed v4.0.4. Any such check is fixed in the
  same pull request.
- **An Omarchy without `applyTranslations`** makes every rebuild throw. Both
  of nixarchy's pins and nixarchy-menu's new pin have it.
- **File watching in the build sandbox** may not fire. The check then fails;
  it cannot pass falsely, because each phase has a timeout.
- **Search ranking** changes slightly: rows gain their English label as a
  keyword. That is what the stock menu does.
- **p620 and razer** get it on the next deploy, after the usual queue check
  and bus announcement.

## Verification

- **O1:** phase b, plus the required rows, in `checks.menu-translations`
  against the built plugin and nixarchy's tree. After the deploy, on p620:
  with `de` set, open nixarchy-menu.
- **O2:** phases b to d, which change the file under one running shell.
- **O3:** phases a and c.
- **O4:** `checks.menu-translations` goes red under the scratch-derivation
  break, with a non-root row named, then green. The same break, against
  nixarchy-menu's `quickshell` check on its own source, goes red too.
- **English search:** phase e. Its own break is removing `searchTerms` from
  the keywords: phase e must then fail.
