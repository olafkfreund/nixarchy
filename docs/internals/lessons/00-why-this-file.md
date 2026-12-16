# Why the root AGENTS.md is shaped the way it is: history

Moved verbatim from the root [`AGENTS.md`](../../../AGENTS.md) (#2302): its old
preamble and its old "Write back" rule, which the root now states in a shorter
form.

# Working in this repository as an AI agent

You are capable and you have no memory of this project. Both of those are why
this file exists: every rule below is here because an agent — sometimes seven
of them in one day — got it wrong in a specific, repeatable way. The rules are
in priority order. The reason is attached to each one, because a rule without
a reason gets rationalised away the moment it is inconvenient.

`CONTRIBUTING.md` covers the human-facing process (forking, PR conventions,
review). This file covers what goes wrong at the keyboard.

**Read the `AGENTS.md` in the directory you are working in.** This file is the
repository-wide register; each of these adds the intent, the layout and the
failure history for its own area, and they are where the long reasoning lives:

| | |
|---|---|
| `installer/AGENTS.md` | the ISO, the wizard, the phase chain, and the flake it writes |
| `modules/AGENTS.md` | the option surface, Mode A, and what each module owns |
| `pkgs/AGENTS.md` | the vendored tree, the patch rules, and `runtimeInputs` |
| `tests/AGENTS.md` | what each check covers, and what only a cheap one can reach |
| `docs/AGENTS.md` | the site, the manual's three lists, and the house style for pictures |
| `docs/internals/flake.md` | the flake's own reasoning — inputs, the overlay, the checks |
| `.agents/skills/nixarchy-contribute/` | how to contribute: the gates, testing, VMs, agents, feedback, and an index of these lessons; `checks.contribute-skill` keeps it pointing at what exists |

`CLAUDE.md` is a symlink to this file, and so is a `CLAUDE.md` beside each
of the registers above. Claude Code has read `AGENTS.md` natively since
v2.1.277 — but only where there is no `CLAUDE.md` at or above the working
directory, and this repository's root has one. A root `CLAUDE.md` puts the
whole tree in CLAUDE.md mode, so the five directory registers were reaching
no Claude Code session at all: measured on 2.1.278, a fresh agent that read
`tests/box-boot.nix` and `modules/services/boxes.nix` got this file and
neither of theirs (#836).

The symlinks are what make the nearest-file rule below true. Removing the
root one would also work, by putting the tree in AGENTS.md mode — and would
silently leave every session before v2.1.277, and every session that cannot
fetch feature flags, with no project instructions whatsoever. Five symlinks
need no version floor and no per-user setting.

## Write back what cost you an hour

Every numbered section below exists because something broke, and most name the
issue. That is not decoration — it is the only reason this file is worth
reading rather than skimming. **Keeping it that way is part of doing the
work**, not a chore afterwards.

So: when something costs you an hour, and the cause was *general* rather than
a fact about the one thing you were fixing, add it here in the same pull
request as the fix. Same PR, because a follow-up commit for documentation is
the one that never gets written.

The test is whether it would bite somebody else:

- **General** — `find` does not follow the `result` symlink; a module argument
  cannot have a `?` default; a check that cannot run reads as one that passes.
  Those belong here.
- **Specific** — this attribute was misspelled, that path moved. Those belong
  in the commit message, where `git log -S` will find them.

Put it in the section it belongs to rather than opening a new one: the numbers
are cross-referenced from `build.yml`, `omarchy.yml`, `tests/bus-mcp.nix` and
the PR template, so **inserting a section renumbers the ones below it and
breaks those references silently.** Append a new section only when nothing
existing fits, and never insert one in the middle.

Area-specific lessons go in that directory's own `AGENTS.md`. A trap in how
checks are written belongs in `tests/AGENTS.md`, where somebody writing a
check is already looking.

And prefer a check to a paragraph. If the mistake can be caught mechanically,
the paragraph is a consolation prize — `checks.iso-source`, the roadmap gate,
the board rows in the nightly review and `readme-counts.sh` all began as
things somebody would otherwise have had to remember.
