---
status: draft
issue: 2270
spec: spec/2026-12-15-2270-menu-provider-translations.md
tiers:
  1: "standard — a new quickshell test script with four phases and file watching; its red run against today's provider is its check"
  2: "light — one QML file, about 35 lines copied from the stock Menu.qml, checked by step 1's script"
  3: "standard — a pin bump plus a new nixarchy check that runs the provider that ships; break proof against the built plugin"
reviewers:
  - codex (plan): agent-team plan review; steps 1 and 3 are standard
  - codex (diff): agent-team diff review, by a provider other than the implementer, over both repositories' diffs
files:
  - plan/2026-12-15-2270-menu-provider-translations.md
  - tests/menu-translations.nix
  - tests/AGENTS.md
  - flake.nix
  - flake.lock
  - "olafkfreund/nixarchy-menu: providers/OmarchyMenu.qml"
  - "olafkfreund/nixarchy-menu: tests/translation_check.py"
  - "olafkfreund/nixarchy-menu: flake.nix (one line in the quickshell check's list)"
dependencies:
  - flake.nix  # the nixarchy-menu input moves to the merged commit
  - flake.lock
---

# Plan: nixarchy-menu shows the menu in the desktop's language

Decisions carried over from the approved spec:

- **The provider translates the stock way.** `providers/OmarchyMenu.qml` in
  olafkfreund/nixarchy-menu copies what Omarchy v4.6.1's
  `shell/plugins/menu/Menu.qml` does (lines 67-69, 324-338, 348-353 and
  1403-1423):
  - It adds `language` (default `"en"`), `menuCatalog` (`{}`) and
    `languagePath`. The path is `OMARCHY_LANGUAGE_FILE`, else
    `$XDG_CONFIG_HOME/omarchy/language`, else `$HOME/.config/omarchy/language`.
  - It adds `parseCatalog` and `setLanguage`. `setLanguage` keeps the
    `^[a-z]{2,3}(-[A-Za-z]{2})?$` check with its fallback to `en`, and drops
    the keybinding timers.
  - It adds the `languageFile` and `menuCatalogFile` watchers.
  - `rebuildItemsFromSources(skipGuards)` runs `applyTranslations` before
    `mergeMenuSources(translated, user, root.menuCatalog.root && root.menuCatalog.root.label)`.
    A rebuild caused only by the catalog skips `evaluateGuards()`.
  - `reload()` also reloads both new files.
- **The user's extension rows are never translated**: they are merged after
  translation, and a user's retitle of a default row wins.
- **No guard for an Omarchy without `applyTranslations`.** Both pins nixarchy
  builds have it.
- **The check runs in both repositories.** nixarchy-menu's
  `tests/translation_check.py` runs four phases: no file → English; `de` → the
  catalog's labels; `xx` → English; `de` again with no restart. It reads the
  expected labels from the `OMARCHY_PATH` it is given. A `PLUGIN_DIR` variable
  selects the provider, defaulting to the repository's source. nixarchy's
  `checks.menu-translations` runs the same script against the built plugin and
  nixarchy's own `omarchy` package, which holds nixarchy's rows and their
  catalogs (#2260).
- **No patch in nixarchy.** The fix reaches it by a pin bump.
- **nixi's search is #2282**, not this task.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 with a catalog language set, nixarchy-menu's rows (Omarchy's and nixarchy's) carry the catalog labels | phase b of translation_check.py in checks.menu-translations (built plugin, nixarchy's tree) | pre-merge |
| O2 a language change retitles the menu without a shell restart | phases b and d, which change the language file under one running shell | pre-merge |
| O3 no language file, or a language with no catalog, leaves the rows in English | phases a and c | pre-merge |
| O4 a check here drives the provider's load path and fails if it stops translating | checks.menu-translations red against a plugin copy with the applyTranslations call reverted, then green | pre-merge |

## Steps

1. **nixarchy-menu `tests/translation_check.py` (new), and `flake.nix`'s
   `quickshell` check list (one line, after `tests/catalog_check.py`).**
   Work in `/mnt/data/vmtest/nixarchy-menu` on a new branch,
   `fix/2270-menu-translations`. Model the script on `tests/catalog_check.py`:
   - Copy `$PLUGIN_DIR/{providers,core}` into a temp dir and make the copy
     writable. `PLUGIN_DIR` defaults to the repository root.
   - Symlink `qs` to `$OMARCHY_PATH/shell`.
   - Write a `shell.qml` that instantiates `OmarchyMenu { id: menu }`.
   - Run `quickshell -p` with this environment:
     - `HOME`, `XDG_RUNTIME_DIR`, `XDG_CONFIG_HOME`: temp dirs, so the user's
       own config is never read;
     - `OMARCHY_PATH`: the tree under test;
     - `OMARCHY_LANGUAGE_FILE`: `<tmp>/language`, absent at start.

   The user's extension file adds a row `test.mine` (label `Mine`) and retitles
   `system.shutdown` to `My shutdown`.

   The Python side computes the expected labels:
   - English: the default `omarchy-menu.jsonc` labels, read through
     `MenuModel.parseMenuJsonc` in the QML;
   - German: every id with a `label` in `$OMARCHY_PATH/default/i18n/de/menu.json`
     that is also a merged row, plus `root`.

   Phases run in this order. Each one changes the language file and then polls
   (a QML `Timer` every 100 ms, at most 10 s) until every expected label
   matches. Each phase logs `PASS <phase>`, or `FAIL <phase> <id>: <got> != <want>`:
   - **a:** absent → English.
   - **b:** write `de` → German. `test.mine` stays `Mine`, and
     `system.shutdown` stays `My shutdown`.
   - **c:** write `xx` → English.
   - **d:** write `de` → German again.

   The Python driver writes the language file between phases when the QML
   asks for the next phase. A small `state` file in the temp dir signals it,
   or the driver polls stdout lines.

   Verify by:
   - `nix build .#checks.x86_64-linux.quickshell -L` on today's provider: it
     must go red, with phase b naming a row. That is the red run.
   - The same build after step 2: green.

   Deps: none.
   Traps:
   - A flake sees only tracked files: `git add` the new script before
     building (§5).
   - Run under bash with pipefail, or not piped (§1).
   - Cheap tier: one at a time under `flock /mnt/data/vmtest/codex-build.lock`
     (§6).
   - Quickshell prints a locale warning on stdout (§13), so parse only the
     `PASS`/`FAIL` markers.
   - Never let the default-path fallbacks read the real
     `~/.config/omarchy/language` (§4's hermetic rule): set every
     `XDG_*`/`HOME`.
   - If `FileView` watching does not fire in the sandbox, the phase times out
     red. Then call `menu.reload()` from the QML between phases, and record
     that under Deviations.

   Skills: none.

2. **nixarchy-menu `providers/OmarchyMenu.qml`.**
   - Add the properties after line 18 (`defaultMenuItems`).
   - Add `parseCatalog` and `setLanguage` before `rebuildItemsFromSources`.
   - Change `rebuildItemsFromSources` (lines 68-80) as the decisions say;
     `if (!skipGuards) root.evaluateGuards()`.
   - Make `reload()` (lines 82-85) reload `languageFile` and `menuCatalogFile`
     too.
   - Add the two `FileView`s after `userMenuFile` (line ~105).

   Verify by:
   - step 1's check: green;
   - nixarchy-menu's other checks (`nix flake check` is not how it works:
     build each `checks.x86_64-linux.*` name), all green.

   Then open the nixarchy-menu pull request: `Refs olafkfreund/nixarchy#2270`,
   signed, with "@codex review" posted. Merge it with `--auto --squash` once its
   CI is green.

   Deps: 1.
   Traps:
   - Copy the stock code rather than rewriting it.
   - The quickshell check's `checkSrc` rewrites the `MenuModel` import with
     `--replace-fail`, so leave the import line unchanged.

   Skills: none.

3. **nixarchy: pin bump, `tests/menu-translations.nix` (new), the
   `checks.menu-translations` entry in `flake.nix` (next to
   `menu-model-merge`), and one line in `tests/AGENTS.md`.**
   - `flake.nix:246`: change the `nixarchy-menu` url to the merged commit,
     then `nix flake update nixarchy-menu`.
   - The check is a `runCommand` with:
     - `nativeBuildInputs`: `quickshell` and `python3`, plus `qt6.qtbase`, as
       nixarchy-menu's `quickshell` check uses;
     - the environment that check sets: `QT_QPA_PLATFORM=offscreen`, plus
       `QML2_IMPORT_PATH` and `QT_PLUGIN_PATH`;
     - the command
       `PLUGIN_DIR=${menuPlugin} OMARCHY_PATH=${omarchy}/share/omarchy python3 ${inputs.nixarchy-menu}/tests/translation_check.py`,
       then `touch $out`.

     `menuPlugin` is `defaultPluginSet.menu.src`, as `menu-model-merge` gets
     it. Before relying on the built plugin, confirm it contains `providers/`
     and `core/`.
   - `tests/AGENTS.md`: one line describing the check.

   Verify by:
   - `nix build .#checks.x86_64-linux.menu-translations` (green).
   - Break proof: in a scratch tree, point `PLUGIN_DIR` at a writable copy of
     the plugin with the `applyTranslations` call replaced by
     `root.defaultMenuItems`. It must go red with phase b naming a row; then
     restore it and watch it go green.
   - `menu-model-merge`, `contribute-skill`, `why-pointers`, every
     `generated-checks.sh` target, `nix fmt -- --ci`, statix and deadnix: all
     green.

   Deps: 2, merged.
   Traps:
   - Make the break land and show it (`grep` the copy) (§1).
   - Write files with `printf` rather than a heredoc inside a `''` string
     (§5).
   - `nix fmt` after the edit (§5).
   - No `$out` line may hold a path from `self` (#2276).
   - Read `generated-checks.sh` rather than editing a workflow (§4).

   Skills: none.

## Post-merge

1. Deploy p620 and razer:
   - Before p620, check the self-hosted runners and the install queue,
     then announce on the bus.
   - On p620, with `de` written to `~/.config/omarchy/language`, open
     nixarchy-menu and see German rows; set the language back afterwards.

## Tests

- nixarchy-menu: `nix build .#checks.x86_64-linux.quickshell` (red before
  step 2, green after), plus every other check there.
- nixarchy: `nix build .#checks.x86_64-linux.menu-translations`, its break
  proof, `menu-model-merge`, and the `generated-checks.sh` targets.

## Rollback

- Revert the nixarchy pull request; the pin goes back to `cfb4fc1`.
- If needed, revert the nixarchy-menu commit as well. Nothing is migrated,
  and no user state is written.

## Deviations

None yet.

## Evidence

## Review triage
