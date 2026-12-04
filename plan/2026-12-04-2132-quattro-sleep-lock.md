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
