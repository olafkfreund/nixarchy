---
status: approved
issue: 2258
spec: spec/2026-12-13-2258-native-session.md
tiers:
  1: "light — the pin moves in flake.nix (two copies) and flake.lock; checked by nix eval and review-pins"
  2: "heavy — the vendored tree has to build on the new pin across about 40 changed launch sites and 16 more upstream commits; login-critical"
  3: "heavy — installs the user units the session starts from; no reliable check exists yet, so step 3 writes one"
  4: "heavy — the session launcher and uwsm wiring in modules/nixos.nix; a mistake leaves machines at the greeter"
  5: "heavy — the session VM check is the only proof of O2 and O4"
  6: "standard — runs the checks under both pins; no code of its own"
  7: "heavy — publishes to edge, which p620 and edge users follow"
reviewers:
  - "codex (plan): plan reviewer for a Claude-managed plan (agent-team on); read-only"
  - "codex (diff): diff reviewer from a provider other than the implementer (Claude); read-only"
files:
  - flake.nix                                  # step 1: the omarchy url and omarchyVersion
  - flake.lock                                 # step 1
  - pkgs/omarchy/default.nix                   # step 2: pin-aware substitutions, runtime inputs
  - pkgs/omarchy/quattro-script-ports.sh       # steps 2-3: edge ports and the unit install
  - pkgs/omarchy/*.sh                          # step 2: other sourced port files, if a mismatch lands there
  - data/bin-ledger.nix                        # step 2: rows for new and changed scripts
  - data/*.nix                                 # step 2: other ledgers the build or checks name
  - modules/nixos.nix                          # step 4
  - modules/greetd.nix                         # step 4: only if the launcher's call site changes
  - modules/AGENTS.md                          # step 4: the session section
  - pkgs/AGENTS.md                             # steps 2-3: the unit install
  - tests/session.nix                          # step 5
  - tests/session-units.nix                    # step 3: new check
  - tests/*.nix                                # step 5: the nine checks that name uwsm, made pin-aware
  - tests/coexistence/default.nix              # step 5
  - README.md                                  # readme-counts.sh --fix, if counts move
  - docs/manual/**                             # same
  - plan/2026-12-13-2258-native-session.md
dependencies:
  - flake.lock                                 # the quattro pin moves
---

# Plan: Edge follows Omarchy's move from uwsm to a native systemd user session

Approved decisions (spec):

- **One carry** on `edge-candidate` moves edge from quattro `6d7e7ea` to
  `3f28435` (or the newest commit when the carry is cut), and ports the whole
  range of 17 commits.
- **On edge**, `omarchySessionLauncher` (`modules/nixos.nix`) execs
  `${cfg.package}/bin/omarchy-system-session start` with `OMARCHY_PATH`
  exported. On main it is unchanged (uwsm).
- **Units, from an explicit manifest.** Only the session files #22226 added go
  into the package's `lib/systemd/user`: `omarchy-hyprland.service`,
  `omarchy-session.target`, `omarchy-session-shutdown.target`,
  `app-graphical.slice`, `omarchy-sleep-lock.service.d/10-omarchy-session.conf`,
  `app-@autostart.service.d/10-omarchy.conf` and
  `app-flatpak-.scope.d/10-omarchy.conf`. Never the whole `etc/systemd/user/`:
  main's tree already holds `app-models.slice`, `session.slice.d` and other
  policies `data/etc-overlay.nix` declines. `/usr/bin/` and the `/bin/bash`
  executable token are rewritten in the sourced `quattro-script-ports.sh`, and
  the package is in `systemd.packages` on edge.
- **The store entry point.** A Nix drop-in on `omarchy-hyprland.service`
  (`overrideStrategy = "asDropin"`, `enableDefaultPath = false`,
  `serviceConfig.ExecStart = [ "" <command> ]`) resets `ExecStart` to
  `${programs.hyprland.package}/bin/start-hyprland -- --config ${cfg.package}/share/omarchy/config/hypr/hyprland.lua`.
- **uwsm on main only:** `withUWSM = !nativeSession`, the `wayland-wm@` overrides,
  and the `uwsm` runtime input.
- **Units nixarchy declares itself** take upstream's new ordering on edge.
  `omarchy-tailscale-receive` and `omarchy-migrate-notify` stay absent
  (modules/AGENTS.md).
- **Substitutions** that match `uwsm-app -- …` become pin-aware
  (`omarchy-launch-app -- …` on edge), and so does generated text such as the
  gliff menu row. Ledger rows follow what shipped scripts need, not a default.
- **The 16 other commits** are ported as the build reports; system-state
  changes NixOS owns (TPM2 unlock, hibernation swapfile) get refusals or
  guidance messages.
- **The switch is `nativeSession`, not `isEdge`.** `pkgs/omarchy/is-quattro.nix`
  is true for main's 4.6.x tag as well (AGENTS.md §8, #2226), so keying uwsm
  on it would remove uwsm from main. The module uses
  `nativeSession = builtins.pathExists "${cfg.package.src or inputs.omarchy}/bin/omarchy-system-session"`
  (the same `pathExists` pattern `modules/nixos.nix` already uses at about
  line 1873), and the package's shell ports test for that file.
- **Recovery** is the previous boot generation. p620 is switched only after
  edge's `verify` passes.

Work happens in a carry branch from `origin/edge`
(`carry/2258-native-session`, in `/mnt/data/vmtest/wt-2258-carry`). The
artifacts live on `fix/2258-native-session` against `main`. The main PR says
`Refs #2258`, because O1 and O5 are proven after the carry publishes.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 edge promotes a quattro commit at or past 3f28435 and #2258 closes | the omarchy-edge run for the carry ends success; edge flake.nix names the commit | post-merge |
| O2 an edge login reaches a working Hyprland session without uwsm, and apps open | checks.session on the edge pin, with the step 5 assertions | pre-merge |
| O3 main's tag pin is unchanged | checks.session, checks.greetd and the generated checks in a main-pin scratch tree | pre-merge |
| O4 logout ends the session and leaves no stale session variables | checks.session on edge: the logout subtest | pre-merge |
| O5 a machine switched inside a uwsm session can still log out, and the next login is native | manual on p620 after the deploy | post-merge |

## Steps

1. `flake.nix` (the `omarchy` input `url`, `omarchyVersion`) and `flake.lock` in the carry branch: pin quattro `3f28435` (or the newest commit, recorded in the Evidence) → verify by `nix eval --raw .#packages.x86_64-linux.omarchy.version` printing `edge-<date>-<sha>`, `jq -r .nodes.omarchy.locked.rev flake.lock` equal to the selected full SHA (review-pins checks only the kind), and `checks.review-pins` passing.
   Deps: none
   Traps: §8, a carry that classifies a new quattro commit pins it in both copies plus the lock; §5, flake sees only tracked files (`git add`).
   Skills: none

2. `pkgs/omarchy/default.nix`, `pkgs/omarchy/quattro-script-ports.sh`, `data/*.nix`: build `.#omarchy` on the edge pin and fix each failure in turn. Each `uwsm-app` substitution becomes pin-aware (a `[ -f "$tree/bin/omarchy-system-session" ]` or `grep -q` guard in the sourced file, as the browser-quoting port does). The gliff row (`pkgs/omarchy/default.nix` about line 351, `uwsm-app -- gliff`) is generated text no substitution failure points at: make it pin-aware too. Add `data/bin-ledger.nix` rows only where a shipped script needs one (`check-bin-ledger.py` rejects a row for an unchanged upstream script without an allowance). Move `tests/stale-scripts.nix`'s fixture with the port: it stubs only `uwsm-app`, so on edge it also stubs `omarchy-launch-app` and reads that log. Add runtime inputs the new scripts call (`hyprctl`, `jq`, `systemd-run`, `dbus-update-activation-environment` are checked against the tree's list). The TPM2 and hibernation scripts get refusals in the existing style. `uwsm` stays a runtime input only when `!nativeSession` → verify by `nix build .#omarchy` exiting 0 on the edge pin, then `checks.bin-ledger`, `checks.install-phase-budget`, `checks.stale-scripts`, `checks.omarchy-package-ledger` and `checks.quattro-boot-refusals` passing.
   Deps: 1
   Traps: §6, the package tier needs `vm-host-free.sh` to print free for both sides and no p620 system build running; the install phase has about 500 bytes of headroom on edge, so new code goes in the sourced file; `--replace-fail` only, never `--replace-quiet`; §1, each new substitution is proven to have applied (grep the output).
   Skills: none

3. `pkgs/omarchy/quattro-script-ports.sh` and the new `tests/session-units.nix` (wired in `flake.nix` checks): when the tree has `bin/omarchy-system-session`, install the seven manifest files (summary above) to `$out/lib/systemd/user`, failing if one is missing, and rewrite `/usr/bin/` and the `/bin/bash` executable token to store paths. The check asserts that, on edge: the installed set under `lib/systemd/user` equals the manifest exactly; no file names `/usr/`, and none has `/bin/bash` as a word that is not a store path; and no installed base unit shares a name with a unit `modules/nixos.nix` declares (a drop-in directory for one, such as `omarchy-sleep-lock.service.d`, is allowed). On main it asserts that `lib/systemd/user` is absent, which also proves `app-models.slice` and `session.slice.d` stay out → verify by `nix build .#checks.x86_64-linux.session-units` passing, and failing with the rewrite removed, and failing with the manifest replaced by a whole-directory copy (two red proofs).
   Deps: 2
   Traps: §1, prove the check fails; §5, a new file must be `git add`ed before evaluation.
   Skills: none

4. `modules/nixos.nix` (`omarchySessionLauncher` at about line 216; `programs.hyprland` at about line 1391; `systemd.user.services` at about line 2367; the user units at about line 2387) and `modules/AGENTS.md`:
   In this step, "on edge" means `nativeSession`, never `isEdge`.
   - add `nativeSession` next to `isEdge` (about line 125);
   - on edge, the launcher execs `omarchy-system-session start`;
   - `systemd.packages = lib.optional nativeSession cfg.package`;
   - an `omarchy-hyprland` drop-in: `overrideStrategy = "asDropin"`, `enableDefaultPath = false`, `serviceConfig.ExecStart = [ "" "<store start-hyprland> -- --config <store hyprland.lua>" ]`, with `OMARCHY_PATH` still `cfg.tree` and the config under `cfg.package`, as the launcher has them now;
   - `withUWSM = !nativeSession`;
   - the `wayland-wm@` override applies only when `!nativeSession`;
   - `omarchy-sleep-lock` gets `after = [ "omarchy-hyprland.service" ]` on edge;
   - the other units the module declares itself match upstream's new `After=`/`PartOf=` on edge (not tailscale-receive or migrate-notify, which are deliberately absent);
   - the file-manager launchers use `omarchy-launch-app` on edge.
   Then update the AGENTS section on the session launcher → verify by `nix eval` of `programs.hyprland.withUWSM` on main's tag pin printing `true` (red: `!isEdge` prints `false` there), and by `checks.options-system`, `checks.options-home`, `checks.why-pointers` and `nix eval` of `vm-toplevel` passing under the edge pin; the effective unit (`systemctl --user cat omarchy-hyprland.service` in step 5's VM) shows the empty `ExecStart=` followed by the store command, and no `PATH=` line from the drop-in.
   Deps: 3
   Traps: §7, priorities (plain assignment on lists, `mkDefault` on scalars); Mode A, nothing outside `cfg.enable`; §14, `withUWSM` is an option users set, so use `mkDefault`.
   Skills: nixos-standards

5. `tests/session.nix`, and the remaining checks that name uwsm (`coexist`, `greetd`, `launch-browser-self-call`, `language-edge`, `menu-guidance`, `omarchy-system`, `webapp-browser`, `coexistence/default.nix`; `stale-scripts` moved to step 2), made pin-aware. Edge session assertions:
   - `omarchy-hyprland.service` and `graphical-session.target` are active;
   - `pgrep -x uwsm` finds nothing;
   - `show-environment` has `WAYLAND_DISPLAY`, a variable only `default/uwsm/env.d/10-omarchy` sets (the fallback ran), and a variable from a `~/.config/uwsm/env` the test writes first (user overrides ran); `OMARCHY_PATH` alone proves nothing, because the module exports it independently;
   - a terminal, a browser, the file manager and a web app, each launched the way its menu entry or keybinding launches it, run in `app-graphical.slice`, and the generated gliff action names `omarchy-launch-app`;
   - Hyprland's `/proc/<pid>/cmdline` has the store `--config`;
   - with linger enabled, first assert `WAYLAND_DISPLAY` and `HYPRLAND_INSTANCE_SIGNATURE` are set in the user manager; after `omarchy-system logout`, the same user manager (same `systemctl --user` instance, checked by its PID) shows the service inactive and both variables unset.

   Main-pin assertions stay as they are → verify by `checks.session` passing on the edge pin, and the red proof: the same subtests run with step 4's launcher change reverted fail.
   Deps: 4
   Traps: §6, VM checks only when no self-hosted runner is busy, at most two; §1, the red proof; §13, read job conclusions, not the summary column.
   Skills: none

6. Run the checks under both pins (no code changes):
   - **Edge carry tree:** every target `generated-checks.sh` prints, plus `session`, `greetd`, `session-units`, `install-phase-budget`, `coexist` and `coexistence` (the last two are excluded from the generated list and step 5 changes them).
   - **Main-pin scratch tree** (`git worktree add --detach`; copy both pin copies from `origin/main`'s `flake.nix`; `nix flake update omarchy`; commit the scratch pin, because targets that read `self.rev` refuse a dirty tree, as the main-pin workflow does): the generated checks, `session`, `greetd`, `session-units`, `coexist` and `coexistence`.

   → verify by every build exiting 0, recorded in the Evidence.
   Deps: 5
   Traps: §8, check the carry under both pins locally, because main-pin CI boots no VM; §5, a `cp -a` worktree shares its index, so use `worktree add --detach`.
   Skills: none

7. Push the carry to `edge-candidate` and dispatch `omarchy-edge.yml` with `from_candidate=true` → verify by the run ending `success` with `verify` and `publish-promotion` green, and `origin/edge`'s `flake.nix` naming the new commit (O1).
   Deps: 6
   Traps: §8, check `gh run list -w omarchy-edge.yml -L 1` first, and do not dispatch over a running edge run; a diverged carry stops the run; force-push is not allowed, so if `edge-candidate` has moved, rebase on it and push normally.
   Skills: none

## Post-merge

1. Check that no runner is busy, announce on the bus, then deploy p620 (`just update-commit-deploy p620 nixarchy`).
2. O5 on p620: before a reboot, Logout from the menu ends the uwsm-started session; after the next login, `systemctl --user is-active omarchy-hyprland.service` prints `active` and `pgrep -x uwsm` prints nothing. Tick O5 on #2258, then close it with O1.

## Tests

- Step 2: `nix build .#omarchy` → exit 0 on the edge pin.
- Step 3: `nix build .#checks.x86_64-linux.session-units` → passes; with the rewrite removed it fails, naming `/usr/bin/start-hyprland`.
- Step 5: `nix build .#checks.x86_64-linux.session` (edge) → passes; with the launcher change reverted it fails.
- Step 6: the generated checks plus `session` and `greetd`, under both pins → all exit 0.

## Rollback

- Before publishing: reset `edge-candidate` to `origin/edge`, by a new commit, not a force-push.
- After publishing: revert the carry commit on `edge-candidate` and dispatch, and edge returns to `6d7e7ea`. On a machine, boot the previous generation.

## Deviations

- Step 1: pinned quattro `02e7623` (18 commits past `6d7e7ea`), the newest when the carry was cut, as the step allows.
- Step 4: `withUWSM = !nativeSession` keeps the plain assignment it had, not `mkDefault`. A user setting `withUWSM = false` on a uwsm pin should still conflict, not silently break the session.
- Spec item 8 (hibernation): `omarchy-hibernation-setup` and `-remove` stay vendored unchanged, as their ledger rows already decided; quattro added a `systemctl enable` of a unit that is not installed here, so only their `allow` grows (`systemctl-system`). No refusal was added.
- Step 2, found by `checks.mise-free`: `patch` leaves a `.orig` backup for every hunk applied at an offset. Five shipped on this pin, four of them already on edge's `6d7e7ea` build. `postFixup` now deletes them; the install phase is untouched.
- Step 2, found by the generated checks: ports beyond the session that this range needed, namely `app.slice`'s `ManagedOOMSwap=kill`, now read from the pinned file; `mise-free`'s ssh PATH order; the `1797182527` migration row; `menu-actions` rows for `omarchy-system-session`; and etc-overlay rows, with `removedByNativeSession` for the keep-shell drop-in.
- Step 4, found by `checks.greetd`: uwsm's NixOS module was what added `/share/wayland-sessions` to `environment.pathsToLink`, so with `withUWSM = false` greeters lost the Omarchy session. `modules/nixos.nix` now links it itself whenever `session` is on.
- Step 4, found by `checks.coexist` on edge: SDDM starts the session launcher with no system `PATH`, and Omarchy's scripts are unwrapped, so `omarchy-system-session` died at `mkdir: command not found`. The native branch of the launcher now prepends `/run/wrappers/bin:/run/current-system/sw/bin`.
- Step 4, found by `checks.greetd` on edge: without uwsm's `hyprland-uwsm.desktop`, SDDM's first session alphabetically is the bare `hyprland.desktop`, which runs Hyprland outside `omarchy-hyprland.service`, so logout never ended it. `services.displayManager.defaultSession` is `mkDefault "omarchy"` when the native session is in force; main's pin is unchanged.
- Step 5: the session check's uwsm `env` override is written through Home Manager, not `systemd.tmpfiles`, which created `~/.config` owned by root; the native subtest finds Hyprland by its unit's cgroup, not by name; the hibernation rows use `pending_allow` for `systemctl-system`, since the 4.6.1 tag does not call it and no upstream file tells the two pins apart. After logout, the subtest waits for `omarchy-hyprland.service` to reach `inactive` or `failed` rather than for `is-active` to fail: `is-active` fails while the unit is still deactivating, before its `ExecStopPost` has run `cleanup-env`, so the first edge run read `WAYLAND_DISPLAY` back mid-stop.
- Codex diff r1, spec item 8: the hibernation rows' deviation (vendor unchanged) rested on a refuted premise. Quattro's `omarchy-hibernation-setup` compares `omarchy-boot-backend`'s stdout with `none`, and the refused helper prints nothing to stdout, so on edge the script ran on into the swap file, `/etc/fstab`, the boot drop-ins and `systemctl enable`. Both commands are now `nix-bin` refusals, as spec item 8 asked (`class = "replace"`, `stub = "true"`). This adds `pkgs/omarchy/nix-bin/omarchy-hibernation-{setup,remove}`, which is outside `files:`.
- Codex diff r1, step 4: `withUWSM` on the native pin is `lib.mkDefault false`, and stays a plain `true` on the uwsm pin, so a host's own uwsm session still merges. `services.displayManager.defaultSession` is set only when nixarchy runs the greeter (`cfg.displayManager`). `omarchy-sleep-lock`'s `partOf` follows upstream per pin (`graphical-session-pre.target` on native). Each has a check: a `hyprland-own-uwsm` fixture in `tests/coexistence/fixtures.nix` (outside `files:`), an assertion on the `greetd-own` fixture, and a `PartOf` comparison in `tests/session-units.nix`.
- Codex diff r1, step 3: the packaged unit's `ExecStartPost`/`ExecStopPost` run the build's store `bash`, not the profile's. `ExecStart` keeps the profile path in the base unit, which the module's drop-in replaces. `checks.session-units` now reads base-unit ownership from the evaluated `systemd.user.services` (`overrideStrategy`), which `flake.nix` passes in from the `vm` configuration, rather than from the source text.
- Codex diff r1, step 5: the native subtest checks each unit with its own `is-active`, reads the compositor's own argv (by executable in the unit's cgroup), verifies each launch by the window it opens and that window's process cgroup, and requires `inactive` with `Result=success` after logout. The passing run before this change listed no terminal scope at all; udiskie's had made up the count.
- Codex diff r1, step 5, found by the per-launch check: Chromium moves its browser process out of `omarchy-launch-app`'s scope into its own `app.slice/app-org.chromium.Chromium-<pid>.scope` (the name xdg-desktop-portal reads an app id from), so the browser and web-app windows are not in `app-graphical.slice`. Upstream ships no drop-in for that scope, and Chromium does the same on Arch, so this is upstream behaviour rather than something the port broke. The subtest accepts that scope for those two launches only; the terminal and the file manager must land in `app-graphical.slice`.

## Evidence

- 1: `jq -r .nodes.omarchy.locked.rev flake.lock` → `02e76235e87652723ee6de22df2f17e2787d2ae7`; `nix eval --raw .#packages.x86_64-linux.omarchy.version` → `edge-20261213-02e7623`; `nix build .#checks.x86_64-linux.review-pins` → exit 0
- 2: `nix build .#omarchy` → exit 0; bin-ledger, omarchy-package-ledger, stale-scripts, install-phase-budget, quattro-boot-refusals, etc-overlay, menu-actions, mise-free, user-migrations-ledger, launch-browser-self-call, webapp-browser, omarchy-system → exit 0
- 2 red: `nix build .#omarchy` on the new pin before the port → `ERROR: pattern uwsm-app\ --\ /usr/bin/spotify doesn't match anything in file …/omarchy-launch-spotify`
- 3: `nix build .#checks.x86_64-linux.session-units` → exit 0 (`session units: 7 files, the manifest exactly`)
- 3 red: `nix build .#checks.x86_64-linux.session-units` with the /usr rewrite removed → `FAIL: a session unit still names /usr`; with a whole-directory copy → `FAIL: the installed user units are not the manifest` (+app-models.slice, +session.slice.d/10-omarchy.conf, +omarchy-agent-local-model-.service.d/10-omarchy.conf, +xdg-document-portal.service.d/10-omarchy.conf)
- 4: `nix eval .#nixosConfigurations.reference.config.programs.hyprland.withUWSM` → `false` on edge, `true` with `--override-input omarchy github:basecamp/omarchy/v4.6.1`; options-system, options-home, why-pointers, statix, deadnix → exit 0
- 4 red: `pkgs/omarchy/is-quattro.nix` for `4.6.1`, `edge-…-6d7e7ea`, `edge-…-3f28435` → `[ true true true ]` (Codex plan review), so `!isEdge` gives `false` on main's tag
- 5: `tests/session.nix` and the pin-aware checks, in the squashed carry ee3c3b71 (rebased onto edge f90fd988 as 157c409f, same 23 files); before the rebase, on edge's pin, `nix build .#checks.x86_64-linux.session` → exit 0, printing "#2258: native session up without uwsm; apps in app-graphical.slice; logout cleared it"; `greetd`, `coexist` and `coexistence` → exit 0
- 5: on main's pin (scratch tree, v4.6.1), `session` → exit 0; `greetd`, `coexist` and `coexistence` derivations unchanged by the carry and already passed
- 5 red: step 4's launcher change reverted (`if nativeSession then` → `if false then`, so quattro is launched through uwsm), `nix build .#checks.x86_64-linux.session` on edge's pin → exit 1, timed out at 170 s in the notification-history subtest (`test -s …/notifications/history.json && jq …`). It fails before reaching the native-session subtest, so this proves the session check goes red without the launcher change, not that the native subtest alone would
- 6: carry 157c409f on edge's pin: every `generated-checks.sh generated` target plus `coexistence`, `session`, `greetd` and `coexist` → 237 targets, all exit 0 except `session`; `session` (541j451c…) then run alone → exit 0
- 6: main-pin scratch tree da9e7050 (157c409f with v4.6.1 restored): the same set → 237 targets, all exit 0 except `session`; `session` (50vbvnyn…) alone → exit 0
- 6: both `session` failures were at `omarchy-menu summon install` ("omarchy-shell is not responding"), with a second VM check building beside it. That call runs under upstream's 2 s IPC budget right after the menu module switch; it predates this carry and is #2264
- 6: after the Codex r1 fixes (2b18a162), every `generated-checks.sh generated` target plus `coexistence`, `greetd` and `coexist` on edge's pin → exit 0, 236 targets; on main's pin (scratch tree, v4.6.1 restored) → exit 0, 236 targets
- 6: `checks.session` alone on edge's pin (4rp3axbw…) → exit 0, with one line per launch: terminal and files in `app-graphical.slice`, the browser and web app in Chromium's own scope; on main's pin → exit 0
- 6 red: each r1 fix broken in turn and its check built → `bin-ledger` exit 1 ("the row says `replace` and the build produces `vendor`", then `etc-write`, `initrd-boot`, `systemctl-system` not allowed); `coexistence` eval error ("`programs.hyprland.withUWSM' has conflicting definition values"); `coexistence` eval error ("greetd-own: nixarchy set the default session on a display manager it does not run"); `session-units` exit 1 ("a session hook does not run a store bash"); `session-units` exit 1 ("omarchy-hyprland.service is shipped as a base unit and also declared by the module"); `session-units` exit 1 ("omarchy-sleep-lock is PartOf graphical-session.target; upstream's unit says graphical-session-pre.target")
- 6: the ownership guard's first version stayed green when broken, because the declared names lacked `.service`; fixed before the run above, and the break then failed as recorded
- 7: `gh workflow run omarchy-edge.yml -f from_candidate=true` → run 49302787550, from edge-candidate 2b18a162 — stopped in prepare: merge-conflict in tests/AGENTS.md with #2265 on main
- 7: f32fe697 merges origin/main into the carry, keeping both tests/AGENTS.md sections; generated tier 237 targets exit 0 and session exit 0 on edge's pin and on main's pin
- 7: `gh workflow run omarchy-edge.yml -f from_candidate=true` → run 49323261866, from edge-candidate f32fe697

## Review triage

- codex-plan r1: 6 findings
- codex-plan r1 F1 [blocker] isEdge is true for main's 4.6.1 tag and edge's previous pin, so keying uwsm on it breaks main and the workflow fallback => fixed (1056b1b9)
- codex-plan r1 F2 [blocker] copying all of etc/systemd/user installs policies the ledger declines (app-models.slice, session.slice.d) => fixed (2922ec2c)
- codex-plan r1 F3 the drop-in needs an empty ExecStart and enableDefaultPath = false; the /bin/bash check would match store bash => fixed (2922ec2c)
- codex-plan r1 F4 O2 tests skip the menu, file manager and web app, miss the generated gliff row, and OMARCHY_PATH cannot prove the fallback ran; O4 must check variables before logout => fixed (2922ec2c)
- codex-plan r1 F5 stale-scripts breaks in step 2 before step 5 fixes it; step 6 omits coexist and coexistence and the self.rev commit => fixed (2922ec2c)
- codex-plan r1 F6 tailscale-receive is deliberately absent; default ledger rows would be rejected => fixed (2922ec2c)
- codex-diff r1: 10 findings
- codex-diff r1 F1 [blocker] the hibernation commands mutate system state on edge: their boot-backend guard reads stdout, which the refused helper leaves empty => fixed (2b18a162)
- codex-diff r1 F2 plain withUWSM = false on the native pin conflicts with a host's own withUWSM = true => fixed (2b18a162)
- codex-diff r1 F3 defaultSession = omarchy reaches a display manager the owner runs themselves => fixed (2b18a162)
- codex-diff r1 F4 omarchy-sleep-lock keeps PartOf=graphical-session.target where quattro uses graphical-session-pre.target => fixed (2b18a162)
- codex-diff r1 F5 the packaged unit's hooks run /run/current-system/sw/bin/bash, the next generation's after a switch => fixed (2b18a162)
- codex-diff r1 F6 the logout wait accepts a failed compositor as a clean stop => fixed (2b18a162)
- codex-diff r1 F7 an aggregate scope count lets an unrelated scope stand in for a launch => fixed (2b18a162)
- codex-diff r1 F8 the --config assertion matches start-hyprland's argv, not the compositor's => fixed (2b18a162)
- codex-diff r1 F9 one systemctl is-active over two units passes when either is active => fixed (2b18a162)
- codex-diff r1 F10 session-units reads ownership from source formatting and missed omarchy-hyprland's lib.mkIf declaration => fixed (2b18a162)
