---
status: draft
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
- **Units.** Upstream's `etc/systemd/user/*` is installed into the package's
  `lib/systemd/user` with `/usr/bin/` and `/bin/bash` rewritten, in the sourced
  `quattro-script-ports.sh`, and enabled through `systemd.packages` on edge.
- **The store entry point.** A Nix drop-in on `omarchy-hyprland.service`
  resets `ExecStart` to
  `${programs.hyprland.package}/bin/start-hyprland -- --config ${cfg.package}/share/omarchy/config/hypr/hyprland.lua`.
- **uwsm on main only:** `withUWSM = !nativeSession`, the `wayland-wm@` overrides,
  and the `uwsm` runtime input.
- **Units nixarchy declares itself** take upstream's new ordering on edge.
- **Substitutions** that match `uwsm-app -- …` become pin-aware
  (`omarchy-launch-app -- …` on edge).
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

1. `flake.nix` (the `omarchy` input `url`, `omarchyVersion`) and `flake.lock` in the carry branch: pin quattro `3f28435` (or the newest commit, recorded in the Evidence) → verify by `nix eval --raw .#packages.x86_64-linux.omarchy.version` printing `edge-<date>-<sha>` and `checks.review-pins` passing.
   Deps: none
   Traps: §8, a carry that classifies a new quattro commit pins it in both copies plus the lock; §5, flake sees only tracked files (`git add`).
   Skills: none

2. `pkgs/omarchy/default.nix`, `pkgs/omarchy/quattro-script-ports.sh`, `data/*.nix`: build `.#omarchy` on the edge pin and fix each failure in turn. Each `uwsm-app` substitution becomes pin-aware (a `[ -f "$tree/bin/omarchy-system-session" ]` or `grep -q` guard in the sourced file, as the browser-quoting port does). Add `omarchy-system-session` and `omarchy-launch-app` rows (`edge = "only"`) to `data/bin-ledger.nix`, plus rows for any other new or changed scripts. Add runtime inputs the new scripts call (`hyprctl`, `jq`, `systemd-run`, `dbus-update-activation-environment` are checked against the tree's list). The TPM2 and hibernation scripts get refusals in the existing style. `uwsm` stays a runtime input only when `!nativeSession` → verify by `nix build .#omarchy` exiting 0 on the edge pin, then `checks.bin-ledger`, `checks.install-phase-budget`, `checks.stale-scripts`, `checks.omarchy-package-ledger` and `checks.quattro-boot-refusals` passing.
   Deps: 1
   Traps: §6, the package tier needs `vm-host-free.sh` to print free for both sides and no p620 system build running; the install phase has about 500 bytes of headroom on edge, so new code goes in the sourced file; `--replace-fail` only, never `--replace-quiet`; §1, each new substitution is proven to have applied (grep the output).
   Skills: none

3. `pkgs/omarchy/quattro-script-ports.sh` and the new `tests/session-units.nix` (wired in `flake.nix` checks): when the tree has `etc/systemd/user/`, copy it to `$out/lib/systemd/user` and rewrite `/usr/bin/start-hyprland` and `/bin/bash` to store paths. The check asserts that, on edge: the four units and three drop-ins are present; no installed unit names `/usr/` or `/bin/bash`; and no unit name overlaps the units `modules/nixos.nix` declares itself. On main it asserts that no `omarchy-hyprland.service` exists → verify by `nix build .#checks.x86_64-linux.session-units` passing, and failing with the rewrite removed (red proof).
   Deps: 2
   Traps: §1, prove the check fails; §5, a new file must be `git add`ed before evaluation.
   Skills: none

4. `modules/nixos.nix` (`omarchySessionLauncher` at about line 216; `programs.hyprland` at about line 1391; `systemd.user.services` at about line 2367; the user units at about line 2387) and `modules/AGENTS.md`:
   In this step, "on edge" means `nativeSession`, never `isEdge`.
   - add `nativeSession` next to `isEdge` (about line 125);
   - on edge, the launcher execs `omarchy-system-session start`;
   - `systemd.packages = lib.optional nativeSession cfg.package`;
   - an `omarchy-hyprland` drop-in (`overrideStrategy = "asDropin"`) resets `ExecStart` to the store `--config` form;
   - `withUWSM = !nativeSession`;
   - the `wayland-wm@` override applies only when `!nativeSession`;
   - `omarchy-sleep-lock` gets `after = [ "omarchy-hyprland.service" ]` on edge;
   - the other self-declared units match upstream's new `After=`/`PartOf=` on edge;
   - the file-manager launchers use `omarchy-launch-app` on edge.
   Then update the AGENTS section on the session launcher → verify by `nix eval` of `programs.hyprland.withUWSM` on main's tag pin printing `true` (red: `!isEdge` prints `false` there), and by `checks.options-system`, `checks.options-home`, `checks.why-pointers` and `nix eval` of `vm-toplevel` passing under the edge pin.
   Deps: 3
   Traps: §7, priorities (plain assignment on lists, `mkDefault` on scalars); Mode A, nothing outside `cfg.enable`; §14, `withUWSM` is an option users set, so use `mkDefault`.
   Skills: nixos-standards

5. `tests/session.nix`, and the nine checks that name uwsm (`coexist`, `greetd`, `launch-browser-self-call`, `language-edge`, `menu-guidance`, `omarchy-system`, `stale-scripts`, `webapp-browser`, `coexistence/default.nix`), made pin-aware. Edge session assertions:
   - `omarchy-hyprland.service` and `graphical-session.target` are active;
   - `pgrep -x uwsm` finds nothing;
   - `show-environment` has `WAYLAND_DISPLAY` and `OMARCHY_PATH`;
   - a terminal and a browser launched through `omarchy-launch-app` run in `app-graphical.slice`;
   - Hyprland's `/proc/<pid>/cmdline` has the store `--config`;
   - after `omarchy-system logout`, with linger enabled, the service is inactive and `WAYLAND_DISPLAY` and `HYPRLAND_INSTANCE_SIGNATURE` are unset.

   Main-pin assertions stay as they are → verify by `checks.session` passing on the edge pin, and the red proof: the same subtests run with step 4's launcher change reverted fail.
   Deps: 4
   Traps: §6, VM checks only when no self-hosted runner is busy, at most two; §1, the red proof; §13, read job conclusions, not the summary column.
   Skills: none

6. Run the checks under both pins (no code changes):
   - **Edge carry tree:** every target `generated-checks.sh` prints, plus `session`, `greetd`, `session-units` and `install-phase-budget`.
   - **Main-pin scratch tree** (`git worktree add --detach`; copy both pin copies from `origin/main`'s `flake.nix`; `nix flake update omarchy`): the generated checks, `session` and `greetd`.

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

None yet.

## Evidence

## Review triage
