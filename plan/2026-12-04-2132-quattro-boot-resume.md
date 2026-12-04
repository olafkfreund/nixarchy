---
status: approved
issue: 2132
spec: spec/2026-12-04-2132-quattro-boot-resume.md
tiers:
  1: "heavy — keep privileged boot changes out of NixOS"
  2: "standard — check boot refusals and command classification on both pins"
files:
  - pkgs/omarchy/quattro-boot-refuse.sh
  - pkgs/omarchy/quattro-script-ports.sh
  - data/bin-ledger.nix
  - tests/quattro-boot-refusals.nix
  - flake.nix
  - flake.lock
  - plan/2026-12-04-2132-quattro-boot-resume.md
dependencies:
  - flake.nix
  - flake.lock
---

# Plan: Guard Quattro boot setup while advancing Edge

## Steps

1. Extend the existing conditional boot-refusal port for both new commands and remove the Secure Boot menu entry with the existing Quattro script ports. Preserve metadata except the unnecessary sudo request. Record Edge-only ledger rows. Prove on the candidate that the packaged commands refuse without touching the fixture state.
   Deps: none.
   Traps: Never run upstream boot writers or change live boot configuration. The NVIDIA migration stays outside the user runner.
2. Verify packaged boot refusals, ledgers and menu on latest Quattro and retained Edge. Update the candidate input URL, version literal and lock together. The official workflow merges current main and promotes after its required checks.
   Deps: 1 and the sleep-lock carry.
   Traps: Current Edge run owns edge-candidate. Wait for a terminal result and read back public Edge before any follow-up dispatch.

## Rollback

Retain the verified Edge revision and previous immutable upstream pin.

## Deviations

- Reuse the existing `delegate` in the script ports for both refusals because it already removes the sudo metadata. The separate boot refusal script needs no edit.
- The upstream update after aad0bdf3 retired the old bootloader helper and folded its action into the refused wizard. Preserve the old assertion before retirement and the wizard assertion on the newer pins.

## Evidence

- 1 red: `nix build --no-link .#checks.x86_64-linux.quattro-boot-refusals` → restoring the Arch menu row on aad0bdf3 fails with “Arch Secure Boot is reachable from the packaged menu”.
- 1: `nix build --no-link .#checks.x86_64-linux.quattro-boot-refusals` → tested both shipped helpers on aad0bdf3, including exit status, the diagnostic, retained metadata and the untouched EFI fixture and call ledger. The same check passed on retained c7e5070.
- 2: `nix build --no-link .#checks.x86_64-linux.bin-ledger .#checks.x86_64-linux.menu-guidance` → passed on c7e5070 and aad0bdf3. Menu actions, the user-migration ledger, sleep locking and launcher provisioning also passed together on aad0bdf3 with the Game Vibes and sleep-lock carries.
- 2: `nix build --no-link .#checks.x86_64-linux.quattro-boot-refusals` → failed on 554da1c9 before the retirement adjustment, then passed on 554da1c9, aad0bdf3 and c7e5070. The newest pin also passed the command, package and migration ledgers, menu checks, sleep locking, launcher provisioning and RetroArch.

## Review triage

- claude-plan r1: not obtained (timed_out)
- agy-diff r1: not obtained (timed_out)
