---
status: draft
issue: 2182
author: Olaf K-Freund
---

# Intent: A machine that turned Superwhisper off never starts its bridge again

Follow-up to [#2179](intent/2026-12-08-2179-superwhisper-bridge.md) (fixed by #2180).

## Problem

#2180 stops a reload from waiting on the bridge, but only while
`apps.superwhisper` is on. Once a machine turns Superwhisper off, the reload can
still freeze. That happened on p620 on 2026-12-08 at 15:46, after #2180 had merged:
Hyprland was in `wait4(<bridge pid>)` on a bridge started from the old, unpatched
`superwhisper-1.2.0` store path.

Three things together keep the bridge coming back:

1. **Omarchy loads the file itself.** On every config load, upstream's
   `default/hypr/dictation-backend.lua` runs `~/.config/<backend>/shortcuts.lua`
   when `~/.config/omarchy/defaults/dictation` names a backend whose
   `omarchy-dictation-<backend>` wrapper exists. That wrapper ships in the
   omarchy tree whether or not Superwhisper is installed. So it does not help to
   uninstall the app or remove the `bindings.lua` block.
2. **The #2180 repair runs only while the app is on.** The activation that
   repoints `shortcuts.lua` at the patched `run.sh` and ends a Hyprland-parented
   bridge is `lib.mkIf (appEnabled "superwhisper")` (`modules/home.nix`). Turning
   the app off in a host's config, rather than through
   `omarchy-remove-dictation-superwhisper`, leaves `shortcuts.lua` pointing at the
   unpatched bridge, which stays in the store until garbage collection.
3. **Clearing the selection does not last.** `omarchy-remove-dictation-superwhisper`
   deletes `defaults/dictation`. The next switch runs `nixarchySeed` (`seed_dir`,
   `cp --update=none`), which recreates any missing default from upstream, and
   upstream's default is `superwhisper`. One switch after removal, the selection
   names Superwhisper again. On p620 the file was back by 10:46, right after a
   switch.

The result: any machine that ever used Superwhisper and then turned it off,
either way, can still freeze on the next config reload. The only recovery is
killing the bridge by hand over SSH.

## Proposed outcome

- With `apps.superwhisper` off, no config load or reload starts a Superwhisper
  bridge, patched or not, whatever `shortcuts.lua` and `defaults/dictation`
  hold.
- The removal holds across later switches. The dictation selection stays off
  Superwhisper, and a deleted selection is not quietly reseeded to it.
- The switch that ships this fix cannot itself freeze a session that still has an
  old bridge.
- Users who keep Superwhisper on see no change: shortcuts work as after #2180.

## Affected users and systems

- Users who ever chose Superwhisper and then turned it off, whether through the
  menu (`omarchy-remove-dictation-superwhisper`) or by editing `apps.superwhisper`.
- p620 today. Its `shortcuts.lua` is moved aside by hand
  (`shortcuts.lua.disabled-nixarchy-2179`), which this work should make
  unnecessary. razer and p510 never used it.
- New homes, if a change touches how `defaults/dictation` is seeded.

## Constraints

- Superwhisper is closed source and rewrites its own `shortcuts.lua` and
  `bindings.lua` block, so the fix cannot rely on editing what it generates.
- `dictation-backend.lua` is upstream Omarchy, and changing upstream files goes
  through the patch rules in `pkgs/AGENTS.md`.
- Mode A: users who never enabled Superwhisper see no change.
- The user's data in `~/.config/superwhisper` (preferences, models) is preserved;
  removal only stops the bridge from starting.
- Every check must be shown to fail on today's `main` (CLAUDE.md §1).
- Deploying to p620 is done by the owner's session; p510 needs the owner's OK.

## Open questions

1. When the app is off, what should happen to the selection: switch it to another
   installed backend (as `nixarchyDictationSelection` does for Voxtype when
   unfree is off), or leave no dictation backend at all?
2. Should the guard sit in nixarchy's own activation and scripts only, or also in a
   patch to upstream's `dictation-backend.lua`, so a backend is loaded only when
   the app is actually installed? A patch would cover every path but carries the
   patch-maintenance cost.
3. Should `nixarchySeed` stop recreating `defaults/dictation` once the user has had
   one, or is the fix limited to Superwhisper's case?
