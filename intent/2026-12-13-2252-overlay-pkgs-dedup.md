---
status: approved
issue: 2252
author: ryantm
---

# Intent: Avoid redundant Nixpkgs overlay fixpoint evaluations in Nixarchy modules

## Problem

`lib.overlayPkgs` calls `pkgs.extend self.overlays.default` unconditionally. In a NixOS configuration with `home-manager.useGlobalPkgs = true`, `modules/nixos.nix` extends `pkgs` once and `modules/home.nix` calls `lib.overlayPkgs pkgs` again for every Home Manager user on the exact same global package set. On a four-user NixOS desktop, the full Nixpkgs fixpoint is recomputed five times instead of once, adding ~1.6 s of wall time and ~7.7 s of CPU per host. Separately, when a consumer already includes `nixarchy.overlays.default` in `nixpkgs.overlays`, calling `lib.overlayPkgs pkgs` still re-runs `pkgs.extend self.overlays.default`, repeating evaluation and overwriting later consumer overlays of Nixarchy packages.

## Proposed outcome

A NixOS configuration with `home-manager.useGlobalPkgs = true` evaluates the Nixarchy overlay fixpoint once and shares it with Home Manager users, while standalone Home Manager and per-user Home Manager package sets continue to extend their own `pkgs`. Calling `lib.overlayPkgs` on a `pkgs` that already has `overlays.default` applied returns that package set without recomputing the fixpoint or clobbering later consumer overrides of Nixarchy packages. Regression checks fail on the current behavior and pass on both supported Nixpkgs pins.

## Affected users and systems

All NixOS Nixarchy users using Home Manager with `useGlobalPkgs = true` (especially multi-user desktops and multi-host fleets) and consumers who include `nixarchy.overlays.default` in `nixpkgs.overlays`. Touches `flake.nix`, `modules/home.nix`, `tests/overlay-semantics.nix`, and `modules/AGENTS.md`.

## Constraints

- Preserve full `pkgs.extend` semantics from #2014 (including `callPackage`, `newScope`, and consumer overlays that affect dependencies via `final`).
- Preserve standalone Home Manager and per-user `pkgs` (`useGlobalPkgs = false`) isolation so Home Manager never inherits a different NixOS `pkgs`.
- Preserve Mode A: a configuration with `programs.nixarchy.enable = false` must yield the same system derivation as without importing the module.
- Must hold on both supported Nixpkgs pins (`main` and `stable-eval`).

## Open questions

None.
