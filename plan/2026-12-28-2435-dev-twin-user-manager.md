---
status: approved
issue: 2435
tiers:
  1: "light: one line of guest configuration and one longer wait in one test file, with an existing check"
reviewers:
  - "codex (diff): agent-team diff review"
files:
  - plan/2026-12-28-2435-dev-twin-user-manager.md
  - tests/microvm-dev-twin-boot.nix
dependencies: []
---

# Plan: the nested dev twin gives its user manager more than 90 seconds to start

## Why

The nightly failed in `checks.microvm-dev-twin-boot` (run 52214383756). In the second logged sandbox
boot systemd gave up on `user@1000.service`, and the test then waited for a user manager that was gone.

`user@.service` sets no start limit, so systemd's default of 90 s applies. This test boots a sandbox
under software emulation inside a VM, and that is close to the limit on a normal night:

| run | user manager start, by boot |
|---|---|
| 51497265267 | 52 s, 49 s |
| 51424821921 | 80 s |
| 52214383756 | 49 s, then **stopped after 95 s** |

In the boot that failed, Home Manager's activation took 304 s, against 152 s in the boot before it. The
same factor on 49 s gives 98 s, which is over the limit. The guest's clock is not the cause: 112 s on
the host were 112 s in the guest.

This does not prove that the user manager was only slow and not stuck. The log has no journal of the unit.

## Proposed outcome

- **O1.** A sandbox whose user manager needs more than 90 s, up to 5 minutes, passes the check.
- **O2.** If the user manager still fails, the log shows its status and journal.
- **O3.** Three scheduled nightlies in a row pass `microvm-dev-twin-boot`.

## Design

`testTcg` in the test already raises Home Manager's limit for the same reason (#2207). It gets the same
line for `user@`: 5 minutes. The test's own wait for `default.target` goes from 60 s to 180 s, and prints
the unit's status and journal when it runs out.

Rejected:

- **Changing `modules/microvm/disposable-tcg.nix`.** That is what users run. There the sandbox is
  emulated once, not inside another VM, and nobody has reported this.
- **Raising the step's 50 minutes.** The failed run was at 43 minutes, and a passing run does not
  use the new limits.

Risk: a user manager that is really stuck now takes up to 5 more minutes to fail, and could reach the
step's 50 minutes first. The journal is there for the case that fits.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a slow user manager passes | `checks.microvm-dev-twin-boot`, and the unit's limit read in the guest | pre-merge |
| O2 a failed one explains itself | the same check with a 5 s limit fails and prints the journal | pre-merge |
| O3 three nightlies in a row pass | the nightly's `-tcg` job | post-merge |

## Steps

1. `tests/microvm-dev-twin-boot.nix`: in `testTcg` (line 27) add
   `systemd.services."user@".serviceConfig.TimeoutStartSec = "5min";` with a comment naming #2435; in
   `check_twin` (line 249) assert that limit in the guest, wait 180 s, and on failure print
   `systemctl status` and the journal of `user@1000.service` before raising → verify by building
   `checks.microvm-dev-twin-boot`.
   Red first: the same tree with `TimeoutStartSec = "5s"` must fail with
   `Failed to start User Manager for UID 1000` and show the journal.
   Deps: none
   Traps: AGENTS.md §1 (prove the red), §6 (a VM check runs only with no self-hosted runner busy; ask
   again when the slot is taken). The check needs about 45 minutes.
   Skills: none

## Post-merge

1. Watch three scheduled nightlies. Close #2435 when all three pass this check. If one shows the journal
   of a stuck user manager, the cause is a different one and this plan is not the fix.

## Tests

`nix fmt`, `statix check .`, `deadnix --fail .`, then the check above, red and green.

## Rollback

Revert the commit. Only the test changes.

## Deviations

- Step 1: the test waits 330 s for `default.target`, not 180 s, so a start that takes the whole 5 minutes
  passes as O1 promises. The limit is asserted after that wait, so a wrong limit still shows the journal.

## Evidence

- 1 red: `nix build .#checks.x86_64-linux.microvm-dev-twin-boot` with a 5 s limit → `Failed to start User Manager for UID 1000`, exit 1 after 756 s, with the unit's journal in the log. Run before the review fixes: it asserted `5s` and waited 180 s
- 1: `nix build .#checks.x86_64-linux.microvm-dev-twin-boot` → exit 0 after 2389 s; the limit read `5min` in all three guests
- 1: `nix fmt`, `statix check .`, `deadnix --fail .` → clean

## Review triage

- codex-diff r1: 2 findings
- codex-diff r1 F1 [blocker] The limit assertion ran before the wait and hid the journal in the red run => fixed (tests/microvm-dev-twin-boot.nix)
- codex-diff r1 F2 A 180 s wait can end while a 5-minute start is still valid => fixed (tests/microvm-dev-twin-boot.nix)
