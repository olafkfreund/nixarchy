---
status: approved
issue: 2319
intent: intent/2026-12-17-2319-gnome-keyring-overlay.md
---

# Spec: gnome-keyring survives a property read from a client it dropped

## Design

- `pkgs/gnome-keyring-property-race.patch`: in
  `gkd_secret_service_get_pkcs11_session`, call
  `gkd_secret_service_ensure_client (self, caller)` before the lookup. Every
  property and method path that needs a session goes through this function,
  so one call covers them all. It runs on the main context, as the filter's
  own idle does.
- `modules/nixos.nix`, inside `config = lib.mkIf cfg.enable`:
  `nixpkgs.overlays` gets one overlay that replaces `gnome-keyring` with
  `overrideAttrs` running `patch -p1 --fuzz=0` in `postPatch` (pkgs/AGENTS.md),
  so other patches keep their `patchFlags`. Under nixpkgs' `readOnlyPkgs`,
  whose `overlays` option is internal and refuses any definition, it is
  `lib.mkIf`'d off and a warning says the daemon is unpatched.
- `checks.gnome-keyring-race`: a `runCommand` that starts the reference
  system's `security.wrappers.gnome-keyring-daemon.source` on a private
  session bus, then 1000 times opens a client that sends
  `NameOwnerChanged(me, me, "")` 50 times and reads `Locked`. Taking the
  daemon from the reference system checks the wiring and the patch together.
- Docs: `docs/internals/modules/nixos.md` gets the section the code points
  at; `modules/services/default.nix`'s "sets nixpkgs.overlays nowhere"
  becomes true again in its new wording.

## Alternatives rejected

- Re-wiring the keyring in nixarchy (disable nixpkgs' module, declare the
  units and wrapper ourselves): two providers could claim
  `org.freedesktop.secrets` on a Mode A machine (§14). Owner's choice.
- Waiting for upstream only: the crash is live now.
- Making `checks.greetd` avoid first-message property reads: hides the bug.

## Risks

- The patched gnome-keyring is not on cache.nixos.org. The reference and VM
  toplevels are on the cache allowlist, so it is pushed from `main`.
- A user's own gnome-keyring overlay composes with ours (list merge). If
  theirs replaces the package wholesale after ours, they lose the patch,
  which is their choice.
- `--fuzz=0` fails the build when a nixpkgs bump moves the patched lines,
  which is when the patch needs a look anyway.

## Verification

- O1: `checks.gnome-keyring-race` passes; the same check run against
  nixpkgs' unpatched daemon fails with the daemon gone from the bus (red
  proof). `checks.greetd` passes. An enabled `readOnlyPkgs` configuration
  evaluates and carries the warning.
- O2: the options case, and an evaluation of the disabled configuration:
  `nixpkgs.overlays` is empty and `pkgs.gnome-keyring`'s drvPath is nixpkgs'
  own.
