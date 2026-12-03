---
status: draft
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
  - leaving the name on the line, because `mise-free` counts it.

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
- **The line:** each build's `share/omarchy/default/bash/init` has no `transform_mise_init` on its `unset -f` line.
- **Lint:** `nix fmt -- --ci`, statix and deadnix are clean.

## Rollback

Revert the commit. Edge keeps refusing quattro head, as it does today.
