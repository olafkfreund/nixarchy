---
status: approved
issue: 2260
intent: intent/2026-12-14-2260-menu-translations.md
---

# Spec: the menu rows nixarchy adds are translated like Omarchy's own

## What the investigation changed

The intent named two paths. Reading the tree corrects the second one, and finds
a third problem.

- **There is one path, not two.** Every nixarchy row, including
  `system.recovery`, the `nixarchy` folder and `help` (Nixi), is generated into
  the tree's own `default/omarchy/omarchy-menu.jsonc` (`menuDefaults`,
  `modules/apps.nix` about line 1269, copied in about line 1491). So every row
  already passes through `applyTranslations`. They stay in English only because
  the catalogs have no entry for their ids. On p620, **73 of 574** ids have no
  `zh-CN` entry.
- **Retitled rows show upstream's meaning in translation.** Where nixarchy keeps
  an upstream id but changes its label, upstream's catalog entry still matches
  the id and replaces our label:

  | Id | English (ours) | Catalog's zh-CN |
  |---|---|---|
  | `update.omarchy` | Nixarchy | Omarchy |
  | `install.package` | Edit app selection | 软件包 (Package) |
  | `remove.package` | App / package | 软件包 (Package) |
  | `learn.herdr-keybindings` | Herdr keybindings | Herdr |

  The `en` catalog has the same entries (`install.package` → "Package"). So a
  user who has picked English through `omarchy-language`, which writes `en` to
  `~/.config/omarchy/language`, sees upstream's labels on these rows too.
- **Locales:** the tree ships 49 catalogs besides `en`, and `locales.json`
  lists 50 languages. "All 51" in the approval means every locale Omarchy
  ships: 49 translated now, plus our `en` entries for the retitled rows. Both
  pins carry the same catalog format: v4.6.1 has `default/i18n/<code>/menu.json`
  and `applyTranslations`.

## Design

**One catalog file per locale, merged over upstream's at build.**

- `pkgs/omarchy/i18n/<code>.json`, for `en` and the 49 others. Each maps an id
  to the fields upstream's catalogs translate: `label` always, and `title` or
  `description` only where the row has one that the user sees. That is
  upstream's own shape: zh-CN holds 504 labels, 21 titles and 16 descriptions.
- Coverage: every id the generator can emit that upstream's menu lacks, and
  every upstream id whose label nixarchy changes. The `en` file holds only the
  retitled ids, with our English labels. New rows already read in English
  without it.
- **The tree build** (`modules/apps.nix` about line 1485) symlinks
  `default/i18n` whole today. It will copy `default/i18n` and, for each locale,
  merge our file over upstream's `menu.json` with `jq -s '.[0] * .[1]'`. Ours
  wins on a shared id, which fixes the retitled rows. A locale we have no file
  for is copied unchanged. The other catalogs (`cli.json`, `shell.json`,
  `keybindings.json`) are linked as before.
- **The user's own rows.** These come in two kinds, and they reach the menu
  differently (Codex plan review r1, F2):
  - **The extension file** (`~/.config/omarchy/extensions/omarchy-menu.jsonc`)
    merges after translation, as upstream designs, so it already wins.
  - **`programs.nixarchy.menu.extraEntries`** is generated into the default
    file (`modules/apps.nix` about line 1244), so translation runs over it. A
    user who sets `label`, `title` or `description` on an id there would see
    our catalog's, or upstream's, translation instead.

  So `omarchyTree` deletes from every merged `menu.json` the ids whose
  `extraEntries` entry sets `label`, `title` or `description`, with
  `jq 'del(.[$ids[]])'`. Those rows then read exactly as the user wrote them,
  in every language. This also fixes the same problem today for a user retitle
  of an upstream id.

**Names are not translated:** Nixi, Nixarchy, Omarchy, Git, GitHub, GitLab,
Herdr, gliff, Podman, Distrobox, Flatpak, Waydroid, Syncthing, Open WebUI,
devenv, MicroVM and other product names stay as written. That is how upstream's
own catalogs treat Omarchy, Hyprland and the browsers.

**Who writes them:** Claude, per the owner's decision. The labels are machine
translations written with the row's purpose in view, not word for word. The PR
says so and invites native speakers to correct them. Each locale's script
direction (ar, fa, he, ur) and punctuation follow that locale's upstream file.

**The check (O2)** is `checks.menu-translations`, a cheap `runCommand`:

1. It generates the menu for the `reference` configuration, and for a fixture
   that turns on every option behind a conditional row (plugins, services,
   secrets, remote, local AI). The plan enumerates the conditions in
   `modules/apps.nix` and names them. User `extraEntries` are empty in both.
2. It takes the ids that are new (absent from upstream's menu) or retitled
   (upstream's label differs). Each must have an entry in every non-`en`
   locale file, and each retitled id must have one in `en.json`.
3. Every locale file must hold exactly the key set the rule requires: no
   missing and no extra keys. A row renamed in `apps.nix` therefore fails,
   instead of leaving a stale entry behind.
4. A failure names the id and the locale.

The baseline is the raw Omarchy input's menu (`inputs.omarchy`), not the
package's: the package already adds `trigger.ask*`, `setup.local-ai` and
`setup.remote*` to its own menu (`pkgs/omarchy/default.nix` about line 328),
so comparing against it would hide exactly those 14 rows (Codex plan review r1,
F1).

**Stale keys, under two pins.** A single build sees one pin's menu, so "no
extra keys" cannot be computed from the menu alone. A catalog key is allowed
when either:

- it is a required id on this pin; or
- its quoted string (`"<id>"`) appears in nixarchy's own sources:
  `modules/apps.nix`, `pkgs/omarchy/default.nix` or `data/*.nix`.

A row renamed or deleted in those sources stops matching and fails. The rule
needs no second pin.

The check reads files we ship, not upstream's catalogs. So an Omarchy bump
that adds or renames upstream ids does not fail it, unless one of the bump's
ids collides with ours, which is what the check should catch.

## Alternatives rejected

- **Translate inside the generator** (write localized labels into the menu
  file). The menu file is one file for every language, and the language is read
  at runtime.
- **Give our rows `nixarchy.`-prefixed ids** so upstream entries cannot
  collide. That renames ids that users' extension files override (`help` is
  shared with nixi's installer on purpose, `modules/apps.nix` about line 477),
  and it still leaves every new row untranslated.
- **Patch `applyTranslations`** to skip retitled rows. That carries a patch to
  upstream code where a data file does the job, and the rows would still read
  in English.
- **Translate only zh-CN and zh-TW now.** The owner chose all locales.

## Risks

- **Translation quality.** Machine-written labels can be wrong or awkward. The
  fallback is a wrong word, not a broken menu, and native speakers can correct
  it in a one-line PR. The PR invites them.
- **Size.** About 75 to 85 ids times 49 locales is roughly 4,000 strings,
  around 200 KB of JSON. That is data, not code, and it is reviewed by the
  check, not by eye.
- **Edge vs main.** Some ids exist under one pin only (quattro renamed AI rows,
  for example). An entry for an id the menu does not emit is harmless at
  runtime. The check's "no extra keys" rule must therefore read the union over
  both pins, or it reads one pin's set and tolerates the other's. The plan runs
  the check under both pins (AGENTS.md §8: a carry is checked under both pins).
- **The tree build changes from a symlink to a copy** of `default/i18n`. That
  is a few MB in the tree, and the `omarchy` tree rebuilds.
- **Hosts:** none directly. The shell reads the new catalogs after the next
  apply.

## Verification

- O1: build the tree for `reference`, and read the merged
  `default/i18n/zh-CN/menu.json`:
  - `system.recovery`, `nixarchy`, `help`, `setup.local-ai` and `setup.remote`
    have Chinese labels;
  - `update.omarchy` reads "Nixarchy";
  - `en/menu.json` gives `install.package` the label "Edit app selection".
  `checks.session` can then set the language to zh-CN and read the menu's row
  labels over the shell's IPC, if the plan finds a cheap way to read them. If
  not, the plan says so.
- O2: break proofs (§1):
  - remove `system.recovery` from `zh-CN.json`: the check fails naming
    `system.recovery` and `zh-CN`;
  - add a new row in `apps.nix` with no entries: the check fails naming it in
    every locale;
  - restore both, and the check passes.
- O3: two cases.
  - **Extension file:** a `menu-model-merge` case applies a catalog that
    translates `system.recovery`, then merges an extension row retitling it.
    The user's label shows.
  - **`extraEntries`:** the check's fixture sets
    `menu.extraEntries."install.search".label = "My search"`. The merged
    tree's catalogs hold no `install.search` entry in any locale.
