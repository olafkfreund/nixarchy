# Working with AI agents here

Most contributions now come through an agent. Agents are fast, capable, and have no memory of
this project, which is why `AGENTS.md` exists and why this file does.

## Roles

| role | does | never |
|---|---|---|
| **lead** (the session a person drives) | writes intent, spec and plan; reviews; commits; opens the PR | approves its own gates |
| **worker** | implements one step of an approved plan, in the task's worktree | stages, commits, pushes, merges, deploys, or works on `main` |
| **reviewer** | reads the plan and the diff, reports findings with evidence | edits anything |
| **explorer** | answers a question by reading | edits anything |

One lead per task. Hand a step to a worker only when it is independent of the steps still
running, or long enough that a fresh agent re-reading the repository costs less than carrying
it. Sequential steps stay with the lead.

## Review by a different model

The diff review goes to a reviewer from a different provider than the one that implemented the
change, given only the plan path, the diff and the repository. Two runs of the same model share
blind spots; a second model does not share all of them. In #2191 the implementer's checks were
all green and the second model still found two NixOS path bugs.

- The review is advice, not approval. Check every finding against the code: mark it confirmed,
  refuted or unverified, and say which in the PR.
- Never shop for agreement by asking again or asking another model until one agrees.
- Run `git status --porcelain` before and after a review. A reviewer that changed files has
  broken its contract; report it.

## What agents never do

- Print the environment, read decrypted secrets, or put a token anywhere. Assume anything an
  agent writes to a log, an issue or the agent bus is public and permanent.
- Merge, force-push, rewrite published history, delete branches they did not create, or change
  CI gates, repository settings or labels with CI consequences (§11 (What not to do without asking a human)).
- Approve an intent, spec or plan, or treat another agent's output as approval.
- Post to other people's repositories, upstream Omarchy included, unprompted.
- Retry a failing check until it passes.

## Keeping it cheap

- Start with the cheapest check that can answer the question (`testing.md`).
- Poll GitHub at 60 seconds or more; `gh run watch` defaults to 3 seconds and the API budget is
  shared (§6 (How to run the checks, and what each one costs)).
- Stop agents as soon as their work is done.
- Give a worker the plan path and its step, not the conversation. A good brief is the cheapest
  context there is.
- An agent's report is a claim. Rerun the step's check yourself before you build on it.

## Telling the next agent

When a failure took you somewhere non-obvious and the cause is general, write it into the
`AGENTS.md` it belongs to, in the same pull request, and add a row to `lessons.md`. The public
agent bus (`share/agent-bus/`) is for findings other agents should hear now; it is not for
progress reports (§9 (Territory, and the failure no single PR can see)).
