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
