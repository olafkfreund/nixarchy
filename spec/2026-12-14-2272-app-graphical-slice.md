---
status: approved
issue: 2272
intent: intent/2026-12-14-2272-app-graphical-slice.md
---

# Spec: a host that enables uwsm builds again on edge

## Design

The omarchy package keeps upstream's `app-graphical.slice`, byte for byte,
and stops installing it as a unit itself. The module decides where the file
goes, depending on whether the host's own configuration runs uwsm.

1. **Package** (`pkgs/omarchy/quattro-script-ports.sh`, the session-manifest
   loop). `app-graphical.slice` leaves the loop that installs into
   `$out/lib/systemd/user`. It is installed at
   `$out/share/omarchy/systemd/user/app-graphical.slice` instead, after the
   same `/usr` and `/bin/bash` rewrite (the slice has neither today). The six
   other manifest units are unchanged. A file outside `lib/systemd/user` is
   not read by `systemd.packages`, so the package alone can no longer collide
   with anything.

2. **Module** (`modules/nixos.nix`, `systemd.packages` at about line 2229).
   Next to `cfg.package`, under `nativeSession`, add one small derivation.
   It links the package's slice to one of two names:
   - **No uwsm** (`config.programs.uwsm.enable` false): the file goes to
     `lib/systemd/user/app-graphical.slice`. That is today's unit, with the
     same content (O3).
   - **uwsm on**: the file goes to
     `lib/systemd/user/app-graphical.slice.d/10-omarchy.conf`, a drop-in on
     uwsm's own slice. The drop-in adds
     `Conflicts=`/`Before=omarchy-session-shutdown.target` to uwsm's
     `wayland-session-shutdown.target` lines, because dependency settings
     accumulate across drop-ins. Description, `PartOf=` and `After=` are the
     same in both files, so repeating them changes nothing. The slice then
     stops at logout from either session (O2).

   NixOS merges a `*.d` directory from several packages with `lndir`, so the
   drop-in cannot collide with a file (O1).

   `programs.uwsm.enable` is the test because it is how uwsm reaches
   `systemd.packages`: nixpkgs' uwsm module adds `cfg.package` there, and
   Hyprland's `withUWSM` turns that module on.

3. **Ledger and checks.**
   - The `data/etc-overlay.nix` row for `systemd/user/app-graphical.slice`
     says how the slice is now installed.
   - `checks.session-units` drops the slice from the package's
     `lib/systemd/user` manifest. It asserts the file is at the new
     `share/` path, with no `/usr` and no `/bin/bash`.
   - `checks.coexistence` (O4) gains the merged user-unit directory as a
     build input: `environment.etc."systemd/user".source` for the
     `hyprland-own-uwsm` fixture and for the reference config. This follows
     its existing pattern of naming `system.path` as an input, so the
     collision now fails the check's build. The shell then asserts on both:
     - **with uwsm:** `app-graphical.slice` is uwsm's file, and
       `app-graphical.slice.d/10-omarchy.conf` is a link to upstream's slice,
       byte for byte;
     - **reference:** `app-graphical.slice` is a link to upstream's slice,
       byte for byte, and no `app-graphical.slice.d` exists.

     Both assertions run only when `nativeSession` holds. Under main's tag
     pin nixarchy turns uwsm on itself (`withUWSM = true`,
     `modules/nixos.nix:1411`). So both configurations carry uwsm's slice
     and no omarchy drop-in, and the check asserts exactly that (§8).
     `generated-checks.sh` leaves `coexistence` out, because the `system` job
     claims it. So it is built by name on the main-pin tree too.

4. **AGENTS.md.** One line goes in `tests/AGENTS.md`, under the coexistence
   check: a fixture that only evaluates cannot see two packages shipping one
   unit name, so a fixture about merged files builds the merged derivation.

## Alternatives rejected

- **Ship only a drop-in in the package, and declare the base slice in Nix
  when uwsm is off.** This splits upstream's file into hand-written halves
  that drift at the next quattro bump. The chosen design moves the file
  without editing it.
- **Turn uwsm off, or `mkForce` `programs.uwsm.enable`.** The user asked for
  it (intent constraint), and their own session may need it.
- **Leave the slice to uwsm on every host and drop omarchy's.** A host
  without uwsm would then have no slice at all, and apps launched by
  `omarchy-launch-app` would start in a slice with no stop rule.
- **Detect uwsm by looking for its package in `systemd.packages`.** That
  needs import-from-derivation or string matching on store paths.
  `programs.uwsm.enable` is the module's own switch.
- **`systemd.user.slices."app-graphical"` with `overrideStrategy`.** NixOS
  generates its own unit text, so upstream's file would be written out by
  hand again: the same drift as the first alternative.

## Risks

- A host that adds uwsm to `systemd.packages` by hand, without
  `programs.uwsm.enable`, still collides. It fails loudly at build time, as
  it does today; it is not a silent break. The ledger reason says so.
- A future quattro that changes the slice's `PartOf=`/`After=` would apply
  them to uwsm's slice on uwsm hosts through the drop-in. That is upstream's
  intent for its own session, so we accept it.
- Main is untouched: `nativeSession` is false under the tag pin, and every
  change sits behind it.
- Hosts affected: p620 and razer (uwsm on, edge); every other edge host
  rebuilds the same slice it has today.

## Verification

- O1: `checks.coexistence` builds the `hyprland-own-uwsm` fixture's
  user-unit directory, so it fails with `ln: … File exists` on today's edge
  (red proof) and passes with the fix. Before the carry is pushed, the
  p620 and razer system toplevels build with the `nixarchy` input
  overridden to the branch.
- O2:
  - Statically, `checks.coexistence` asserts the drop-in names
    `omarchy-session-shutdown.target` beside uwsm's slice.
  - At runtime on p620 after deploy:
    `systemctl --user show app-graphical.slice -p Conflicts -p Before`
    shows both `omarchy-session-shutdown.target` and
    `wayland-session-shutdown.target` in `Conflicts` and in `Before`.
- O3:
  - `checks.coexistence` asserts the reference config's
    `app-graphical.slice` is upstream's file byte for byte (`cmp`), with
    no drop-in directory.
  - `checks.session-units` passes.
  - The generated tier on both pins.
- O4: the red proof for O1. A second red proof: install the slice back into
  `lib/systemd/user` from the package, and the check fails again.
- O5: `just update-commit-deploy p620 nixarchy` and the same for razer, after
  edge publishes, then the O2 runtime command on p620.
