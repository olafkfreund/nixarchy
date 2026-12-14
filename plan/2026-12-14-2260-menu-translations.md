---
status: draft
issue: 2260
spec: spec/2026-12-14-2260-menu-translations.md
coders:
  3: claude   # independent once step 2 is done: a third of the locales, checked alone by checks.menu-translations
  4: claude   # independent, as step 3, the second third
  5: claude   # independent, as step 3, the last third
tiers:
  1: "standard — a new runCommand check with its own fixture; route-outcomes: no history for check"
  2: "standard — the tree build changes from a symlink to a merge, which rebuilds the omarchy tree; checked by step 1's check"
  3: "standard — data only, ~16 locale files, outside light's size; checked by checks.menu-translations"
  4: "standard — as step 3"
  5: "standard — as step 3"
  6: "light — documentation and one case in an existing check"
reviewers:
  - codex (diff)   # agent-team default diff review; the translation steps are Claude's, so Codex is the other provider
files:
  - plan/2026-12-14-2260-menu-translations.md
  - tests/menu-translations.nix   # new check
  - tests/menu-translations.py    # its logic
  - flake.nix                     # checks.menu-translations beside menu-actions
  - modules/apps.nix              # omarchyTree merges our catalogs
  - pkgs/omarchy/i18n/*.json      # en plus 49 locales
  - tests/menu-model-merge.js     # O3 case
  - tests/AGENTS.md
  - modules/AGENTS.md
dependencies: []
---

# Plan: the menu rows nixarchy adds are translated like Omarchy's own

## Approved decisions, carried from the spec

- **The cause.** Every nixarchy row is already in the tree's default menu,
  which `menuDefaults` (`modules/apps.nix` ~1269) generates and `omarchyTree`
  (~1471) copies in, so every row passes through upstream's
  `applyTranslations`. The rows stay English because upstream's catalogs
  (`default/i18n/<code>/menu.json`) have no entry for their ids.
- **The second bug.** Four retitled ids (`update.omarchy`, `install.package`,
  `remove.package`, `learn.herdr-keybindings`) get upstream's catalog label.
  That includes `en`, which applies once a user has picked English.
- **The data.** One file per locale, `pkgs/omarchy/i18n/<code>.json`, shaped
  like upstream's: `{id: {label, title?, description?}}`. Every non-`en` locale
  upstream ships gets one: 49 locales. It covers every new id the generator can
  emit, plus the four retitled ids. `en.json` holds only the retitled ids.
  Translate `title` or `description` only where the row has one.
- **Names stay as written:** Nixi, Nixarchy, Omarchy, Git, GitHub, GitLab,
  Herdr, gliff, Podman, Distrobox, Flatpak, Waydroid, Syncthing, Open WebUI,
  devenv, MicroVM, and any other product name. Follow each locale's upstream
  file for script direction and punctuation.
- **The merge.** `omarchyTree` copies `default/i18n` instead of linking it. For
  every locale we have a file for, it writes
  `jq -s '.[0] * .[1]' upstream ours > menu.json`, so ours wins on a shared
  id. Other catalog files and other locales are unchanged.
- **User rows** (`programs.nixarchy.menu.extraEntries`, the extension file)
  are not translated, and the check never fails a user's build.
- **The check**, `checks.menu-translations`:
  - it builds the menu and the tree for `reference` plus an all-rows fixture;
  - it computes the new and retitled ids;
  - it requires each in every locale file, and the retitled ones in `en.json`;
  - it refuses extra keys, over the union of both pins;
  - it asserts the merged tree's catalogs carry our labels;
  - every failure names the id and the locale.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 every menu row nixarchy adds shows a label in the desktop language | checks.menu-translations reads the merged tree catalogs (zh-CN system.recovery, update.omarchy reads Nixarchy, en install.package reads Edit app selection) | pre-merge |
| O2 a check fails when a nixarchy row lacks a catalog entry, naming row and locale | break proofs of checks.menu-translations in Evidence | pre-merge |
| O3 a user's own rows still win over every translation | checks.menu-model-merge with the new user-retitle case | pre-merge |

## Steps

1. tests/menu-translations.nix, tests/menu-translations.py, flake.nix: the check.
   - Build the fixture as `tests/menu-actions.nix` does:
     `inputs.self.nixosConfigurations.reference.extendModules`, with every
     condition of `overrideSpec` on. Those are:
     - `services.boxes.enable` and `services.devenv.enable`;
     - `virtualisation.podman.enable`;
     - `services.snapper.configs.home` (with a `SUBVOLUME`);
     - `defaultPlugins.menu`, which defaults to on;
     - `flatpakCatalogue` is a constant, so it needs nothing.

     `isEdge` comes from the pin, so the union over pins is how step 6 runs the
     check, not the fixture.
   - Inputs:
     - `menu = eval.config.environment.etc."nixarchy/omarchy-menu.jsonc".source`;
     - `tree = eval.config.programs.nixarchy.tree`;
     - `upstreamMenu = ${shipped}/share/omarchy/default/omarchy/omarchy-menu.jsonc`;
     - `ours = ../pkgs/omarchy/i18n`.
   - The Python script (strip JSONC the way `menuDefaults` does) computes:
     - `new` = ids in menu, not upstream;
     - `retitled` = shared ids whose `label` differs.

     It then fails on:
     - a non-`en` locale in the tree's `default/i18n` without a file;
     - a locale file missing any id of `new ∪ retitled`;
     - `en.json` missing a retitled id, or holding any other id;
     - an entry lacking `label`;
     - a merged `tree/default/i18n/<code>/menu.json` whose label for an id
       differs from ours.

     Extra keys are reported as a failure only under `--strict`. Step 6 runs it
     strict once under each pin and compares the union by hand, because a
     single build sees one pin's ids.
   - Add `"menu-translations"` beside `"menu-actions"` in flake.nix's list.
   → verify by `nix build .#checks.x86_64-linux.menu-translations`. It fails
   before step 2, naming missing files; record that as the red line.
   Deps: none
   Traps:
   - §5 `git add` before evaluating;
   - §1 read why it failed, not just the exit status;
   - §6 cheap tier under `flock /mnt/data/vmtest/codex-build.lock`;
   - nixfmt after editing `.nix`, and a heredoc in a `''` string reindents the
     file (§5): keep the logic in the `.py` file.
   Skills: none

2. modules/apps.nix ~1485 (`omarchyTree`), pkgs/omarchy/i18n/en.json: the merge.
   - Stop linking `"$src"/default/i18n`. Instead:
     `[ "$(basename "$entry")" = omarchy ] || [ "$(basename "$entry")" = i18n ] || ln -s …`,
     then `cp -r --no-preserve=mode "$src"/default/i18n $out/default/i18n`.
   - For each `${../pkgs/omarchy/i18n}/*.json`, if
     `$out/default/i18n/<code>/menu.json` exists, run
     `jq -s '.[0] * .[1]' that ours > tmp && mv tmp …`.
   - Add `jq` to the runCommand's `nativeBuildInputs`.
   - Write `en.json` with the four retitled ids and our English labels, read
     from the generated menu. Do not type them by hand.
   → verify:
     - the check's remaining failures are only the 49 missing locale files;
     - `jq '."update.omarchy"' $tree/default/i18n/en/menu.json` reads
       `Nixarchy`;
     - `nix build .#checks.x86_64-linux.menu-guidance` still passes, because
       it reads the tree.
   Deps: 1
   Traps:
   - the tree is package tier: check the §6 gates first (no install or edge
     `verify` job, load below 48, no p620 system build);
   - `--no-preserve=mode`, or `mv` into a read-only copy fails;
   - modules/AGENTS.md#the-tree-omarchy-path-points-at.
   Skills: none

3. pkgs/omarchy/i18n/{ar,bg,bn,ca,cs,da,de,el,es-MX,et,fa,fi,fil,fr,ga,he}.json: translations.
   - The worker gets:
     - `ids.json`, which I generate from the check's computed set: each id
       with its English label, title and description, plus the row's parent
       label for context;
     - the names rule;
     - upstream's file for each locale, for tone, terminology and script.
   - The worker writes valid JSON with exactly the ids in `ids.json`, minus the
     `en`-only rule. It runs no builds (it cannot). I run the check.
   → verify by `checks.menu-translations` reporting no failure for these
   locales, and `python3 -I -m json.tool` on each file.
   Deps: 2
   Traps:
   - never print or dump the environment;
   - a worker never stages, commits or pushes;
   - JSON must be UTF-8 without escapes (`ensure_ascii=False` style), matching
     upstream's files.
   Skills: none

4. pkgs/omarchy/i18n/{hi,hr,hu,id,is,it,ja,ko,lt,lv,ms,nl,no,pl,pt,pt-BR}.json: as step 3.
   Deps: 2
   Traps: as step 3
   Skills: none

5. pkgs/omarchy/i18n/{ro,ru,si,sk,sl,sr,sv,sw,ta,th,tr,uk,ur,uz,vi,zh-CN,zh-TW}.json: as step 3.
   Deps: 2
   Traps: as step 3
   Skills: none

6. tests/menu-model-merge.js, tests/AGENTS.md, modules/AGENTS.md: O3, the pins, and the docs.
   - **O3:** add a case to `menu-model-merge.js`. Apply `applyTranslations`
     with a catalog that translates `system.recovery`, then merge a user row
     that retitles `system.recovery`. The user's label shows.
   - **Both pins:** run `checks.menu-translations --strict` under edge's pin
     and in a main-pin scratch tree (§8: copy both pin copies from
     `origin/main`, then `nix flake update omarchy`). Merge the two extra-key
     lists. Remove keys neither pin emits. Keep keys that only one pin emits.
   - **Docs:**
     - a `tests/AGENTS.md` section on what the check sees: generated rows for
       one pin at a time; user rows never;
     - a `modules/AGENTS.md` note at the tree's anchor: i18n is copied and
       merged, not linked.
   → verify:
     - `checks.menu-model-merge` passes, and fails with the new case's merge
       reversed (§1);
     - why-pointers check exits 0;
     - the generated tier passes under both pins.
   Deps: 3, 4, 5
   Traps:
   - §1 prove the break landed;
   - §8 a carry is checked under both pins;
   - `git checkout HEAD --` to restore (§5).
   Skills: none

## Post-merge

1. After edge publishes and p620 is redeployed, set the language to zh-CN in
   Setup and open System. Backup and recovery reads in Chinese. Reply on #2260
   with a screenshot, and invite native-speaker corrections.

## Tests

- `nix build .#checks.x86_64-linux.menu-translations` (cheap): pass.
- `nix build .#checks.x86_64-linux.menu-model-merge` (cheap): pass.
- Every target `.github/scripts/generated-checks.sh` prints, under both pins:
  pass. That covers `menu-guidance`, `menu-actions` and `menu-verbs`, which
  read the tree or the menu.
- Break proofs for O2:
  - delete `system.recovery` from `zh-CN.json`: fails, naming
    `system.recovery` and `zh-CN`;
  - add a row `"setup.nixarchy-test"` to `overrideSpec`: fails, naming it in
    all 49 locales;
  - restore both, and it passes.

## Rollback

Revert the PR. `omarchyTree` returns to linking upstream's `default/i18n`, the
menu is English for nixarchy's rows again, and no user state changes.

## Deviations

None yet.

## Evidence

## Review triage
