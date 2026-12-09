---
status: draft
issue: 2194
spec: spec/2026-12-09-2194-contribute-skill.md
tiers:
  1: light — documentation only, checked by step 2's check
  2: standard — new local logic (a reference checker), with its own red/green proof per failure kind
  3: light — four documentation edits, checked by step 2 and the generated checks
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

1. The skill folder and the symlink.
   → verify: step 2's check. Traps: new files must be `git add`ed before a flake sees them (§5);
   write prose without host names (§9 redaction).
2. `tests/contribute-skill.py` and `tests/contribute-skill.nix`; add `"contribute-skill"` to
   `uniformChecks` in `flake.nix`.
   → verify: red for each failure kind on a scratch copy, then green. Traps: run the proof under
   bash as a script (§1); `find` does not follow symlinks (§5), so resolve the link explicitly.
3. README Contributing section, `CONTRIBUTING.md`, `docs/internals/onboarding.md`, `AGENTS.md`
   (the register table at the top).
   → verify: the generated checks (`readme-counts` included), `nix fmt -- --ci`, statix, deadnix.

## Tests

`checks.contribute-skill` red per failure kind, then green; every generated check; fmt, statix,
deadnix.

## Rollback

Revert the commit; nothing ships to installed machines.
