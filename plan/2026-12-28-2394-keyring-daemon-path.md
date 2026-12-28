---
status: draft
issue: 2394
tiers:
  1: "light: one expression and one sentence of documentation, with an existing check"
reviewers:
  - "codex (diff): agent-team diff review"
files:
  - plan/2026-12-28-2394-keyring-daemon-path.md
  - flake.nix
  - docs/internals/modules/nixos.md
dependencies: []
---

# Plan: the keyring check finds the daemon where the new nixpkgs ships it

## Why

The nixpkgs update in #2437 cannot pass. `checks.gnome-keyring-race` reads the daemon's path from
`security.wrappers.gnome-keyring-daemon`, and nixpkgs commit 2675b28d6d removed that wrapper. In run
52246513757 the check fails to evaluate: `attribute 'gnome-keyring-daemon' missing`.

The other cause of that run's failures, `devenv` 2.4.0, is fixed in nixpkgs and arrives with the next channel
update. This one would still be there.

## Proposed outcome

- **O1.** `gnome-keyring-race` runs the reference system's patched daemon with the nixpkgs on `main` and with the one in #2437.

## Design

On x86_64 the check takes the daemon from the `gnome-keyring` in the reference system's `services.dbus.packages`,
the package D-Bus starts it from. If none is there, evaluation stops with a message that says so.
With the nixpkgs on `main` this is the same store path as the wrapper's source, so the check still tests what ships.

Rejected: `pkgsFor.gnome-keyring` on x86_64 as well. That always carries our patch, so the check would pass even
if the patch stopped reaching the system (#2319).

Risk: none for users. Only a check and an internal page change.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 `gnome-keyring-race` runs the reference system's patched daemon with both nixpkgs versions | the check builds in both trees, and fails when the module stops applying the patch | pre-merge |

## Steps

1. `flake.nix:2611`: replace the wrapper's `source` with the D-Bus package's `bin/gnome-keyring-daemon`. `docs/internals/modules/nixos.md:128-129`: the sentence that counts four places and names the setuid wrapper no longer does. → verify by `nix build .#checks.x86_64-linux.gnome-keyring-race`
   Deps: none
   Traps: AGENTS.md §1: prove it fails without the patch, by dropping the overlay in `modules/nixos.nix:1179`. Keep the page's anchor, code points to it.
   Skills: none

## Post-merge

1. Update #2437 to the new `main`. It turns green once its nixpkgs has the `devenv` fix.

## Tests

`gnome-keyring-race` and `coexistence`, `nix fmt -- --ci`, `statix check .`, `deadnix --fail .`, and every generated check.

## Rollback

Revert the commit.

## Deviations

None yet.

## Evidence

## Review triage
