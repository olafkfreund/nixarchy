---
status: approved
issue: 2367
tiers:
  1: "light — one line in replace_file, checked by checks.app-selection"
  2: "light — one assertion updated and one case added to checks.app-selection"
files:
  - plan/2026-12-21-2367-flake-copy-readable.md
  - modules/apps.nix          # replace_file
  - tests/app-selection.nix   # the mode assertions
dependencies: []
---

# Plan: apply leaves every file it copies into the flake readable by everyone

## Why

`replace_file()` in `modules/apps.nix` gives the flake copy the source's
mode when the copy is new, and the old copy's mode when it exists. A user
whose `~/.config/nixarchy/*.nix` are 0600 gets 0600 files in the flake,
and in a root-owned flake at `/etc/nixos` those are `0600 root:root`.
`nh os switch` evaluates the flake as the invoking user and fails with
"Permission denied" on `nixarchy/advanced.nix`; `sudo nixos-rebuild`
still works, which hides it. Because an existing copy's mode wins, a file
that is 0600 once stays 0600 on every later apply. The shim write in the
same script already guards this (`chmod 0644` for a first-ever file).

## Proposed outcome

- **O1.** After an apply, every file apply copied into the flake is
  readable by everyone, whatever the source's mode.
- **O2.** A flake copy already left 0600 by an earlier apply is readable
  by everyone after the next apply that copies it.

## Design

Keep the existing `chmod --reference` (so other bits a user set on the
flake copy survive), then add `chmod a+r "$tmp"` before the `mv`, with the
same `|| { rm -f "$tmp" || :; return 1; }` as its neighbours (apply's
functions propagate every fallible command, `modules/AGENTS.md`). Nothing
in the flake root is private: it is read by `nix` as whoever evaluates it.

Rejected: a flat `chmod 0644` (the reporter's suggestion). It works, but
drops any other bits a user put on a flake copy; `a+r` changes only what
the bug needs.

Root ownership cannot be reproduced in a `runCommand` (no root). The
property that breaks `nh` is "not readable by others", which the check
can see directly as the mode.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 every copied file is readable by everyone | checks.app-selection: a 0600 source gives a copy with the read bit for others | pre-merge |
| O2 an existing 0600 copy is repaired | checks.app-selection: a copy chmodded to 0600 is readable after the next apply | pre-merge |

## Steps

1. `modules/apps.nix:5055-5060` (`replace_file`): after the `if/else`
   that copies the mode, add
   `chmod a+r "$tmp" || { rm -f "$tmp" || :; return 1; }`.
   → verify by `nix build .#checks.x86_64-linux.app-selection` after step 2.
   Deps: none
   Traps: §5 indented `''` string, run `nix fmt`; `|| return 1` in apply's
   functions; build checks.grep-q-pipefail after a shell edit.
   Skills: none

2. `tests/app-selection.nix:271-275`: the assertion "apply did not rename
   the flake copy with its mode" compares the copy's mode with the
   source's (640); it becomes "the copy has a new inode and mode 644"
   (640 plus the read bit for others). Add after it: chmod the source and
   the flake copy of `apps.nix` to 600, change the source, apply, and
   assert the copy is 644; and a new draft at 600 lands in
   `flake/nixarchy/packages/` as 644.
   → verify by breaking step 1 (remove the line), watching the new
   assertions fail, restoring, watching them pass (§1).
   Deps: 1
   Traps: no pipe into `grep -q`; capture exit status first.
   Skills: none

## Post-merge

None.

## Tests

```bash
nix fmt && nix fmt -- --ci && statix check . && deadnix --fail .
flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.app-selection --print-build-logs
flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.grep-q-pipefail
```

## Rollback

Revert the commit; files apply wrote stay readable, which is harmless.

## Deviations

- Step 1 also adds `chmod a+r "$tmp"` to the shim rewrite's default branch
  (`modules/apps.nix`, the `*)` case after `write_home_pair`), and step 2
  asserts an existing 0600 `nixarchy-apps.nix` comes back 644. The shim
  write copied an existing shim's mode the same way `replace_file` did, so a
  0600 shim would still stop `nh` (codex diff review r1 F1). Same file, same
  rule; no new outcome.
- Step 1 also repairs copies whose contents did not change (88df18af): the
  selection loop and the package loop `continue` before `replace_file`, and
  `write_home_pair` skips an identical `home.nix`, so an unchanged 0600
  copy (the reporter's `advanced.nix`) was never repaired. Each skip now
  runs `chmod a+r`. Step 2 adds an unchanged-contents case to
  `checks.app-selection`, and one to `tests/home-selection.nix` (case 8),
  a file outside `files:` (codex PR review). O2 now holds for every apply,
  not only one that copies the file.
- The repair of an unchanged copy goes through a new `make_readable` in
  apply (f7d9ce5c): nothing for a copy already readable by everyone, else
  `chmod a+r`, else `replace_file` (a copy we own). An unconditional chmod
  failed apply in a shared flake whose copy belongs to another user, even
  at 0644 (codex PR review r2). `checks.app-selection` runs the extracted
  function with a refused chmod, since another owner needs root;
  `tests/home-selection.nix` adds it to its extracted-function list.

## Evidence

- 1: 56763873
- 2: 56763873
- 1: `nix build .#checks.x86_64-linux.app-selection` → app-selection: every case passed
- 2 red: `nix build .#checks.x86_64-linux.app-selection` with the chmod a+r line removed → FAILED apply left a 0600 flake copy at 600; FAILED apply copied a 0600 draft as 600
- O1: `nix build .#checks.x86_64-linux.app-selection` → a 0600 draft is copied as 644
- O2: `nix build .#checks.x86_64-linux.app-selection` → a 0600 flake copy is 644 after the next apply
- 1: `nix build .#checks.x86_64-linux.grep-q-pipefail` → built
- 1: a5ed564a
- 2 red: `nix build .#checks.x86_64-linux.app-selection` with the shim chmod a+r removed → FAILED apply rewrote a 0600 shim as 600

- 1: 88df18af
- 2: 88df18af
- 2 red: `nix build .#checks.x86_64-linux.app-selection` with the two loop chmods removed → FAILED apply left an unchanged 0600 flake copy at 600; FAILED apply left an unchanged 0600 draft at 600
- 2 red: `nix build .#checks.x86_64-linux.home-selection` with write_home_pair's chmod replaced by `:` → FAILED 8: an unchanged 0600 home.nix copy: rc=0 mode 600
- 2: `nix build .#checks.x86_64-linux.home-selection` → built

- 1: f7d9ce5c
- 2: a1ee2494
- 2 red: `nix build .#checks.x86_64-linux.app-selection` with the already-readable shortcut never matching → FAILED a readable copy we may not chmod failed apply or was replaced
- 2 red: `nix build .#checks.x86_64-linux.app-selection` without the replace_file fallback → FAILED an unreadable copy we may not chmod was not replaced

## Review triage

- codex-diff r1: 1 finding
- codex-diff r1 F1 an existing 0600 shim stays 0600 because the default branch copies its mode => fixed (see Deviations)
- codex-pr r1: 1 finding
- codex-pr r1 F1 unchanged copies skip replace_file, so a 0600 copy whose contents match is never repaired => fixed (88df18af)
- codex-pr r2: 1 finding
- codex-pr r2 F1 the unconditional chmod on an unchanged copy fails apply when another user owns an already readable copy => fixed (f7d9ce5c)
