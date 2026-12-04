---
status: approved
issue: 2132
spec: spec/2026-12-04-2132-quattro-sleep-lock.md
coders:
  2: "codex — ledger edits are independent of packaging"
  3: "codex — isolated fixture edits can run with the package work"
tiers:
  1: "heavy — security-sensitive power and locking behavior"
  2: "standard — upstream policy classifications and stable-pin checks"
  3: "standard — fixture for the optional packaged RetroArch helper"
  4: "standard — exact multi-pin package evidence"
reviewers:
  - claude (plan)
  - agy (diff)
files:
  - pkgs/omarchy/default.nix
  - data/bin-ledger.nix
  - data/user-migrations.nix
  - data/omarchy-packages.nix
  - tests/sleep-lock-generation.sh
  - tests/retroarch-paths.nix
  - plan/2026-12-04-2132-quattro-sleep-lock.md
dependencies: []
---

# Validate the Quattro carry on all supported pins

## Steps

1. In `pkgs/omarchy/default.nix`, anchor the sleep-lock IPC replacement to the unique shell invocation and leave the upstream deadline intact. Fail closed on a reshaped Tiny branch and keep it disabled. Give the new browser prewarm stop helper the same refusal semantics as the shipped launch helper. Extend `tests/sleep-lock-generation.sh` to verify that a Tiny variable still follows the secure full-desktop path and never asks for logout. Red proof is the candidate's package rejection and the new Tiny test with its guard removed.
   Deps: none.
   Traps: Preserve the existing graphical-session unit lifetime and packaged helper paths. Keep supported passwordless policy. The browser prewarm service remains disabled.
2. In the three ledgers, classify `1796371830` as unnecessary with Tiny disabled and a NixOS-owned user unit. Keep system-only migrations excluded. Keep the three new AMD packages optional and decline automatic install. Record the new refused browser stop helper and any guard-required static allowance without weakening existing classification. Test the ledger files on supported old pins and the proposed upstream source.
   Deps: none to implement, step 1 for final packaged checks.
   Traps: Ledger `nix` rows mean Nixarchy ships the package. Do not classify harmless byte-identical vendor files. Do not authorize extra system writes.
3. In `tests/retroarch-paths.nix`, let the fixture find the new packaged RetroArch theme helper through the package while retaining its command stubs. Verify the fixture on the old pin and candidate. Preserve the data and path assertions.
   Deps: none to implement, step 1 for candidate builds.
   Traps: Current stable has no generated RGUI theme helper. Keep stubs before the package binaries and use disposable paths.
4. Run the named package, user-migration, menu, bin/package ledger, sleep-lock and RetroArch checks on stable, retained Edge and candidate `9d4db78`. Prepare an isolated candidate for the official release only after the checks pass and the current release finishes.
   Deps: 1, 2, 3.
   Traps: The active Edge run owns its candidate. A working fallback remains publishable while the new pin is verified.

## Rollback

Revert the carry and retain the published Quattro pin.

## Deviations

- Submit the compatibility carry to main. The Edge workflow will merge main and set both Omarchy pin declarations and the lock file. Rehearse candidate pin changes in detached worktrees. The published Edge already supplies the Tiny launcher and session refusals.
- The browser stop stub follows the existing launch stub's successful diagnostic return when prewarming is disabled. Only pins that ship the stop helper get the stub.

## Evidence

- 1 red: `nix build --no-link .#checks.x86_64-linux.sleep-lock-generation` → with only the candidate's Tiny guard removed, the fixture failed because the running shell received no lock request. The original official package also failed its exact sleep-lock substitution in run 47331048000.
- 1: `nix build --no-link .#checks.x86_64-linux.sleep-lock-generation` → passed on RC3, retained c7e5070 and candidate 9d4db78. The candidate exercised real Quickshell IPC with an inherited Tiny variable and no Tiny session actions.
- 2: `nix build --no-link .#checks.x86_64-linux.user-migrations-ledger .#checks.x86_64-linux.omarchy-package-ledger .#checks.x86_64-linux.bin-ledger` → all passed on the three pins. The official preparation log had identified 1796371830 as unclassified.
- 3: `nix build --no-link .#checks.x86_64-linux.retroarch-paths` → passed on the three pins. The worker's isolated shell fixture failed on the candidate when the helper was removed from PATH.
- 4: `nix build --no-link .#checks.x86_64-linux.user-migrations .#checks.x86_64-linux.menu-guidance` → passed on the three pins along with steps 1–3. The final candidate package's hidden prewarm stop command returned the disabled-service diagnostic.

## Review triage

- claude-plan r1: 7 findings
- claude-plan r1 F1 State how the carry reaches Edge => fixed (main PR followed by the official Edge workflow)
- claude-plan r1 F2 Exercise the helper with the Tiny variable and detect logout => fixed (tests/sleep-lock-generation.sh)
- claude-plan r1 F3 Preserve each pin's IPC deadline => fixed (pkgs/omarchy/default.nix)
- claude-plan r1 F4 Only port the existing stop helper and match the launch diagnostic => fixed (pkgs/omarchy/default.nix)
- claude-plan r1 F5 Retain the full desktop unit lifetime => fixed (the packaged helper keeps the full desktop path and the unit definition is unchanged)
- claude-plan r1 F6 Account for all five migrations => fixed (1796371830 is recorded, while 1796346000, 1796372352, 1796372353 and 1796379325 are system-only)
- claude-plan r1 F7 Verify the named checks on exact stable, retained and candidate pins => fixed (stable RC3, retained c7e5070 and candidate 9d4db78 in detached checks, with the official Edge promotion serialized)
- agy-diff r1: not obtained (timed_out)
