---
status: approved
issue: 2270
spec: spec/2026-12-15-2270-menu-provider-translations.md
tiers:
  1: "standard — nixarchy-menu's Omarchy pin bump plus a new quickshell test script with five phases and file watching; its red run against today's provider is its check"
  2: "light — one QML file, about 40 lines copied from the stock Menu.qml plus searchTerms in one keyword line, checked by step 1's script"
  3: "standard — a pin bump plus a new nixarchy check that runs the provider that ships; break proof by scratch derivation"
reviewers:
  - codex (plan): agent-team plan review; steps 1 and 3 are standard
  - codex (diff): agent-team diff review, by a provider other than the implementer, over both repositories' diffs
files:
  - plan/2026-12-15-2270-menu-provider-translations.md
  - spec/2026-12-15-2270-menu-provider-translations.md
  - tests/menu-translations.nix
  - tests/AGENTS.md
  - flake.nix
  - flake.lock
  - "olafkfreund/nixarchy-menu: providers/OmarchyMenu.qml"
  - "olafkfreund/nixarchy-menu: tests/translation_check.py"
  - "olafkfreund/nixarchy-menu: flake.nix (the omarchy input, and one line in the quickshell check's list)"
  - "olafkfreund/nixarchy-menu: flake.lock"
  - "olafkfreund/nixarchy-menu: any check that assumed Omarchy v4.0.4"
dependencies:
  - flake.nix  # nixarchy's nixarchy-menu input moves to the merged commit
  - flake.lock
  - "olafkfreund/nixarchy-menu: flake.nix, flake.lock (omarchy v4.0.4 -> v4.6.1)"
---

# Plan: nixarchy-menu shows the menu in the desktop's language

Decisions carried over from the approved spec:

- **The provider translates the stock way.** In olafkfreund/nixarchy-menu,
  `providers/OmarchyMenu.qml` copies what Omarchy v4.6.1's
  `shell/plugins/menu/Menu.qml` does (lines 67-69, 324-338, 348-353 and
  1403-1423):
  - It adds `language`, `menuCatalog` and `languagePath` (from
    `OMARCHY_LANGUAGE_FILE`, else `$XDG_CONFIG_HOME/omarchy/language`, else
    `$HOME/.config/omarchy/language`).
  - It adds `parseCatalog` and `setLanguage`, without the keybinding timers.
  - It adds the `languageFile` and `menuCatalogFile` watchers.
  - `rebuildItemsFromSources(skipGuards)` translates before
    `mergeMenuSources(translated, user, root.menuCatalog.root && root.menuCatalog.root.label)`.
    A rebuild caused only by the catalog skips `evaluateGuards()`.
  - `reload()` reloads all four files.
- **The user's rows are never translated**, and a user's retitle wins.
- **English search keeps working.** `searchInfo`'s keywords include
  `entry.searchTerms`, which is where `applyTranslations` puts the English
  label. The stock `MenuModel.js:373` matches on them too.
- **nixarchy-menu's own Omarchy pin moves from v4.0.4 to v4.6.1**, so its
  checks can exercise translation. No `typeof` guard is added.
- **The check is `tests/translation_check.py` in nixarchy-menu.**
  - Its environment is explicit: `HOME` and every `XDG_*` point at temporary
    directories.
  - Its expected ids come from the input JSONC plus `root`. Its German labels
    come from `de/menu.json`. The user rows (`test.mine` = `Mine`,
    `system.shutdown` = `My shutdown`) are laid over every phase.
  - Its phases:
    - a: no file → English;
    - b: `$XDG_CONFIG_HOME/omarchy/language` = `de`, with
      `OMARCHY_LANGUAGE_FILE` unset → German;
    - c: `xx` → English;
    - d: `de` again → German;
    - e: the German query `passwordless` finds `setup.security.passwordless-login`.
  - Optional required ids must differ between English and German.
  - There is no `reload()` fallback.
- **nixarchy's `checks.menu-translations`** runs the same script against:
  - the built plugin;
  - nixarchy's `omarchy` package;
  - the required ids `install.package` (nixarchy's) and
    `setup.security.passwordless-login` (Omarchy's).

  Its break proof is a scratch derivation that copies the plugin and removes
  the translation.
- **No patch in nixarchy.** nixi's search is #2282.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 with a catalog language set, nixarchy-menu's rows (Omarchy's and nixarchy's) carry the catalog labels | phase b plus the required ids, in checks.menu-translations against the built plugin and nixarchy's tree | pre-merge |
| O2 a language change retitles the menu without a shell restart | phases b to d, which change the language file under one running shell, with no reload fallback | pre-merge |
| O3 no language file, or a language with no catalog, leaves the rows in English | phases a and c | pre-merge |
| O4 a check here drives the provider's load path and fails if it stops translating | checks.menu-translations red under the scratch-derivation break with a non-root row named, then green | pre-merge |

## Steps

1. **nixarchy-menu: the Omarchy pin, then `tests/translation_check.py`
   (new) and its line in the `quickshell` check.** Work in
   `/mnt/data/vmtest/nixarchy-menu` on a new branch,
   `fix/2270-menu-translations`, cut from an up-to-date `origin/main` (read
   the pull's status, §5).

   a. **Move the pin.** In `flake.nix:13`, change the `omarchy` url to
      `github:basecamp/omarchy/v4.6.1`, then run
      `nix flake update omarchy`. Build every `checks.x86_64-linux.*` name
      there and fix any check that assumed v4.0.4 (a fix in this step,
      recorded in the PR).
   b. **Write the script**, modelled on `catalog_check.py`:
      - Copy `$PLUGIN_DIR/{providers,core}` (default: the repository root)
        to a writable temp dir, and symlink `qs` to `$OMARCHY_PATH/shell`.
      - The child environment is a fresh dict, not `os.environ`. It holds:
        - `PATH`, `QML2_IMPORT_PATH` and `QT_PLUGIN_PATH`, copied from the
          parent;
        - `HOME`, `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_STATE_HOME`,
          `XDG_CACHE_HOME` and `XDG_RUNTIME_DIR`, all temp dirs;
        - `OMARCHY_PATH`;
        - `QT_QPA_PLATFORM=offscreen`, `QT_QUICK_BACKEND=software`,
          `QT_QPA_PLATFORMTHEME=generic` and `LC_ALL=C.UTF-8`;
        - `QML_IMPORT_PATH` set to the work dir.

        There is no `OMARCHY_LANGUAGE_FILE`.
      - Write the user fixture to
        `$HOME/.config/omarchy/extensions/omarchy-menu.jsonc`.
      - Python computes the expectations. It parses the default JSONC itself:
        strip `//` comments and trailing commas, as `MenuModel.parseMenuJsonc`
        does, then cross-check that the set of ids is the provider's id set
        minus `test.mine`. It writes them to `expect.json`, keyed by phase.
      - QML reads `expect.json` with a `FileView`. A `Timer` polls every
        100 ms. When `menu.items` matches the current phase, QML logs
        `PASS <phase>` and touches `<work>/ready-<phase>`. On timeout (10 s
        per phase) it logs `FAIL <phase> <id>: <got> != <want>` for up to
        five mismatches, missing ids included, then quits.
      - Python waits for each `ready-<phase>` file, then writes the next
        language state: delete the file, `de`, `xx`, `de`.
      - Phase e, still in German, calls `menu.query({scope:"", sub:"",
        query:"passwordless", rawQuery:"passwordless",
        settings:{confirmDestructive:true}, pending:function(){}})`. The
        results must include `setup.security.passwordless-login` (German
        label `Passwortlose Anmeldung`), which only its English
        `searchTerms` can match. `system.shutdown` is not used here, because
        the user's retitle owns its label.
      - `--require id1,id2` (or a `REQUIRE_IDS` variable): each listed id
        must be present, with German ≠ English, in phase b.
      - Parse only the `PASS`/`FAIL` markers (§13: quickshell prints a
        locale warning on stdout). The script exits non-zero on any `FAIL`,
        on a missing marker, or on a timeout.
   c. **Register it.** Add `tests/translation_check.py \` after
      `tests/catalog_check.py \` in `flake.nix`'s `quickshell` check list.

   Verify by `nix build .#checks.x86_64-linux.quickshell -L` on today's
   provider. It must go red with `FAIL b` naming a non-root row; save that
   output, which is the red run.

   Deps: none.
   Traps:
   - `git add` new files before building (§5).
   - Run under bash, not piped (§1).
   - Cheap tier, one build at a time under
     `flock /mnt/data/vmtest/codex-build.lock` (§6).
   - If phase b times out because the watcher did not fire, stop and
     re-plan; do not add a `reload()` call.

   Skills: none.

2. **nixarchy-menu `providers/OmarchyMenu.qml`.**
   - Add the properties after line 18.
   - Add `parseCatalog` and `setLanguage` before `rebuildItemsFromSources`.
   - Change `rebuildItemsFromSources` (lines 68-80): it translates as the
     decisions say, then `if (!skipGuards) root.evaluateGuards()`.
   - Extend `reload()` (lines 82-85).
   - Add the two `FileView`s after `userMenuFile`.
   - Line 291: the keywords become aliases + `searchTerms` + the leaf token.

   Verify by:
   - step 1's check: green;
   - every other nixarchy-menu check: green;
   - the search break: remove `searchTerms` from line 291 and watch phase e
     fail, then restore it.

   Then open the nixarchy-menu pull request: `Refs olafkfreund/nixarchy#2270`,
   signed, with "@codex review" posted. Merge it with `--auto --squash` once its
   CI is green.

   Deps: 1.
   Traps:
   - Copy the stock code.
   - Leave the `MenuModel` import line unchanged (`checkSrc` uses
     `--replace-fail`).

   Skills: none.

3. **nixarchy: pin bump, `tests/menu-translations.nix` (new), the
   `checks.menu-translations` entry in `flake.nix` beside `menu-model-merge`,
   and one line in `tests/AGENTS.md`.**
   - `flake.nix:246`: change the url to the merged nixarchy-menu commit, then
     `nix flake update nixarchy-menu`. Keep `inputs.omarchy.follows`.
   - The check is a `runCommand` with:
     - `nativeBuildInputs`: `quickshell`, `python3` and `qt6.qtbase`;
     - the `QML2_IMPORT_PATH` and `QT_PLUGIN_PATH` that nixarchy-menu's
       `quickshell` check sets;
     - the command
       `PLUGIN_DIR=${menuPlugin} OMARCHY_PATH=${omarchy}/share/omarchy python3 ${inputs.nixarchy-menu}/tests/translation_check.py --require install.package,setup.security.passwordless-login`,
       then `touch $out`.

     `menuPlugin` is `defaultPluginSet.menu.src`, as `menu-model-merge` gets
     it.
   - `tests/AGENTS.md`: one line describing the check.

   Verify by:
   - `nix build .#checks.x86_64-linux.menu-translations`: green.
   - The break proof: a scratch `runCommand`, not committed, that
     - copies `${menuPlugin}` to `$TMPDIR/p`;
     - runs `sed` to replace `MenuModel.applyTranslations(root.defaultMenuItems, root.menuCatalog)`
       with `root.defaultMenuItems`;
     - proves the edit landed (`grep -c applyTranslations` prints 0);
     - runs the script with `PLUGIN_DIR=$TMPDIR/p`.

     It must go red with `FAIL b` naming a non-root row. Save that output.
   - `menu-model-merge`, `contribute-skill`, `why-pointers`, every
     `generated-checks.sh` target, `nix fmt -- --ci`, statix and deadnix: all
     green.

   Deps: 2, merged.
   Traps:
   - Write files with `printf`, not a heredoc inside a `''` string (§5).
   - `nix fmt` after the edit (§5).
   - No path from `self` in `$out` (#2276).
   - No workflow edit (§4).

   Skills: none.

## Post-merge

1. Deploy p620 and razer:
   - Before p620, check the self-hosted runners and the install queue, then
     announce on the bus.
   - On p620, with `de` written to `~/.config/omarchy/language`, open
     nixarchy-menu and see German rows. Then restore the previous language.

## Tests

- nixarchy-menu:
  - `nix build .#checks.x86_64-linux.quickshell`: red before step 2, green
    after;
  - every other check there, under v4.6.1;
  - the search break.
- nixarchy:
  - `nix build .#checks.x86_64-linux.menu-translations` and its scratch break;
  - `menu-model-merge`;
  - the `generated-checks.sh` targets.

## Rollback

- Revert the nixarchy pull request; the pin returns to `cfb4fc1`.
- If needed, revert the nixarchy-menu commit as well.
- No user state is written or migrated.

## Deviations

- Step 2: phase e searches `opacity` for `appearance.windows.transparency`
  (Window Opacity / Fensterdeckkraft) instead of `passwordless` for
  `setup.security.passwordless-login`. The provider already searches each
  row's id leaf, and `passwordless` is in that id, so the phase passed with
  the searchTerms line removed (break run below). The check now asserts its
  word is in the English label and not in the id, aliases or German label.
  `--require` still names `setup.security.passwordless-login`, for its label.
- Step 3: the check is `checks.menu-provider-translations` in
  `tests/menu-provider-translations.nix`, not `checks.menu-translations`:
  #2260 had already taken that name for the catalog-coverage check, which
  this step leaves untouched.
- Step 1, recorded after the codex diff review (F4): the user fixture row is
  `mine`, not `test.mine`; the expected labels are embedded in the generated
  QML rather than an `expect.json`; and phases advance on `READY <phase>`
  lines on quickshell's stdout rather than ready files. The checks are the
  same, read from the same sources.
- Outside the listed files: one §5 paragraph in the root `AGENTS.md` (the
  template's "write back what cost you an hour"): editing a tracked file while
  a `nix build` batch evaluates aborts it, which happened during step 3.
- Step 1, after the codex diff review (F1-F3), in olafkfreund/nixarchy-menu#33
  (fd96368), with the pin moved to it: the language file is written under its
  own `XDG_CONFIG_HOME`, the row comparison runs both ways, and a killed or
  failing quickshell fails.

## Evidence

- 1: olafkfreund/nixarchy-menu 8a16f0d pins Omarchy v4.6.1; all eight nixarchy-menu checks build on it → `engine`, `install-guard`, `lint`, `migrate-state`, `plugin`, `qml-unit`, `quickshell`, `shellcheck` ok
- 1 red: `nix build .#checks.x86_64-linux.quickshell` (nixarchy-menu 4a3ecda, today's provider) → exit 1, `FAIL b appearance: "Appearance" != "Aussehen" | trigger: "Trigger" != "Auslösen" | setup: "Setup" != "Einrichtung"`
- 2: olafkfreund/nixarchy-menu 282a74f; `nix build .#checks.x86_64-linux.quickshell` → `PASS translation: 494 rows in English and German, live language changes, English search terms`; all eight checks ok
- 2 red: the searchTerms line reverted (drv 99dn21k7…) → exit 1, `FAIL e []`; first try with `passwordless` passed when broken (drv n1nv18lc…), see Deviations
- 3: `nix build .#checks.x86_64-linux.menu-provider-translations` (nixarchy-menu pinned at 36cceec) → `PASS translation: 507 rows in English and German, live language changes, English search terms`
- 3 red: scratch runCommand over the built provider with `MenuModel.applyTranslations(root.defaultMenuItems, root.menuCatalog)` replaced → `applyTranslations left: 0`, exit 1, `FAIL b appearance: "Appearance" != "Aussehen" | trigger: "Trigger" != "Auslösen"`
- 3: `nix fmt -- --ci`, statix, deadnix → exit 0
- 1: olafkfreund/nixarchy-menu fd96368 (#33); breaks → a HOME-only language path: `FAIL b`; an injected row: `FAIL a bogus.extra: unexpected row`; `Qt.exit(3)`: `quickshell exited 3`; fixed tree: all eight checks ok
- 3: at fd96368, `nix build .#checks.x86_64-linux.menu-provider-translations` → `PASS translation: 507 rows …`; the scratch break → `applyTranslations left: 0`, exit 1, `FAIL b`
- 3: every target `generated-checks.sh generated` prints (233, menu-model-merge and menu-provider-translations included), plus contribute-skill and why-pointers, at 673212e1 → exit 0; again at the fd96368 pin → exit 0

## Review triage

- codex-plan r1: 5 findings
- codex-plan r1 F1 [blocker] nixarchy-menu's own flake pins Omarchy v4.0.4, so its check has no de catalog => fixed (spec and plan revised: the pin moves to v4.6.1, step 1a)
- codex-plan r1 F2 [blocker] the reload() fallback lets O2 pass with a broken watcher, and the Setup-path fallback was untested => fixed (fallback removed; phase b uses $XDG_CONFIG_HOME/omarchy/language with OMARCHY_LANGUAGE_FILE unset)
- codex-plan r1 F3 expected ids came from the provider's output, system.shutdown had two expectations, and setup.security.sshd is "SSHD" in both languages => fixed (ids from the input JSONC plus root, the user overlay in every phase, required ids install.package and setup.security.passwordless-login)
- codex-plan r1 F4 the provider never reads searchTerms, so English search would break => fixed (keywords include searchTerms; phase e and its break)
- codex-plan r1 F5 the built-plugin break needs a scratch derivation, not an environment variable => fixed (step 3's scratch runCommand, with the edit proved by grep)
- codex-diff r1: 4 findings
- codex-diff r1 F1 [blocker] XDG_CONFIG_HOME was $HOME/.config, so a provider ignoring it passed phase b => fixed (olafkfreund/nixarchy-menu fd96368)
- codex-diff r1 F2 rows the input does not define passed the comparison => fixed (olafkfreund/nixarchy-menu fd96368)
- codex-diff r1 F3 a watchdog kill after PASS e read as success => fixed (olafkfreund/nixarchy-menu fd96368)
- codex-diff r1 F4 fixture id, embedded expectations, stdout READY markers and the AGENTS.md edit were unrecorded => fixed (Deviations)
- codex-diff r2: 1 finding
- codex-diff r2 F1 the root AGENTS.md paragraph is outside the listed files => rejected: recorded under Deviations, as the template asks for a general lesson in the same PR
