---
status: approved
issue: 2298
intent: intent/2026-12-16-2298-edge-alert-reopen.md
---

# Spec: an edge alert reopens its last issue instead of filing a new one

## Design

One file changes behaviour, `.github/scripts/edge-report.sh`, and one check
grows cases, `tests/edge-report.nix` (`checks.edge-report`, `flake.nix:1919`).
The caller, `omarchy-edge.yml:769` ("Update the omarchy-edge issues", `main`
only, not on a dry run), is unchanged.

**Finding the last issue of a kind.** `post()` (line 31) calls
`find_issue` (line 17), which lists *open* issues by label and matches the
title exactly. A new helper beside it lists *closed* ones the same way:

```bash
find_closed() { # label title
  local out
  out=$(gh issue list --label "$1" --state closed --json number,title) || return
  jq -r --arg t "$2" '[.[] | select(.title == $t)][0].number // empty' <<<"$out"
}
```

`gh issue list` returns newest-created first, so the first exact-title match
is the latest issue of that kind. One API request. Its default limit is 30,
and the label only carries this kind's issues, so the latest is always in the
first page. Capture first, `|| return`: a failed listing must fail the job,
not read as "none closed" and file a new issue (§4, §5). `post()` calls it as
`old=$(find_closed …) || return 1` only when `find_issue` found nothing open.

**Reopening.** In `post()`, the branch that today runs `gh issue create`
(lines 38–42) becomes:

- an open issue exists → unchanged (comment only when the signature changed);
- else a closed one exists → `gh issue reopen "$old" --comment "$body"`, with
  the body's first line `reopened: edge failed again after recovering.`
  followed by today's body (signature line, run link, extra, digest).
  `ISSUE_NUM` is set; `ISSUE_JSON` stays empty, as after a create, so the
  escalation below does nothing on the run that opens an episode;
- else → `gh issue create`, unchanged.

The signature line is still in the reopen comment, so the next run's
"same as the last signature" check (lines 44–49) keeps one comment per
changed failure, as today. `gh label create --force` (line 36) and the
milestone stay; a reopened issue keeps the milestone it had.

**Escalation counts from the reopen, not the creation.** `report_held`
(lines 68–74) escalates once after 20 hours, measured from `.createdAt` and
checked against any earlier `held-escalated:` comment. On a reopened issue
both would be wrong: `createdAt` may be weeks old (escalate on the first
run) and an escalation from the previous episode would suppress this one.
The `gh issue view` at line 43 already fetches `comments` (with `createdAt`
per comment in `gh`'s JSON), so the jq changes, with no extra request:

- the episode starts at the `createdAt` of the newest comment whose body
  starts with `reopened:`, or the issue's `createdAt` when there is none;
- "already escalated" looks only at comments after that marker.

**Recovery is unchanged**: `close_issue` (line 22) closes with a comment as
today, so a reopened issue reads as a dated log of that condition.

## Alternatives rejected

- **Never close; leave one issue open forever and comment recovery.** The
  open/closed state is what the board, the nightly review's `board` row and
  the owner read as "edge is broken now". An always-open issue loses that.
- **Reopen only within N days.** The owner decided "always reopen the latest":
  a long gap is the same condition, and N would be a number nobody tunes.
- **Search by title with `--search`.** GitHub search is eventually consistent
  and fuzzy; the label plus an exact-title jq match is what `find_issue`
  already trusts.
- **A new label per episode or an issue-id file in the repo.** State the
  issue tracker already holds.

## Risks

- **A person closed the last issue as "not planned" or duplicate** to mean
  "stop telling me". It is reopened on the next failure. Accepted: a failure
  is still news, and the reopen comment says why it reopened.
- **An issue deleted or transferred** is not in the list; a new one is filed,
  which is today's behaviour.
- **Two report jobs at once** could both reopen; they cannot happen, since
  `omarchy-edge.yml`'s runs share one concurrency group (§8).
- The first real run is after merge on `main` (the step is `main`-only); the
  check is the only pre-merge proof.

## Verification

The stub `gh` in `tests/edge-report.nix` (lines 34–44) keys list fixtures by
label only; it learns `--state` (`list-<label>-closed.json` for closed, the
existing `list-<label>.json` for open) and logs `issue reopen` calls like the
others.

- O1: new cases. No open "not publishing" issue, a closed #12 fixture → the
  calls contain `issue reopen 12 --comment reopened:` and no `issue create`.
  The same for "held back" (closed #14). No closed fixture either →
  `issue create` as today (the existing `other-new`/`fallback-new` cases keep
  passing). A failing closed listing (stub fails `issue list --state closed`
  only) → non-zero exit and no `issue create`.
  Red proof: replace the reopen branch with the old `issue create` → the new
  O1 cases fail naming `issue reopen`.
- O2: the existing `promoted-newest` and `skip` cases still assert
  `issue close … --comment` (unchanged code path).
- O3: the reopen case asserts the comment holds `edge-sig: …`, `Run:
  https://x/run/1` and the digest fence; a following run with the same
  signature posts no comment (existing dedupe, now on a reopened issue).
- O4: the cases above are the check. Escalation cases: an issue created
  30 days ago with a `reopened:` comment 1 hour old → no `held-escalated`;
  the same marker 21 hours old → one `held-escalated`; an old
  `held-escalated:` comment *before* the marker does not suppress it. Red
  proof: revert the jq to `.createdAt` → the 1-hour case escalates and fails.
