---
status: approved
issue: 2031
spec: spec/2026-12-03-2031-operator-agent-stop.md
coders:
  1: "codex — independently implement the shared stop and snapshot lifecycle with a race fixture"
tiers:
  1: "heavy — stopping a replacement at a reused name can interrupt unrelated work"
  2: "standard — verify the host action and hand the pinned help contract to the plugin"
reviewers:
  - "claude — review the lock and stop binding against the approval and the packaged protocol"
files:
  - pkgs/microvm.nix
  - tests/microvm-mutations.sh
  - tests/microvm-template.nix
  - tests/microvm_mcp.py
  - docs/manual/sandboxes.md
  - pkgs/omarchy/skills/microvm-sandbox/SKILL.md
  - plan/2026-12-03-2031-operator-agent-stop.md
dependencies: []
---

# Plan: Stop this user's running agent VMs from the plugin

## Steps

1. Add `nixarchy vm stop-agents` to the host CLI and its exact help. A confirmed invocation selects the running disposable entries with valid private owner and instance. Take each selection under the existing lifecycle lock. Retain a read-only descriptor for the current launch record through dispatch, so a replacement inode cannot be reused. Keep IDs and descriptors inside the host operation. Process the selected VMs in order and bind graceful stop through the existing guarded `stop_vm` path. Verify the authoritative instance and owner and that the current generation is the pinned record before revoking the launch. Keep the existing final pinned-generation check at the QMP operation, including when waiting for locks. An exited or changing target is reported. The command continues with the rest and reports any refusal or timeout by name. It does not expose or alter the MCP schema. Extend the packaged mutation fixture with two owners, unlabeled and stopped VMs, a same-name replacement, a new launch of the same VM and a failing stop. Deliberately remove the generation binding and require the replacement test to fail.
   Deps: privately rehearse on the integrated #2029 and #2030 guarded stop preview. Publish after the two prerequisites ship.
   Traps: a path stat is not a held generation. The VM's instance remains stable across launches. Keep all existing lock ordering and legacy per-name stop behavior.

2. Verify using the exact packaged CLI and disposable lab state. Exercise graceful guest stop and a surviving unrelated guest with generated fixtures. Update the sandbox manual and skill help. Hand the confirmed action and help to the downstream #59 plugin in a separate approved change. Its explicit confirmation invokes the host action and refreshes inventory in either plugin surface. Verify that no agent method can invoke the host batch from the read-only inventory fields.
   Deps: 1.
   Traps: no polling loop should retry a refused stop against a newer launch. Leave owner labels and the filter display-only.

## Rollback

Revert the command and retire the plugin affordance when help no longer advertises it. Preserve VM state and volumes.
