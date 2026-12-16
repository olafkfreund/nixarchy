---
status: approved
issue: 2282
spec: spec/2026-12-15-2282-nixi-search-translations.md
coders:
  2: "codex — the owner asked for codex and agy on these tasks (2026-12-15); step 2 is a new script with its own red run"
  3: "codex — the owner asked for codex and agy; step 3 passes step 2's check on its own"
tiers:
  1: "standard — a pin bump in nixi plus fixing any nixi check that assumed Omarchy v4.0.4; nixi's own checks are its regression check"
  2: "standard — a new headless quickshell test with four phases and a fixture tree; its red run against today's MenuSearch.qml is its check"
  3: "light — one QML file, about 40 lines modelled on nixarchy-menu's provider, checked by step 2"
  4: "standard — a nixi pin bump plus a new nixarchy check on the shipped package; break proof by scratch derivation"
reviewers:
  - "codex (plan) — agent-team plan review; steps 1, 2 and 4 are standard"
  - "codex (diff) — agent-team diff review by a fresh run, over both repositories' diffs"
  - "agy (diff) — the owner asked for agy on these tasks; it reviews from a pasted diff, as it cannot run git"
files:
  - plan/2026-12-15-2282-nixi-search-translations.md
  - tests/nixi-search-translations.nix
  - tests/AGENTS.md
  - flake.nix  # one checks entry
  - flake.lock
  - "olafkfreund/nixi-nixarchy: MenuSearch.qml"
  - "olafkfreund/nixi-nixarchy: tools/menu_translation_check.py"
  - "olafkfreund/nixi-nixarchy: tools/fixtures/menu-translations/ (new)"
  - "olafkfreund/nixi-nixarchy: flake.nix (the omarchy input, one checks entry)"
  - "olafkfreund/nixi-nixarchy: flake.lock"
  - "olafkfreund/nixi-nixarchy: any check that assumed Omarchy v4.0.4"
dependencies:
  - flake.lock  # nixarchy's nixi input moves to the merged nixi commit
  - "olafkfreund/nixi-nixarchy: flake.nix, flake.lock (omarchy v4.0.4 -> v4.6.1)"
---

# Plan: nixi's menu search shows the menu in the desktop's language

Decisions carried over from the approved spec:

- **`MenuSearch.qml` translates the way nixarchy-menu does since #2270**
  (copied from Omarchy v4.6.1's `shell/plugins/menu/Menu.qml`):
  - properties `language`, `menuCatalog`, `languagePath`; the path is
    `OMARCHY_LANGUAGE_FILE`, else `$XDG_CONFIG_HOME/omarchy/language`, else
    `$HOME/.config/omarchy/language`;
  - a watched `languageFile` FileView (trimmed code; missing file means
    English) and a `menuCatalogFile` FileView reading
    `$OMARCHY_PATH/default/i18n/<code>/menu.json` (missing or unparsable
    means no translation);
  - `rebuild()` merges `MenuModel.applyTranslations(defaultMenuItems,
    menuCatalog)` with `userMenuItems`, so user rows stay as written; every
    load and change ends in `rebuild()`.
- **O2 needs no code:** `applyTranslations` keeps the English label in
  `searchTerms`, and v4.6.1's `MenuModel` matching reads it.
- **nixi's own Omarchy pin moves v4.0.4 → v4.6.1**; nixarchy already passes
  its own (`inputs.omarchy.follows`).
- **nixi gains `checks.menu-translations`**: `MenuSearch.qml` under headless
  quickshell. The data tree (`OMARCHY_PATH`) is the caller's choice: nixi's
  own check passes a fixture tree (a few default rows, `de/menu.json`).
  The language file sits under a private `XDG_CONFIG_HOME`, the user's
  extensions under a separate private `HOME` (nixi reads
  `$HOME/.config/omarchy/extensions` whatever `XDG_CONFIG_HOME` says,
  `MenuSearch.qml:58`). `MenuSearch.qml` imports `qs.Commons` for
  `Util.execDetached`, called only to run a chosen row (`:388-390`); the check
  only searches, so a stub `qs/Commons` module with an empty `Util` singleton
  goes on the import path, and the English phase must pass before a later
  phase's failure counts. Phases: English (no file); `de` (German labels,
  found by the German and the English word); a code with no catalog
  (English); and, while German is active, a user override of a catalogued
  default row that keeps the user's label. Modelled on nixarchy-menu's
  `tests/translation_check.py`.
- **nixarchy gains `checks.nixi-search-translations`**, running nixi's script
  against the `nixi` package nixarchy builds and the tree the desktop reads,
  the VM configuration's `programs.nixarchy.tree` (generated defaults and
  merged catalogs, `modules/apps.nix:1529`, `1803`), not the plain Omarchy
  package. It requires a visible row nixarchy adds, `install.search`
  (`Search`, German `Suchen`), and a stock one, `install.package`.
  `setup.security.passwordless-login` cannot serve: nixarchy hides it
  (`modules/apps.nix:828`) and nixi drops hidden rows before searching. The
  pre-fix break keeps the same tree and driver and swaps only the nixi
  package. Plus a line in `tests/AGENTS.md` beside #2270's.
- **Rejected:** a patch carried in nixarchy, sharing code with nixarchy-menu,
  translating in nixi's Python, a static grep check.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 rows carry the catalog's labels in a translated language | nixi `checks.menu-translations` phase `de`; red before step 3 | pre-merge |
| O2 a translated row is found by its translated and its English label | the same phase's two queries | pre-merge |
| O3 a language change retitles without restart; no catalog or no file leaves English | the same check's other phases | pre-merge |
| O4 a check here drives nixi's load path with a catalog | `checks.nixi-search-translations`, red against nixi 39af9e38 | pre-merge |

## Steps

1. nixi `flake.nix:7` and `flake.lock`: Omarchy `v4.0.4` → `v4.6.1`
   (`nix flake update omarchy` after the URL edit). Run every nixi check
   (`nix flake check` there builds `package`, `selfcheck` and the rest); fix
   any that assumed v4.0.4 in the same nixi PR, and list each fix.
   Verify by: all nixi checks green on the bumped pin.
   Deps: none. Traps: work in a clone under `/mnt/data/vmtest/`
   (nixi-nixarchy), on a branch; nixi master needs its 5 checks green.
   Skills: none.
2. nixi `tools/menu_translation_check.py` and
   `tools/fixtures/menu-translations/`: the driver from the spec. `--tree
   <dir>` sets `OMARCHY_PATH`; without it the driver uses the fixture tree
   (a few default rows, `default/i18n/de/menu.json`). It makes a private
   `XDG_CONFIG_HOME` holding `omarchy/language`, and a separate private
   `HOME` holding `.config/omarchy/extensions/omarchy-menu.jsonc` with a user
   override of a catalogued default row. It puts a stub `qs/Commons` module
   (`qmldir` plus an empty `Util` singleton) on `QML2_IMPORT_PATH`. It runs a small
   `shell.qml` that instantiates the PACKAGED `MenuSearch.qml` (its
   `MenuModel` import is rewritten by `nix/package.nix`), sets `query`, and
   prints `rows` as JSON lines; the driver rewrites the language file
   between phases without restarting quickshell. Phases, in order: a
   English (no file), which must pass before any later phase's result
   counts, so a stub that fails to load cannot read as a translation
   failure; b `de` (German labels; the German and the English word each find
   the row); c a code with no catalog (English); d `de` again: one settled
   result must show the user's override with its own label AND an
   unoverridden catalogued row with its German label, so the phase cannot
   pass before German has loaded. Break for d: translate after the merge; d
   fails on the override. A watchdog kill or non-zero exit fails it;
   rows are compared both ways (missing and unexpected). `--require <ids>`
   names rows that must be visible and carry a German label different from
   the English one (for nixarchy's check).
   Wire it as `checks.menu-translations` in nixi's `flake.nix`.
   Verify by: red on today's `MenuSearch.qml` with phase a passing and phase
   b failing on an English label, the failing output kept for the PR.
   Deps: 1. Traps: §1 — a phase that passes broken (#2270's phase e matched
   on the row id; choose query words that appear only in the label). Skills:
   none.
3. nixi `MenuSearch.qml` (properties near 46-60, `rebuild()` 103-109,
   FileViews 520-536): the translation from the spec.
   Verify by: `checks.menu-translations` green; all nixi checks green.
   Break: drop the `applyTranslations` call, check goes red (phase b).
   Deps: 2. Traps: none. Skills: none.
4. nixarchy: after the nixi PR merges, `nix flake update nixi`;
   `tests/nixi-search-translations.nix` (modelled on
   `tests/menu-provider-translations.nix`) runs the merged nixi's
   `tools/menu_translation_check.py` against
   `self.packages.<system>.nixi` with `--tree` set to the VM configuration's
   `programs.nixarchy.tree`, as `tests/options.nix` reaches it
   (`inputs.self.nixosConfigurations.vm.config.programs.nixarchy.tree`) and `--require install.package,install.search`;
   register `checks.nixi-search-translations` in `flake.nix`; one line in
   `tests/AGENTS.md`.
   Verify by: green; a scratch derivation with the same tree and driver and
   only nixi 39af9e38's package swapped in is red on the first required row; the generated cheap tier green.
   Deps: 3 merged. Traps: §5 — `git add` new files before evaluating; the
   pin bump also brings nixi's other commits since 39af9e38 (list them in the
   PR); §6 tiers for builds. Skills: none.

## Post-merge

1. Deploy follows the next routine p620/razer update; no host action is
   specific to this change.

## Tests

- nixi: `checks.menu-translations` red before step 3, green after; all nixi
  checks green.
- nixarchy: `checks.nixi-search-translations` green, red against 39af9e38;
  the generated cheap tier.

## Rollback

Revert the nixarchy pin bump (back to 39af9e38) and the check; in nixi,
revert the QML commit. The pin bump in nixi's own Omarchy input is
independent of what nixarchy ships.

## Deviations

- Step 2's merge-order break fails at phase b, not d: the fixture's override is already in place in phase b, so the overwritten label shows on the first German result. Phase d keeps its own assertion (override plus an unoverridden German row in one result).

- Step 2: with a caller's tree (`--tree`, nixarchy's step 4), the driver writes
  no user rows. It searches each `--require` row by its own label and checks
  that row only, without failing on neighbours that share label words; phase d
  (the override) runs on the fixture tree alone. The reason: MenuModel's
  `normalizeItem` fills every field a user entry leaves out (`action: ""`,
  `label: id`), so any user entry for a required row replaces the label under
  test. The fixture's override copies the whole row and changes only its label.

## Evidence

- 1: nixi cfa7a7f: `nix build` of all eight nixi checks (hm-companion-echo-cancel, hm-companion-peers, hm-companion-shared, hm-companion-whatsapp, hm-module-eval, package, qml-syntax, selfcheck) on Omarchy v4.6.1 → exit 0, no other change needed
- 2: nixi ceb093a: `tools/menu_translation_check.py`, `tools/fixtures/menu-translations/`, `checks.menu-translations`
- 2 red: `nix build .#checks.x86_64-linux.menu-translations` (nixi ceb093a, today's MenuSearch.qml) → exit 1: `PASS phase a English`, `FAIL phase b German: nixitest-alpha: expected 'Fernrohr', got 'Telescope' | nixitest-beta: expected 'Wiese', got 'Meadow'`
- 2 red: translate after the merge (nixi 105e270's `MenuSearch.qml`, merged rows translated in order and re-merged) → exit 1, `PASS phase a English`, `FAIL phase b German: nixitest-gamma: expected 'My own menu label', got 'Laterne'`
- 3: nixi cab6126 (codex run daedfe22): `nix build .#checks.x86_64-linux.menu-translations` → exit 0, phases a, b (German, German query, English query), c and d PASS; all nine nixi checks → exit 0
- 3 break: MenuSearch.qml without the `applyTranslations` call → exit 1, `FAIL phase b German: nixitest-alpha: expected 'Fernrohr', got 'Telescope'`; restored → green
- 4: aa39369c, b57fc144: `tests/nixi-search-translations.nix`, `checks.nixi-search-translations`, nixi pinned to 105e270 (nixi PR #246 merged)
- 4: `nix build --override-input nixi github:olafkfreund/nixi-nixarchy/cab6126 .#checks.x86_64-linux.nixi-search-translations` → exit 0, phases a, b, b English query and c PASS for install.package and install.search
- 4 red: scratch derivation with the same tree and driver and only nixi 39af9e38's package → exit 1, `FAIL phase b German install.package: install.package: missing row (expected 'App-Auswahl bearbeiten')`
- 4: `nix build --keep-going` of all 234 `generated-checks.sh generated` targets plus `nixi-search-translations` at b57fc144 → exit 0
- 4: `nix build --keep-going --max-jobs 2 .#checks.x86_64-linux.{plugin,options-home,options-system,options-microvm,options-files}` at b57fc144 → exit 0

## Review triage

- codex-plan r1: 4 findings
- codex-plan r1 F1 [blocker] `setup.security.passwordless-login` is hidden by nixarchy, so nixi drops it before searching => fixed (spec 7f3aadf5, plan: `install.search`)
- codex-plan r1 F2 [blocker] step 4 read the plain Omarchy package, not the tree the desktop reads => fixed (spec 7f3aadf5, plan: `--tree` is `programs.nixarchy.tree`)
- codex-plan r1 F3 the user row sat under `XDG_CONFIG_HOME`, and a user-only row cannot catch translation after the merge => fixed (spec 7f3aadf5, plan: separate `HOME`, override of a catalogued row)
- codex-plan r1 F4 the claim that `MenuSearch.qml` uses nothing from `qs.Commons` is wrong (`Util.execDetached`) => fixed (spec 7f3aadf5, plan: `Util` stub, English phase first)
- codex-plan r2: 2 findings
- codex-plan r2 F1 [blocker] phase d could pass before German loaded, since the override already shows in English => fixed (plan: d needs the override and an unoverridden German row in one result, with its own break)
- codex-plan r2 F2 step 4 named the wrong model for reaching the VM tree => fixed (plan: `inputs.self.nixosConfigurations.vm.config.programs.nixarchy.tree`, as in tests/options.nix)
- codex-diff r1: 1 finding
- codex-diff r1 F1 step 2's translate-after-merge break was never run; the recorded reds show only untranslated rows => fixed (Evidence `2 red` translate after the merge; Deviations: caught at phase b)
- agy-diff r1: not obtained (agent-mcp run 8ca27208: `denied_actions`, `read_file` refused as `read_only`)
- codex-pr r1: 1 finding
- codex-pr r1 F1 the check built the bare nixi input package, not the installed one whose `omarchySrc` is the patched menu model (`modules/home.nix` services.nixi.package) => fixed (163f4b8d: `nixi` is the vm's `home-manager.users.omarchy.services.nixi.package`; red with that package minus `applyTranslations`: "FAIL phase b German install.package: missing row (expected 'App-Auswahl bearbeiten')")
