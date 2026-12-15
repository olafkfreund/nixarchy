---
status: approved
issue: 2276
spec: spec/2026-12-15-2276-overlay-opt-in-commit.md
tiers:
  1: "light — one output line in one test file, checked by commit-independent.sh and a break proof"
  2: "light — one sentence in tests/AGENTS.md, checked by why-pointers"
reviewers:
  - codex (diff): agent-team diff review, by a provider other than the implementer; no plan review, since both steps are light with a check
files:
  - tests/overlay-opt-in.nix
  - tests/AGENTS.md
  - plan/2026-12-15-2276-overlay-opt-in-commit.md
dependencies: []
---

# Plan: checks.overlay-opt-in keeps its proof across a commit that changes nothing it builds

Decisions carried over from the approved spec:

- The cause is the output text, not the comparison. `tests/overlay-opt-in.nix:35`
  writes `${before.toplevel}` and `${before.home}` into `$out`; both are paths
  from `self`'s closure, so they change with every commit (CLAUDE.md §5) and the
  check's output path moves with them.
- The fix writes a fixed sentence to `$out`. The three assertions above it are
  unchanged and still print both paths in their messages when they fail.
- The check is not added to `data/commit-bound-checks.nix`: what it asserts
  holds for any commit. Hashing the paths and a new pull-request check were
  rejected (same dependence; doubles evaluation).
- `tests/AGENTS.md:238` gains one sentence: print compared paths in an
  assertion's message, not in `$out` (#2276).
- Test-only; nothing ships.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 commit-independent.sh exits 0 for overlay-opt-in | `.github/scripts/commit-independent.sh overlay-opt-in` on the branch head, against exit 1 on main | pre-merge |
| O2 the check still fails when the opt-in changes a drvPath, and passes on the current tree | `checks.overlay-opt-in` green, then red with a package added to the opt-in module, then restored | pre-merge |
| O3 the next nightly's commit-independent job passes | the first nightly run after merge | post-merge |

## Steps

1. `tests/overlay-opt-in.nix:35`: replace
   `echo "opt-in leaves ${before.toplevel} and ${before.home} unchanged" > $out`
   with `echo "opt-in leaves the system toplevel and Home Manager activation unchanged" > $out`
   → verify by `nix build .#checks.x86_64-linux.overlay-opt-in` (green), the
   break in O2 (red on the toplevel assertion), then, on a clean committed
   tree, `.github/scripts/commit-independent.sh overlay-opt-in` (exit 0).
   Deps: none
   Traps: the script refuses a dirty tree, so commit first (§5); prove the
   break landed by reading the assertion message, not just the exit (§1); cheap
   tier, run under `flock /mnt/data/vmtest/codex-build.lock` (§6); `nix fmt`
   after the edit (§5, the formatter hook).
   Skills: none

2. `tests/AGENTS.md:238`: after "and print `builtins.unsafeDiscardStringContext`
   copies.", add: "Print them in an assertion's message, not in `$out`: a path
   from `self`'s closure changes with every commit, so in `$out` it ties the
   check's proof to the commit and fails the nightly `commit-independent` job
   (#2276)." → verify by `nix build .#checks.x86_64-linux.why-pointers` (green).
   Deps: none
   Traps: no new heading, so no anchor moves.
   Skills: none

## Post-merge

1. Watch the next nightly's `commit-independent` job. When it passes, tick O3 on
   #2276 with the run link and close the issue.

## Tests

- `nix build .#checks.x86_64-linux.overlay-opt-in` → builds.
- `.github/scripts/commit-independent.sh overlay-opt-in` → `none moved`, exit 0.
- Pre-push tier: every target `generated-checks.sh generated` prints, plus
  `nix fmt -- --ci`.

## Rollback

Revert the commit; the check goes back to moving with every commit, which only
fails the nightly guard.

## Deviations

None yet.

## Evidence

- 1: 8cb545c5
- 1: `nix build .#checks.x86_64-linux.overlay-opt-in` → exit 0
- 1 red: `nix build .#checks.x86_64-linux.overlay-opt-in` with `environment.systemPackages = [ pkgs.hello ]` added to the opt-in module list → exit 1, "the opt-in changes the system toplevel: …x7xa1bwb…-nixos-system-nixarchy-….drv -> …h2pxl3ff…-nixos-system-nixarchy-….drv"; restored → exit 0
- 2: tests/AGENTS.md
- 2: `nix build .#checks.x86_64-linux.why-pointers` → exit 0
- O1: `.github/scripts/commit-independent.sh overlay-opt-in` at 8cb545c5 → "commit-independent: 1 checks, none moved", exit 0; on main 50277659 → two paths (43iq8frm…, p7a675sm…), exit 1
- O2: `nix build .#checks.x86_64-linux.overlay-opt-in` → exit 0 on the fixed tree, exit 1 with the hello break above
- pre-push: all 232 `generated-checks.sh generated` targets plus why-pointers → exit 0; `nix fmt -- --ci` → 0 changed

## Review triage

- codex-diff r1: 0 findings
