---
status: approved
issue: 2300
author: x
---

# Intent: VM checks wait on readiness through one helper with one time budget

## Problem

About 20 issues in the month to 2026-12-16 were a check racing on a loaded
host. Examples: a guest that took input only after its keyboard device
existed (#1876), a greeter check that read the keyring during handover
(#2171), and a menu IPC call that inherited a two-second budget (#2264). Each
was fixed on its own, with its own wait or its own timeout.

The VM checks in `tests/` (`session.nix` alone is over 4,000 lines) mix three
ways of waiting: fixed `machine.sleep(N)`, `wait_until_succeeds` with a
timeout picked at each call, and helpers that some sections share and others
copy. Nothing says what a check is waiting *for*, so a starved guest and a
real hang look the same. When p620 is loaded, a timeout tuned on an idle host
fails a check that would have passed given a little more time.

## Proposed outcome

- **O1.** One helper in a shared test library waits for a named readiness
  condition with a deadline, and on failure reports the condition and the
  last state it saw. That is different from "timed out".
- **O2.** Every time budget in the VM checks derives from one scale factor,
  so a loaded host can be given more time in one place, not call by call.
- **O3.** `tests/session.nix`'s waits move onto the helper. Its bare
  `machine.sleep` calls are replaced by readiness waits, or kept with a
  one-line reason where only time can be waited on.
- **O4.** A cheap check fails when new code adds a bare `machine.sleep` without
  such a reason, so the pattern does not grow back.

## Affected users and systems

- `tests/session.nix` first; the other VM checks (`plugin`, `coexist`,
  `integration`, the installer checks) can move later.
- CI on p620 and local VM runs.

## Constraints

- Behaviour-preserving: the checks must still fail on the bugs they exist to
  catch. Each moved wait keeps a red proof where one existed (§1).
- A longer budget must never hide a hang: the helper always has a deadline.
- VM builds follow §6's tiers.

## Open questions

None for the owner.
