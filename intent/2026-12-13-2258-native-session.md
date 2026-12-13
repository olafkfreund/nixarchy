---
status: draft
issue: 2258
author: olafkfreund
---

# Intent: Edge follows Omarchy's move from uwsm to a native systemd user session

## Problem

Edge is held on quattro `6d7e7ea` (#2258). The next upstream range, up to
`3f28435`, has 17 commits, and the largest replaces uwsm with a native
systemd user session and a scoped app launcher (omacom/omarchy#22226: 92
files, +800/-184). It adds `bin/omarchy-system-session` and
`bin/omarchy-launch-app`, rewrites every `uwsm-app -- …` launch in `bin/`
and in the Hyprland config, and changes the user units, the session desktop
file and the login-session splash.

nixarchy is built around uwsm today:

- `modules/nixos.nix` starts the session itself through
  `uwsm start -N Omarchy -D Hyprland -- start-hyprland` (the
  `omarchySessionLauncher`), sets `programs.hyprland.withUWSM = true`, and
  carries `wayland-wm@` unit overrides for uwsm's instance name.
- `pkgs/omarchy/default.nix` and `pkgs/omarchy/quattro-script-ports.sh`
  patch `uwsm-app -- …` lines, and `uwsm` is a runtime input of the tree.
- About ten checks name uwsm.

The first patch to stop matching was `omarchy-launch-spotify`'s
`uwsm-app -- /usr/bin/spotify`, so edge's `prepare` failed on the package
build and 211 checks were not reached. That is only the first of the
mismatches. Until this is done, edge users get none of the upstream fixes in
this range, and the gap grows with each upstream commit.

The other 16 commits (the hibernation swapfile, the TPM SSH agent and the
TPM2 disk-unlock command, the oomd and transparent hugepage tuning, the
battery charge limit, USB-C power detection, translations, and Folio
archives) may also need porting. That is unknown until the tree builds.

## Proposed outcome

- **O1.** Edge promotes a quattro commit at or past `3f28435`: an
  `omarchy-edge` run on `main` ends `success`, with `verify` (the VM checks)
  and `main-pin` green, and #2258 closes.
- **O2.** On the edge pin, a fresh login reaches a working Hyprland session
  started the way upstream now starts it, without uwsm. `checks.session`
  boots it, and apps launched from the menu and keybindings (terminal,
  browser, file manager, a web app) open.
- **O3.** On main's tag pin (v4.6.1, still uwsm), nothing changes: the
  session, launchers and every check behave as today.
- **O4.** Logging out of the edge session ends the session cleanly. A user
  manager that lingers keeps no stale session variables, which upstream
  added clean-up for.
- **O5.** An existing edge machine that switches to the new generation while
  logged into a uwsm-started session can still log out. A reboot or a fresh
  login lands in the native session.

## Affected users and systems

- Everyone on the edge channel, including p620, and the edge CI (`prepare`,
  `main-pin`, `verify`).
- `modules/nixos.nix` (session launcher, `programs.hyprland`, the user unit
  overrides), `pkgs/omarchy/default.nix`,
  `pkgs/omarchy/quattro-script-ports.sh`, the ledgers in `data/`, and the
  checks that name uwsm.
- Main-pin users are affected only if O3 fails.

## Constraints

- The edge carry goes on `edge-candidate`, pins the new quattro commit in
  both copies in `flake.nix` plus `flake.lock`, and is checked under both
  pins before it is pushed (AGENTS.md §8).
- Whatever depends on the session mechanism has to be pin-aware: main keeps
  uwsm until main moves to a quattro tag.
- Mode A: a configuration with `programs.nixarchy.enable = false` is
  untouched.
- A p620 switch kills installs in flight. VM checks run only when no
  self-hosted runner is busy (§6).
- The session start is login-critical: a mistake here leaves a machine at
  the greeter. The spec has to say how a broken login is recovered from.

## Open questions

- Should the session launcher follow upstream's `omarchy-system-session`
  exactly on edge, or keep nixarchy's own launcher, rewritten for the native
  session? (Spec compares both.)
- Should the other 16 upstream commits land in this carry, or in separate
  carries? The first failures will show how much they need. Recommendation:
  one carry, so that edge moves once.
