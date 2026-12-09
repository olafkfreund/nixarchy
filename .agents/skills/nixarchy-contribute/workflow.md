# The workflow: issue → intent → spec → plan → implement → review → PR

## Why we work this way

Most bugs that reached users here were not hard. They were decided too early: a fix chosen
before anyone wrote down what was wrong, checked by a test that could not fail, and reviewed by
the same mind that wrote it. The gates exist to put a stop between each of those.

- **Intent** (the why) is where you find out the problem is not the one you thought. An issue
  filed on something already true wastes everyone's time (`AGENTS.md` §12 (Issues, milestones and the board)).
- **Spec** (the what) is where the second option and the risks get written down, before code
  makes the first option feel inevitable. Runtime questions surface here: #2191's spec listed
  every command Omarchy Voice runs, which is how its NixOS path bugs were found.
- **Plan** (the how) makes the work handable: each step names its file, its check and the traps
  that apply, so whoever implements it, a person or an agent, needs nothing else.
- **Review by someone else** catches what the author cannot see. A second model reviewing a
  diff found two real NixOS bugs in #2191 that every check had passed.

The cost is a few minutes of writing. The saving is the hour, or the evening, that §1-§14 of
`AGENTS.md` each record.

## What needs the gates, and what does not

| change | gates |
|---|---|
| tracked as an issue, or touching more than one file | all three |
| a typo, a comment, a one-line config change, a flake lock bump | none; say so in the PR |
| unsure | ask in the issue |

## The steps

1. **Issue.** Search first, by the behaviour, not the implementation you expect (§12 (Issues, milestones and the board)).
   Give it an area label and a milestone when you file it; `Keeping the lights on` is the
   milestone for small fixes. See `feedback.md`.
2. **Branch and worktree.** `<type>/<issue>-<description>`, for example `fix/2185-ssh-sync-enrol`,
   in a worktree of its own:
   ```bash
   git fetch origin && git worktree add -b fix/123-thing ../wt-123 origin/main
   ```
   Read the status of the fetch: a branch cut from a stale `main` re-lands merged work (§5 (Git and flake mechanics that bite)).
3. **Intent.** `intent/YYYY-MM-DD-<issue>-<slug>.md` from `templates/intent.md`, `status: draft`.
   Commit it on the branch and ask for review. Stop.
4. **Spec**, only after the intent is approved: `spec/<same slug>.md`. It names real files, the
   rejected alternatives with their reasons, the risks per machine, and how "done" is proven.
   A change that sets an option a user also sets gets a *Coexistence* section (§14 (Coexist with the user's own config)). Stop.
5. **Plan**, only after the spec is approved: `plan/<same slug>.md`. It copies every approved
   spec decision, so it can be implemented without opening the spec. Each step: file and lines,
   the change, the check that proves it, the traps that apply. Each step gets a tier in
   `tiers:` (below). Stop.
6. **Implement** only against an approved plan. Name the step you are on. If the work has to
   deviate, update the plan's `## Deviations` in the same commit as the code.
7. **Check** locally, by tier (`testing.md`), including the break-it-first proof.
8. **Review**: a diff review by a reviewer other than the implementer, given only the plan, the
   diff and this repository. See `agents.md`.
9. **Pull request**: fill in the template, link all three artifacts, paste the red output, list
   the checks you ran and the ones you could not, with the reason.

## Approval

Approval is a commit, so history is the audit trail: flip `status: draft` to
`status: approved` and commit that change alone:

```text
docs(intent): approve 2026-12-09-123-thing (#123)
```

- **Outside contributors** never approve their own artifacts. A maintainer approves in a comment
  on the issue or the pull request; you then make the approval commit and name the comment's
  link in its body. Changes requested: edit, commit, ask again; the status stays `draft`.
- **Maintainers** approve in the conversation they are having with their agent, and the agent
  records it the same way.

Name artifact files in full when approving: a glob like `spec/*-18-*.md` matches a date as
happily as an issue number (§13 (Reading what a tool is actually telling you)). Check the commit
touched the file you meant: `git log -1 --name-only`.

## Walkthrough: from a fork to the first approval

1. Fork the repository, clone your fork, and add the original as `upstream`.
2. Find or file the issue (`feedback.md`). Say in it that you are taking it.
3. Branch in a worktree off `upstream/main`, write `intent/<slug>.md` from the template with
   `status: draft`, commit it, push, and open a **draft** pull request whose body says
   "Intent ready for review" and links the file.
4. A maintainer reads it there and replies with an approval, or with changes.
5. On approval, flip the status to `approved` in a commit of its own, with the comment's link
   in its body. Push, then write the spec the same way, in the same pull request.
6. After the plan is approved, implement it. Mark the pull request ready for review when the
   checks you can run are green and the template is filled in.

The draft pull request is where the conversation happens, so the maintainer sees every artifact
in one place and the history records who approved what.

## Tiers

Every implementation step gets a starting tier and a one-line reason in `tiers:`. Grade risk
before size.

| tier | when |
|---|---|
| `light` | mechanical edits or documentation, at most two files and about 40 lines, with an existing check |
| `standard` | new local logic, or a routine change larger than that, with a regression check |
| `heavy` | security, secrets, migration, concurrency or deployment changes, or no reliable check of a critical invariant, whatever the size |

A plan where every step is `light` and has a check needs no separate plan review; any other
plan gets one before implementation. A step with an open question does not get a higher tier:
it goes back to the spec.

## Edge and the two pins

`main` pins a released Omarchy tag. The `edge` branch follows Omarchy's newest development
commits ("quattro") and is merged from `main` by a scheduled workflow. A change that edge needs
for a new upstream commit is a **carry** on `edge-candidate`, and it must pass under both pins:
the commit edge adopts, and `main`'s tag. Write lines that hold under both, guarded by what the
pinned source contains (`builtins.pathExists "${inputs.omarchy}/..."`), not by which branch you
are on. The full procedure, and what goes wrong, is §8 (Commits and pull requests).
