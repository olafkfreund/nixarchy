---
status: approved
issue: 2037
intent: intent/2026-12-01-2037-microvm-sandbox-skill.md
---

# Spec: Teach agents to use nixarchy MicroVMs

## Design

Ship `pkgs/omarchy/skills/microvm-sandbox/SKILL.md` through the existing
package copy and Home Manager links. Select it for disposable Nixarchy
MicroVM work. Point graphical-control tasks to `ai-mirror` for its consent
flow. Use the installed `nixarchy vm templates` catalogue and each
subcommand's help to select supported capabilities.

Explain the public lifecycle in one page. Cover `templates` and `list`
with `--json`, `create --template`, attached and detached `run`,
`console`, `set-template --keep-volumes`, and `stop` and `rm`.
Keep flags in their supported positions in examples. Name the default
template and explain the purpose and egress limits of `agent` and
`agent-claude`. Distinguish the guest's read-only store and per-VM staging
share. Tell readers that files placed in staging and credentials given to
a workload are visible to that workload. Use task-specific files and
narrowly scoped, short-lived credentials for approved work. Limit file
sharing examples to the per-VM staging directory.

The cleanup example targets one VM with a valid, task-specific name.
Register cleanup after successful creation, request shutdown, and wait for
the VM to stop before removing it. Bound the wait and report remaining state
if shutdown fails. Explain that removal deletes the per-VM staging files and
volumes. Document `stop -- <name>` and `rm -- <name>` for supported legacy
cleanup and describe the leading-letter rule for new names.

Add the skill to the existing CI package inventory and to the README and
manual listings. Synchronize the published counts. The inventory change adds
one expected directory and follows the maintainer review rule in §11.
Keep related skill guidance on the workflow it owns and link to the new skill
where existing guidance sends agents to the generic CLI workflow.

Put the drift check in `checks.microvm-template`, which already exercises the
packaged command's help. Read public subcommands and flags from the emitted
top-level and subcommand usage and require each in the skill. Derive expected
entries from the CLI so a new entry is caught without updating a second
list. Match complete tokens. Treat the legacy delimiter as an argument
separator and cover it explicitly. Use public help as the inventory boundary.

For each later feature in #2031, update this skill and any affected adjacent
skills in the feature's PR. That includes the share limits and defaults in
#2024 and #2025. Issue #2030 will serve this packaged source via the MCP Skills
extension and retain the installed copy for local use.

## Alternatives rejected

The manual alone would leave agents without a focused skill at task selection.
A static list shared by the skill and its test would miss new CLI entries.
Publishing planned commands ahead of their implementation would make the
workflow unreliable on current hosts.

## Risks

A sample using an existing VM name could delete someone else's state.
A success-only cleanup path could leave a running guest after a test fails.
An allowlist limits egress and still permits sending data to allowed
destinations. The skill explains these boundaries and checks installed
capabilities before selecting commands.

## Verification

Build `checks.microvm-template` with the packaged CLI and skill source.
Show that removing a public command and then a public flag from a scratch
copy of the skill each fails the check with the missing token, then restore
the skill and show it passes. Check the supported argument order and the
legacy cleanup examples against emitted help and the existing CLI fixture.
Verify the packaged skill directory and frontmatter, the README count check,
and the updated manual listing. Run the existing CI checks before merging.
