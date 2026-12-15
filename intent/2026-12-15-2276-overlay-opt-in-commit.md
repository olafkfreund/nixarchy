---
status: approved
issue: 2276
author: x
---

# Intent: checks.overlay-opt-in keeps its proof across a commit that changes nothing it builds

## Problem

The 2026-12-15 nightly failed its `commit-independent` job (run 49452519128):
"A commit that changes nothing built preserves every check proof" named one
check, `overlay-opt-in`, with two different output paths for the same tree
before and after an empty probe commit.

`checks.overlay-opt-in` (#2255, `tests/overlay-opt-in.nix`) compares drvPaths
of the reference system with and without nixarchy's overlay, which is
correct. But it then writes the system toplevel and Home Manager activation
drvPaths into its output text. Those paths contain the flake source, so they
change with every commit (CLAUDE.md §5), and so does the check's output path.
A proof pushed for one commit is never reused for the next, and the nightly
guard goes red every night until it is fixed.

Reproduced on `main` (50277659):
`.github/scripts/commit-independent.sh overlay-opt-in` printed two paths
(`43iq8frm…`, `p7a675sm…`) and exited 1.

## Proposed outcome

- **O1.** `.github/scripts/commit-independent.sh overlay-opt-in` exits 0 on
  the fixed tree.
- **O2.** `checks.overlay-opt-in` still fails when the overlay opt-in changes
  the system or Home Manager drvPath, and still passes on the current tree.
- **O3.** The next nightly's `commit-independent` job passes.

## Affected users and systems

CI only: the nightly `commit-independent` job, and the proof cache that lets
pull requests skip `overlay-opt-in`. No user-facing change.

## Constraints

- Do not add the check to `data/commit-bound-checks.nix`: nothing it asserts
  depends on the commit, only the text it prints.
- Keep the assertions as they are; only the output text changes.

## Open questions

None.
