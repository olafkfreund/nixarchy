---
status: approved
issue: 2014
intent: intent/2026-11-30-2014-overlay-semantics.md
---

# Spec: Preserve Nixpkgs overlay semantics in Nixarchy modules

## Design

Implement `lib.overlayPkgs` in `flake.nix` using the consumer package set's `pkgs.extend self.overlays.default`. This restores the Nixpkgs fixpoint for existing and new packages, including `callPackage`, `newScope` and dependencies that refer to `final`.

Share one lazy `nixarchyPkgs` binding between `modules/nixos.nix`, `modules/apps.nix` and `modules/services/agent-local.nix`. Resolve the binding after imports are known and keep it outside feature-gated configuration to avoid forcing a module argument while assembling the option graph. Home Manager keeps one local binding built from its own `pkgs`, including standalone and per-user package sets. Maintain the caller's ability to override the package option and leave the consumer's global `nixpkgs.overlays` alone.

Replace the `tests/options.nix` assertions that forbid every call to `pkgs.extend` with behavior checks. Update the adjacent module guidance to explain the shared binding and its scope.

## Alternatives rejected

- The shallow fixpoint merge retains references from the original Nixpkgs fixpoint and loses consumer behavior.
- Installing the overlay globally changes the consumer package set even when Nixarchy is disabled.
- Extending independently at every use site repeats the original evaluation work.

## Risks

Forcing the shared module argument during import collection can recurse. Home Manager can use a different package set from NixOS, so sharing across those scopes would discard user configuration. Check both shipped Nixpkgs pins and compare evaluation cost with the tree before #2013 using the same configuration and requested outputs.

## Verification

Use a consumer overlay that defines `gliff = prev.hello` and makes an ImageMagick input refer to `final.gliff`. Compare the NixOS greeter publisher's resolved `ExecStart` and a package constructed through `newScope` with the result from `pkgs.extend` for the same package set. Verify the package used by Home Manager with its own consumer package set. Capture the failures on the current helper before applying the fix, then rerun on both pins.

Verify the disabled configuration yields the same system derivation as the configuration without the Nixarchy import. Run the affected options shards and stable evaluation checks. Confirm all NixOS consumers use the single lazy binding and report the evaluation measurements.
