---
status: draft
issue: 2319
spec: spec/2026-12-17-2319-gnome-keyring-overlay.md
tiers:
  1: "heavy — a concurrency fix in the user's secrets daemon, carried as a patch"
  2: "heavy — a global nixpkgs overlay, the first nixarchy sets (Mode A)"
  3: "standard — new check plus an options case; both proven red"
  4: "light — documentation of the overlay, two files"
reviewers:
  - "codex (plan) — agent-team plan review; steps are not all light"
  - "codex (diff) — agent-team diff review by another provider"
files:
  - intent/2026-12-17-2319-gnome-keyring-overlay.md
  - spec/2026-12-17-2319-gnome-keyring-overlay.md
  - plan/2026-12-17-2319-gnome-keyring-overlay.md
  - pkgs/gnome-keyring-property-race.patch
  - modules/nixos.nix
  - tests/gnome-keyring-race.nix
  - tests/gnome-keyring-race.py
  - tests/options.nix
  - flake.nix
  - docs/internals/modules/nixos.md
  - modules/services/default.nix
dependencies: []
---

# Plan: gnome-keyring survives a property read from a client it dropped

gnome-keyring 50.0 aborts when a caller it holds no client entry for reads a
property, and it drops an entry on any `NameOwnerChanged` naming the caller,
from any sender. A three-line patch registers the caller on the spot. nixpkgs'
keyring module has no `package` option, so the owner chose a global
`nixpkgs.overlays` entry (2026-12-17), inside `programs.nixarchy.enable`
and skipped under `readOnlyPkgs`.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the shipped keyring answers a property read from a dropped client | `checks.gnome-keyring-race` green, red on nixpkgs' daemon; `checks.greetd` green | pre-merge |
| O2 nixarchy disabled: no overlay, nixpkgs' keyring | options case `gnomeKeyringOverlayOnlyWhenEnabled`; an eval of both states | pre-merge |

## Steps

1. pkgs/gnome-keyring-property-race.patch: in
   `gkd_secret_service_get_pkcs11_session`, call
   `gkd_secret_service_ensure_client (self, caller)` before the lookup
   → verify by the patched build surviving the reproduction that kills the
   unpatched one
   Deps: none
   Traps: `--fuzz=0` (pkgs/AGENTS.md); a patch says when to drop it
   Skills: none
2. modules/nixos.nix, top of `config = lib.mkIf cfg.enable`:
   `nixpkgs.overlays = lib.mkIf (!(options.nixpkgs.overlays.internal or false))`
   with one overlay that adds the patch to `gnome-keyring`
   → verify by the reference system's
   `security.wrappers.gnome-keyring-daemon.source` being the patched build
   Deps: 1
   Traps: Mode A (§7); `nixarchyPkgs` cannot build it (it extends the same
   `pkgs`, so it would recurse)
   Skills: none
3. tests/gnome-keyring-race.{nix,py}, flake.nix, tests/options.nix: the
   runCommand check on the reference system's daemon (300 clients, each
   sends its own departure 50 times and reads `Locked`), and the options
   case `gnomeKeyringOverlayOnlyWhenEnabled`
   → verify by the check passing, and failing when handed nixpkgs' daemon
   (§1)
   Deps: 2
   Traps: §1 (a race the sandbox does not hit is a green light: the flood
   makes it fire); dbus-run-session needs `--config-file` in the sandbox
   Skills: none
4. docs/internals/modules/nixos.md, modules/services/default.nix: the
   overlay's section and the corrected "no overlays" comments
   → verify by the `Why:` anchor resolving and `nix fmt -- --ci`
   Deps: 2
   Traps: none
   Skills: none

## Post-merge

1. Deploy razer and p620 and confirm the running daemon is the patched build.

## Tests

`checks.gnome-keyring-race`, `options-*`, `options-shards`,
`overlay-opt-in`, `overlay-semantics`, `greetd`, the toplevels, fmt,
statix, deadnix.

## Rollback

Revert the PR: the overlay, the patch and the check go together.

## Deviations

None yet.

## Evidence

## Review triage
