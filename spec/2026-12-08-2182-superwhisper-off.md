---
status: approved
issue: 2182
intent: intent/2026-12-08-2182-superwhisper-off.md
---

# Spec: turning Superwhisper off cannot leave Hyprland starting its bridge

## Design

A new script, `modules/retire-dictation-bridge.sh`, with two verbs, run by two Home
Manager activations that exist only when
`osConfig.programs.nixarchy.enable && !appEnabled "superwhisper"`. The script
exits 0 at once when `superwhisper` is on PATH (the user's own install).

- `retire`, before `writeBoundary` (where #2180's repair runs, ahead of any
  reload the switch causes):
  - move a regular-file `~/.config/superwhisper/shortcuts.lua` to
    `shortcuts.lua.nixarchy-off`, numbered backup if one exists; a symlink is
    left alone;
  - end any bridge whose argv is `*/share/superwhisper/app/bin/superwhisper
    shortcut-bridge` and whose parent's exe matches `*[Hh]yprland*` (#2180's
    identity rule, moved here).
- `select`, after `nixarchySeed` (which restores a missing selection as
  `superwhisper`): a selection reading exactly `superwhisper` becomes
  `voxtype` when `programs.nixarchy.dictation.enable` is on, and empty
  otherwise. An empty file is upstream's own "none": `omarchy-default-dictation`
  says "No dictation backend configured", `dictation-backend.lua` reads nil and
  returns, and the seed's `cp --update=none` leaves it in place.

This replaces `nixarchyDictationSelection` (allowUnfree=false implies the app is
off, so the new gate covers it). The selection it writes changes from always
`voxtype` to `voxtype` only when Voxtype dictation is on: pointing at a backend
that is not installed was the same bug in a milder form.

Both verbs honour `DRY_RUN` through Home Manager's `run`.

## Amendment (after CI on #2183)

The selection rewrite (`select`, and the empty or `voxtype` value) is dropped: it broke
#1613's "ready to choose" state, which `checks.coexistence` holds. `retire` alone (move
`shortcuts.lua` aside, end the Hyprland-parented bridge) fixes the freeze, because the
loader skips a missing integration file. `nixarchyDictationSelection` stays as it was.
See the plan's Deviations.

## Alternatives rejected

- Patching upstream's `dictation-backend.lua` (Codex's C): a carried patch at
  every Omarchy bump, and it cannot free a bridge Hyprland already waits on.
  The empty selection gives the loader the same skip with no patch.
- Selection only (A alone): the switch that turns the app off still reloads
  with the live bridge attached.
- `none` as the value: valid to upstream's regex, so `omarchy dictation` would
  print "(none) is not installed".

## Risks

- A user who wants Superwhisper selected while not installing it through
  nixarchy loses the selection: guarded by the PATH check.
- `shortcuts.lua` is regenerated if Superwhisper is installed again; the enable
  branch (#2180) repoints it then.

## Verification

`checks.superwhisper-off` (runCommand) runs the real script:
- a fake `Hyprland` (a copy of bash) waiting on a fake bridge: `retire` ends the
  bridge and the wait returns; an unrelated child survives;
- `shortcuts.lua` moved with its bytes, a second run numbers the backup, a
  symlink untouched;
- `select`: `superwhisper` -> empty, -> `voxtype` with the flag, `hex` kept, and
  a seed copy afterwards does not restore it;
- `superwhisper` on PATH: nothing changes.

`tests/options.nix`: both activations exist with the app off on a nixarchy
machine, and neither exists with the app on or with nixarchy off.
Break proofs: the gate back to `appEnabled`, and each script step removed.
