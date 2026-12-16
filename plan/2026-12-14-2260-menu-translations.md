---
status: approved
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
- **User rows.** The extension file merges after translation and already
  wins. `programs.nixarchy.menu.extraEntries` is generated into the default
  file, so `omarchyTree` deletes from every merged `menu.json` each id whose
  `extraEntries` entry sets `label`, `title` or `description`. The check never
  fails a user's build.
- **The baseline** is the raw `inputs.omarchy` menu, not the package's: the
  package already adds the 14 `trigger.ask*`, `setup.local-ai` and
  `setup.remote*` rows (`pkgs/omarchy/default.nix` ~328).
- **Stale keys.** A key is allowed if it is required on this pin, or if its
  quoted id appears in `modules/apps.nix`, `pkgs/omarchy/default.nix` or
  `data/*.nix`. That rule is pin-independent.
- **The check**, `checks.menu-translations`:
  - it builds the menu and the tree for `reference` plus an all-rows fixture;
  - it computes the new and retitled ids;
  - it requires each in every locale file, and the retitled ones in `en.json`;
  - it refuses stale keys by the source rule above;
  - it refuses blank strings;
  - it asserts the merged tree's catalogs carry our labels;
  - every failure names the id and the locale.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 every menu row nixarchy adds shows a label in the desktop language | checks.menu-translations reads the merged tree catalogs (zh-CN system.recovery, update.omarchy reads Nixarchy, en install.package reads Edit app selection) | pre-merge |
| O2 a check fails when a nixarchy row lacks a catalog entry, naming row and locale | break proofs of checks.menu-translations in Evidence | pre-merge |
| O3 a user's own rows still win over every translation | checks.menu-model-merge with the new user-retitle case | pre-merge |

## Steps

1. tests/menu-translations.nix, tests/menu-translations.py, flake.nix, pkgs/omarchy/i18n/en.json (`{}`): the check.
   - **The fixture.** Build it as `tests/menu-actions.nix` does, with
     `inputs.self.nixosConfigurations.reference.extendModules`, turning on
     every condition of `overrideSpec`:
     - `services.boxes.enable` and `services.devenv.enable`;
     - `virtualisation.podman.enable`;
     - `services.snapper.configs.home` (with a `SUBVOLUME`);
     - `defaultPlugins.menu`, which defaults to on;
     - `flatpakCatalogue` is a constant, so it needs nothing;
     - `menu.extraEntries."install.search".label = "My search"`, for O3.

     The `!isEdge` branches are not reached on either current pin, because
     both are quattro. They set `setup.direct-boot` fields without a label, so
     nothing is lost.
   - **Inputs:**
     - `menu = eval.config.environment.etc."nixarchy/omarchy-menu.jsonc".source`;
     - `tree = eval.config.programs.nixarchy.tree`;
     - `upstreamMenu = ${inputs.omarchy}/default/omarchy/omarchy-menu.jsonc`,
       the raw input, not the package;
     - `ours = ../pkgs/omarchy/i18n`;
     - `sources`: `modules/apps.nix`, `pkgs/omarchy/default.nix` and
       `data/*.nix`, for the stale rule.
   - **The script** strips JSONC as `menuDefaults` does. Before anything else,
     it asserts that the fixture produced these rows, so a dropped fixture
     setting cannot shrink the set silently: `apps.distrobox`,
     `trigger.devenv`, `trigger.podman`, `system.recovery.home-backup`,
     `setup.local-ai` and `trigger.ask.logs`.
   - It computes:
     - `new` = ids in menu, not in upstream;
     - `retitled` = shared ids whose `label`, `title` or `description`
       differs;
     - `user` = the ids `extraEntries` retitles, read from a `userIds` input
       derived in Nix.
   - It fails, naming id and locale, on:
     - a non-`en` locale in the tree's `default/i18n` without a file;
     - a locale file missing an id of `(new ∪ retitled) − user`;
     - a required field that is missing or blank: `label` always, and
       `title` or `description` where the generated row has a differing one;
     - `en.json` missing a retitled id;
     - a key in any file that is neither required here nor quoted in
       `sources` (stale);
     - a merged `tree/default/i18n/<code>/menu.json` whose value differs from
       ours for an id outside `user`;
     - a merged file still holding an id in `user`;
     - the spec's examples:
       - zh-CN `system.recovery` and `setup.local-ai` labels that equal the
         English label;
       - `update.omarchy` not reading `Nixarchy` in the merged zh-CN and `en`
         catalogs;
       - `en` `install.package` not reading `Edit app selection`.
   - Add `"menu-translations"` beside `"menu-actions"` in flake.nix's list.
   → verify by `nix build .#checks.x86_64-linux.menu-translations`. It fails
   before step 2, naming the 49 missing locale files; record that as the red
   line.
   Deps: none
   Traps:
   - §5 `git add` before evaluating;
   - §1 read why it failed, not just the exit status;
   - §6 cheap tier under `flock /mnt/data/vmtest/codex-build.lock`;
   - nixfmt after editing `.nix`, and a heredoc in a `''` string reindents the
     file (§5): keep the logic in the `.py` file.
   Skills: none

2. modules/apps.nix ~1485 (`omarchyTree`), pkgs/omarchy/i18n/en.json: the merge.
   - Stop linking `"$src"/default/i18n` whole. Make a real directory per
     locale, and link every file in it except `menu.json`. The other catalogs
     stay links, as the spec says.
   - Write each `menu.json` as
     `jq -s --argjson ids '<user ids>' '(.[0] * .[1]) | del(.[$ids[]])' upstream ours`.
     For a locale with no file of ours, use `{}` as ours.
   - `<user ids>` is
     `builtins.toJSON (builtins.attrNames (lib.filterAttrs (_: e: e ? label || e ? title || e ? description) cfg.menu.extraEntries))`.
   - Add `jq` to the runCommand's `nativeBuildInputs`.
   - Fill `en.json` with the retitled ids and our English fields, read from
     the generated menu. Do not type them by hand.
   → verify:
     - the check's remaining failures are only the 49 missing locale files;
     - `jq '."update.omarchy"' $tree/default/i18n/en/menu.json` reads
       `Nixarchy`;
     - `checks.session` is not needed for this step: the new check reads the
       tree the shell reads (`programs.nixarchy.tree`), and `menu-guidance`
       reads the package, not the tree (Codex r1).
   Deps: 1
   Traps:
   - the tree is package tier: check the §6 gates first (no install or edge
     `verify` job, load below 48, no p620 system build);
   - `--no-preserve=mode`, or `mv` into a read-only copy fails;
   - docs/internals/modules/apps.md#the-tree-omarchy-path-points-at.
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
   - **O3, extension file:** add a case to `menu-model-merge.js`. Apply
     `applyTranslations` with a catalog that translates `system.recovery`,
     then merge an extension row that retitles it. The user's label shows.
     The `extraEntries` half is step 1's fixture.
   - **Both pins:** run `checks.menu-translations` in this tree (main's pin,
     `9cf54d39`) and in an edge-pin scratch tree. Build that tree with
     `git worktree add --detach`, copy both pin copies from `origin/edge`'s
     `flake.nix`, then `nix flake update omarchy`. Both must pass.
   - **Collision proof:** a key that is legitimate on one pin must not
     overwrite an unrelated upstream row on the other. For each catalog key
     that is not required on a pin, confirm the raw upstream menu on that pin
     has no such id. Record the list in Evidence.
   - **Stale-rule proof:** add a key `"setup.nixarchy-gone"` to `zh-CN.json`:
     the check fails. Restore it.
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

## Decisions recorded

- **The session IPC probe** in the spec's O1 is not done. The check reads the
  same merged file `Menu.qml` reads (`default/i18n/<code>/menu.json` under
  `programs.nixarchy.tree`), and `applyTranslations` is upstream's code,
  unchanged.
- **The PR body** says the translations are machine-written, and invites
  native speakers to correct them.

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
  - delete `setup.local-ai` from `zh-CN.json`: fails, naming it;
  - set a zh-CN label to `""`: fails as blank;
  - add a row `"setup.nixarchy-test"` to `overrideSpec`: fails, naming it in
    all 49 locales;
  - restore both, and it passes.

## Rollback

Revert the PR. `omarchyTree` returns to linking upstream's `default/i18n`, the
menu is English for nixarchy's rows again, and no user state changes.

## Deviations

- Step 1: `retitled` counts a field only where some upstream catalog
  translates that field for the id, because only those are replaced at
  runtime (`applyTranslations` sets a field the catalog has). Comparing every
  field gave 132 rows, almost all description edits that no catalog
  overwrites; the narrow rule gives 7. New rows need `label`, plus `title`
  where shown, matching upstream's own practice (16 descriptions translated of
  504 rows). The check reads the raw catalogs via a new `upstreamI18n` input.
- Step 1: the fixture guard names `trigger.box`, not `apps.distrobox`. p620's
  older edge build named the Distrobox row `apps.distrobox`; on main it is
  `trigger.box`.
- Steps 1 and 6: the fixture's user retitle is `system.lock`, not
  `install.search`. `install.search` is in no catalog, so dropping user ids
  from the merge could not change the result for it, and that proof would
  stay green. `system.lock` is in upstream's catalogs. `install.search` is
  then an ordinary new row; its label in each locale is upstream's own
  `common.search` from that locale's `shell.json`, without the trailing dots.
- Step 6: the edge-pin run is this branch merged into `origin/edge`, not a
  pin swap. Main's tree under quattro fails to build the omarchy package
  (`omarchy-remove-security-fingerprint does not exist`), because edge's
  patches are carries. On that merge, the check names two rows only edge
  retitles: `setup.security.ssh.sshd` and `setup.security.ssh.stop-logins`.
  Edge-only code in `modules/apps.nix` moves them there (quattro d10a208,
  #2184), and quattro's catalogs translate their descriptions. Main names
  neither id, so their entries cannot live on main: main's stale rule would
  rightly reject them. They go to edge as a carry after this merges, as
  AGENTS.md §8 does for edge-only rows: both descriptions in all 49 locale
  files on `edge-candidate`, checked by `checks.menu-translations` on the edge
  tree.
- Codex diff r1: the tree merge drops only the fields a user set through
  `menu.extraEntries`, not the whole id, so a row whose description alone is
  the user's keeps its translated label. A renamed AI id (quattro's
  `install.ai.desktop.*`) is listed under both names; the rename table moved
  from `menuDefaults`' Python into a Nix binding, `aiRenames`, that both read.
  The check takes the user's fields as a written-out map, and its locale list
  from upstream's `default/i18n`, not from the tree under test.
- Codex diff r1 F3: nixarchy-menu's provider never translates, so O1 covers
  Omarchy's stock menu, the default. The provider is a separate flake input
  and outside this spec, so it is #2270.

## Evidence

- 1: tests/menu-translations.nix
- 1 red: `nix build .#checks.x86_64-linux.menu-translations` → exit 1: "67 new, 7 retitled, 1 user-retitled, 49 locales", FAILED for each of the 49 missing locale files, the 7 retitled ids missing from en.json, and the zh-CN/en examples (system.recovery not translated, update.omarchy reads 'Omarchy', install.package reads 'Package')
- 2: modules/apps.nix
- 2: pkgs/omarchy/i18n/en.json
- 2: `nix build .#checks.x86_64-linux.menu-translations` → exit 1 with no en failure and no user-retitle failure: only the 49 missing locale files and the zh-CN examples remain
- 3: agent-mcp run 1e527e51 (claude, standard) wrote ar … he, 16 files; manager validated with `validate.py ids.json` → ok
- 4: agent-mcp run 82a86d19 (claude, standard) wrote hi … pt-BR, 16 files; manager validated with `validate.py ids.json` → ok
- 5: agent-mcp run bd53d63a (claude, standard) wrote ro … zh-TW, 17 files; manager validated with `validate.py ids.json` → ok
- 3: `nix build .#checks.x86_64-linux.menu-translations` → exit 0: "67 new, 7 retitled, 1 user-retitled, 49 locales"
- 4: same check → exit 0
- 5: same check → exit 0
- O1: `nix build .#checks.x86_64-linux.menu-translations` → exit 0, asserting merged zh-CN system.recovery 备份与恢复 and setup.local-ai 本地 AI, update.omarchy Nixarchy in zh-CN and en, en install.package Edit app selection
- O2: `breaks2260.sh` drop system.recovery from zh-CN → exit 1 "FAILED zh-CN: system.recovery has no entry"
- O2: drop setup.local-ai from zh-CN → exit 1 "FAILED zh-CN: setup.local-ai has no entry"
- O2: blank zh-CN trigger.ask.logs label → exit 1 "FAILED zh-CN: trigger.ask.logs.label is missing or blank"
- O2: stale key setup.nixarchy-gone in zh-CN → exit 1 "FAILED zh-CN: setup.nixarchy-gone is stale: not a row here, and no nixarchy source names it"
- O2: new row setup.nixarchy-test in overrideSpec → exit 1 "FAILED ar: setup.nixarchy-test has no entry" (every locale)
- O3: remove `| del(.[$ids[]])` from the tree merge → exit 1 "FAILED ar: the tree's merged catalog still translates system.lock, which the user retitled"; restored, exit 0
- 6: 16af92b2
- 6: c8c643a5
- 6 red: `checks.menu-model-merge` with the user row translated too → exit 1 "FAIL a user retitle lost to the catalog: Herunterfahren"; restored, exit 0 "PASS a user retitle wins over the catalog"
- 6: `nix build .#checks.x86_64-linux.why-pointers` → exit 0, "226 pointers into 6 documents, 0 failures"
- 6: edge merge (9bd414ba, origin/edge + this branch) `checks.menu-translations` → exit 1 naming only setup.security.ssh.sshd and setup.security.ssh.stop-logins (see Deviations)
- 6: edge collision proof → no key of ours is an unchanged upstream row on edge, and every key is emitted there
- 6: 63de4be4
- 6: `nix build .#checks.x86_64-linux.menu-translations` → exit 0, "67 new, 9 retitled, 3 user-retitled, 49 locales"
- 6 red: renamed id dropped from the user fields → exit 1, "FAILED ar: the tree's merged catalog still translates install.ai.desktop.amp.label, which the user set"
- 6 red: whole entry dropped → exit 1, "FAILED zh-CN: system.shutdown's label is None in the tree, upstream's is '关机'; only its description was the user's"
- 6 red: tree skips fr → exit 1, "FAILED fr: the tree ships no default/i18n/fr/menu.json"
- 6: edge merge plus the edge carry (en and 49 locales for setup.security.ssh.sshd and setup.security.ssh.stop-logins) `checks.menu-translations` → exit 0, "67 new, 11 retitled, 3 user-retitled, 49 locales"

## Review triage

- codex r1: 6 findings
- codex r1 F1 [blocker] the baseline is the package menu, which already holds the 14 trigger.ask, setup.local-ai and setup.remote rows => fixed (plan step 1 uses inputs.omarchy; a setup.local-ai break proof is added)
- codex r1 F2 [blocker] an extraEntries retitle is overwritten by translation, so O3's "no change" is false => fixed (spec reopened: omarchyTree drops those ids from the merged catalogs; fixture case in step 1)
- codex r1 F3 stale keys are checked only under an uninvoked --strict, and the two-pin procedure assumed the tree was on edge => fixed (pin-independent source rule; step 6 runs main here and edge in a scratch tree, plus a collision proof)
- codex r1 F4 an empty label or a missing title or description passes => fixed (step 1 rejects blank required fields and checks the spec's zh-CN examples)
- codex r1 F5 the fixture's conditional rows are not asserted, and the red proof needs the i18n directory => fixed (step 1 asserts six representative rows and creates en.json as {})
- codex r1 F6 other catalogs are copied, not linked; no PR disclosure; no decision on the IPC probe => fixed (step 2 links the other files; Decisions recorded section)
- codex-diff r1: 5 findings
- codex-diff r1 F1 a menu.extraEntries retitle of a renamed AI id is translated, because the drop used the pre-rename id => fixed (63de4be4)
- codex-diff r1 F2 dropping the whole entry loses the translated label when the user set only a description => fixed (63de4be4)
- codex-diff r1 F3 nixarchy-menu's provider never calls applyTranslations, so the new test does not cover it => deferred: #2270
- codex-diff r1 F4 locales were listed from the tree under test, so a dropped locale shrank the expected set => fixed (63de4be4)
- codex-diff r1 F5 the edge carry was not proven => fixed (the carry passes checks.menu-translations on the edge merge; see Evidence)
