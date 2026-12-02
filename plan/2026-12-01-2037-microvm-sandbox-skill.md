---
status: approved
issue: 2037
spec: spec/2026-12-01-2037-microvm-sandbox-skill.md
coders:
  1: codex # Guide and existing package inventory
  2: codex # Help parsing and regression checks
reviewers:
  - claude # Independently review the draft from the Codex manager
  - claude # Review the final diff in a fresh session after Codex implements it
files:
  - pkgs/omarchy/skills/microvm-sandbox/SKILL.md
  - pkgs/omarchy/skills/ai-mirror/SKILL.md
  - .github/workflows/build.yml
  - README.md
  - docs/index.md
  - docs/llms.txt
  - docs/manual/ai.md
  - tests/microvm-template.nix
  - plan/2026-12-01-2037-microvm-sandbox-skill.md
dependencies: []
---

# Plan — Nixarchy MicroVM sandbox skill

Package a focused skill for disposable Nixarchy MicroVM work through the existing Omarchy package copy and Home Manager links. Keep graphical control under the ai-mirror skill’s consent flow. Derive CLI coverage from packaged public help and retain the installed skill as the single source for #2030’s later MCP integration.

## Steps

1. Write or expand `pkgs/omarchy/skills/microvm-sandbox/SKILL.md`. Preserve the sharing guidance from #2024 if it has merged. Cover `templates` and `list` with `--json`, the default `shell` template, `create --template`, attached and detached `run`, `console`, `set-template --keep-volumes`, and `stop` and `rm`. Check argument order in `pkgs/microvm.nix` and use `<subcommand> --help` for installed capabilities. Explain when to use `agent` and `agent-claude` and their egress limits, the read-only store, and the per-VM staging share. Use staging to transfer data. Explain that guest workloads can read staged files and any credentials granted to them. Use narrowly scoped, short-lived credentials for authorized work.

   Use a unique task VM name with a leading letter. Register cleanup after successful creation and wait for the VM to stop with a bound before removal. Report the retained VM if shutdown fails, and explain that removal deletes staging files and volumes. Document `stop -- <name>` and `rm -- <name>` for supported legacy cleanup. Route desktop driving to ai-mirror. In the ai-mirror VM section, link to this guide and use a task-specific VM name in the example.

   Update the expected skill directory in the existing workflow inventory with maintainer review. Update the published counts and tables in `README.md`, `docs/index.md`, `docs/llms.txt`, and `docs/manual/ai.md`. The package copy and Home Manager link all packaged skill directories. Use `.github/scripts/readme-counts.sh --check` against a built `omarchy` tree, then check the installed `SKILL.md` and frontmatter.
2. In `tests/microvm-template.nix` near packaged CLI help check (h), extract command names from the indented top-level usage lines. Extract flags from each subcommand’s public usage, including the standalone legacy `--` from `stop` and `rm`. Require command examples of the form `nixarchy vm <subcommand>` in code spans or blocks and exact flag tokens in code. Keep the plugin’s existing help assertions and fail if help yields no commands. Read the existing skill path `../pkgs/omarchy/skills/microvm-sandbox/SKILL.md` from the test. Deriving the inventory from help catches future flags such as `--share` when they first ship.

   In a scratch tree, remove the `nixarchy vm stop` examples while leaving “stop” in prose and verify the check reports the missing command. Restore the examples, remove one documented flag and verify its diagnostic, then restore and build the check successfully. Check example arguments against emitted help and the legacy fixture.

## Tests

- `nix build .#checks.x86_64-linux.microvm-template` with both negative controls and the restored skill.
- Build `omarchy`, run the README count check, and verify packaged `share/omarchy/default/agents/skills/microvm-sandbox/SKILL.md` matches the source.
- Run the generated PR checks and the existing `omarchy` inventory check. Each later #2031 feature updates this skill and adjacent guides that mention that feature in its own PR.

## Rollback

Revert this issue’s implementation commits. If #2024 had already shipped, keep its share section and package inventory from that release.

## Deviations

The branch builds on the #2024 share stub. The package inventory and
published skill counts already include this skill.

The step 2 worker returned `timed_out` after writing the checker. The
manager integrated it, ran both negative controls and built the full check.
