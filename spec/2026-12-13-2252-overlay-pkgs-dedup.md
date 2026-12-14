---
status: approved
issue: 2252
intent: intent/2026-12-13-2252-overlay-pkgs-dedup.md
---

# Spec: Avoid redundant Nixpkgs overlay fixpoint evaluations in Nixarchy modules

## Design

`lib.overlayPkgs` becomes idempotent for the nixarchy revision that defines it. Sharing one fixpoint between NixOS and its Home Manager users becomes something a configuration opts into, with no automatic sharing.

**1. A marker keyed to the revision.** `overlays.default` (`flake.nix:1414`) composes one more extension, `nixarchyOverlay = self.outPath;`. `flake.nix:1805` becomes

```nix
overlayPkgs = pkgs: if (pkgs.nixarchyOverlay or null) == self.outPath then pkgs else pkgs.extend self.overlays.default;
```

A set already extended by *this* revision's overlay comes back unchanged. That keeps the overrides of any consumer overlay listed after ours, and it saves a second fixpoint. A set extended by another nixarchy revision has a different `outPath`, so it is extended again with this revision's recipes, exactly as today. Any set without the marker is extended as today, so #2014's `pkgs.extend` semantics are untouched.

**2. Sharing is opt-in.** A configuration that adds `nixarchy.overlays.default` to `nixpkgs.overlays` gives NixOS and every Home Manager user under `useGlobalPkgs = true` a `pkgs` that already carries the marker. `modules/nixos.nix:423` and `modules/home.nix:16` already call `lib.overlayPkgs pkgs`, so with step 1 both reuse that one fixpoint. Nothing in nixarchy decides on the user's behalf that their Home Manager `pkgs` is the system's. A user's `extraSpecialArgs.pkgs` or per-user `_module.args.pkgs` override keeps working, because each module extends whatever `pkgs` it actually receives. `docs/manual/configuration.md` gets a section of its own for the opt-in, linked from the Home Manager setup. It covers who it is for, what it costs today (measured), the snippet, what changes and what does not, how to check that it worked, and why it is not automatic. The owner asked for it to be documented clearly; an opt-in nobody can find is no fix.

**This narrows the approved intent.** The intent asked that a `useGlobalPkgs = true` configuration share the fixpoint without any change on the user's side. The owner chose the opt-in (2026-12-13) after the plan review showed that automatic sharing would ignore a user's own Home Manager `pkgs`. Without the opt-in, the cost stays what it is today.

## Alternatives rejected

- **Automatic sharing whenever `useGlobalPkgs = true`** (this spec's first draft). Home Manager sets the system `pkgs` at `mkDefault`, and `extraSpecialArgs.pkgs` or a per-user `_module.args.pkgs` overrides it. Sharing would substitute the system set for nixarchy's packages regardless (Codex plan review, F1).
- **Sharing with override detection.** It means reading Home Manager's internal definitions, which is more code that can break on a Home Manager bump. The owner declined it.
- **A boolean marker.** It would accept another nixarchy revision's overlay and keep that revision's recipes, including its pinned Omarchy (review F5).
- **nixarchy adding its overlay to `nixpkgs.overlays` itself.** That changes every consumer's global package set and breaks Mode A.

## Risks

- `nixarchyOverlay` becomes a visible attribute of the extended set; nothing in nixpkgs uses that name.
- `self.outPath` changes with every commit. That is the point: a marker from another commit means another revision.
- Mode A: nothing changes unless something calls `overlayPkgs`; `checks.options-files` compares the disabled and unimported closures.

## Verification

- `tests/overlay-semantics.nix`, whose proofs `checks.options-system`, `checks.options-home` and `checks.stable-eval` force, gains two entries in `systemProof`:
  - **later override kept:** `pkgs` with `overlays.default` and then a consumer overlay setting `omarchy` with a distinguishing attribute. `(lib.overlayPkgs p).omarchy` keeps that attribute. This fails today, because a second `extend` re-applies our overlay over it.
  - **other revision replaced:** a set whose `nixarchyOverlay` is a different string. `(lib.overlayPkgs p).nixarchyOverlay == self.outPath`.
- The cost, measured rather than checked: on the reference configuration with four Home Manager users under `useGlobalPkgs = true` and the overlay in `nixpkgs.overlays`, force the system's and each user's `programs.nixarchy.package.drvPath` with `--no-eval-cache` and `NIX_SHOW_STATS=1`, before and after, and compare `cpuTime` and `nrThunks`. The numbers go in the PR.
- **The opt-in is safe, and checked:** `checks.overlay-opt-in` evaluates the reference configuration with a Home Manager user twice, with and without `nixarchy.overlays.default` in `nixpkgs.overlays`, and asserts identical `toplevel` and activation-package drvPaths, and that the overlay replaces no attribute nixpkgs already has (it replaces none today). The owner asked for a check that users can rely on; the manual points at this check and gives users the same drvPath comparison to run on their own configuration.
- `checks.options-files` for Mode A; the generated cheap tier on main's pin and edge's.
