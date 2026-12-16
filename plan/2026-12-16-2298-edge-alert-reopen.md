---
status: draft
issue: 2298
spec: spec/2026-12-16-2298-edge-alert-reopen.md
tiers:
  1: "standard — new cases and a stub change in one check file, with the check itself as the regression check"
  2: "standard — local new logic in one CI script (not a workflow or gate); checks.edge-report covers it and step 1 is its red proof"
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
| O1 no open issue of the kind → the latest closed one is reopened with a comment; a new issue only when none exists | checks.edge-report reopen cases for both kinds, the none-closed case and the failed-closed-listing case | pre-merge |
| O2 recovery still closes the issue with a comment | checks.edge-report promoted-newest and skip cases | pre-merge |
| O3 each comment carries the signature, run link and digest | checks.edge-report reopen case asserts edge-sig, Run: and the digest fence; the same-signature case posts nothing | pre-merge |
| O4 a check with a stubbed gh fails if the script creates instead of reopening | the step 2 red proof (old create branch restored) | pre-merge |

## Steps

1. tests/edge-report.nix:34–44 and after the existing cases (~line 110 onward):
   - The stub's `"issue list"` branch also reads `--state` (default `open`):
     `open` → `$FIX/list-<label>.json` as today, `closed` →
     `$FIX/list-<label>-closed.json`, else `[]`. A new `$FIX/fail-closed-list`
     makes only the closed listing exit 1 (the existing `fail-list` still
     fails every listing).
   - `"issue reopen"` is logged like every call (the `CALL $*` line) and exits 0.
   - New fixtures: `closed_nopub` (`[{"number":12,"title":"$NOT_PUB"}]` into
     `list-omarchy-edge-closed.json`), `closed_held` (#14).
   - New cases:
     - `reopen-nopub`: no open, closed #12, a failing PREPARE → `has 'issue reopen 12 --comment reopened:'`, `has 'edge-sig: '`, `has 'Run: https://x/run/1'`, the digest fence when a digest is given, `hasnt 'issue create'`.
     - `reopen-held`: the same with `HELD_BY=bin-ledger $HELD` and #14, plus `hasnt 'held-escalated'` (an episode's first run never escalates).
     - `none-closed`: no fixtures → `issue create` as today.
     - `closed-list-fails`: `fail-closed-list` → non-zero exit, `hasnt 'issue create'`, `hasnt 'issue reopen'`.
     - `escalate-from-reopen`: open #9 whose view has `createdAt` 30 days old and a `reopened:` comment 1 hour old → `hasnt 'held-escalated'`; the same marker 21 hours old → exactly one `held-escalated`; plus an older `held-escalated:` comment *before* the marker → still one new `held-escalated`.
   - The `view()` helper's comments JSON carries `createdAt` per comment (use `iso`).
   → verify by `git add -A && flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.edge-report --print-build-logs` **failing** on the new cases (the script has no reopen yet) while every existing case still passes; save that output as the red proof.
   Deps: none
   Traps: a flake sees only tracked files (§5, `git add`); the stub must stop returning the open fixture for a closed listing, or every existing case with an open fixture would "find" a closed issue; read *why* it fails, the check's own FAILED lines, not just the exit (§1); `set +e`/`set -e` around `go` is deliberate, keep it; no heredoc inside the `''` string (§5, use printf as the file already does).
   Skills: none

2. .github/scripts/edge-report.sh:17–54 and 68–74:
   - add `find_closed() { local out; out=$(gh issue list --label "$1" --state closed --json number,title) || return; jq -r --arg t "$2" '[.[] | select(.title == $t)][0].number // empty' <<<"$out"; }` after `find_issue`;
   - in `post()`, when `ISSUE_NUM` is empty: `old=$(find_closed "$label" "$title") || return 1`; if `old` is set, `gh issue reopen "$old" --comment "$(printf 'reopened: edge failed again after recovering.\n\n%s' "$body")"`, `ISSUE_NUM=$old`, `return 0`; else the existing create;
   - in `report_held`, replace the `created=$(jq -r '.createdAt' …)` and the `held-escalated` test with one jq over `ISSUE_JSON` that computes `start` (the newest `reopened:` comment's `createdAt`, else `.createdAt`) and whether any `held-escalated:` comment has `createdAt > start`; `age=$((now - $(date -d "$start" +%s)))`.
   → verify by the same build now passing, then `flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.grep-q-pipefail .#checks.x86_64-linux.edge-report`; then the red proof: temporarily restore the old create branch (`git stash` is denied here; copy the file aside, edit, `git add`, build, copy back, `git diff` to prove the restore) → the `reopen-*` cases fail naming `issue reopen`; and revert only the escalation jq to `.createdAt` → `escalate-from-reopen` fails on the 1-hour case. Capture both outputs.
   Deps: 1
   Traps: `set -e` does not reach inside `$(...)` (§5): `old=$(find_closed …) || return 1`, not a bare assignment; a `local` name must not shadow an exported one such as `out` (§5, the file already uses `out` inside `find_issue` the same way); no `mapfile < <(…)` (§4); the caller at line 92–93 also calls `find_issue` for the recovery close, which stays open-only on purpose; after the break, prove it landed (`grep` the file) before reading a green as a blind check (§1); `checks.grep-q-pipefail` after any shell edit (memory: it failed CI twice).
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

None yet.

## Evidence

## Review triage
