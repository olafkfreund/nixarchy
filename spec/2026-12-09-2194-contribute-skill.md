---
status: approved
issue: 2194
intent: intent/2026-12-09-2194-contribute-skill.md
---

# Spec: a contribute skill carries the process to every contributor's agent

## Design

One folder, `.agents/skills/nixarchy-contribute/`, the location upstream Omarchy already uses
for agent-neutral skills (`omarchy-agent-instructions`). `.claude/skills/nixarchy-contribute`
is a relative symlink to it, as `CLAUDE.md` is to `AGENTS.md`.

Staged loading, so a small task reads one short file:

| file | holds |
|---|---|
| `SKILL.md` | when to use it, ten rules that are never optional, a router by task |
| `workflow.md` | issue → intent → spec → plan → implement → review → PR, why each gate exists, what is exempt, how outside contributors get approval |
| `templates/{intent,spec,plan}.md` | the three artifacts, with `tiers:`, `reviewers:` and Deviations |
| `testing.md` | check tiers and their cost on a contributor's machine, the break-it-first proof, both Omarchy pins, reading CI results, flaky or broken |
| `environment.md` | `nix develop`, worktrees, KVM, VM and MicroVM checks, resource limits, an optional runner of your own |
| `agents.md` | roles, what agents never do, a second-model review, cost control |
| `feedback.md` | upstream or here, filing issues, answering review, the agent bus |
| `lessons.md` | symptom → cause → where it is written, as an index into `AGENTS.md` and the registers |

It points to the existing lessons; it does not copy them.

Approval for outside contributors: a maintainer approves each artifact in a pull request or
issue comment, and the contributor records it as its own commit naming the comment. A maintainer's own
work approves in conversation, as today.

`checks.contribute-skill` (a uniform check, `tests/contribute-skill.nix`, Python in
`tests/contribute-skill.py`) fails when:

- a repository path the skill names in backticks or a link does not exist;
- a `§N` names a section `AGENTS.md` does not have, or its heading words changed (each
  reference carries the section's title);
- the templates lack the frontmatter `workflow.md` describes (`status`, `issue`, the
  predecessor link, `tiers:`, `reviewers:`);
- `.claude/skills/nixarchy-contribute` is not a symlink to the folder;
- `SKILL.md` exceeds 160 lines, which turns "does not slow agents down" into a checkable property.

Documentation: README's Contributing section, `CONTRIBUTING.md`,
`docs/internals/onboarding.md` and the top of `AGENTS.md` name the skill, say why it exists and
how to change it. Changing the skill is ordinary contribution: a pull request, with the check
green.

## Alternatives rejected

- Copying the lessons into the skill: two copies of 12,000 lines drift within a week (§4).
- Putting it under `pkgs/omarchy/skills/`: those ship to installed machines for end users;
  this is for people changing the repository.
- A wiki page: no check can see the wiki (§12).

## Risks

- An agent that reads neither `.agents/skills` nor `.claude/skills` misses the skill. `AGENTS.md`,
  which every agent reads, points to it.
- `readme-counts.sh` counts skills under `pkgs/omarchy/skills`; a new folder elsewhere must not
  move that number. Verified by running the generated checks.

## Verification

`checks.contribute-skill` red for each failure kind (a missing path, a renamed section, a
missing template field, a broken symlink, an oversized `SKILL.md`), then green. Every
generated check, `nix fmt -- --ci`, statix, deadnix. Codex diff review.
