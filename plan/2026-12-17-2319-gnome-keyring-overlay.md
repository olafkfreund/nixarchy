---
status: approved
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
  - pkgs/gnome-keyring-overlay.nix
  - modules/nixos.nix
  - tests/gnome-keyring-race.nix
  - tests/gnome-keyring-race.py
  - tests/options.nix
  - tests/coexistence/fixtures.nix
  - tests/coexistence/default.nix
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
`nixpkgs.overlays` entry (2026-12-17), inside `programs.nixarchy.enable`,
applied in `postPatch` so other patches keep their flags, and skipped with a
warning under `readOnlyPkgs`.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the shipped keyring answers a property read from a dropped client; readOnlyPkgs gets a warning | `checks.gnome-keyring-race` green, red on nixpkgs' daemon with the daemon gone; `checks.greetd` green; a readOnlyPkgs eval shows the warning | pre-merge |
| O2 nixarchy disabled: no overlay, nixpkgs' keyring | options case `gnomeKeyringOverlayOnlyWhenEnabled`; `o2.sh`'s eval: overlay count 0 and drvPath equal to nixpkgs' | pre-merge |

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
   `nixpkgs.overlays = lib.mkIf (!keyringReadOnly)` with one overlay whose
   `postPatch` applies the patch to `gnome-keyring`, and a warning when
   `keyringReadOnly` (`options.nixpkgs.overlays.internal`)
   → verify by the reference system's
   `security.wrappers.gnome-keyring-daemon.source` being the patched build,
   and an enabled readOnlyPkgs configuration evaluating with the warning
   Deps: 1
   Traps: Mode A (§7); `nixarchyPkgs` cannot build it (it extends the same
   `pkgs`, so it would recurse)
   Skills: none
3. tests/gnome-keyring-race.{nix,py}, flake.nix, tests/options.nix: the
   runCommand check on the reference system's daemon (1000 clients, each
   sends its own departure 50 times and reads `Locked`), and the options
   case `gnomeKeyringOverlayOnlyWhenEnabled`
   → verify by the check passing, and failing when handed nixpkgs' daemon
   with "killed the keyring" (the daemon left the bus), not a mere error (§1)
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

- Step 3: the coexistence assertion reads the keyring from the fixture's `environment.systemPackages`: checks.coexistence hands it a bare config, which has no `_module`. The first local run reported rc=0 for this failure because the queue script read `0` after a `Thu 17 Dec 09:34:31 GMT 2026` substitution; CI's system-build caught it. The race check takes the reference daemon on x86_64 only (Codex's PR review).
- Step 2: the overlay is the flake output `overlays.gnome-keyring` (pkgs/gnome-keyring-overlay.nix) and `pkgsFor` applies it too. NixOS test nodes take `pkgs` read-only, so under the step as planned `checks.greetd` booted nixpkgs' unpatched daemon and every VM check printed the warning. The warning now fires only when the read-only `pkgs`' keyring lacks the patch, and names the overlay to apply.
- Step 3 also adds the coexistence fixture `keyring-own-patch` (tests/coexistence/), from Codex's diff review; `files:` lists both files.

## Evidence

- 1: pkgs/gnome-keyring-property-race.patch
- 1: `repro.sh` (one client: departure signal, then read Locked) on nixpkgs' 50.0 → died at reads 10, 105, 150, 46; patched build → survived 300 reads, three runs
- 1 red: `repro.sh` on nixpkgs' gnome-keyring 50.0 → NoReply: Message recipient disconnected from message bus without replying
- 2: `nix eval .#nixosConfigurations.reference.config.security.wrappers.gnome-keyring-daemon.source` → the patched build (its drv names gnome-keyring-property-race)
- 2: `ro.sh` (eval-config, readOnlyPkgs, nixarchy enabled) → { keyringIsNixpkgs = true; warned = true; wrapper = true; }
- 2 red: `ro.sh` with the readOnlyPkgs guard removed → error: nixpkgs.overlays is set to read-only
- 3: `nix build .#checks.x86_64-linux.gnome-keyring-race` → the keyring answered all 1000 reads (twice, the second with --rebuild)
- 3 red: the same check handed nixpkgs' daemon → FAIL: read 11 of 1000 killed the keyring; second run: read 42 of 1000
- 3: `options-shards`, `overlay-opt-in`, `stable-eval` → built
- 4: `nix fmt -- --ci`, statix, deadnix → 0
- 3: `coex.sh` (fixture keyring-own-patch: a user's overlay, placed first, adds a patch with patchFlags -p0) → { flags = [ "-p0" ]; ours = true; own = true; }
- 3 red: `coex.sh` with nixarchy's overlay setting patchFlags (the first design) → flags = [ "-p1" "--fuzz=0" ], the user's -p0 lost
- 2: `ro.sh` after the deviation → plain readOnly pkgs { patchedDaemon = false; warned = true; }, with overlays.gnome-keyring applied { patchedDaemon = true; warned = false; }
- 2: greetd's derivation → its gnome-keyring drv carries gnome-keyring-property-race; a VM check's evaluation prints the #2319 warning 0 times (it printed it four times before the deviation)
- O1: `checks.gnome-keyring-race` → green on the shipped daemon, red on nixpkgs'
- O2: `o2.sh` → { off = 0; offKeyringIsNixpkgs = true; on = 1; }

- 3: `nix build .#checks.x86_64-linux.coexistence` → keyring-own-patch: ok (rc 0, status taken before any other command)
- 3 red: the same with the overlay setting patchFlags = [ "-p1" ] → keyring-own-patch: FAIL the user's own setting did not stand (rc 1)
- 3: `nix eval .#checks.aarch64-linux.gnome-keyring-race.drvPath` → an aarch64 gnome-keyring, not the x86_64 reference daemon

## Review triage

- codex-plan r1: 3 findings
- codex-plan r1 F1 [blocker] O1 promised a patched daemon that readOnlyPkgs machines cannot get => fixed (O1 excludes them; a warning says so, and a readOnlyPkgs eval proves both)
- codex-plan r1 F2 the red proof counted any D-Bus error as the crash => fixed (the probe asks the bus whether the daemon is gone and says "killed the keyring" only then)
- codex-plan r1 F3 overriding patchFlags drops the flags of a user's own patches => fixed (the patch runs in postPatch; patchFlags is untouched)
- codex-diff r1: 3 findings
- codex-diff r1 F1 the check runs the x86_64 reference daemon in every system's checks => rejected: hyprland-xwayland-fd and reference-toplevel take the same x86_64 reference system in the same eachSystem set, and CI builds x86_64 only
- codex-diff r1 F2 nothing exercises a user's own gnome-keyring patch beside ours => fixed (coexistence fixture keyring-own-patch, red under the patchFlags design)
- codex-diff r1 F3 O1 names checks.greetd but no greetd result is recorded => fixed (greetd's run is recorded under Evidence before the PR is marked ready)
- codex-pr r1: 1 finding
- codex-pr r1 F1 the race check executes the x86_64 reference daemon on an aarch64 builder => fixed (x86_64 takes the reference daemon, other systems the patched gnome-keyring from pkgsFor); this reverses codex-diff r1 F1's rejection, which wrongly likened it to hyprland-xwayland-fd, a check that only reads source
