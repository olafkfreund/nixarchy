---
status: approved
issue: 1989
spec: spec/2026-11-28-1989-scheduled-app-automerge.md
coders:
  1: codex # fail-closed rule and candidate checks with parser fixtures
  2: codex # separate updater publication and protected merge arming
  3: agy   # watchdog dispatch, rollout controls, and test updates
reviewers:
  - agy    # read-only plan review against the spec and GitHub API constraints
  - claude # independent review of the implementation diff against the plan
---

# Plan for scheduled app-bump auto-merge

Work on `ci/1989-scheduled-app-automerge` in `/mnt/data/vmtest/codex-1989-automerge`. Keep main's existing protections and the incomplete updater PR #1983. Protect only `refs/heads/update/pinned-packages` with an active repository ruleset restricting creation, updates, and deletion. The dedicated updater GitHub App is its sole bypass actor and has no bypass on main. Keep its installation token out of the updater build and the launch guest. Preserve all existing draft outcomes and keep scheduled and catch-up arming off until rollout evidence is complete. The maintainer separately approves App setup, credentials, ruleset edits, and activation.

## Steps

1. **Verify branch protection, the candidate, and every required check.** Extend `.github/scripts/update-launch.py` and `tests/update-launch-fixture.py`, using the existing eligibility checks. Read the full classic branch protection for main and the active ruleset requirements applying to main, and combine their contexts and configured producer IDs. Compare the candidate SHA against paginated check-run data. Require each context to have started from its configured producer. If a required context uses legacy commit statuses, read the status data with the same producer constraint or refuse arming when that constraint cannot be verified. Verify active updater protection against the exact ref, the three restrictions, and the policy revision the maintainer verified. During separate approved setup, the maintainer reads the full ruleset and records its ID, visible revision and policy details in the protected arming environment, after confirming the App is its sole always-bypass actor and has no main bypass. The workflow reads back the active policy and compares it with that recorded revision before arming. Missing responses, unpublished or changed policy, an empty requirement set, and inconsistent data block arming. Test missing `omarchy` or `box`, wrong producer, a stale commit, incomplete or MANUAL verdicts, and missing or wrong branch rules with `nix build --no-link .#checks.x86_64-linux.update-launch`. In an isolated fixture remove each guard, demonstrate red, restore it, and capture green.

2. **Isolate publication and use App identity for the exact-head merge.** In `.github/workflows/update.yml`, keep the shared concurrency group and the existing open-PR hold. Separate read-only update/build from candidate publication. Transfer the surviving patch and build outcome as run-attempt-specific artifacts. The publication job uses a fresh checkout of the exact updater base, checks the patch's pin-only diff and baseline against that base, and treats transferred files as data. It opens a draft with the App installation token. Launch stays read-only and records verdicts against the authenticated publication result, head SHA and attempt. Arming reads only trusted workflow code and validates workflow outputs, the open PR's repository, base, head, bot identity and commit marker. Use the configured App's bot identity instead of calling the user endpoint with an installation token. Recheck live branch policy and the candidate before making it ready, then use `gh pr merge --auto --squash --match-head-commit "$SHA"`. Require a clean update/build and a successful launch with one PASS per changed app. The GitHub merge gate still enforces the required checks' conclusions. An incomplete update still reports a failed run, even when its surviving changes can be offered in a draft.

   - Keep App credentials in the protected `pinned-app-updater-main` environment restricted to the trusted main workflow ref and expose the short-lived token solely to publisher and arming operations. Use separate token scopes for repository writes and check/policy reads. Verify the App can open a PR that triggers checks and use the expected-head arming command on a throwaway candidate before production activation.
   - Use Administration read for the classic branch policy. GitHub hides bypass actors unless the caller can modify the ruleset, so the maintainer verifies the bypass list outside the workflow. Use the documented ruleset ID and `updated_at` plus the normalized visible policy as the revision readback. In the separately authorized scratch exercise, demonstrate that a bypass-only edit changes the visible revision and invalidates arming. If that cannot be established, keep arming off and bring the policy verification design back for review. Keep repository policy write permissions out of the workflow. Disable arming and disarm open updater PRs before changing the ruleset or rotating the policy record. [Protected branch API permissions](https://docs.github.com/en/rest/branches/branch-protection#get-status-checks-protection) · [Ruleset response visibility](https://docs.github.com/en/rest/repos/rules#get-a-repository-ruleset)
   - Verify with `actionlint .github/workflows/update.yml`, the eligibility fixture, and a test workflow that records successful publication, holds the same head on the next run, and reports exact required contexts. Confirm a refused arming request leaves or returns the PR to draft.

3. **Wire the default-off rollout and watchdog.** In `.github/workflows/update.yml` keep `arm_auto_merge` false by default for manual dispatch and use the default-off repository variable `PINNED_APP_AUTO_MERGE` for automatic rollout. A main cron can request arming only when it is enabled. In `.github/scripts/schedule-watchdog.sh` update only the `update.yml` dispatch to send `arm_auto_merge=true` once the same rollout variable is confirmed enabled through the Actions variables API. If the variable is unavailable, still dispatch the missed job without arming. Keep existing scheduling, locking, duplicate detection and state cleanup. An explicit manual arming request must pass the same App, writer, candidate and check gates. Extend `tests/schedule-watchdog.nix` for enabled and disabled dispatch and the unavailable-variable case. Run `nix build --no-link .#checks.x86_64-linux.schedule-watchdog` and assert that ordinary manual dispatch still leaves a fully tested candidate in draft by default.

4. **Gather hosted evidence before any production arming.** Replay only the `pkgs/apps/omacut.nix` diff from #1936, starting at historical base `421405d4cbd5e72a6b9d35f87f969921885f7b7a` and taking the Omacut 0.8.3 → 0.8.4 version and source hash from head `39087421ef5661a188dafd0c05191f683b2b6703`. Overlay that exact file delta onto a scratch replay tree carrying the approved launch checker, leaving the scratch launch job evidence-only. Record the replay tree SHA and original file-delta endpoints in each verdict. Use the existing `checks.x86_64-linux.update-launch-vm` with Omacut selected. Run once with the project closure available and once on a fresh hosted runner without that closure and without project-cache lookup. Record separate build and launch times, app verdict and head SHA. On the same launcher run, override app lifetime only in the VM replay so the real window maps and exits within the settle interval. Capture failure and repeat without the override. Also exercise the protected scratch branch under separately approved settings. Demonstrate ordinary push and deletion refusal, App publication, candidate immutability, and stale-verdict refusal when a distinct App-written head is tested.

5. **Activate and reconcile.** Present the hosted evidence, credential boundary, and scratch ruleset results before requesting activation. After maintainer approval, require the production policy readback to match the tested rules before enabling rollout. The existing open-draft hold still applies to #1983. Record its manual-only evidence and let the maintainer resolve its disposition before expecting the updater to publish a new candidate. Observe one ordinary cron and one watchdog catch-up with the actual protected updater branch and attach the run links, tested SHA, and resulting merge SHA to #1989. Check #1941's remaining acceptance evidence and use the README Roadmap workflow to reconcile the parent after the scheduled path is verified.

## Hosted replay evidence

Both runs checked the exact Omacut 0.8.3 to 0.8.4 delta on replay tree `e7d4f013f0a4ff36c223778b4ac7428cc0cc693c`.

- The cold run built Omacut from source and had zero project-cache downloads. Its closure preparation took about 28m15s and its VM probe about 1m50s. Omacut passed. [Cold job](https://github.com/olafkfreund/nixarchy/actions/runs/46179273318/job/141084929944)
- The warm run used cached dependencies and forced a fresh VM derivation for each verdict. Closure preparation took 169s and the first VM probe took 68s. The real window that exited before settling failed the probe, and the restored launcher passed a fresh VM run. [Warm job](https://github.com/olafkfreund/nixarchy/actions/runs/46182391672/job/141094647695)

The maintainer authorized merging the legacy updater draft #1983. Its original launch record classified Checkmate, Omaview, and Omarchy Local AI as manual. The updated head `abc16c42` passed the package, build, and installer checks against the newer nixpkgs pin. The resulting squash commit `eb2f1b59` has the same tree. [Legacy launch record](https://github.com/olafkfreund/nixarchy/actions/runs/46110471855) · [Merged PR](https://github.com/olafkfreund/nixarchy/pull/1983)

## Review fixes (Claude diff review, 2026-11-30)

- `launch` runs under `!cancelled()` with `needs.publish.result == 'success'`. The
  default `success()` also reads `bump`, so a partial bump skipped launch.
- `checks.update-launch` runs update.yml's arming decision for five cases (a manual
  dispatch stays a draft) and runs every guard mutation, requiring each to go red.
- The required-check wait polls every 60 s (AGENTS.md section 6, #1948). Its
  150-minute limit was measured on 2026-11-30: on the last 25 merged PRs all six
  required checks started within 0-23 minutes, or 89-101 when `box` ran its VM
  path. The 191-209 minute outliers were re-runs or late dispatches of a
  bot-opened PR, whose `pull_request` build never fired; App-opened PRs do
  trigger it. A timeout still leaves the draft.
- The watchdog logs an unreadable rollout variable instead of dispatching unarmed
  silently.
- The host CLI probe runs without `GITHUB_OUTPUT`, `GITHUB_ENV` and `GITHUB_PATH`,
  so the app under test cannot write the verdict through them.

## Tests and rollback

The unprotected build job reads the repository rollout variable for both scheduled and explicit arming requests, so environment variables cannot override the default-off decision. The publisher validates a pin-only diff before writing it. The current `update.pinned` set consists of 20 app packages with launch probe mappings. The `box` check is created after gate, carry and the VM matrix. Read the live requirements before waiting, poll the exact head with the read-only workflow token, then mint fresh App tokens to recheck policy and arm.

Run the cheap fixtures and red-to-green mutations first under the repo's build lock. Follow the repo's load tiers and pre-push validation, with a separate owner exception if hosted validation is needed before local checks. The maintainer merges CI-gate changes per AGENTS.md §11. Keep production arming off until all evidence above is recorded.

To roll back, disable the rollout variable, cancel any in-flight updater run that already read it, and disarm existing updater PRs. Confirm no pending auto-merge remains before relaxing the branch rule or changing the publisher credential. The ordinary checks remain the merge gate while the updater returns to manual review.
