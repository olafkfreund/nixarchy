---
status: approved
issue: 2261
author: x
---

# Intent: checks.sshd-enable case 25 stops racing under load

## Problem

Case 25 of `checks.sshd-enable` (`tests/sshd-enable.nix:244`) proves that `nixarchy-service-enable openssh` refuses to commit when `services.nix` changed while it waited for the writer lock. It orders three processes with two `sleep 1` calls: a holder takes the lock, the worker snapshots the file and waits in `flock -w 5 9` (`pkgs/writer-lock.sh:10`), and the test then edits the file.

Under load, one second is not always enough. If the worker has not taken its snapshot when the edit lands, it reads the edited file and refuses it for having no key (exit 1, "sshd needs a key from you first"). If the holder has not taken the lock in time, the worker takes it first. Either way the case fails with the derivation unchanged. It failed once on #2257's tree while two VM checks shared the machine, and passed on a plain rebuild. A check that fails at random teaches people to rebuild until green, which is how a real failure gets waved through.

## Proposed outcome

- **O1.** Case 25 edits the file only after the holder holds the writer lock and the worker is blocked waiting for it, whatever the load. No fixed sleep decides the order.
- **O2.** The case still fails when the refusal it guards is removed: a worker that commits anyway is caught (§1).
- **O3.** A deliberate delay in the worker before its snapshot, which made the old case fail, leaves the new case passing.

## Affected users and systems

- `tests/sshd-enable.nix`, case 25 only.
- No shipped code: `pkgs/writer-lock.sh` and `nixarchy-service-enable` are unchanged.
- Everyone whose PR or edge run builds `checks.sshd-enable` (it is in the generated set).

## Constraints

- A check change, not a CI-gate change: no workflow edits.
- Every wait is bounded, so a broken worker fails the case instead of hanging the build.
- Works in the build sandbox (no `/usr/bin/env`, only what the check puts on `PATH`).
- Cheap tier: run one at a time under the build flock.

## Open questions

None.
