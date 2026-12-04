---
status: approved
issue: 2031
intent: intent/2026-12-03-2031-operator-agent-stop.md
---

# Spec: Stop this user's running agent VMs from the plugin

## Design

Add a host CLI action for the current Unix user. When the user confirms the action, the CLI snapshots running disposable VMs with a valid private owner and instance. Capture the current launch identity under the same protected lifecycle state. Recheck the owner, instance and launch while binding ordinary graceful stop, including after any lock wait. Report each result and continue for other selected guests even if a target changes or a stop fails.

The plugin detects this command from successful CLI help and gives the host user a separate confirmation. The command selects its targets at confirmation time from authoritative state. It takes no owner, VM name or command authority from UI labels or MCP client input. Existing per-VM stop remains available.

## Alternatives rejected

Looping over names from `list --json` would let a stop reach a replacement. Calling the MCP wrapper with an invented owner would blur the distinction between an operator and an agent.

## Risks

A guest may stop or relaunch while the batch is in progress. The command must verify the original launch and hold the same action binding used by guarded stop. A timed-out stop can leave a live guest, which the result and refreshed inventory must identify.

## Verification

Use synthetic owner records and recorded stop actions for multiple owners, unlabeled VMs, stale launch identity, same-name recreation, an already stopped target and a stop failure. Confirm one action dispatch from the plugin and no dispatch before confirmation. Exercise graceful stop with disposable test guests.
