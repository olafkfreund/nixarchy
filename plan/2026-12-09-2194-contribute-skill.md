---
status: approved
issue: 2194
spec: spec/2026-12-09-2194-contribute-skill.md
tiers:
  1: light — documentation only, checked by step 2's check
  2: standard — new local logic (a reference checker), with its own red/green proof per failure kind
  3: light — four documentation edits, checked by step 2 and the generated checks
  4: standard — a CI-gate change (two case arms), checked by checks.install-gate fixtures; a maintainer merges it (AGENTS.md §11)
reviewers:
  - codex: plan review (step 2 is standard) and diff review (agent-team mode; a provider other than the implementer, Claude)
---

# Plan: a contribute skill carries the process to every contributor's agent

Decisions from the spec:
- Folder `.agents/skills/nixarchy-contribute/` with `SKILL.md`, `workflow.md`, `templates/`,
  `testing.md`, `environment.md`, `agents.md`, `feedback.md`, `lessons.md`. `.claude/skills/nixarchy-contribute`
  is a relative symlink to it.
- Pointers, not copies. No host names, private paths or tokens.
- Outside contributors: a maintainer approves in a comment; the approval commit names it.
- `checks.contribute-skill` validates paths, `§N` + title references, template frontmatter, the
  symlink and a 160-line budget for `SKILL.md`.
- README, `CONTRIBUTING.md`, `docs/internals/onboarding.md` and the top of `AGENTS.md` name it.

## Steps

1. The skill folder and the symlink (`.claude/skills/nixarchy-contribute` →
   `../../.agents/skills/nixarchy-contribute`, exactly). Content each file must carry:
   `SKILL.md` the ten rules and the router; `workflow.md` why each gate exists, what is exempt,
   approval commits (outside contributors: a maintainer's comment, recorded as its own commit
   naming it), tiers, the two-pin rule, and a walkthrough from a clean fork to the first
   approval; `testing.md` tiers, the break-it-first proof, both pins, reading CI, flaky or
   broken; `environment.md` setup, worktrees, KVM, VM and MicroVM checks, CI and forks;
   `agents.md` roles, second-model review, what agents never do, cost; `feedback.md` routing,
   issues, PRs, review; `lessons.md` symptom → cause → pointer.
   → verify: step 2's check. Traps: new files must be `git add`ed before a flake sees them (§5);
   no host names, private paths or tokens (§9 redaction).
2. `tests/contribute-skill.py` and `tests/contribute-skill.nix`; add `"contribute-skill"` to
   `uniformChecks` in `flake.nix`. The checker:
   - `SKILL.md` frontmatter: `name: nixarchy-contribute` and a non-empty `description`; at most
     160 lines.
   - Every file in the folder is linked from `SKILL.md`'s router, and every file the router names
     exists.
   - A backticked path that looks like a repository path (contains `/` or ends in a known
     extension) resolves from the repository root or from the citing file's directory; a
     markdown link resolves from the citing file's directory.
   - Each `§N (Title)` matches `AGENTS.md`'s `## N. Title` heading exactly.
   - Template frontmatter keys: intent `status issue author`; spec `status issue intent`; plan
     `status issue spec tiers reviewers`.
   - `.claude/skills/nixarchy-contribute` is a symlink whose target is exactly
     `../../.agents/skills/nixarchy-contribute`.
   → verify: a red fixture per kind (a missing path, a nested-relative link, a renamed section, a
   missing template key, a missing name, a guide deleted with its router link, a dangling
   symlink, a symlink to another existing folder, an oversized `SKILL.md`), each paired with a
   green one, run in the check itself. Traps: run the proof under bash (§1); `find` does not
   follow symlinks (§5).
3. README Contributing section, `CONTRIBUTING.md`, `docs/internals/onboarding.md` (a full
   repository URL for the skill, since the page is copied to the wiki; and its `nix flake check`
   advice aligned with `CONTRIBUTING.md`'s named checks), `AGENTS.md` (the register table).
   → verify: the generated checks, `.github/scripts/readme-counts.sh --check`, `nix fmt -- --ci`,
   statix, deadnix.
4. `.github/scripts/pr-touches-build.sh`: root `AGENTS.md`, `.agents/*` and `.claude/*` make the
   build relevant and the install not; nested `*/AGENTS.md` stay exempt. `tests/install-gate.nix`
   gains the matching cases.
   → verify: the new cases fail before the script edit and pass after.

## Tests

`checks.contribute-skill` red per failure kind, then green; every generated check; fmt, statix,
deadnix.

## Deviations

- Codex's plan review (before approval) found: a root `AGENTS.md` edit skips the build, so a
  stale `§N` reference could merge green, while a skill-only edit triggered an install VM (step 4
  added); the checker could pass an undiscoverable skill (name, description, router coverage
  added to step 2); fixture cases were ambiguous (listed in step 2); step 1 lacked its content
  requirements and a fork-to-approval walkthrough; onboarding is copied to the wiki and told
  newcomers to run `nix flake check`; `readme-counts.sh --check` runs outside the generated set.

- Codex's diff review found, and this commit fixes: paths under a missing directory and
  top-level non-markdown paths passed the checker (paths are now detected by extension or a
  trailing slash); a guide named outside the router counted as routed (the router is now the
  "What are you doing?" table only); a quoted empty description passed; the `.agents/*` gate arm
  shadowed the nested `AGENTS.md` exemption (moved below it, with a fixture); the fork guide
  omitted the maintainer-run install; the batch command could build the default package on an
  empty list; `environment.md` presented `session` as local when `tests/AGENTS.md` marks it CI only.

## Rollback

Revert the commit; nothing ships to installed machines.
