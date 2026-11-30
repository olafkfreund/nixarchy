---
status: approved
issue: 1989
intent: intent/2026-11-28-1989-scheduled-app-automerge.md
---

# Spec for scheduled app-bump auto-merge

## Design

1. **Protect the tested branch.** Propose a repository ruleset scoped to `refs/heads/update/pinned-packages` that restricts creation, updates, and deletion. The only exception is a dedicated GitHub App installed on this repository for the pinned-app updater. Use a short-lived installation token for its existing branch and PR write operations. Keep the credential out of the build and launch probes. Give the App no bypass on `main`. Retain the existing workflow hold on an open updater PR and serialize the workflow, so the App writes a single candidate before testing and holds that head until the PR is closed. Maintainer fixes go through their own branch. Apply any repository setting only after separate maintainer approval. [GitHub ruleset bypass actors](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/creating-rulesets-for-a-repository#granting-bypass-permissions-for-your-branch-or-tag-ruleset) · [GitHub branch rules](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets)
2. **Require the full verification record before arming.** Reuse the exact-head diff and launch checks in `.github/workflows/update.yml` and `.github/scripts/update-launch.py`. The merge step verifies that the repository, base, updater identity, candidate head, and automation ownership are still current. Require a successful updater/build result and a passing verdict for every changed app from the same run and SHA. Read the required contexts and expected producers from the effective main protection and active rules. Require all of them to have started on that candidate, including `omarchy` and `box`. GitHub remains responsible for enforcing their passing conclusions. If the effective requirements or the writer restriction cannot be verified, leave the draft in place. Use `gh pr merge --auto --squash --match-head-commit` after these guards. [GitHub branch rules API](https://docs.github.com/en/rest/repos/rules#get-rules-for-a-branch) · [GitHub CLI merge flags](https://cli.github.com/manual/gh_pr_merge)
3. **Enable scheduled arming after the rollout evidence is recorded.** Have the existing verified updater flow distinguish the cron event from a dispatch and keep ordinary manual dispatches disarmed by default. The watchdog sends the existing explicit arming input for its `update.yml` catch-up after rollout. Introduce one default-off rollout switch that controls scheduled and catch-up arming until the App and branch rules are verified. Manual opt-in must pass the same ownership, launch, scope, and branch protection checks. Preserve explicit manual-only outcomes and the failure status when some updater or build work was reverted.
4. **Close the maintenance loop.** Record one observed ordinary scheduled run and one watchdog catch-up with exact-head evidence. Once the unattended path ships and is verified, reconcile the README roadmap and close #1941 according to the parent issue's remaining acceptance evidence. Keep the current draft #1983 as a manual-only case.

## Alternatives rejected

- Enabling the schedule with the current user token and the current four-context lookup would leave an armed PR writable and miss two required contexts.
- Disarming on a subsequent push leaves a race before the disarming workflow runs. A repository-wide launch requirement would add a new required check to every PR and need a way to verify the authority and provenance of its verdict. The single-branch restriction keeps the change scoped to the updater.

## Risks

- A missing App installation, inactive branch rule, wrong bypass actor, unreadable rule data, or absent required context must leave the draft disarmed. Verify the production rule configuration before rollout. A manual rollback first disables scheduled arming and disarms any existing auto-merge request before relaxing the branch rule.
- Repository-level permissions and credential placement determine whether other workflows can impersonate the dedicated writer. Scope the App to this repository and verify where the installation token can be minted. A branch rule or protected secret that fails the negative test blocks rollout.
- A cold runner can miss its budget, and manual-only apps will still need attention. Capture timing and check status so these cases remain visible.

## Verification

- Replay a supported GUI bump on hosted KVM with the approved #1943 launch probe. Start with the Omacut, Omawrite, or Monologue subset from #1936 as the replay candidate. Record the tested SHA, app verdicts, and separate build and launch times in a cache-warm run and a run that starts without the project closure. The final plan needs an exact replay diff tied to a real app version change.
- Run an evidence-only hosted case in which a real app opens a window and exits before the settle interval. Capture a red verdict, restore the launcher, and capture green. Keep this replay out of the production arming path.
- Exercise a throwaway protected updater branch. Show that an ordinary write and deletion fail, that the App can publish one candidate, and that a changed head makes the old verdict ineligible. Show that an open candidate is held across later runs. Prove that the guard blocks a missing required context, stale or incomplete verdict, wrong producer when one is configured, wrong writer rule, and manual-only app. Repeat the mutation proofs with the guards restored.
- Observe both schedule and watchdog catch-up on the deployed workflow. Check that each successful auto-merge uses the tested SHA and waits for all effective required checks. Verify that a plain manual dispatch leaves a complete candidate in draft when arming is off. Attach the runs before closing #1989 and reconciling #1941.
