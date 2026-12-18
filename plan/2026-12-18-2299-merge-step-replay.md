---
status: approved
issue: 2299
tiers:
  1: "standard — a new case in an existing runCommand check (about 50 lines of fixture shell), proven red by breaking the workflow step it runs"
reviewers:
  - "codex (plan) — agent-team plan review; the one step is standard, not light"
  - "codex (diff) — agent-team diff review by a fresh run, given only this plan, git diff and the reviewer contract"
files:
  - plan/2026-12-18-2299-merge-step-replay.md
  - tests/merge-counts.nix     # case 9: the workflow's whole "Merge main" step
dependencies: []
---

# Plan: checks.merge-counts runs edge's whole "Merge main" step, so #2299's O3 no longer waits for a real count conflict

## Why

Plan `plan/2026-12-16-2299-ledger-proposer.md` (approved, merged in #2306)
left its outcome O3 half open: "the next edge run whose merge of main
touches a count passes `prepare`". `main` has not moved since edge last
merged it (`2c6b32b`), so no edge run can reach that state, and nothing
says when one will. #2299 stays open on a natural event.

What that run would prove beyond `checks.merge-counts` is the workflow's
own step text: the unpin branch (`MAIN_IN=false`), the helper bootstrap from
`GITHUB_SHA`, the call `edge-merge-main.sh origin/main`, and the
`failed=` reporting (`.github/workflows/omarchy-edge.yml:176-233`). Case 8
of the check runs only the bootstrap lines (`tests/merge-counts.nix:123-150`).

On 2026-12-18 a by-hand replay ran that step verbatim, extracted with `yq`
from `main`'s workflow, in a clone whose `origin/main` was a synthetic
commit on top of `2c6b32b`, against the real `origin/edge` (`36484717`),
with rerere off:

- count: main `**699 shell commands**` → 700, edge has 735: exit 0,
  `merge-counts: resolved count-only conflicts in README.md`, `HEAD^2` is
  the synthetic commit, README keeps 735, no conflict markers, no `failed=`.
- prose: main rewords the same line: exit 1,
  `failed=merge-conflict: README.md`.

Codex and a Fable explorer, asked independently, both recommended that
replay; Codex also suggested making it repeatable inside the check.

**This plan changes how O3 is proven.** On 2026-12-18 the owner chose to have
#2299's O3 proven by this check instead of by a hosted edge run with a
count conflict. Approving this plan approves that change. The 2026-12-16 plan
stays as approved and locked; #2299's O3 box is ticked citing this plan.

## Proposed outcome

- **O1.** `checks.merge-counts` runs the `Merge main` step's `run:` text
  from `omarchy-edge.yml` unmodified, on an edge that lacks main and carries
  an older Omarchy pin: a count-only conflict commits a merge whose second
  parent is `origin/main`, and a prose conflict exits non-zero with
  `failed=merge-conflict: <file>` in `GITHUB_OUTPUT`.
- **O2.** That case goes red when the step is broken: with the
  `edge-merge-main.sh` call removed from the workflow, with
  `merge-counts.py`'s resolution disabled, or with the unpin removed.

## Design

A ninth case in `tests/merge-counts.nix` builds on its `fresh` fixture:

- a `flake.nix` holding `github:basecamp/omarchy/<rev>"` and
  `omarchyVersion = "<v>"`, plus a `flake.lock`, on the base commit, so the
  step's unpin branch has a pin to read at the merge base;
- edge re-pins to a different URL, version and `flake.lock` (as edge
  does), main changes a count, edge changes the same count;
- a `wf` commit carrying both helpers stands in for `GITHUB_SHA`, as case 8
  does;
- `refs/remotes/origin/main` points at `main`, since the step names
  `origin/main` literally (lines 199, 222).

The step text is extracted from `$workflow` with `yq-go`
(`.jobs.prepare.steps[] | select(.id == "merge") | .run`), refused if empty,
and run with `bash` under `MAIN_IN=false`, `GITHUB_SHA`, `RUNNER_TEMP` and
`GITHUB_OUTPUT` set. After the count variant, `flake.nix` and `flake.lock`
must equal the base commit's, so a skipped unpin or lock restore is
visible. It then runs again with a prose conflict.

Rejected:

- **A dry-run dispatch from a scratch start branch.** It is the only way to
  exercise the hosted runner. But it cancels any running edge run (the
  `omarchy-edge` group has `cancel-in-progress`), spends up to 90 hosted
  minutes in `prepare`, and boots VMs on p620 unless cancelled. It also
  proves only one moment, not every later change to the step.
- **Waiting.** This is the current state, with no date attached.
- **The by-hand replay alone as evidence.** It proves `2c6b32b`'s step once.
  The check proves every later revision of it.

What this cannot see: the hosted runner's git and python versions, the token
and push, and `edge-build.sh`'s later `readme-counts.sh --fix`. Those run on
every nightly edge run regardless of conflicts, so their failures show
without a count conflict.

Risks: the case depends on the step's environment contract (`MAIN_IN`,
`GITHUB_SHA`, `RUNNER_TEMP`, `GITHUB_OUTPUT`). A new input in the step fails
the case loudly, which is wanted. No workflow file changes (§11).

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 checks.merge-counts runs the Merge main step text: a count conflict merges, a prose conflict fails with failed=merge-conflict | `nix build .#checks.x86_64-linux.merge-counts` green, printing 9 cases | pre-merge |
| O2 the case goes red when the step, the resolver or the unpin is broken | the three breaks in Tests, each red with the case-9 message, then restored green | pre-merge |

## Steps

1. `tests/merge-counts.nix`: add `pkgs.yq-go` to `nativeBuildInputs`.
   Add `flake.nix` and `flake.lock` with an Omarchy pin to `fresh`'s base
   commit; check that cases 1-8 still pass with it. After case 8, add case 9
   as in Design: a count variant asserting exit 0, `HEAD^2` = `main`, edge's
   count kept, `flake.nix` and `flake.lock` equal to the base commit's, and
   no `failed=`; and a prose variant asserting exit 1 and
   `failed=merge-conflict: docs/a.md`. Change the closing message to
   `9 cases hold`.
   → verify by `nix build .#checks.x86_64-linux.merge-counts --print-build-logs`,
   under `flock /mnt/data/vmtest/codex-build.lock` (a cheap check, §6).
   Deps: none
   Traps: §1 break first and prove the break landed (`git diff`); a failing
   `$(…)` ends a runCommand silently, so guard the extraction and say what
   was missing; never name a variable `out`; no pipe into `grep -q`; a
   column-zero line in a `''` string changes the indent; `''${` escapes in
   Nix strings; run `nix fmt`, `statix check .`, `deadnix --fail .`.
   Skills: none

## Post-merge

1. On #2299, tick O3 citing this plan's merged check and the 2026-12-18
   replay, then close the issue when its other boxes are ticked.

## Tests

- `nix build .#checks.x86_64-linux.merge-counts` → `merge-counts: 9 cases hold`.
Both breaks run case 9 alone: cases 1-8 commented out in the worktree,
staged so the flake sees it, never committed. Case 8 greps the workflow for
the helper call and would stop Break A before case 9 runs.

- Break A: replace the step's `bash "$helper/edge-merge-main.sh" origin/main`
  with a plain `git merge --no-edit origin/main` → red at case 9's count
  variant.
- Break B: `merge-counts.py` exits 1 before it resolves → red at case 9's
  count variant (`failed=merge-conflict: docs/a.md`).
- Break C: delete the step's unpin `sed` lines → red at case 9's flake
  comparison.
- Restore both and rebuild → green.

## Rollback

Revert the commit; the check returns to eight cases.

## Deviations

None yet.

## Evidence

- 1: `nix build .#checks.x86_64-linux.merge-counts --print-build-logs --rebuild` → `merge-counts: 9 cases hold`
- O1: `nix build .#checks.x86_64-linux.merge-counts --print-build-logs --rebuild` → `merge-counts: 9 cases hold` (case 9, run under bash -e as Actions does: count variant merged, the merge commit keeps edge's 735 and the base's flake files; prose variant exit 1 with `failed=merge-conflict: docs/a.md`)
- O2: `case 9 alone, Break A (plain git merge in place of edge-merge-main.sh)` → `merge-counts: merge-step count: exit 1: ::error::merging main into edge conflicts in: … docs/a.md`
- O2: `case 9 alone, Break B (merge-counts.py main returns 1)` → `merge-counts: merge-step count: exit 1: Auto-merging docs/a.md`
- O2: `case 9 alone, Break C (only the two unpin sed lines deleted)` → `merge-counts: merge-step count: the merge commit kept edge's pin, not the base's: diff --git a/flake.nix b/flake.nix`

## Review triage

- codex-plan r1: 3 findings
- codex-plan r1 F1 [blocker] the check cannot close O3 as approved, which names an edge run => fixed (this plan states that the owner changed O3's proof on 2026-12-18, and that approving the plan approves the change)
- codex-plan r1 F2 [blocker] Break A stops at case 8's grep before case 9 runs => fixed (every break runs case 9 alone)
- codex-plan r1 F3 case 9 passes with the unpin deleted => fixed (edge gets its own pin; the merged flake files must equal the base's; Break C)
- codex-diff r1: 3 findings
- codex-diff r1 F1 case 9 runs the step without bash -e, which Actions uses for a step with no shell => fixed (tests/merge-counts.nix runs `bash -e "$step"`)
- codex-diff r1 F2 count and pin assertions read the working tree, not the merge commit => fixed (they read `HEAD:docs/a.md` and `git diff main HEAD`)
- codex-diff r1 F3 Break C also deleted the flake.lock restore, so flake.lock alone could turn it red => fixed (rerun with only the two unpin sed lines deleted; red names flake.nix)
