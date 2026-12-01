---
status: approved
issue: 2029
author: x
---

# Intent: Run commands in agent-owned MicroVMs

## Problem

An agent can start a disposable VM and still needs the interactive
console to use it. The host cannot tell when the guest is ready to
execute commands or which agent owns a VM.

## Proposed outcome

`nixarchy vm wait-ready <name> [--timeout s]` waits for the current
guest to accept commands, with a bounded failure if it cannot.
`nixarchy vm exec <name> -- argv…` runs an argument vector as the guest
user, streams stdout and stderr separately, and returns the guest exit
status. Transport failures are distinguishable from guest exits.

An operator can label a VM at creation with `--owner <agent-id>`.
The CLI retains the label in private VM state and exposes it in
`list --json` so the plugin can identify agent-owned VMs. A writable
share for an agent-owned VM must stay within an explicitly selected
worktree.

## Affected users and systems

Agents running disposable guests and the Nixarchy MicroVM plugin.
Depends on the share and credential work under #2031 and supplies the
guest command and ownership contract for #2030.

## Constraints

- Preserve argument boundaries and keep shell interpretation out of
  the transport. Run as the guest user under the template's existing
  restrictions and egress policy.
- Tie readiness and execution to the requested VM's current launch.
  A runner lock alone is insufficient to say a guest is ready.
- Retain existing VM state and JSON compatibility. Treat the owner
  label as classification. The caller authorization for MCP belongs
  in #2030.
- Verify two guests, timeout, command results, restart behavior, and
  writable-share confinement with disposable fixtures.

## Open questions

None. The spec will choose the transport and define readiness and
worktree validation precisely.
