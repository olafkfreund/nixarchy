---
status: approved
issue: 2037
author: x
---

# Intent: Teach agents to use nixarchy MicroVMs

## Problem

An agent testing work in a MicroVM has to piece together the workflow from
command help and skills written for other tasks. The guidance also needs
to track which sandbox capabilities are actually available on a given host.

## Proposed outcome

Ship a discoverable `microvm-sandbox` skill covering the current
`nixarchy vm` lifecycle. An agent can choose a template, check the
installed command's help, start a guest, and clean up a guest it created
even when a test fails. The skill explains the egress limits of the agent
templates and gives guidance on supported and legacy names.

A check catches new public subcommands or flags in the CLI help that are
missing from the skill. Each later #2031 change updates the skill and any
other shipped guidance affected by that change. The MCP server in #2030
serves the same skill that users have on disk.

## Affected users and systems

Agents and users running disposable MicroVMs, and maintainers changing
the CLI or the guidance shipped with Nixarchy.

## Constraints

The first version describes capabilities already available on main.
It checks the installed CLI before choosing a workflow. Capture host
share limits, read-only defaults, and scoped secret handling as those
features land. Guidance must make clear that a workload can read any
secret it receives. Cleanup must target the guest created for the task.

## Open questions

None.
