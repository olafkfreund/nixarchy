---
status: approved
issue: 2085
intent: intent/2026-12-03-2085-preserve-model-icons.md
---

# Spec — Preserve model launcher icons

## Design

Guard the packaged `omarchy-models-launchers` where it draws, links and prunes. Model setup/removal, the shell panel and migrations `1794839007` and `1795277141` all reach this helper. Match the two known script shapes in the Omarchy package with fail-on-drift substitutions and record the patch in `data/bin-ledger.nix`.

For a validated vendor, let `name` be `omarchy-models-<vendor>.svg`. The public tile is in `$XDG_DATA_HOME/icons/hicolor/scalable/apps`, the fallback in `$XDG_STATE_HOME/omarchy/agent-local/icons`, and the selected render in `$HOME/.local/state/omarchy/current/icons`. Honor the helper’s existing XDG defaults.

| Shipped helper | Authorized icon writes |
| --- | --- |
| RC2 (`c3bc97e5`) and retained Quattro (`885482ad`) draw directly into hicolor and prune by prefix. | Create an absent active tile. Refresh an existing regular tile, or remove a stale one, only if its complete bytes match a known generator output for that vendor. Reuse the vendor-specific SHA-256 inventory from `63278b6a` and the pinned draw output. Preserve unknown legacy bytes and all hicolor links. |
| RC3 (`68a637db`) draws a state fallback, force-links it into hicolor unless it sees a theme link, then prunes both directories. | Apply the same regular-file rule to fallback creation, refresh and stale cleanup. Link an absent public name only to its verified, same-name fallback. Leave selected-render links to the theme writer, including during pruning. Recognize a helper fallback link only by its exact literal same-name target and verified target file. On removal, unlink that stale link before pruning its fallback. Leave public regular files to the migration. |

### Coexistence

Use `pkgs/omarchy/nixarchy-store-owned.sh`’s `store_owned` before writes, including directory creation below missing ancestors. Also reject linked ancestors into writable dotfiles, dangling or foreign links, special files, and foreign-owned or multiply linked replacement candidates. Check both ends of an authorized RC3 link. A preserved custom vendor icon remains the launcher's `Icon=` and counts as in use even when drawing is skipped.

Keep the existing launcher lock and RC3 theme lock order. Validate lock paths before opening them. Stage new icon bytes in a unique sibling, recheck directory and leaf identity before replacement or unlink, and create absent entries without clobbering a late arrival. Preserve generated launcher commands, model filtering and shared-vendor accounting. A failed status read authorizes no icon pruning.

### RC3 login

Promotion must include the guarded `1796124612` port from `63278b6a` or defer that ID. Upstream matches a rectangle, removes tiles and can run the bulk helper at login. Use the port’s path checks before the selected-set redraw. Under `.icons.lock`, replace a legacy tile with a link to the same-name render only after rechecking its vendor digest and file identity, the selected source, the rendered file and an owned, nonempty, same-name generated fallback for Original. Skip the conversion if any check fails. Only a byte-matching old generated desktop entry gets the titlebar key, with its mode preserved. Reuse the matching fixtures from `63a99484`.

## Alternatives rejected

A prefix, SVG rectangle, owner UID or writable directory also matches user artwork. A migration-only fix leaves setup and removal exposed. Forcing a named icon set would discard the user’s selection. The upstream plain-file fix is a separate contribution.

## Risks

An unknown older generator may leave a stale tile. Retaining it is preferable to deleting artwork. A byte-identical copy at the expected vendor path is indistinguishable from generated output. Launcher and theme locks serialize cooperating writers, while identity checks catch edits made during inspection.

## Verification

Extend `tests/home-links-quattro.nix` and the existing `tests/fixtures/quattro-model-icons/check.sh` from `63a99484`. Run the shipped helper with fixture model status in isolated HOME and XDG roots on all three pins, and drive the packaged migration runner from existing-user state. Exercise the older helper-calling migrations on each pin and the guarded login route on RC3. Assert `1796124612` is absent on the older pins.

- Create two text models sharing a vendor. Inspect their launcher commands and icon bytes or exact link targets. Remove one, then the last. Verify shared-icon retention, eligible cleanup, repeat-run behavior and preservation after invalid status. On RC3, verify that login converts an eligible tile and adds exactly one titlebar key, that Original resolves to the fallback, and that a missing fallback preserves the regular tile.
- Exercise active and stale custom SVGs containing the legacy rectangle, a valid digest under the wrong vendor, custom fallback bytes, store links, writable dotfile links, dangling links, a linked lock and missing descendants below a managed directory. Compare bytes, types, literal link targets and target sentinels before and after. Include a protected file beside an eligible one so a blanket skip fails.
- In disposable copies, restore direct overwrite, forced linking and each broad prune separately. Bypass the ancestor check against a writable redirected tree and require its sentinel assertion to fail. Weaken the migration digest, fallback and identity guards individually, including a file swap after hashing. Confirm each mutation landed and its matching fixture fails. Restore the guard and require the same case to pass. Verify the guarded migration completes through `checks.user-migrations`.
