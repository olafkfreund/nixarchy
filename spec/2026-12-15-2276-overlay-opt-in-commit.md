---
status: approved
issue: 2276
intent: intent/2026-12-15-2276-overlay-opt-in-commit.md
---

# Spec: checks.overlay-opt-in keeps its proof across a commit that changes nothing it builds

## Design

1. `tests/overlay-opt-in.nix:35`: the output line stops interpolating
   `before.toplevel` and `before.home`. It becomes a fixed sentence:
   `echo "opt-in leaves the system toplevel and Home Manager activation unchanged" > $out`.
   The three assertions above it stay exactly as they are. They compare in
   Nix, and their failure messages still print both paths, so a red run still
   names what changed.

2. `tests/AGENTS.md:238` tells check authors to "print
   `builtins.unsafeDiscardStringContext` copies" of compared drvPaths. That is
   what #2255 followed. Add one sentence: print them in an assertion's
   message, not in `$out`. A path from `self`'s closure changes with every
   commit, so in `$out` it ties the check's proof to the commit, and the
   nightly `commit-independent` job fails (#2276).

Measured before writing this: in a scratch tree with only change 1 applied
and committed, `.github/scripts/commit-independent.sh overlay-opt-in` printed
`commit-independent: 1 checks, none moved` and exited 0. On `main` it printed
two paths and exited 1.

## Alternatives rejected

- **List the check in `data/commit-bound-checks.nix`.** That list is for
  checks whose subject is the commit. This check's subject is an equality that
  holds for any commit, so listing it would mean every pull request rebuilds it
  for no reason.
- **Hash the paths into the output.** Same dependence on the commit, just
  harder to read.
- **A pull-request check for paths from `self` in a check's output.** The
  nightly guard already finds this, one night late. A PR-time version would
  have to evaluate every check twice, which is what the nightly job costs.

## Risks

- None for users: no module or package changes.
- The output text no longer names the paths it compared. A passing run never
  needed them, and a failing run prints them in the assertion message.

## Verification

- O1: `.github/scripts/commit-independent.sh overlay-opt-in` on the branch
  head exits 0 with `none moved`; the same command on `main` (before) exits 1.
- O2: build `checks.overlay-opt-in` on the fixed tree (green). Then break it:
  make the opt-in add a package (for example
  `environment.systemPackages = [ pkgs.hello ];` in the `optIn` module list)
  and watch the toplevel assertion fail with its message, then restore.
- O3: after merge, the next nightly's `commit-independent` job passes.
  Post-merge, so the PR says `Refs #2276` and the issue closes once that run is
  green.
