---
status: approved
issue: 1985
spec: spec/2026-12-01-1985-quattro-migration-follow-up.md
coders:
  1: codex # Declarative rows of an existing type, same files as the inventory carry.
  2: codex # Ownership test on files in a user home; same file as the inventory launcher clause.
  3: codex # Packaged fixtures beside the inventory plan's launcher cases.
tiers:
  1: "light — ledger rows checked by user-migrations-ledger"
  2: "heavy — deletes and rewrites files in a user home; ownership must fail closed"
  3: "standard — packaged regression fixtures with a failing control"
  4: "heavy — manager-owned pin integration, Edge verification and promotion"
reviewers:
  - "Codex (plan) — independent read of ownership and the excluded installer"
  - "Codex fresh session (diff) — Codex implemented, so a fresh session reviews from plan + diff only"
---

# Plan: Classify the next Quattro user migrations

Approved spec decisions, carried over:

- `1796124612` (local-model icons and launcher): `ported`, `run = "edited"`,
  Edge-only. Remove only user-owned regular SVGs in the local-model icon
  namespace whose bytes match a known output of the previous Omarchy fallback
  renderer. Never decide by filename or by the upstream rectangle fragment.
  Preserve links, unknown content and managed directories. Refresh icons
  through the existing theme command. Add the missing titlebar key to
  recognised fallback launchers only. Never call the bulk regeneration command
  (it replaces and prunes by filename).
- `1796126326` (theme icons): `ported`, `run = "edited"`, Edge-only, through
  the same theme command. Respect managed paths and keep the selected icon set.
- `1796128215` (agy installer and Antigravity settings): `not-needed` on NixOS.
  The declarative agent install owns this. An absent agy stays absent; when
  agy is present, settings and links are untouched.
- `data/user-migration-commands.nix`: the indirect icon refresh follows the
  existing mechanism (`follow = true`, `edge = "only"`, like
  `omarchy-models-launchers`). Both agent installer commands are excluded,
  with a reason. The Arch OpenRazer dependency check keeps its existing
  exclusion.

This plan shares `data/user-migrations.nix`, `pkgs/omarchy/user-migrations.nix`
and `tests/home-links-quattro.nix` with the approved inventory plan
(`plan/2026-12-01-1985-quattro-inventory.md`). Per the batching rule, it runs
on the inventory branch (`fix/1985-quattro-inventory`) after inventory
steps 1–3, as its own commit, and both ship in one carry.

## Steps

1. **Rows.** In `data/user-migrations.nix`, after the inventory plan's two
   new rows, add:
   - `1796124612` and `1796126326` as
     `{ edge = "only"; decision = "ported"; run = "edited"; reason = …; }`;
   - `1796128215` as `{ edge = "only"; decision = "not-needed"; reason = …; }`.

   In `data/user-migration-commands.nix`, add three rows, each with its own
   non-empty `reason`:
   - `omarchy-theme-set-icons`: `{ edge = "only"; follow = true; }`;
   - `omarchy-install-ai-cli` and `omarchy-install-ai-cli-agy`:
     `{ edge = "only"; follow = false; }`.

   These names are upstream's, at `1796126326.sh:3` and
   `1796128215.sh:7-8` (`2e78168`). Verify with
   `nix build .#checks.x86_64-linux.user-migrations-ledger` on all three
   pins.
   Traps: an older Edge pin without these scripts is reported as
   "edge-only migration this pin does not have yet". That is expected
   (#1896). An installer row without `edge = "only"` fails as extra on
   stable.
2. **Edited scripts.** In `pkgs/omarchy/user-migrations.nix`, inside the
   `edited)` `case $id in` block, add one clause per ID.
   - **The shared path guard,** for both IDs. Before anything is written,
     every component of the managed icon path (`$XDG_DATA_HOME/icons`
     down to `hicolor/scalable/apps`) and the applications directory must
     be a real directory: not a link, not store-owned
     (`nixarchy-store-owned.sh`), and writable. Any failure skips the
     whole migration with exit 0. The guard runs before the migration
     calls `omarchy-theme-set-icons`, because that command writes through
     `$ICONS`, `$LINKS` and `icons.revision`
     (`bin/omarchy-theme-set-icons:90-107,137`).
     A linked `icons.revision` also skips the migration.
   - **`1796124612`.**
     - Build the known-output set: sha256 sums of every SVG the previous
       renderer (`bin/omarchy-models-launchers:102-109` at the retained
       Edge pin) can emit. Write it as a literal list, with a one-line
       comment naming the source revision.
     - A tile is a candidate only if all of these hold: `-f`, `! -L`,
       `-O`, and its sum is in the set.
     - **Keep a legacy tile until a replacement exists.** Remove it only
       when the selected icon set provides an icon for that launcher's
       `Icon=` name. Otherwise leave it in place: under `original`, or for
       a vendor the set does not draw, the tile stays.
     - **Recognise a generated launcher** by the previous renderer's
       complete desktop-entry format, every line, so a customised
       `Exec=` or any other changed line is not generated.
     - Only a recognised launcher gains
       `X-Omarchy-Titlebar-Icon=$icon-logo`. Write it with the inventory
       clause's temp-file, recheck and rename method.
   - **`1796126326`.** The upstream script is the single line
     `omarchy-theme-set-icons`. Port it behind the shared path guard, and
     add nothing else.
   - Under `set -euo pipefail`, every skip path exits 0, so later
     migrations still run. Quote every path.

   Verify with step 3.
   Traps: `runtimeInputs` (§7). Run `nix fmt` and read
   `git diff --stat` afterwards (§5).
3. **Fixtures.** In `tests/home-links-quattro.nix`, beside the inventory
   launcher cases, run the packaged scripts under Bash. Use the real
   packaged `omarchy-theme-set-icons`, not a stub (spec lines 29-32).
   - **Gating:** gate each fixture on the upstream migration's presence
     in that pin's tree. Where it is present, require the packaged
     script. On the exact candidate, require both IDs to run.
   - **Removal and survival:**
     - a legacy tile with a replacement in the selected set is removed,
       and the launcher's `Icon=` still resolves;
     - under `original`, the legacy tile survives;
     - a custom SVG holding the same rectangle fragment survives, byte
       for byte;
     - a foreign-owned file with the legacy bytes survives;
     - legacy bytes behind an ancestor link (`$XDG_DATA_HOME/icons`
       linked to a writable dotfiles directory) survive, and so do
       their target contents.
   - **Launchers:** a genuine generated launcher gains the key. One that
     differs only in `Exec=` stays byte-identical.
   - **Theme refresh (`1796126326`):** against a linked icons directory, a
     linked `icons.revision` and a dangling link, the targets and the
     selected icon set are unchanged afterwards.
   - **Idempotence:** compare launcher bytes, icon contents, link
     targets, managed files and the selection. `icons.revision` may
     advance.
   - **`1796128215`:** not packaged. With agy present or absent, a
     managed `settings.json` link and a user-owned one are unchanged.

   §1 proof: copy the clause aside, then drop the `-O` and ancestor-link
   tests. Show that the foreign-owner and ancestor-link cases fail,
   restore, and show they pass. Record both outputs.
4. **Integrate and promote.** The lead runs this, as the inventory plan's
   steps 4–5, on the combined carry. Pin the current upstream (URL, label
   and lock together). Build both ledgers and `home-links-quattro` on the
   candidate, the retained Edge pin and main's pin. Push to the candidate
   branch, dispatch through `candidate_ref`, and verify the promoted pin
   reads back. The fleet rollout is separate.

## Tests

- On all three pins: `.#checks.x86_64-linux.user-migrations-ledger`,
  `.#checks.x86_64-linux.omarchy-package-ledger` and
  `.#checks.x86_64-linux.home-links-quattro`.
- `nix fmt -- --ci`, `git diff --check`, and the generated checks reached
  by the changed files, by §6 tier, with cheap builds under
  `flock /mnt/data/vmtest/codex-build.lock`.

## Rollback

Revert the commit on the candidate branch. Edge stays on its last good pin
until a candidate passes. A deleted legacy icon is re-rendered by the theme
refresh, so a runtime rollback loses nothing the user drew.

## Deviations

- Step 2 now retains a regular legacy tile until its matching agent-local
  fallback is a non-empty, user-owned regular file and is not a symlink.
  When a later icon set omits the vendor, the theme writer needs that
  fallback to keep the launcher icon visible.

- Step 2: `1796124612` is marked `run = "edited"` but the packaged script is
  replaced whole. It is the shared `iconGuard` followed by
  `pkgs/omarchy/user-migrations/1796124612.sh`, and it does not patch
  upstream's body. The upstream body deletes by fragment, so there is nothing
  safe to keep. The known-output set is a separate file
  (`legacy-model-icons.sha256`, 48 hashes) rather than an inline list.
- Step 3: the fixture logic lives in `tests/fixtures/quattro-model-icons/`.
  `home-links-quattro.nix` calls it.

## Review

Codex (gpt-6.2-astra, agent-mcp run 18f5b78f) reviewed the draft: four P1s
(legacy icon removed with no replacement, theme writer unguarded, missing
owner and ancestor-link tests, launcher recognition) and three P2s (fixture
gating, command rows, idempotence). All seven were confirmed against the
upstream sources it cited, and are folded into steps 1-3 above.
