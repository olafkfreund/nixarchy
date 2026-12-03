---
status: approved
issue: 2031
spec: spec/2026-12-03-2031-microvm-panel-pin.md
tiers:
  1: "standard — exact source pin with existing package, help and desktop integration checks"
  2: "heavy — fleet publication and live package readback"
files:
  - flake.nix
  - flake.lock
  - plan/2026-12-03-2031-microvm-panel-pin.md
dependencies:
  - flake.nix
  - flake.lock
---

# Plan: Ship the tested MicroVM panel

## Steps

1. Check upstream main contains the merged #59 forwarding, owner and
   batch controls. Update the explicit `nixarchy-microvm` revision in
   `flake.nix` and run `nix flake lock`. Confirm only that lock node
   changed. Build the panel and the menu-verb, options-files and plugin
   checks. Cross-check published `nixarchy vm help` with the panel's
   capability parser. Run generated checks before opening the PR.
   Deps: the host operator action and downstream #59 are shipped.
   Traps: retain the `nixarchy.microvm` manifest id and nixpkgs follows.

2. Bring the merged revision through the existing Edge gates. Read back
   the public ref, validate the fleet configurations, and deploy to razer
   followed by p620 after the hosted jobs finish. Read back greetd, the
   CLI verbs and the default panel package on both hosts before closing
   the epic.
   Deps: 1 and the other sandbox child issues.
   Traps: keep p620's attached jobs running through completion and
   preserve the current desktop login backend and rollback generations.

## Rollback

Restore the preceding panel revision and active fleet generation through
the existing rollback path.
