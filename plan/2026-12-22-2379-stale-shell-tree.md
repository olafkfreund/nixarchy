---
status: approved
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

- **O1.** After an update, a new interactive shell started by an older program
  has the updated system's `OMARCHY_PATH` and no PATH entry from an old tree,
  for each of bash, zsh and fish that is enabled in the system configuration.
- **O2.** For a shell whose `OMARCHY_PATH` is outside the store (`omarchy dev
  link`, a checkout) or unset, startup ends with the same `OMARCHY_PATH` and
  PATH as without this change.
- **O3.** In a new Herdr pane on p620, `omarchy phone status` works after an
  update without restarting Herdr.

## Design

The system's interactive startup file is rebuilt with every update, so it can
carry the new tree's path as text. A few lines at its start do two things:

1. An `OMARCHY_PATH` in the store becomes the new tree.
2. If `OMARCHY_PATH` is now the new tree, each PATH entry under *any* Omarchy
   tree in the store is moved to the new one, in place. A tree is recognised by
   its name: `*-nixarchy-omarchy-tree`, or `*-omarchy-*/share/omarchy` where the
   apps module generates none. There are two such entries in practice, `bin` and
   `agent-dispatch`.

The two are separate because they can be stale separately: Home Manager's
`.zshenv` can set the new `OMARCHY_PATH` before these lines run, while PATH is
still the old one (review, F1).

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

- A menu command from the new tree reaches the old desktop's plugins until the
  shell restarts. Which shell it reaches is settled (review); whether each newer
  command suits an older plugin is not checked. An ssh login does this today.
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
     `__NIXOS_SET_ENVIRONMENT_DONE=1`, for these inherited states: all stale;
     only PATH stale; a stale package tree; the current tree; a checkout; unset.
     It compares the whole PATH, so order and unrelated entries count.
   - It also runs each shell's full evaluated `interactiveShellInit`, Omarchy's
     rc included. All stale must end on the new tree. A checkout and unset must
     end the same as with the lines removed (O2).
   - The options case enables zsh and fish on both machines. It finds the
     machine's own tree in all three texts, also with `bashIntegration` and
     `shellIntegration` off, and none of the lines where nixarchy is not
     enabled. A second assertion holds them before the rc's `source` line.
   - Red first, each on its own: the lines emptied; the PATH step made to run
     only when `OMARCHY_PATH` was stale (F1's case); zsh's PATH written as
     `${PATH//"$OMARCHY_PATH/"/...}`, which replaces nothing in zsh; the lines
     moved to after the rc with `lib.mkAfter`.
   Deps: none
   Traps: in a Nix `''` string `''${` escapes `${`; a bash or zsh started in a
   test without the guard variable runs NixOS's own setup and hides the result.
   Skills: none
2. `docs/manual/plugins.md:284`: say that new terminals (in a shell the system
   configuration enables) use the updated Omarchy at once, that the bar and menu follow at the shell restart, and that open
   terminals keep the old one until reopened → verify by the docs checks.
   Deps: 1
   Traps: house style in `docs/AGENTS.md`.
   Skills: none

## Post-merge

1. Edge takes it with its next merge of `main`; p620 with its next update.
2. O3: before that update, record the Herdr server's pid and its old tree. After
   it, confirm that `/etc/set-environment` names a different tree and that the
   server is the same process. Then, in a new pane of that server,
   `echo $OMARCHY_PATH` matches `/etc/set-environment` and `omarchy phone
   status` works.

## Tests

`checks.stale-shell-tree`, `checks.options-{files,system,home,microvm}`,
`checks.coexistence`, `checks.shell-session`, `checks.grep-q-pipefail`,
`nix fmt -- --ci`, `statix check .`, `deadnix --fail .`.

## Rollback

Revert the commit. Nothing is written to disk, so there is no state to undo.

## Deviations

- Step 1 also adds `tests/stale-shell-tree.sh`, the script that
  `tests/stale-shell-tree.nix` runs. `files:` names only the Nix file.
- Step 1: `lib.mkAfter` is caught by the options case only. The full startup run
  can still end on the right tree with the lines after the rc.

## Evidence

- 1: `nix build .#checks.x86_64-linux.options-{system,home,microvm,files,shards}` → rc 0; both new cases on=1, off empty
- 1: `nix build` of all 251 generated checks (`.github/scripts/generated-checks.sh`) → rc 0; `stale-shell-tree` 37 PASS, 0 FAIL
- 1: `nix build .#checks.x86_64-linux.coexistence` → rc 0
- 1 red: lines emptied → `FAIL: bash: all stale`, and the same in zsh and fish
- 1 red: PATH step only when OMARCHY_PATH was stale → `FAIL: <shell>: only PATH stale` in all four, and nothing else
- 1 red: `${PATH//"$OMARCHY_PATH/"/...}` in zsh → `FAIL: zsh: all stale`
- 1 red: a store-name pattern that crosses slashes → `FAIL: bash: a nested lookalike`, also bash -u and zsh
- 1 red: `lib.mkAfter` → `shellTreeBeforeTheRc` on=false
- 1 red: the lines leaked into fish on a disabled machine → `shellTreeInEveryShell` off=true
- 1 red: fish's rc line renamed → `shellTreeBeforeTheRc` on=false
- 2: `docs/manual/plugins.md`, with the docs checks in the 251 above → rc 0
- O1: `stale-shell-tree` "all stale", "only PATH stale" and "full startup, all stale" → PASS in bash, zsh and fish
- O2: `stale-shell-tree` "a checkout", "unset" and "same as without the lines" → PASS in bash, zsh and fish

## Review triage

- codex-plan r1: 4 findings
- codex-plan r1 F1 PATH can stay stale when Home Manager has already set the new OMARCHY_PATH => fixed (plan/2026-12-22-2379-stale-shell-tree.md)
- codex-plan r1 F2 O2 promised more than the rc files allow => fixed (plan/2026-12-22-2379-stale-shell-tree.md)
- codex-plan r1 F3 the system-shell limit was missing from O1, the manual and the options case => fixed (plan/2026-12-22-2379-stale-shell-tree.md)
- codex-plan r1 F4 two break proofs could stay green => fixed (plan/2026-12-22-2379-stale-shell-tree.md)
- codex-diff r1: 5 findings
- codex-diff r1 F1 the bash and zsh pattern crossed slashes and could replace an unrelated directory => fixed (modules/shell-tree.nix)
- codex-diff r1 F2 the options case could miss a leak into one shell => fixed (tests/options.nix)
- codex-diff r1 F3 the order case could not tell a missing rc from a correct one => fixed (tests/options.nix)
- codex-diff r1 F4 no evidence was recorded => fixed (plan/2026-12-22-2379-stale-shell-tree.md)
- codex-diff r1 F5 the test script was not accounted for => fixed (plan/2026-12-22-2379-stale-shell-tree.md)
