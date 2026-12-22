---
status: draft
issue: 2379
tiers:
  1: "standard: new logic in every interactive shell's startup, with a check that runs it in all three shells"
  2: "light: two sentences in the manual, read by the existing docs checks"
reviewers:
  - "codex (plan): agent-team plan review; step 1 is standard"
  - "codex (diff): agent-team diff review by a fresh run"
files:
  - plan/2026-12-22-2379-stale-shell-tree.md
  - modules/shell-tree.nix        # new: the startup lines, one text per shell syntax
  - modules/nixos.nix             # bash, zsh and fish interactiveShellInit
  - tests/stale-shell-tree.nix    # new check
  - tests/options.nix             # the lines reach the evaluated system
  - flake.nix                     # registers the check
  - docs/manual/plugins.md        # what a restart does and does not cover
dependencies: []
---

# Plan: a new terminal uses the current Omarchy, whatever started it

## Why

`OMARCHY_PATH` names a store path that changes with every update. A shell
inherits it from its parent. A Herdr or tmux server that was running before the
update hands the old path, and the old tree's PATH entries, to every new pane.

`/etc/set-environment` holds the new path but does not run again: the child
inherits `__NIXOS_SET_ENVIRONMENT_DONE`. Home Manager's session variables have a
guard of the same kind. `nixarchy-shell-session sync` (#1255, #1306) updates
Hyprland and the user manager, not programs that are already running.

Commands then mix two versions. On p620 the new `omarchy-phone-open` looked for
its Python module in the old tree: `No module named omarchy_phone`. Restarting
the Herdr server would fix it and would end every agent running in it.

## Proposed outcome

- **O1.** After an update, a new interactive bash, zsh or fish shell started by
  an older program has the updated system's `OMARCHY_PATH` and no PATH entry
  from the old tree.
- **O2.** A shell whose `OMARCHY_PATH` is outside the store (`omarchy dev link`,
  a checkout) or unset is left exactly as it was.
- **O3.** In a new Herdr pane on p620, `omarchy phone status` works after an
  update without restarting Herdr.

## Design

The system's interactive startup file is rebuilt with every update, so it can
carry the new tree's path as text. A few lines at its start compare that with
the inherited `OMARCHY_PATH`. If the inherited one is a different store path,
they replace it, and replace the old tree's prefix in PATH. There are two such
entries in practice, `bin` and `agent-dispatch`.

- The lines go in `programs.{bash,zsh,fish}.interactiveShellInit` with
  `lib.mkBefore`, because Omarchy's own rc, sourced there, reads `OMARCHY_PATH`.
- They do not depend on `bashIntegration` or `shellIntegration`: the module sets
  `OMARCHY_PATH` for every shell on such a machine, so it also keeps it right.
- No new option, no state file, no process started.

**A decision for the owner.** Between an update and the shell restart, a new
terminal will use the *new* Omarchy while the bar and menu are still the old one.
Today a terminal opened from the desktop stays on the old one until the restart.
I recommend the change: a terminal already finds the updated commands in
`/run/current-system/sw/bin`, and ssh logins already get the new path. #1255's
reasons for pinning are untouched, because they concern the running desktop: how
it is identified and restarted, and what garbage collection keeps. The helpers
that talk to the desktop already accept a caller from another tree.

### Alternatives rejected

- **Ask the user manager in each shell** (`systemctl --user show-environment`,
  8 ms here): needs a user bus, and until the restart it names the old tree, so
  the mixed state stays.
- **Have `sync` write the live tree to a file:** the same limit, plus a file
  that outlives the session.
- **A stable `OMARCHY_PATH`:** rejected in #1306, for reasons that still hold.
- **Make each script resolve its own tree:** 162 scripts name the variable, and
  a patch on them is re-applied at every source bump.

### Risks

- A store path set on purpose, in an interactive shell, is replaced. Export it
  after the shell starts instead.
- Not covered: shells already open; non-interactive shells, which inherit from
  the interactive one that starts them; Home Manager without NixOS, and a zsh or
  fish enabled only in Home Manager, where the system writes no startup file.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 new shells get the new tree | `checks.stale-shell-tree`, and the options case | pre-merge |
| O2 a chosen or absent tree is untouched | `checks.stale-shell-tree` | pre-merge |
| O3 a new Herdr pane works | a new pane on p620 after its next update | post-merge |

## Steps

1. Add `modules/shell-tree.nix`: a function of the tree returning `posix` and
   `fish` text. Use it with `lib.mkBefore` in the three `interactiveShellInit`
   blocks at `modules/nixos.nix:1507-1555`, under the same per-shell
   `programs.<shell>.enable` conditions. Add `tests/stale-shell-tree.nix` and
   register it beside `shell-session` in `flake.nix`. Add a case to
   `tests/options.nix` → verify by `checks.stale-shell-tree`, `checks.options-*`.
   - The check runs the real text in real bash, `bash -u`, zsh and fish, with
     `__NIXOS_SET_ENVIRONMENT_DONE=1`, for five inherited values: an old store
     tree, an old one that has no PATH entry, a checkout, unset, and the current
     tree. It compares the whole PATH, so order and unrelated entries count.
   - The options case reads the evaluated `interactiveShellInit` of all three
     shells and finds the machine's own tree; a machine without nixarchy enabled
     has none of the lines. A second assertion holds them before the rc's
     `source` line.
   - Red first: with the lines emptied, with zsh's PATH line written as
     `${PATH//"$OMARCHY_PATH/"/...}` (which silently replaces nothing in zsh,
     found while drafting), and with `mkBefore` removed.
   Deps: none
   Traps: in a Nix `''` string `''${` escapes `${`; a bash or zsh started in a
   test without the guard variable runs NixOS's own setup and hides the result.
   Skills: none
2. `docs/manual/plugins.md:284`: say that new terminals use the updated Omarchy
   at once, that the bar and menu follow at the shell restart, and that open
   terminals keep the old one until reopened → verify by the docs checks.
   Deps: 1
   Traps: house style in `docs/AGENTS.md`.
   Skills: none

## Post-merge

1. Edge takes it with its next merge of `main`; p620 with its next update.
2. O3: in a new Herdr pane there, `echo $OMARCHY_PATH` matches
   `/etc/set-environment`, and `omarchy phone status` works.

## Tests

`checks.stale-shell-tree`, `checks.options-{files,system,home,microvm}`,
`checks.coexistence`, `checks.shell-session`, `checks.grep-q-pipefail`,
`nix fmt -- --ci`, `statix check .`, `deadnix --fail .`.

## Rollback

Revert the commit. Nothing is written to disk, so there is no state to undo.

## Deviations

None yet.

## Evidence

## Review triage
