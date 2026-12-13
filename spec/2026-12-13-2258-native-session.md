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

### What nixarchy does on edge (`isEdge`, from `pkgs/omarchy/is-quattro.nix`)

1. **Session entry point.** `omarchySessionLauncher` (`modules/nixos.nix`,
   used by the `wayland-sessions` entry and by `greetd.nix`) stays the single
   entry point. On edge it exports `OMARCHY_PATH` and execs
   `${cfg.package}/bin/omarchy-system-session start`. On main it is unchanged
   (`uwsm start … start-hyprland -- --config …`).

2. **User units come from the package, verbatim.** The omarchy package
   installs the tree's `etc/systemd/user/*` (units and drop-ins) under
   `$out/lib/systemd/user`, with `/usr/bin/` and `/bin/bash` rewritten to store
   paths in the sourced `pkgs/omarchy/quattro-script-ports.sh` (the install
   phase has 513 bytes of budget; a sourced file costs nothing). The module
   adds the package to `systemd.packages` on edge, so the units carry
   upstream's text and follow it on every bump.

3. **nixarchy's store entry point survives.** A Nix drop-in on
   `omarchy-hyprland.service` (`overrideStrategy = "asDropin"`) resets
   `ExecStart` to
   `${hyprland}/bin/start-hyprland -- --config ${cfg.package}/share/omarchy/config/hypr/hyprland.lua`,
   which is what the uwsm launcher passes today
   (modules/AGENTS.md#omarchys-session-launched-from-its-own-hyprland-lu).
   The Hyprland package is the module's `programs.hyprland.package`.

4. **uwsm leaves edge.** `programs.hyprland.withUWSM = !isEdge`. The
   `wayland-wm@` overrides and the keep-shell drop-in apply only on main.
   `uwsm` stays in the tree's runtime inputs only while main needs it
   (`lib.optional (!isEdge)`).

5. **Units nixarchy declares itself follow upstream's edits**
   (`omarchy-sleep-lock`, `omarchy-crash-watch`, fcitx5, tailscale-receive,
   `app.slice` oomd): on edge they take upstream's new `After=`/`PartOf=` lines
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
   launchers in `modules/nixos.nix`. Ledger rows (`data/bin-ledger.nix`) are
   added for `omarchy-system-session` and `omarchy-launch-app` with
   `edge = "only"`.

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
  branch. Caught by edge's `main-pin` job (cheap checks), and by running
  `checks.session` in a main-pin scratch tree before the push (§8: main-pin
  does not boot VMs).
- **`systemd.packages` also installs units nixarchy declares itself**
  (`omarchy-sleep-lock`, `omarchy-crash-watch`, …). The package's
  `lib/systemd/user` gets only `etc/systemd/user/*`, not
  `default/systemd/user/*`, which nixarchy declares itself, so the two sets do
  not overlap. The plan has a check that asserts the overlap is empty.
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
  - `systemctl --user show-environment` has `WAYLAND_DISPLAY` and `OMARCHY_PATH`;
  - a terminal and a browser launched through `omarchy-launch-app` run in
    `app-graphical.slice`;
  - the Hyprland process's command line carries the store
    `--config …/hyprland.lua`.
  Before the fix, the same assertions fail: the package does not build on
  `3f28435`, which is the held run's error.
- **O3:** `checks.session`, `checks.greetd` and the generated cheap checks
  are run in a main-pin scratch tree (main's `flake.nix` pin copies,
  `nix flake update omarchy`), and the uwsm session assertions still hold.
- **O4:** in `checks.session` on edge, `omarchy-system logout`, then with the
  user manager lingering: `omarchy-hyprland.service` is inactive, and
  `show-environment` lacks `WAYLAND_DISPLAY` and `HYPRLAND_INSTANCE_SIGNATURE`.
- **O5:** post-merge, on p620: after the switch and before a reboot, Logout
  from the menu ends the uwsm-started session, and the next login is native
  (`systemctl --user is-active omarchy-hyprland.service`). No VM check
  reaches this, because it needs a session started by the previous generation.
  It is recorded as a manual row.
