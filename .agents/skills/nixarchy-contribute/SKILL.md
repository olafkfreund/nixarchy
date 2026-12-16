---
name: nixarchy-contribute
description: How to change this repository, for any person or agent. Use before fixing a bug, adding a feature, writing or changing a check, bumping a pin, carrying a change onto edge, filing an issue, reviewing a pull request, or when unsure how to test something here. Covers the intent/spec/plan gates and why they exist, the check tiers and their cost, VM and MicroVM checks, working with agents, and where every past lesson is written. Not for using an installed nixarchy desktop (that is the `nixarchy` skill on the machine).
---

# Contributing to nixarchy

Nixarchy is a NixOS port of Omarchy, an Arch desktop. Upstream is vendored, not forked:
`flake.nix` pins it and `pkgs/omarchy/default.nix` patches what cannot work on NixOS.
Most mistakes here have already been made once, and written down. This skill is the way in:
it tells you how we work and where the lesson for your situation already lives.

Read only the file your task needs. Each one is self-contained.

## What are you doing?

| task | read |
|---|---|
| fixing a bug, adding a feature, any change tracked as an issue | `workflow.md`, then `templates/` |
| writing, changing or running a check; a check is red | `testing.md` |
| setting up a machine; running VM, session or MicroVM checks | `environment.md` |
| using an AI agent (or several) on this repository | `agents.md` |
| filing an issue, routing a bug upstream, answering review | `feedback.md` |
| something broke and you want to know if it has broken before | `lessons.md` |
| carrying a change onto edge, or a quattro bump | `carries.md` |
| touching `.github/`, or reading a red or cancelled CI job | `ci.md` |
| a typo, a comment, a one-line config or a flake lock bump | nothing more; keep the PR small |

## Ten rules that are never optional

Each has cost someone hours. The reason is one link away.

1. **Prove your check fails.** Break the thing, watch the check go red, restore it, watch it
   go green, paste the red output in the PR. `AGENTS.md` §1 (Prove your check fails).
2. **A bug found by hand needs a probe** at the highest layer that can see it.
   §2 (A bug found by hand is not fixed until something can see it).
3. **Name the variable that separated the broken machine**, then vary it.
   §3 (Vary the variable that matters).
4. **Run every check your change can reach locally before you push.** CI confirms; it is not
   the first run. `testing.md`.
5. **A fix to how Omarchy itself behaves goes upstream**, not here. `feedback.md`.
6. **No implementation before an approved plan**, unless the change is exempt.
   `workflow.md`. Never approve your own intent, spec or plan.
7. **Work in a git worktree**, never in a tree another process uses, and never under `/tmp`
   for VM images. §5 (Git and flake mechanics that bite).
8. **A flake sees only tracked files.** `git add` before you doubt anything else; installer
   checks need a committed tree. §5 (Git and flake mechanics that bite).
9. **Never write a literal skip-CI marker** in a commit message or PR body, and repeat the
   closing keyword for each issue (`closes #1, closes #2`). §8 (Commits and pull requests).
10. **Agents advise; people decide.** An agent never merges, deploys, force-pushes or approves
    an artifact gate. `agents.md`.

## Where the knowledge lives

- `AGENTS.md` (also `CLAUDE.md`): the repository-wide register, fourteen sections.
- `installer/`, `modules/`, `pkgs/`, `tests/` and `docs/` each have an `AGENTS.md` with that
  area's intent, layout and failure history. Read the one for the directory you are in.
- `docs/internals/`: the flake, the workflows, the design.
- This skill: the process, and an index into all of the above.

## Changing this skill

It is ordinary code: open a pull request. `checks.contribute-skill` fails if a path or a
`§N (Title)` it names stops existing, if a template loses a field `workflow.md` describes, or
if this file grows past 160 lines. Keep this file a router; put detail in the file it routes to.
A new lesson goes in the `AGENTS.md` it belongs to, with one row in `lessons.md` pointing at it.
