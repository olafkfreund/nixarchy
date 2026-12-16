---
status: approved
issue: 2258
intent: intent/2026-12-13-2258-native-session.md
---

# Spec: Edge follows Omarchy's move from uwsm to a native systemd user session

## Design

One carry on `edge-candidate` that moves edge's pin to quattro `3f28435` (or
the newest commit when the carry is cut), and ports everything in that range.
The session change is the core; the other 16 commits are ported as their
patch mismatches and ledger rows require.

### How upstream starts the session now (quattro `2af05b7`, omacom/omarchy#22226)

- `default/wayland-sessions/omarchy.desktop` and `default/splash/login-session`
  run `omarchy-system-session start`.
- `bin/omarchy-system-session start` sources the session environment, imports
  it into the user manager (`systemctl --user import-environment`), and runs
  `systemctl --user start --wait omarchy-hyprland.service`. The other verbs
  are `stop` (logout, which also stops the legacy `wayland-wm@*` units),
  `finalize`, `wait-ready` and `cleanup-env`.
- New user units in `etc/systemd/user/`: `omarchy-hyprland.service`
  (`Type=notify`, `ExecStart=/usr/bin/start-hyprland`, `ExecStartPost` runs
  `wait-ready`, `ExecStopPost` runs `cleanup-env`), `omarchy-session.target`,
  `omarchy-session-shutdown.target`, `app-graphical.slice`, plus drop-ins for
  `app-@autostart.service`, `app-flatpak-.scope` and `omarchy-sleep-lock`.
- `bin/omarchy-launch-app` replaces `uwsm-app`. `default/hypr/helpers.lua`'s
  `o.launch` and every `bin/omarchy-launch-*` / `omarchy-install-*` use it.
- `default/hypr/autostart.lua` calls `omarchy-system-session finalize` in
  place of `dbus-update-activation-environment --systemd --all`.

### What nixarchy does on edge (`nativeSession`)

"On edge" below means `nativeSession`, which is true when the pinned tree ships
`bin/omarchy-system-session`. It is not `isEdge`: `pkgs/omarchy/is-quattro.nix`
is true for main's 4.6.1 tag and for edge's previous pin `6d7e7ea` too
(evaluated: `[ true true true ]`), and the edge workflow's fallback builds
that previous pin. `nativeSession` gives `[ false false true ]` for main,
`6d7e7ea` and `3f28435`.

1. **Session entry point.** `omarchySessionLauncher` (`modules/nixos.nix`,
   used by the `wayland-sessions` entry and by `greetd.nix`) stays the single
   entry point. On edge it exports `OMARCHY_PATH` and execs
   `${cfg.package}/bin/omarchy-system-session start`. On main it is unchanged
   (`uwsm start … start-hyprland -- --config …`).

2. **User units come from the package, verbatim, from an explicit manifest.**
   The omarchy package installs only the session files #22226 added (named in
   the plan, each checked against upstream at the pinned SHA) under
   `$out/lib/systemd/user`. It does not copy the whole `etc/systemd/user/`:
   main's tree already holds `app-models.slice`, `session.slice.d` and other
   policies that `data/etc-overlay.nix` declines, and NixOS applies every
   drop-in directory a package ships. The files are installed with `/usr/bin/` and `/bin/bash` rewritten to store
   paths in the sourced `pkgs/omarchy/quattro-script-ports.sh` (the install
   phase has 513 bytes of budget; a sourced file costs nothing). The module
   adds the package to `systemd.packages` on edge, so the units carry
   upstream's text and follow it on every bump.

3. **nixarchy's store entry point survives.** A Nix drop-in on
   `omarchy-hyprland.service` (`overrideStrategy = "asDropin"`,
   `enableDefaultPath = false`, as the `wayland-wm@` override already has,
   because a generated PATH hid Hyprland at login) resets `ExecStart` with an
   empty entry and then
   `${hyprland}/bin/start-hyprland -- --config ${cfg.package}/share/omarchy/config/hypr/hyprland.lua`,
   which is what the uwsm launcher passes today
   (docs/internals/modules/nixos.md#omarchys-session-launched-from-its-own-hyprland-lu).
   The Hyprland package is the module's `programs.hyprland.package`.

4. **uwsm leaves edge.** `programs.hyprland.withUWSM = !isEdge`. The
   `wayland-wm@` overrides and the keep-shell drop-in apply only on main.
   `uwsm` stays in the tree's runtime inputs only while main needs it
   (`lib.optional (!isEdge)`).

5. **Units nixarchy declares itself follow upstream's edits**
   (`omarchy-sleep-lock`, `omarchy-crash-watch`, fcitx5 and the `app.slice`
   oomd policy, whichever of these the module actually declares;
   `omarchy-tailscale-receive` and `omarchy-migrate-notify` are deliberately
   absent, see modules/AGENTS.md): on edge they take upstream's new `After=`/`PartOf=` lines
   and the `omarchy-sleep-lock` `After=omarchy-hyprland.service` ordering.

6. **The environment.** `omarchy-system-session` reads `SYS_ENV_DIR`
   (`/usr/share/uwsm/env.d`, absent here), and then falls back to
   `$OMARCHY_PATH/default/uwsm/env.d/10-omarchy`, which the launcher's export
   makes resolve. Users' `~/.config/uwsm/env*` files are still read. No change
   is needed; the session check asserts it.

7. **Patches that named `uwsm-app`.** Every substitution in
   `pkgs/omarchy/default.nix` and `quattro-script-ports.sh` that matches
   `uwsm-app -- …` gets a pin-aware form that matches
   `omarchy-launch-app -- …` on edge. That includes the spotify/signal
   `/usr/bin/$binary` rewrite, the browser quoting fix and the file-manager
   launchers in `modules/nixos.nix`. Generated text counts too: the gliff
   menu row in `pkgs/omarchy/default.nix` writes `uwsm-app -- gliff`, and no
   failing substitution will point at it. Ledger rows are derived from what
   the shipped scripts actually need (diff and allowances), not added by
   default; an unchanged upstream script needs no row.

8. **The other 16 commits.** Port each patch mismatch, missing runtime input
   and ledger row the build reports, under the existing rules. Anything that
   needs a decision rather than a port (the TPM2 disk unlock and the
   hibernation swapfile touch system state that NixOS owns) gets a refusal
   or a guidance message in the same style as today's refusals, and is
   listed in the PR.

### Recovering from a broken login

The previous generation stays in the boot menu. Main and stable users are not
on this path. The carry is booted by `checks.session` (VM) before it reaches
edge, and p620 is switched only after edge's `verify` passes.

## Alternatives rejected

- **Keep nixarchy's own launcher, rewritten around the new units.** It would
  duplicate `omarchy-system-session`'s environment import, readiness wait and
  signal-to-shutdown logic, and drift from it at every bump. Upstream's helper
  is portable: its only `/usr` reference has a fallback that already works
  here.
- **Keep uwsm on edge.** Upstream's scripts, Lua helpers and units no longer
  call it. Keeping it means re-patching about 40 launch sites back to
  `uwsm-app`, and diverging from what upstream tests.
- **Declare the new units in Nix.** That is about 90 lines of unit text
  transcribed by hand, which goes stale silently. `systemd.packages` with the
  package's own files keeps the text upstream's, and a drop-in carries the
  one line we need to differ.
- **Separate carries per upstream commit.** The owner decided on one carry
  (intent).

## Risks

- **Login fails on edge machines (p620).** Caught by `checks.session` on the
  edge pin. Recovered by booting the previous generation.
- **The main pin regresses**, because a pin-aware substitution takes the wrong
  branch. The plan's first guard is that `withUWSM` evaluates `true` under
  main's tag. Caught by edge's `main-pin` job (cheap checks), and by running
  `checks.session` in a main-pin scratch tree before the push (§8: main-pin
  does not boot VMs).
- **`systemd.packages` could install policies nixarchy declines.** The
  manifest keeps them out, and a check asserts the installed set equals the
  manifest exactly. A drop-in for a unit the module declares (the sleep-lock
  ordering) is intended; a second base unit for one is not, and the check
  tells the two apart.
- **A switch while logged into the old session.** A running uwsm session
  keeps its units. Logout from the new tree calls
  `omarchy-system-session stop`, which stops `wayland-wm@*` as well, upstream's
  own upgrade path.
- **The install-phase budget.** Substitutions go into the sourced
  `quattro-script-ports.sh`, and `checks.install-phase-budget` runs under both
  pins.
- **Upstream moves again before this lands.** The carry pins one commit;
  later ranges are ordinary follow-ups.

## Verification

- **O1:** the `omarchy-edge` run that publishes the carry ends `success`
  (`prepare`, `main-pin`, `verify`, `publish-promotion`), and edge's
  `flake.nix` names a quattro commit at or past `3f28435`.
- **O2:** `checks.session` on the edge pin asserts:
  - `omarchy-hyprland.service` and `graphical-session.target` are active;
  - no `uwsm` process is running;
  - `systemctl --user show-environment` has `WAYLAND_DISPLAY`, a value that
    only the `default/uwsm/env.d/10-omarchy` fallback sets, and a value from a
    `~/.config/uwsm/env` file the test writes (`OMARCHY_PATH` alone proves
    nothing, because the module exports it independently);
  - a terminal, a browser, the file manager and a web app launched the way the
    menu and keybindings launch them run in `app-graphical.slice`, and the
    generated gliff action names `omarchy-launch-app`;
  - the Hyprland process's command line carries the store
    `--config …/hyprland.lua`.
  Before the fix, the same assertions fail: the package does not build on
  `3f28435`, which is the held run's error.
- **O3:** `checks.session`, `checks.greetd` and the generated cheap checks
  are run in a main-pin scratch tree (main's `flake.nix` pin copies,
  `nix flake update omarchy`), and the uwsm session assertions still hold.
- **O4:** in `checks.session` on edge, first assert both variables are set
  in the user manager, then `omarchy-system logout`, then, querying the same
  lingering user manager: `omarchy-hyprland.service` is inactive, and
  `show-environment` lacks `WAYLAND_DISPLAY` and `HYPRLAND_INSTANCE_SIGNATURE`.
- **O5:** post-merge, on p620: after the switch and before a reboot, Logout
  from the menu ends the uwsm-started session, and the next login is native
  (`systemctl --user is-active omarchy-hyprland.service`). No VM check
  reaches this, because it needs a session started by the previous generation.
  It is recorded as a manual row.
