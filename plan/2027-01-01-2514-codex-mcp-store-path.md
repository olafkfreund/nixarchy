---
status: approved
issue: 2514
tiers:
  1: "standard: about 40 lines of new shell and awk that edit a user's file, with a fixture check"
  2: "light: one argument in one helper and two callers, with a check on the activation text"
reviewers:
  - codex          # plan review, required by the team policy for a standard step
  - codex (diff)   # diff review, by a provider that did not write the steps
files:
  - plan/2027-01-01-2514-codex-mcp-store-path.md
  - pkgs/codex-mcp-refresh.nix
  - tests/codex-mcp-refresh.nix
  - tests/options.nix
  - modules/home.nix
  - flake.nix        # registers the check
dependencies: []
---

# Plan: Codex follows the NixOS MCP server to its current store path

## Why

`appendToml` in `modules/home.nix` adds `[mcp_servers.nixos]` to `~/.codex/config.toml` once. When the table is there it
leaves it alone, which protects an entry the user wrote but also freezes ours, and ours names a `/nix/store` path. After
an update and a garbage collection the path is gone and Codex cannot start the server. `[mcp_servers.ai-mirror]` has the
same flaw. Claude, opencode and pi do not: `mergeJson` writes the current path at every activation.

## Proposed outcome

- **O1.** Activation replaces an old store path of ours in those two tables with the current one.
- **O2.** A command that is not a store path to our program, and everything else in the file, stays byte for byte as it
  is.

## Design

`pkgs/codex-mcp-refresh.nix`, a package of its own like `ai-mirror-mcp-remove.nix`, so its test runs this exact code:

`nixarchy-codex-mcp-refresh <config.toml> <table> <fragment.toml> <program>...`

- It reads the new `command = "..."` line from the fragment `appendToml` would have written.
- Inside `[<table>]` only, it replaces a `command` line whose whole value is
  `/nix/store/<32 characters>-<name>/bin/<program>`, for the programs named. Anything else is the user's and stays.
- `nixos` passes `mcp-nixarchy` and its old name `mcp-nixos`; `ai-mirror` passes `ai-mirror`.
- It writes beside the file with the file's own mode, then renames. When nothing changes it writes nothing.

`appendToml` takes `programs ? [ ]` and runs the script in the branch that today only says "leaving it alone". The
dry-run and symlink branches come before it, so both keep writing nothing.

Rejected:

- Asking for the "added by nixarchy" comment as well: the entry that showed this bug has none, so it would stay broken.
- Rewriting the whole table: it drops what the user added to it, such as a timeout or `enabled = false`.
- Writing `/run/current-system/sw/bin/...`: the server is not installed there on every machine (nixos_config #4045).
- A fix in nixos_config only: every nixarchy user with Codex has the bug.

Risks:

- A user who chose an old version by its bare store path has it replaced. That path stops working at a garbage
  collection anyway. To pin one, use a path outside the store, or put a comment after the command: both are kept.
- A multi-line TOML string holding our exact table header and an old path of ours is changed too. Codex's file has no
  such value, and a TOML writer would reformat the whole file.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 an old store path of ours is replaced | `checks.codex-mcp-refresh`, and the options check finds the script in the activation | pre-merge |
| O2 the rest of the file stays as it is | `checks.codex-mcp-refresh` compares whole files, one of them without a final newline | pre-merge |

## Steps

1. `pkgs/codex-mcp-refresh.nix`, `tests/codex-mcp-refresh.nix`, `flake.nix` (beside `ai-mirror-mcp-remove`): the script and
   its check. Fixtures: the old name, the current name at an old path, the same path in another table, a user's own
   command, extra keys in our table, a file mode of 0600, no final newline, a second run → verify by
   `nix build .#checks.x86_64-linux.codex-mcp-refresh`, and the same check red with the replacement removed.
   Deps: none
   Traps: in a Nix `''` string only `''${` escapes; `git add` new files before a build; prove the check fails (§1).
   Skills: none
2. `modules/home.nix`: `appendToml` takes `programs` and calls the script; the two callers pass theirs.
   `tests/options.nix`: a case that is on when both activations name the script with their own table and programs, and
   off when the VM or Helix activation names it → verify by evaluating that case with the change and without it.
   Deps: 1
   Traps: `nixarchy-vm` and Helix also use `appendToml` and must not change.
   Skills: none

## Post-merge

1. Once `edge` carries it and the hosts are switched: on p510 `~/.codex/config.toml` names the current path. That closes
   olafkfreund/nixos_config#4045.

## Tests

The checks above, `nix fmt -- --ci`, `statix check .`, `deadnix --fail .`. The options check runs in CI.

## Rollback

Revert the commit. Entries already refreshed stay valid until the next update, as before.

## Deviations

After the diff review the script does more than the design says, for the same two outcomes:

- It replaces only the path inside the line, so indentation, a comment on the table header and CRLF endings are kept.
- It leaves a read-only file alone, without an error.
- It compares the file again before the rename. When Codex saved it meanwhile, that save stays and the next activation
  moves the path.

## Evidence

- 1: `nix build .#checks.x86_64-linux.codex-mcp-refresh` → passes
- 1: `the same check with each of eight rules broken in turn` → fails at the fixture for that rule, eight of eight
- 2: `nix eval of casesB.codexMcpRefreshed` → on=true off=false; on=false with main's home.nix, and with "mcp-nixos" dropped
- O1: `the real nixarchyMcpCodex activation on a copy of the stale file, before the review fixes` → only the command line changed; a second run changed nothing
- O2: `nix build .#checks.x86_64-linux.codex-mcp-refresh` → whole files compared with cmp

## Review triage

- codex r1: 3 findings
- codex r1 F1 [blocker] a user's own store-path pin is overwritten; require the nixarchy comment too => rejected: the entry that showed the bug has no comment, so the fix would miss it; O2 and the risks now say what is kept and how to pin
- codex r1 F2 a lookalike in a multi-line string, and a missing final newline => rejected: the string case needs our exact header and path inside a string, now a listed risk; the newline half is accepted and has a fixture
- codex r1 F3 check each caller, and that the VM and Helix callers do not change => fixed (tests/options.nix)
- codex-diff r1: 4 findings
- codex-diff r1 F1 [blocker] a save between the read and the rename is lost => fixed (pkgs/codex-mcp-refresh.nix)
- codex-diff r1 F2 [blocker] a read-only config.toml makes activation fail => fixed (pkgs/codex-mcp-refresh.nix)
- codex-diff r1 F3 a stale path in another TOML layout is missed => fixed (pkgs/codex-mcp-refresh.nix)
- codex-diff r1 F4 the options case does not look at the program names => fixed (tests/options.nix)
