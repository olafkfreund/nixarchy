---
status: draft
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
  quickshell on a fixture tree, with a stub `qs/Commons/qmldir` (the file
  imports `qs.Commons` and uses nothing from it). Phases: English, `de`
  (German labels, found by German and English words), a code with no catalog
  (English), and a user row that stays as written. Modelled on
  nixarchy-menu's `tests/translation_check.py`.
- **nixarchy gains `checks.nixi-search-translations`**, running nixi's script
  against the `nixi` package and Omarchy nixarchy ships, requiring
  `setup.security.passwordless-login` and `install.package`; plus a line in
  `tests/AGENTS.md` beside #2270's.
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
   `tools/fixtures/menu-translations/`: the driver from the spec. It builds a
   temp `OMARCHY_PATH` (two default rows, `default/i18n/de/menu.json`), a
   private `XDG_CONFIG_HOME` with `omarchy/language`, a user
   `extensions/omarchy-menu.jsonc` with one row, and a stub
   `qs/Commons/qmldir` on `QML2_IMPORT_PATH`. It runs a small
   `shell.qml` that instantiates the PACKAGED `MenuSearch.qml` (its
   `MenuModel` import is rewritten by `nix/package.nix`), sets `query`, and
   prints `rows` as JSON lines; the driver rewrites the language file
   between phases without restarting quickshell. Phases a-d as in the
   spec; a watchdog kill or non-zero exit fails it; rows are compared both
   ways (missing and unexpected). `--require <ids>` names rows that must have
   a German label different from the English one (for nixarchy's check).
   Wire it as `checks.menu-translations` in nixi's `flake.nix`.
   Verify by: red on today's `MenuSearch.qml` (phase b fails: English label),
   the failing output kept for the PR.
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
   `self.packages.<system>.nixi` and the shipped Omarchy with
   `--require install.package,setup.security.passwordless-login`;
   register `checks.nixi-search-translations` in `flake.nix`; one line in
   `tests/AGENTS.md`.
   Verify by: green; a scratch derivation running it against nixi 39af9e38's
   package is red on the first required row; the generated cheap tier green.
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

None yet.

## Evidence

## Review triage
