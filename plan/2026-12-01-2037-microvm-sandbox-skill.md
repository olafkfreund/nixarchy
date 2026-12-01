---
status: draft
issue: 2037
spec: spec/2026-12-01-2037-microvm-sandbox-skill.md
coders:
  1: codex # Guide and existing package inventory
  2: codex # Help parsing and regression checks
reviewers:
  - claude # Independent plan review and fresh diff review after Codex implementation
files:
  - pkgs/omarchy/skills/microvm-sandbox/SKILL.md
  - pkgs/omarchy/skills/ai-mirror/SKILL.md
  - pkgs/omarchy/skills/nixos/SKILL.md
  - .github/workflows/build.yml
  - .github/scripts/readme-counts.sh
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

1. Write or expand `pkgs/omarchy/skills/microvm-sandbox/SKILL.md`. If the #2024 share section has landed, preserve it and document the live CLI. Cover `templates` and `list` with `--json`, the default template, `create --template`, attached and detached `run`, `console`, `set-template --keep-volumes`, and `stop` and `rm`. Check argument order in `pkgs/microvm.nix` and use `<subcommand> --help` for installed capabilities. Explain the agent templates’ egress limits, read-only store, and per-VM staging share. Use staging to transfer data. Explain that guest workloads can read staged files and any credentials granted to them. Use narrowly scoped, short-lived credentials for authorized work.

   Use a unique task VM name with a leading letter. Register cleanup after successful creation and wait for the VM to stop with a bound before removal. Report the retained VM if shutdown fails, and explain that removal deletes staging files and volumes. Document `stop -- <name>` and `rm -- <name>` for supported legacy cleanup. Route desktop driving to ai-mirror and link to this guide from existing generic VM guidance without duplicating the lifecycle.

   Update the expected skill directory in the existing workflow inventory with maintainer review. Update the published counts and tables in `README.md`, `docs/index.md`, `docs/llms.txt`, and `docs/manual/ai.md`. The package copy and Home Manager link all packaged skill directories. Use `.github/scripts/readme-counts.sh --check` against a built `omarchy` tree, then check the installed `SKILL.md` and frontmatter.
2. In `tests/microvm-template.nix` near packaged CLI help check (h), extract the public commands from the top-level usage and the flags from each subcommand’s public usage. Require complete token matches in the skill. Cover the standalone legacy `--` delimiter explicitly. Keep the plugin’s existing help assertions and fail if help yields no commands. Use the packaged CLI as the expected inventory and the repo skill file as the text under test.

   In a scratch tree, remove one covered command and verify the check reports it. Restore it, remove one documented flag and verify its diagnostic, then restore and build the check successfully. Check the example arguments against emitted help and the existing legacy fixture.

## Tests

- `nix build .#checks.x86_64-linux.microvm-template` with both negative controls and the restored skill.
- Build `omarchy`, run the README count check, and verify packaged `share/omarchy/default/agents/skills/microvm-sandbox/SKILL.md` matches the source.
- Run the existing CI checks. Each later #2031 feature updates this skill and adjacent guides that mention that feature in its own PR.

## Rollback

Revert this issue’s implementation commits. If #2024 had already shipped, keep its share section and package inventory from that release.

## Deviations

None yet.
