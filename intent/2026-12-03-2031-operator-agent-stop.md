---
status: approved
issue: 2031
author: codex
---

# Intent: Stop this user's running agent VMs from the plugin

## Problem

The MicroVM plugin needs one operator action to stop the currently running agent-owned disposable VMs. A row can outlive the launch it displayed and a guest name can be reused.

## Proposed outcome

A host user can confirm one action to stop the selected running agent-owned disposable VMs. VMs that were replaced during the operation and unrelated VMs keep running. The plugin reports failures.

## Affected users and systems

The Nixarchy disposable VM CLI and the nixarchy-microvm plugin. Permanent machines are outside this operation.

## Constraints

No state deletion and no new MCP authority. Only the host-side controller can request a batch action. The runtime must check ownership and verify the same launch before dispatch.

## Open questions

None.
