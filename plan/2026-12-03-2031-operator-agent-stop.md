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
   Hold one lifecycle lock at a time in selection. Allocate each pinned descriptor above fd 9; the existing helpers own fds 5–9. Release that target’s lifecycle lock before dispatching a separate child stop. Use only the snapshot’s authoritative owner for this call, discarding inherited owner authority. Check the pinned generation after acquiring fd 7 inside the shared stop and before writing the revocation record. Keep a bounded timeout for each child. Report a missing, changed or detached-handoff generation as refused, with no retry. Also break the instance check for a separate same-name recreation proof.
   Deps: privately rehearse on the integrated #2029 and #2030 guarded stop preview. Publish after the two prerequisites ship.
   Traps: a path stat is not a held generation. The VM's instance remains stable across launches. Keep all existing lock ordering and legacy per-name stop behavior.

2. Verify using the exact packaged CLI and disposable lab state. Exercise graceful guest stop and a surviving unrelated guest with generated fixtures. Update the sandbox manual and skill help. Hand the confirmed action and help to the downstream #59 plugin in a separate approved change. Its explicit confirmation invokes the host action and refreshes inventory in either plugin surface. Verify that no agent method can invoke the host batch from the read-only inventory fields.
   Deps: 1.
   Traps: no polling loop should retry a refused stop against a newer launch. Leave owner labels and the filter display-only.

## Rollback

Revert the command and retire the plugin affordance when help no longer advertises it. Preserve VM state and volumes.

## Review triage

- claude r1: 4 findings
- claude r1 F1 [blocker] Re-check generation inside the launch lock => fixed (Step 1)
- claude r1 F2 [blocker] Release lifecycle before child dispatch => fixed (Step 1)
- claude r1 F3 Child process must bound each stop without ending the whole batch => fixed (Step 1)
- claude r1 F4 Keep pinned descriptors clear of the existing lock descriptors and test absent generations => fixed (Step 1)
- claude (diff): distinguish a still-running VM with an earlier stop request
  from other selection refusals. Completed with explicit guidance and a test.
  The batch keeps its per-target bound. Total run time depends on the number
  of selected VMs. The package and live checks below cover the CLI contract.

## Deviations

The internal legacy prebuilt entry also rotates its launch record on each
invocation. This keeps the same generation check valid when an operator
batch meets a legacy runner.

The combined dev-twin rehearsal exposed that the fake detached launcher
retained Bash's saved directory-lock descriptor while waiting for the child.
The two background `dtach -N` fixtures now exec the child, matching the
descriptor boundary of the real service manager.

## Evidence

- 1 red: Bypass the launch check in the recording fixture → the relaunched VM was stopped. Bypassing the instance check separately stopped the recreated VM.
- 1 red: Reuse the current generation in the legacy prebuilt path → the relaunch identity check failed.
- 1: `nix build .#checks.x86_64-linux.microvm-template` at `2dd12376` → the packaged recording fixture passed with one action for each original instance, refusal for replacements, a bounded timeout followed by remaining stops and no stdin inherited from the plugin.
- 2: `nix build .#checks.x86_64-linux.microvm-mcp .#checks.x86_64-linux.docs-lists` at `2dd12376` → both passed. An MCP request for the host batch or a crafted stop operand was refused before any CLI call.
- 2: Packaged CLI `2dd12376` on razer with two disposable KVM guests → the host batch accepted piped `n` as irrelevant, requested one graceful stop for the owned VM, and left the unlabeled VM available for commands. A repeat batch with only that VM running did nothing.
