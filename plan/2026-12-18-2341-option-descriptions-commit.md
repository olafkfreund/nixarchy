---
status: approved
issue: 2341
tiers:
  1: "light — one expression in modules/nixos.nix's optionsDoc; checks.option-descriptions and the commit-independence probe"
reviewers:
  - "codex (diff) — agent-team diff review"
files:
  - plan/2026-12-18-2341-option-descriptions-commit.md
  - modules/nixos.nix
dependencies: []
---

# Plan: checks.option-descriptions no longer follows the commit

## Why

The nightly's `commit-independent` job failed on 2026-12-18 (run
50214508411, #2341). The only offender was `option-descriptions`, the check
#2334 added for #2326:

```
option-descriptions  /nix/store/1dx7...-options.json  /nix/store/mz13...-options.json
```

That check is `system.build.nixarchyOptionsStrict`, which is `optionsDoc true`
in `modules/nixos.nix`. `optionsDoc`'s `transformOptions` turns each option
declaration under the source tree into a link,
`https://github.com/olafkfreund/nixarchy/blob/${rev}/<path>`. The `${rev}`
in that link changes with every commit, so the check's proof is rebuilt on
each commit, and the nightly says so. Reproduced locally: the check's drvPath
moves across an empty commit.

## Proposed outcome

- **O1.** `checks.option-descriptions`' derivation is the same across a
  commit that changes nothing it builds.
- **O2.** The check still fails when a nixarchy option has no description.
- **O3.** The shipped `nixarchyOptions` (the manual's `options.json`) keeps
  its declaration links to the commit.

## Design

The strict variant exists to turn a missing description into a build error
(`warningsAreErrors = strict`). It needs no declarations at all. So when
`strict` is true, `transformOptions` sets `declarations = [ ]`; the
non-strict, shipped variant keeps its links unchanged.

Rejected: listing `option-descriptions` in `data/commit-bound-checks.nix`.
That table is for checks whose output must follow the commit, and this one
need not. Listing it would rebuild an evaluation of the reference machine's
options on every commit, for nothing.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the check's derivation is the same across an empty commit | `nix eval --raw .#checks.x86_64-linux.option-descriptions.drvPath` before and after `git commit --allow-empty` prints the same path; it moved before the fix | pre-merge |
| O2 the check still fails on a missing description | with one option's `description` renamed to `example`, the check fails with `has no description` | pre-merge |
| O3 the shipped options.json keeps its links | `system.build.nixarchyOptions`' `options.json` still holds `blob/<rev>/` URLs | pre-merge |
| O4 the nightly's commit-independent job passes | the next nightly run's `commit-independent` job | post-merge |

## Steps

1. `modules/nixos.nix` (`optionsDoc`, the `declarations =` line in
   `transformOptions`): `declarations = if strict then [ ] else map (…)`
   → verify by the O1, O2 and O3 commands, and
   `nix build .#checks.x86_64-linux.option-descriptions`.
   Deps: none
   Traps: §1 prove the probe red first (done: it moved before the fix);
   evaluate in a scratch worktree, since an empty commit is needed;
   `nix fmt`, `statix`, `deadnix`.
   Skills: none

## Post-merge

1. The next nightly's `commit-independent` job passes; close #2341 with its
   run link.

## Tests

- The drvPath probe across an empty commit: same path after, moved before.
- The description break: red with `has no description`, then restored.
- `checks.option-descriptions` green.

## Rollback

Revert the commit.

## Deviations

None yet.

## Evidence

- 1: `nix build .#checks.x86_64-linux.option-descriptions` → green
- 1 red: drvPath across `git commit --allow-empty` before the fix → `9iq7366q…-options.json.drv` then `p5yzxkbv…-options.json.drv` (MOVES)
- O1: the same probe after the fix → `rlb2ys0g…-options.json.drv` both times (SAME)
- O2: `trustInterface`'s `description` renamed to `example` → `error: option programs.nixarchy.services.tailscale.trustInterface has no description`; restored → green
- O3: `nixarchyOptions`' `options.json` → 343 `nixarchy/blob/<40-hex>/` links

## Review triage
- codex-diff r1: 0 findings
