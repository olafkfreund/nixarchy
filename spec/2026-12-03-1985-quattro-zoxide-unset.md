---
status: approved
issue: 1985
intent: intent/2026-12-03-1985-quattro-zoxide-unset.md
---

# Spec: quattro 15a2294 builds again

## Design

- **The patches.** Delete hunk 4, the `unset -f` hunk, from `pkgs/omarchy/1625-no-mise-edge.patch` and `1625-no-mise-edge-share.patch`. It only drops `_omarchy_transform_mise_init` from one line. That line now also lists quattro's new `_omarchy_transform_zoxide_init`, so the hunk's context no longer matches on quattro.
- **The build.** In the existing `lib.optionalString (isEdge && hasAccountDispatch)` block that follows the 1625 patch in `pkgs/omarchy/default.nix`, add:

  ```
  substituteInPlace "$out/share/omarchy/default/bash/init" --replace-fail ' _omarchy_transform_mise_init ' ' '
  ```

  It matches the one word, so the other names on the line do not matter. `--replace-fail` makes a future quattro that drops the name fail the build loudly. That block's condition is exactly the two variants that carried the hunk; the other two never touched the line.

## Alternatives rejected

- **A fifth 1625 variant for quattro 15a2294:** each re-cut patch is a whole file kept beside the others, for one changed word.
- **Leave the name on the line:** `unset -f` of an undefined function is harmless, but `checks.mise-free` counts that line as an unlisted mise line.

## Risks

- **Line offsets:** the hunk is the last one for that file, so removing it shifts no other hunk.
- **Wrong word:** a substitution that removed the wrong word would break bash startup. `checks.mise-free` and `checks.session` read the file.

## Verification

- **Red:** `nix build .#omarchy` on a scratch tree pinned to quattro `15a2294` fails at hunk 4 before the change, and passes after.
- **Pins:** `nix build .#omarchy` passes on `main`'s pin (rc3) and on edge's `885482a`, whose patch variant is `edge-share`.
- **Checks:** `checks.mise-free` passes on all three pins.
- **The line:** in each build, `grep -n 'unset -f' share/omarchy/default/bash/init` shows no mise name.
