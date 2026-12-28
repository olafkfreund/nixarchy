---
status: approved
issue: 2394
tiers:
  1: "light: one expression and one sentence of documentation, with an existing check"
  2: "light: deletes unused dependencies from one package file, with an existing check"
reviewers:
  - "codex (diff): agent-team diff review"
files:
  - plan/2026-12-28-2394-keyring-daemon-path.md
  - flake.nix
  - docs/internals/modules/nixos.md
  - pkgs/apps/omarchy-screensaver.nix
dependencies: []
---

# Plan: the keyring check works with the new nixpkgs, and the screensaver drops two unused libraries

## Why

The nixpkgs update in #2437 cannot pass. `checks.gnome-keyring-race` reads the daemon's path from
`security.wrappers.gnome-keyring-daemon`, and nixpkgs commit 2675b28d6d removed that wrapper. In run
52246513757 the check fails to evaluate: `attribute 'gnome-keyring-daemon' missing`.

The other cause of that run's failures, `devenv` 2.4.0, is fixed in nixpkgs and arrives with the next channel
update. This one would still be there.

Separately, `omarchy-screensaver` 1.4.0 carries its own font and no longer uses fontconfig or libxkbcommon. The
nightly updater bumps the version, but it leaves our `fc-match` wrapper, both libraries and a comment that
is no longer true.

## Proposed outcome

- **O1.** `gnome-keyring-race` runs the reference system's patched daemon with the nixpkgs on `main` and with the one in #2437.
- **O2.** `omarchy-screensaver` 1.4.0 is built without fontconfig and libxkbcommon, and starts.

## Design

On x86_64 the check takes the daemon from the `gnome-keyring` in the reference system's `services.dbus.packages`,
the package D-Bus starts it from. If none is there, evaluation stops with a message that says so.
With the nixpkgs on `main` this is the same store path as the wrapper's source, so the check still tests what ships.

Rejected: `pkgsFor.gnome-keyring` on x86_64 as well. That always carries our patch, so the check would pass even
if the patch stopped reaching the system (#2319).

In `omarchy-screensaver.nix`, `libxkbcommon`, `fontconfig`, `makeWrapper` and `postFixup` go. `wayland` and
`pkg-config` go too if 1.4.0 builds and links without them.

Risk: none for users from step 1, where only a check and an internal page change. Step 2 changes how the
screensaver is packaged; a font lookup left in 1.4.0 would show as missing text, which the run in O2 would show.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 `gnome-keyring-race` runs the reference system's patched daemon with both nixpkgs versions | the check builds in both trees, and fails when the module stops applying the patch | pre-merge |
| O2 `omarchy-screensaver` 1.4.0 is built without the two libraries, and starts | the package builds, its closure has neither, and the program runs in a headless Wayland session | pre-merge |

## Steps

1. `flake.nix:2611`: replace the wrapper's `source` with the D-Bus package's `bin/gnome-keyring-daemon`. `docs/internals/modules/nixos.md:128-129`: the sentence that counts four places and names the setuid wrapper no longer does. → verify by `nix build .#checks.x86_64-linux.gnome-keyring-race`
   Deps: none
   Traps: AGENTS.md §1: prove it fails without the patch, by dropping the overlay in `modules/nixos.nix:1179`. Keep the page's anchor, code points to it.
   Skills: none
2. `pkgs/apps/omarchy-screensaver.nix`: once `main` has 1.4.0, remove the two libraries, the wrapper and its comment. → verify by `nix build .#omarchy-screensaver`, `nix path-info -r`, and a run under a headless compositor
   Deps: none
   Traps: keep the install path, `postInstall`'s comment says why.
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

- 1: `nix build .#checks.x86_64-linux.gnome-keyring-race` → rc 0
- 1: 4bfe8af1
- 1 red: `the same check with nixpkgs 08188e72 and the module's overlay dropped` → rc 1, FAIL: read 58 of 1000 killed the keyring: Message recipient disconnected from message bus
- 2: `nix build .#omarchy-screensaver` → rc 0, omarchy-screensaver-1.4.0
- 2: feed1ae6
- O1: `gnome-keyring-race with nixpkgs 08188e72` → rc 0, the keyring answered all 1000 reads
- O1: `gnome-keyring-race with the nixpkgs on main` → rc 0
- O2: `nix path-info -r on the package` → only glibc, gcc-lib, libgcc, libidn2 and libunistring; no fontconfig, no libxkbcommon
- O2: `the program under headless sway for 9 s` → starts, maps its overlay and keeps running. It draws one frame and stops there; the package on main does the same, so the headless output is the cause
- O2: `cmp of the program inside main's wrapper and the new one` → byte-identical; the source embeds its font with include_bytes and has no font lookup

## Review triage

- codex-diff r1: 0 findings
