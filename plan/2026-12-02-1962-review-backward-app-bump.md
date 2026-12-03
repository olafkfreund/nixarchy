---
status: approved
issue: 1962
spec: spec/2026-12-02-1962-review-backward-app-bump.md
coders:
  1: "codex — worker exposes the existing watched-app row to the offline fixture and adds the regression cases."
  2: "codex — the same worker fixes the production decision after the manager captures the failing row."
tiers:
  1: "standard — the fixture must exercise release selection, GitHub request direction and the production finding counter."
  2: "standard — local shell logic with a regression check for each outcome."
reviewers:
  - "Claude Code (Opus, medium), plan reviewer — check release eligibility, compare direction and exact-merge acceptance against the approved spec."
  - "Claude Code (Opus, medium), fresh diff reviewer — check the final diff against this plan, including the production call path and failure handling."
files:
  - pkgs/review.sh
  - tests/review-pins.nix
  - plan/2026-12-02-1962-review-backward-app-bump.md
dependencies: []
---

# Plan: Report a watched-app bump only when the eligible upstream version is newer

At `25f477e9`, the watched-app loop recommends `bump <file>` for every unequal version. Local AI is pinned at `0.20.4`. Its latest published release was `v0.20.3`, and the approved spec records tag `v0.20.4` at `a9bcccf1`, two commits ahead. The corrected report must show both versions, identify the pin as ahead, and contribute zero findings for that row.

Keep the existing release-first policy for every watched app. Keep Local AI at `0.20.4` and leave future version selection to `nix-update --flake omarchy-local-ai`. The implementation touches the report and its existing check. The manager owns approval tracking, builds, both review requests, commits, the PR and post-merge evidence.

## Steps

1. **Expose the production row and prove the regression.** In `pkgs/review.sh` around lines 362–374 and 418–430, extract the current loop body into one function taking `name`, `file` and `repo`. Call it directly in the loop so `ok` and `finding` update the parent shell’s `rows` and `findings`. Keep the original inequality for this step. In `tests/review-pins.nix`, alongside the existing stubbed `gh` fixtures, load the production pin reader, resolver, row accumulator and app function using the existing shell-function fixture pattern. Require each function to load. Use a temporary package file at `pkgs/apps/omarchy-local-ai.nix` with a fixed `0.20.4` version so a future pin bump cannot change the test input. Run each case under Bash with `errexit`, `nounset` and `pipefail`. Append every stub request, including unexpected requests, to a private temp log file readable after command substitutions. Assert the complete ordered request trace and fail on unexpected calls, and assert exactly one complete row and its numeric finding count. The manager runs the focused build before step 2 and saves the diagnostic showing the actual `**bump pkgs/apps/omarchy-local-ai.nix**` row against the expected pin-ahead `ok` row. A missing function, fixture error or failed build setup does not establish this regression.

2. **Fix the shared app decision.** In the extracted function, call `latest_tag` once. Preserve its existing order: `/releases/latest` first, then the first version-shaped entry from `/tags` only if the release request fails. Retain the original candidate tag for API requests and strip one optional leading `v` for comparison and display. An empty candidate produces the existing `?` and `cannot reach GitHub` finding. An exact version match produces `ok`. For unequal versions, require that both versions match `^[0-9]+([.][0-9]+)*$` before applying the review’s `LC_ALL=C sort -V` convention. If neither is strictly ahead because the ordering ties after normalization, report indeterminate. This preserves the resolver’s first-tag selection without assuming API order is version order or calling release candidates stable. A genuinely newer candidate produces the existing `bump <file>` finding. For an older candidate only, request `repos/$repo/compare/$candidate_tag...$pinned_tag`, copying the candidate tag’s leading `v` only when it has one (`v0.20.4` for Local AI). A repository whose tag spellings changed remains indeterminate if its ref cannot be verified. Guard the request under `errexit` and use its exit status and returned compare status. Only a successful `ahead` response establishes that the pin is ahead. Emit one `ok` row with both versions and the pin-ahead explanation. An unorderable pair, failed request, missing ref or any other compare status emits one **comparison indeterminate** finding. The manager reruns the same focused build and checks the packaged review builds.

3. **Review and merge.** The manager requests the named plan review before implementation and the fresh Claude diff review after step 2. Give the diff reviewer the plan path, diff and reviewer contract. Resolve findings against the fixture and approved scope. Record the actual red diagnostic, green build result and worker responsibilities in the PR. Link the intent, spec and plan, and reference #1962 without a closing keyword. The clean production review owns closure.

4. **Verify the exact merged revision.** Record the full merged `main` SHA. Locate the `build.yml` and `install-check.yml` runs for it, wait for success, and record their run IDs, URLs and `headSha` values. Inspect the jobs and steps. Require the build work to have run and the installer’s “Install onto a blank disk, and into free space beside a neighbour” step to have succeeded. A green install job can take the irrelevant-change path and skip that step. If necessary, dispatch the existing workflow on `main` while it still points to the merged SHA, then verify the resulting SHA and step outcome. Once both runs qualify, dispatch `review.yml` on `main`. Verify that run’s `headSha` against the same full SHA before crediting it. Record its URL, the visible Local AI row, the `All green` summary and the `closed #1962` output. Confirm #1962 is closed with the automatic comment linking that review run. If `main` moves, evidence is missing, or another finding remains, report the outstanding condition and leave acceptance pending.

## Tests

Run `nix build -L .#checks.x86_64-linux.review-pins` before and after the decision change. Preserve the existing pin-list and other review checks. Use an offline `gh` stub for the following cases, with `0.20.4` as the fixture pin throughout.

| Upstream fixture | Required row and finding count |
|---|---|
| Published `v0.20.3`. Exactly `v0.20.3...v0.20.4` returns `ahead` by two. | Local AI, `0.20.4`, `0.20.3`, pin identified as ahead, `ok`. Count 0. |
| Published `0.20.3` without a `v`. Exactly `0.20.3...0.20.4` returns `ahead`. | The unprefixed refs are used and the result is `ok`, count 0. |
| Published `v0.20.4` | Both versions `0.20.4`, `ok`. Count 0. No compare request. |
| Published `v0.20.10` | `0.20.4` → `0.20.10`, `bump pkgs/apps/omarchy-local-ai.nix`. Count 1. No compare request. |
| Release request fails with a 404 body. Tag fallback supplies `v0.20.10`. | The fallback version appears in the bump row. Count 1. |
| Release request fails and fallback yields no candidate | Upstream `?`, `cannot reach GitHub`. Count 1. |
| Published `v0.20.3`. Compare fails, returns an unreadable response, or reports `diverged`, `behind` or `identical`. | Both versions visible, comparison indeterminate. Count 1 in each case. |
| Fallback returns `v0.21.0-rc1`, which cannot be ordered as a stable dotted version against `0.20.4` | Candidate visible, comparison indeterminate. Count 1. No compare request. |

For published releases, the request trace must show that the resolver never consulted `/tags`. For the backward case, the trace must include the exact compare endpoint, so reversing the refs or dropping either `v` fails the check. Run `nix build -L .#review`, the local packaged ShellCheck gate, and `git diff --check` before merge. Record that the generated PR checks run `review-pins` and the packaged check is local.

The historical baseline from the approved spec is `7b575cd9`: its main build and installer passed, installer run `46842628511`, and review run `46849185835` reported only the backward Local AI bump. Record the new run evidence separately. A successful `review.yml` conclusion alone cannot establish zero findings because `--report` also succeeds when it updates an open issue.

## Rollback

Revert the report change and its fixture together through the normal PR path. Run the focused check and packaged build on the revert. The previous inequality can report the backward bump again. Leave subsequent tracker updates to `review.yml`.

## Deviations

None. This draft uses local sources at `25f477e9` and the baseline recorded in the approved spec. The red/green builds, Claude reviews, merged-run evidence and automatic closure remain pending.
