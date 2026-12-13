---
status: approved
issue: 2253
author: ryantm
---

# Intent: Break the power-profiles-daemon and TLP default cycle with nixos-hardware laptops

## Problem

`modules/nixos.nix` sets `services.power-profiles-daemon.enable = lib.mkDefault (!config.services.tlp.enable)`. `nixos-hardware`'s `common/pc/laptop/default.nix` sets `services.tlp.enable = lib.mkDefault (!config.services.power-profiles-daemon.enable && !config.services.tuned.enable)`. When a NixOS laptop configuration imports both `nixarchy.nixosModules.nixarchy` and a `nixos-hardware` laptop profile without explicitly overriding either option, NixOS evaluation fails with `infinite recursion encountered` while evaluating `services.tlp.enable`.

## Proposed outcome

Importing `nixarchy.nixosModules.nixarchy` alongside `nixos-hardware`'s `common/pc/laptop/default.nix` evaluates cleanly with no infinite recursion, while an explicit `services.tlp.enable = true` in a user's configuration still disables Nixarchy's default `power-profiles-daemon` without triggering the NixOS mutual-exclusion assertion. A regression check reproduces the `common-pc-laptop` default expression, fails with infinite recursion before the fix, and passes afterward.

## Affected users and systems

Any NixOS laptop importing `nixos-hardware.nixosModules.common-pc-laptop` (directly or through a vendor laptop profile) together with `nixarchy.nixosModules.nixarchy`. Touches `modules/nixos.nix` and `tests/options.nix` (or a dedicated check).

## Constraints

- Preserve Mode A: leaving `programs.nixarchy.enable = false` must not alter `services.power-profiles-daemon.enable`.
- Coexist with both explicit `services.tlp.enable = true`, explicit `services.power-profiles-daemon.enable = false`, and `nixos-hardware`'s `mkDefault` expressions.
- Must hold on both supported Nixpkgs pins (`main` and `stable-eval`).

## Open questions

Should Nixarchy prefer `power-profiles-daemon` over `nixos-hardware`'s default TLP (via priority or inspecting explicit `options.services.tlp.enable.definitionsWithLocations` / `highestPrio`), or defer to TLP when `nixos-hardware` is present? (Spec can compare both options.)
