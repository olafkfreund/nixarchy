---
status: approved
issue: 2298
spec: spec/2026-12-16-2298-edge-alert-reopen.md
tiers:
  1: "standard — local new logic in one CI script (not a workflow or gate) and its stub cases; checks.edge-report is the regression check, red first"
reviewers:
  - "codex (plan) — agent-team plan review; one step is not light"
  - "codex (diff) — agent-team diff review; the manager (Claude) implements, so another provider reviews"
files:
  - .github/scripts/edge-report.sh        # find_closed, the reopen branch in post(), the escalation jq in report_held
  - tests/edge-report.nix                  # the gh stub learns --state and logs reopen; new cases
  - plan/2026-12-16-2298-edge-alert-reopen.md
dependencies: []
---

# Plan: an edge alert reopens its last issue instead of filing a new one

`.github/scripts/edge-report.sh` (run by `omarchy-edge.yml:769`, "Update the
omarchy-edge issues", `main` only, not on a dry run; the workflow is not
changed) files "The Omarchy edge channel is not publishing" (label
`omarchy-edge`) and "Omarchy quattro is held back" (label `omarchy-edge-held`)
and closes them on recovery. Today it reuses only an *open* issue
(`find_issue`, line 17), so each failure after a recovery files a new issue:
24 + 14 in the month to 2026-12-16. The approved decisions:

- **Find the last issue of a kind** with a new `find_closed` helper beside
  `find_issue`: one `gh issue list --label L --state closed --json
  number,title` call, the first exact-title match (`gh` lists newest-created
  first; the label carries only this kind, so the default limit of 30
  reaches the latest). Capture first, `|| return`: a failed listing fails the
  job and never reads as "none closed" (§4, §5).
- **In `post()`** (lines 31–54): open issue found → unchanged (comment only
  when the signature changed). Else a closed one → `gh issue reopen N
  --comment "$body"`, where the body's first line is `reopened: edge failed
  again after recovering.` followed by today's body (signature line, run
  link, extra, digest); `ISSUE_NUM=N`, `ISSUE_JSON` stays empty, so escalation
  does nothing on the run that starts an episode. Else → `gh issue create`,
  unchanged. `gh label create --force` and the milestone stay.
- **Escalation counts from the reopen.** In `report_held` (lines 68–74) the
  20-hour clock starts at the `createdAt` of the newest comment whose body
  starts with `reopened:`, or the issue's `createdAt` when there is none; and
  "already escalated" looks only at `held-escalated:` comments created after
  that start. No extra API request: the `gh issue view` at line 43 already
  fetches `comments` with their `createdAt`.
- **Recovery is unchanged**: `close_issue` (line 22) closes with a comment.
- Always reopen the latest, however old (owner decision); never keep one issue
  open forever; no `--search`; no per-episode label or state file.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 no open issue of the kind → the latest closed one is reopened with a comment; a new issue only when none exists | checks.edge-report reopen cases for both kinds (newest of two exact-title matches behind a different title), the none-closed case and the failed-closed-listing case | pre-merge |
| O2 recovery still closes the issue with a comment | checks.edge-report promoted-newest and skip cases | pre-merge |
| O3 each comment carries the signature, run link and digest | checks.edge-report reopen case asserts edge-sig, Run: and the digest fence; reopen-then-same (signature only in the reopen comment) posts nothing | pre-merge |
| O4 a check with a stubbed gh fails if the script creates instead of reopening | the step 1c mutation proof (old create branch restored) | pre-merge |

## Steps

1. tests/edge-report.nix:34–44 and after the existing cases (~line 110 onward), then .github/scripts/edge-report.sh:17–54 and 68–74. One step, one commit: tests first, the red build captured locally, then the script, so no commit on the branch is red.

   **a. Tests** (tests/edge-report.nix):
   - The stub's `"issue list"` branch also reads `--state` (default `open`):
     `open` → `$FIX/list-<label>.json` as today, `closed` →
     `$FIX/list-<label>-closed.json`, else `[]`. A new `$FIX/fail-closed-list`
     makes only the closed listing exit 1 (the existing `fail-list` still
     fails every listing).
   - `"issue reopen"` is logged like every call (the `CALL $*` line) and exits 0.
   - New fixtures, newest-created first as `gh` lists them, so that a lost
     title filter or a pick of the oldest match fails:
     - `closed_nopub`: `[{"number":20,"title":"something else"},{"number":13,"title":"$NOT_PUB"},{"number":12,"title":"$NOT_PUB"}]` into `list-omarchy-edge-closed.json`;
     - `closed_held`: `[{"number":21,"title":"something else"},{"number":15,"title":"$HELD_T"},{"number":14,"title":"$HELD_T"}]` into `list-omarchy-edge-held-closed.json`.
   - New cases:
     - `reopen-nopub`: no open issue, `closed_nopub`, `go PREPARE=failure PREPARE_FAILED=omarchy PREPARE_DIGEST='line one'` → `has 'issue reopen 13 --comment reopened:'`, `has 'edge-sig: prepare: omarchy'`, `has 'Run: https://x/run/1'`, `has '```text'`, `has 'line one'`, `hasnt 'issue reopen 12'`, `hasnt 'issue reopen 20'`, `hasnt 'issue create'`.
     - `reopen-held`: the held branch is reached only through `PROMOTED=true FALLBACK=true` (edge-report.sh:102–106), so reuse the `fallback-new` invocation: `list_nopub` plus `closed_held`, `go PROMOTED=true FALLBACK=true NEWEST=true HELD_BY=bin-ledger $HELD` → `has 'issue close 7 --comment edge was promoted by'`, `has 'issue reopen 15 --comment reopened:'`, `has 'held-sig: abcdef0: bin-ledger'`, `has 'needs a classification row'`, `hasnt 'issue reopen 14'`, `hasnt 'issue create'`, `hasnt 'held-escalated'` (an episode's first run never escalates).
     - `reopen-then-same` (O3, the run after a reopen posts no duplicate): open #9 whose `view` body carries an old, different signature (`held-sig: 1111111: skill-parity`) and whose only comment is `reopened: edge failed again after recovering.\n\nheld-sig: abcdef0: bin-ledger\n\nRun: https://x/run/0` → `go PROMOTED=true FALLBACK=true HELD_BY=bin-ledger $HELD`, then `[ "$(ncomments)" = 0 ]`. The signature sits only on the reopen comment's third line, so a script that skipped it would comment.
     - `none-closed`: no fixtures → `issue create` as today.
     - `closed-list-fails`: `fail-closed-list` → non-zero exit, `hasnt 'issue create'`, `hasnt 'issue reopen'`.
     - `escalate-from-reopen`: open #9 whose view has `createdAt` 30 days old and a `reopened:` comment 1 hour old → `hasnt 'held-escalated'`; the same marker 21 hours old → exactly one `held-escalated`; plus an older `held-escalated:` comment *before* the marker → still one new `held-escalated`.
   - The `view()` helper's comments JSON carries `createdAt` per comment (use `iso`).
   - → `git add tests/edge-report.nix && flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.edge-report --print-build-logs` **fails** on the new cases while every existing case passes. Save that output as the red proof (§1). Do not commit.

   **b. Script** (.github/scripts/edge-report.sh):
   - add `find_closed() { local out; out=$(gh issue list --label "$1" --state closed --json number,title) || return; jq -r --arg t "$2" '[.[] | select(.title == $t)][0].number // empty' <<<"$out"; }` after `find_issue`;
   - in `post()`, when `ISSUE_NUM` is empty: `old=$(find_closed "$label" "$title") || return 1`; if `old` is set, `gh issue reopen "$old" --comment "$(printf 'reopened: edge failed again after recovering.\n\n%s' "$body")"`, `ISSUE_NUM=$old`, `return 0`; else the existing create;
   - in `report_held`, replace the `created=$(jq -r '.createdAt' …)` and the `held-escalated` test with one jq over `ISSUE_JSON` that computes `start` (the newest `reopened:` comment's `createdAt`, else `.createdAt`) and whether any `held-escalated:` comment has `createdAt > start`; `age=$((now - $(date -d "$start" +%s)))`.
   - → the same build passes; then `flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.grep-q-pipefail .#checks.x86_64-linux.edge-report`.

   **c. Mutation proofs** (O4), on the tracked script, never staged: a flake reads a tracked file's working copy, so no `git add` is needed for the break.
   - `cp .github/scripts/edge-report.sh /mnt/data/vmtest/2298-edge-report.green`; restore the old create branch in `post()`; `grep` the file to prove the break landed; build → the `reopen-*` cases fail naming `issue reopen`. Capture the output.
   - Restore with `cp /mnt/data/vmtest/2298-edge-report.green .github/scripts/edge-report.sh`; revert only the escalation jq to `.createdAt`; build → `escalate-from-reopen` fails on the 1-hour case. Capture the output.
   - Restore from the green copy again, then prove both the working copy and the index match the green version: `cmp /mnt/data/vmtest/2298-edge-report.green .github/scripts/edge-report.sh` and `git diff --cached --quiet -- .github/scripts/edge-report.sh` (nothing staged). Rebuild green. Then `git add` both files and commit with the Evidence lines.

   Deps: none
   Traps: a flake sees only tracked files (§5, `git add` the test file before its first build); the stub must stop returning the open fixture for a closed listing, or every existing case with an open fixture would "find" a closed issue; read *why* it fails, the check's own FAILED lines, not just the exit (§1); `set +e`/`set -e` around `go` is deliberate, keep it; no heredoc inside the `''` string (§5, use printf as the file already does); `set -e` does not reach inside `$(...)` (§5): `old=$(find_closed …) || return 1`, not a bare assignment; a `local` name must not shadow an exported one such as `out` (§5, the file already uses `out` inside `find_issue` the same way); no `mapfile < <(…)` (§4); the caller at line 92–93 also calls `find_issue` for the recovery close, which stays open-only on purpose; after a break, prove it landed (`grep`) before reading a green as a blind check (§1); `git checkout -- <path>` restores the index, not the commit (§5), so restore from the saved copy; `checks.grep-q-pipefail` after any shell edit (memory: it failed CI twice).
   Skills: none

## Post-merge

1. After the next red edge run on `main`, read `gh issue list -R olafkfreund/nixarchy -l omarchy-edge --state all -L 3 --json number,state,title` and `gh issue view <n> --comments`: the previous "not publishing" issue is open again with a `reopened:` comment, and no new issue number appeared. Comment the result on #2298; if it filed a new issue instead, reopen #2298 and investigate.

## Tests

- `flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.edge-report --print-build-logs` → passes, with the new cases listed.
- `flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.grep-q-pipefail` → passes.
- Every target `.github/scripts/generated-checks.sh generated` prints, by §6 tier (all cheap here), before pushing.
- `nix fmt -- --ci`, `nix run nixpkgs#statix -- check .`, `nix run nixpkgs#deadnix -- --fail .` → clean.

## Rollback

Revert the squash commit. The script goes back to filing a new issue per episode; issues reopened in the meantime stay open or closed as they are and need no clean-up.

## Deviations

- Step 1a: comment `createdAt` comes from a new `cmt <body> <age>` helper used in the fixtures, not from a change to `view()`; `view()` still takes the comments JSON as given. The one existing comment fixture the new escalation jq reads (`held-escalated:` in escalate-again-same) gained a `createdAt` after the issue's, as a real comment always has one. The escalation cases are named escalate-from-reopen-early, -late and -old-escalation.

## Evidence

- 1: `flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.edge-report --print-build-logs` → rc 0, "edge-report: all assertions hold"
- 1: `flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.edge-report .#checks.x86_64-linux.grep-q-pipefail` → rc 0
- 1: `nix fmt -- --ci`, `nix run nixpkgs#statix -- check .`, `nix run nixpkgs#deadnix -- --fail .` → rc 0 each
- 1 red: `nix build .#checks.x86_64-linux.edge-report` with the new tests and the old script (step 1a) → rc 1, "9 failed": reopen-nopub and reopen-held "expected 'issue reopen 13|15 --comment reopened:'" and "unexpected 'issue create'", closed-list-fails "a failed closed listing read as none closed", escalate-from-reopen-early "unexpected 'held-escalated:'", escalate-from-reopen-old-escalation "an escalation before the reopen blocked the new one"; every existing case passed
- 1 red: `nix build .#checks.x86_64-linux.edge-report` with the reopen branch removed from post() (step 1c, `grep -c 'issue reopen'` → 0) → rc 1, "6 failed", reopen-nopub, reopen-held and closed-list-fails
- 1 red: `nix build .#checks.x86_64-linux.edge-report` with the escalation clock back on `.createdAt` (step 1c) → rc 1, "3 failed", escalate-from-reopen-early and escalate-from-reopen-old-escalation
- 1: `cmp /mnt/data/vmtest/2298-edge-report.green .github/scripts/edge-report.sh` and `git diff --cached --quiet -- .github/scripts/edge-report.sh` after the restores → both rc 0
- O1: `nix build .#checks.x86_64-linux.edge-report` → rc 0 with reopen-nopub (13 of 20/13/12), reopen-held (15 of 21/15/14), none-closed and closed-list-fails
- O2: `nix build .#checks.x86_64-linux.edge-report` → rc 0 with promoted-newest, skip and reopen-held's "issue close 7 --comment edge was promoted by"
- O3: `nix build .#checks.x86_64-linux.edge-report` → rc 0 with reopen-nopub asserting edge-sig, Run: and the ```text digest, and reopen-then-same posting no comment
- O4: `nix build .#checks.x86_64-linux.edge-report` with the old create branch restored → rc 1, reopen-nopub "unexpected 'issue create'" (the second 1 red line)
- review F1 red: `nix build .#checks.x86_64-linux.edge-report` with the clock's `max` changed to `min` (`grep -c '| min //'` → 1) → rc 1, "1 failed", escalate-from-second-reopen "unexpected 'held-escalated:'"; restored from a saved copy, `cmp` and `git diff HEAD --quiet` → rc 0
- review F1: `nix build .#checks.x86_64-linux.edge-report` → rc 0 with escalate-from-second-reopen (reopens at 100000 s and 3600 s; only the newest starts the clock)

## Review triage

- codex-plan r1: 5 findings
- codex-plan r1 F1 [blocker] the held reopen case drives the failing-PREPARE branch, which never reaches report_held => fixed (step 1a reopen-held uses PROMOTED=true FALLBACK=true, as fallback-new does)
- codex-plan r1 F2 [blocker] O3 has no case for the run after a reopen; existing fixtures carry the signature in the body => fixed (step 1a reopen-then-same, signature only in the reopen comment, zero comments asserted)
- codex-plan r1 F3 [blocker] each closed list holds one match, so a lost title filter or an oldest pick would pass => fixed (step 1a fixtures: a different title first, then two exact matches newest first; the middle number asserted)
- codex-plan r1 F4 [blocker] step 1 ends red, so a per-step commit leaves a red commit => fixed (steps 1 and 2 merged; the red build is captured locally and not committed)
- codex-plan r1 F5 the mutation is staged and only the working copy is restored => fixed (step 1c: no staging during mutations; restore from a saved copy, then cmp and git diff --cached --quiet)
- codex-diff r1: 1 findings
- codex-diff r1 F1 no fixture has two reopened: comments, so max→min in the escalation clock stays green => fixed (escalate-from-second-reopen in tests/edge-report.nix; red with min, green with max)
