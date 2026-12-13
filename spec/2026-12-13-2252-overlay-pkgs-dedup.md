---
status: approved
issue: 2252
intent: intent/2026-12-13-2252-overlay-pkgs-dedup.md
---

# Spec: Avoid redundant Nixpkgs overlay fixpoint evaluations in Nixarchy modules

## Design

Two changes, one for each half of the problem.

**1. `lib.overlayPkgs` is idempotent.** `overlays.default` adds one marker attribute, `nixarchyOverlay = true`, to the set it builds. `flake.nix:1805` becomes

```nix
overlayPkgs = pkgs: if pkgs ? nixarchyOverlay then pkgs else pkgs.extend self.overlays.default;
```

`pkgs ? nixarchyOverlay` checks for the attribute without evaluating any package. A consumer who lists `nixarchy.overlays.default` in `nixpkgs.overlays` gets their own set back, with any later overlay's overrides of nixarchy packages intact, and without a second fixpoint. A set without the marker is extended exactly as today, so #2014's `pkgs.extend` semantics (`callPackage`, `newScope`, `final` reaching dependencies) are untouched.

**2. Home Manager under NixOS with `useGlobalPkgs` reuses the system's set.** `modules/nixos.nix` already computes `nixarchyPkgs` once (line 423). When the Home Manager NixOS module is imported (`options ? home-manager`) and `home-manager.useGlobalPkgs` is true, it adds a shared module setting `_module.args.nixarchySharedPkgs = nixarchyPkgs`. `modules/home.nix:16` becomes

```nix
nixarchyPkgs = config._module.args.nixarchySharedPkgs or (inputs.self.lib.overlayPkgs pkgs);
```

This goes through `config._module.args` rather than a function argument, because a module argument cannot have a default (CLAUDE.md §5). With `useGlobalPkgs = false`, or in standalone Home Manager, nothing is shared and each user extends its own `pkgs`, as today. So Home Manager never receives a set built from a different `pkgs`.

## Alternatives rejected

- **Put the overlay into `nixpkgs.overlays` from the NixOS module.** That changes every consumer's global package set, which breaks Mode A's promise, and it is a different feature.
- **Compare the sets for identity.** Nix has no cheap pointer equality on attribute sets; `==` walks them.
- **A function argument with a default in `home.nix`.** Module arguments cannot have `?` defaults; this fails with `attribute missing` (§5).

## Risks

- The marker becomes a visible attribute of the extended set. It is named so it cannot collide with a package.
- A consumer who applied the overlay to a *different* `pkgs` than the one they pass in is unaffected: the check is on the set handed over, not on any global.
- Mode A: with nixarchy off, `nixos.nix` adds no shared module; `checks.options-*` cover both states, and Mode A's drvPath equality must still hold.

## Verification

- `tests/overlay-semantics.nix` gains two cases, each failing today (§1 break proof in the PR):
  - a consumer overlay listed **after** `overlays.default` overrides `omarchy` with a marker, and `(lib.overlayPkgs pkgs).omarchy` keeps it;
  - a NixOS fixture with two Home Manager users and `useGlobalPkgs = true` exposes `nixarchySharedPkgs` to each user, and a `useGlobalPkgs = false` fixture does not.
- The evaluation cost is measured on the four-user fixture with `NIX_SHOW_STATS`, before and after, and the numbers go in the PR. That is a measurement, not a check.
- `checks.overlay-semantics`, `options-*` and the cheap tier pass on main's pin and edge's. The intent's `stable-eval` pin is covered by whatever job evaluates it today; the plan names it.
