---
status: approved
issue: 1985
spec: spec/2026-12-03-1985-quattro-zoxide-unset.md
tiers:
  1: standard  # a patch-selection change read by three pins, with mise-free and the omarchy build as checks
reviewers:
  - codex  # plan reviewer (agent-team default)
  - codex  # diff reviewer: the manager implements, so another provider reviews
---

# Plan: quattro 15a2294 builds again

Approved decisions:
- **Patches:** delete hunk 4, the `unset -f` hunk, from `1625-no-mise-edge.patch` and `1625-no-mise-edge-share.patch`.
- **Build:** remove `_omarchy_transform_mise_init` from `default/bash/init` with one word-level `substituteInPlace --replace-fail`. It goes in the existing `lib.optionalString (isEdge && hasAccountDispatch)` block after the 1625 patch, whose condition is exactly the two variants that carried the hunk.
- **Rejected:**
  - a fifth patch variant, which would be a whole file for one word;
  - leaving the name on the line. `unset -f` of an undefined function is harmless, and `mise-free` would not catch it (`\bmise\b` does not match inside the identifier). The substitution is kept so the shipped file names no function the patch removed, and so `--replace-fail` reports the next upstream change to this line. The spec's reason for rejecting this was wrong; Codex's review corrected it.

## Steps

1. Edit three files in one step.
   - **The two patches:** in `pkgs/omarchy/1625-no-mise-edge.patch` and `pkgs/omarchy/1625-no-mise-edge-share.patch`, delete the hunk under `--- a/default/bash/init` that starts `@@ -168,7 +134,7 @@` (edge-share: the matching `unset -f` hunk). It runs through the context line before `--- a/default/bash/aliases`.
   - **`pkgs/omarchy/default.nix`:** inside `${lib.optionalString (isEdge && hasAccountDispatch) '' … ''}` after the 1625 patch (around line 1285), add one line:

     ```
     substituteInPlace "$out/share/omarchy/default/bash/init" --replace-fail ' _omarchy_transform_mise_init ' ' '
     ```

   Verify with the Tests below.

   **Traps:**
   - The `''` string: only `${` interpolates, so do not escape `$` (§5).
   - Run `nix fmt`, then read `git diff --stat`: the editor hook can reformat (§5).
   - Package tier: wait until `vm-host-free.sh` prints `free` for both install and edge (§6).
   - A scratch pin tree must be made with `git worktree add --detach` (§5).

## Tests

- **Red and green on quattro `15a2294`:** in a detached scratch worktree, copy both pin copies (`flake.nix`'s input `url` and `omarchyVersion = "edge-20261203-15a2294"`), run `nix flake update omarchy`, then build `.#omarchy`.
  - Before step 1, it fails with `Hunk #4 FAILED` on `default/bash/init`.
  - After step 1, it passes.
- **The other pins:** `.#omarchy` passes on `main`'s own pin (rc3) and on edge's `885482a`, the `edge-share` variant, in the `edge-candidate` scratch tree.
- **mise-free:** `checks.mise-free` passes on all three pins.
- **The line:** in each build's `share/omarchy/default/bash/init`, the `unset -f` line has no `transform_mise_init`. On quattro `15a2294` it still lists `_omarchy_transform_zoxide_init`. Each passes `bash -n`.
- **Lint:** `nix fmt -- --ci`, statix and deadnix are clean.

## Plan review (Codex)

Codex reviewed read-only. It confirmed that the guard covers exactly rc3 and quattro, which use the `edge` variant, and `885482a`, which uses `edge-share`. It also confirmed that the word-level match hits once per pin and leaves the zoxide name in place.

| Finding | Severity | Verdict | Change |
|---|---|---|---|
| `mise-free` cannot catch the leftover name, so the reason given for rejecting "leave it" is wrong | Low | Confirmed | The reason is corrected; the line assertion now also checks the zoxide name and `bash -n` |

## Rollback

Revert the commit. Edge keeps refusing quattro head, as it does today.

## Deviations

- **A second drift on quattro `15a2294`, found by the green build.** After hunk 4, the #1305 "displaced request" substitution failed on `shell/plugins/menu/Menu.qml`. It expected `altHeld = false` at the top of `openExistingMenu` whenever `isEdge`, and quattro removed that line. The condition is now `hasMenuAltReset`, read from the source. That keeps rc3 and `885482a` (which have the line) and older tags (which do not) unchanged.
- **Codex diff review, two Low findings taken.** The `hasMenuAltReset` probe now matches the full text the replacement searches for, and the build fails if the finished `unset -f` line still names `_omarchy_transform_mise_init`, so a match on a comment cannot pass silently.
