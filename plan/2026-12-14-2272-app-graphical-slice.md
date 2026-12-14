---
status: draft
issue: 2272
spec: spec/2026-12-14-2272-app-graphical-slice.md
tiers:
  1: "standard — new coexistence assertions over a merged derivation, with a red proof on today's edge"
  2: "standard — moves one unit out of the package's systemd manifest, checked by session-units"
  3: "standard — a conditional link derivation in the module, checked by coexistence and the session VM"
  4: "light — one ledger reason and one AGENTS.md line"
reviewers:
  - codex (plan)   # agent-team default plan review; steps are not all light
  - codex (diff)   # agent-team default diff review; the manager implements, so Codex is the other provider
files:
  - plan/2026-12-14-2272-app-graphical-slice.md
  - tests/coexistence/default.nix
  - pkgs/omarchy/quattro-script-ports.sh
  - tests/session-units.nix
  - modules/nixos.nix
  - data/etc-overlay.nix
  - tests/AGENTS.md
dependencies: []
---

# Plan: a host that enables uwsm builds again on edge

Edge's native-session carry (#2258) installs upstream's `app-graphical.slice`
through `systemd.packages` from the omarchy package. uwsm 0.27.2 ships a
unit with the same name. A host with `programs.uwsm.enable` therefore fails
to build `user-units` with `ln: … app-graphical.slice: File exists`.
p620 and razer both fail this way.

The approved decisions, carried from the spec:

- The package stops installing `app-graphical.slice` into
  `lib/systemd/user`. The other six manifest units stay.
- The module adds one small derivation to `systemd.packages`, under
  `nativeSession`, that links upstream's slice:
  - **uwsm off:** as `lib/systemd/user/app-graphical.slice`, which is
    today's unit (O3).
  - **uwsm on:** as `lib/systemd/user/app-graphical.slice.d/10-omarchy.conf`.
    This drop-in adds omarchy's `Conflicts=`/`Before=` to uwsm's own slice
    (O2). NixOS merges `*.d` directories from several packages with `lndir`
    (`nixos/lib/systemd-lib.nix:443-448`), so the drop-in cannot collide (O1).
- The switch is `config.programs.uwsm.enable`. nixpkgs' uwsm module adds
  its package to `systemd.packages` (`programs/wayland/uwsm.nix:137`), and
  Hyprland's `withUWSM` turns that module on.
- `checks.coexistence` builds each fixture's merged user-unit directory
  (`environment.etc."systemd/user".source`), the same way it already names
  `system.path`. It asserts the layout for the `hyprland-own-uwsm` fixture
  and for the reference config. The assertions are guarded on the native
  session, so main's tag pin asserts only that no slice is shipped (§8).
- The ledger row and `checks.session-units` follow the move.
  `tests/AGENTS.md` gets the lesson.

**One refinement of the spec, for the approver.** The spec put a rewritten
copy of the slice at `share/omarchy/systemd/user/`. The package already
ships upstream's tree, so the unmodified file is at
`share/omarchy/etc/systemd/user/app-graphical.slice`. It contains no `/usr`
and no `/bin/bash`, so there is nothing to rewrite. The module links that
file, and the package installs no second copy. `checks.session-units`
asserts that the file needs no rewrite, so a future quattro that adds a
`/usr` path to it turns the check red, not the session.

Delivery is an edge carry. The branch `fix/2272-app-graphical-slice` is cut
from `origin/edge`. It is opened as a draft PR against `edge-candidate` for
the review record, landed by a fast-forward push to `edge-candidate`, and
then edge is dispatched with `from_candidate=true`. `main` is unaffected:
every change sits behind `nativeSession`.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 A configuration that enables uwsm beside the native session builds its system, user-units included | `checks.coexistence` builds the hyprland-own-uwsm fixture's user units: red on today's edge, green with the fix | pre-merge |
| O2 On such a host, app-graphical.slice stops at logout from either session | coexistence asserts the drop-in names omarchy-session-shutdown.target beside uwsm's slice; on p620, `systemctl --user show app-graphical.slice -p Conflicts -p Before` lists both shutdown targets | post-merge |
| O3 A configuration without uwsm keeps today's slice | coexistence asserts the reference's app-graphical.slice is upstream's file with no drop-in directory; session-units and session pass | pre-merge |
| O4 checks.coexistence builds the hyprland-own-uwsm user units and fails when the slices collide | the red proofs of steps 1 and 2 | pre-merge |
| O5 p620 and razer deploy on the fixed edge | `just update-commit-deploy p620 nixarchy` and `just update-commit-deploy razer nixarchy` exit 0 after edge publishes | post-merge |

## Steps

1. `tests/coexistence/default.nix`: the merged user units, built and asserted.
   - In the `let` (near `ownHypeScript`, about line 832), bind
     `uwsmHost = configOf fixtures.hyprland-own-uwsm` and
     `refHost = configOf { }`.
   - Bind `nativeSession = builtins.pathExists
     "${refHost.programs.nixarchy.package.src}/bin/omarchy-system-session"`.
     This is the same test as `tests/session-units.nix:9`.
   - Write `userUnitsScript`. Interpolating
     `${c.environment.etc."systemd/user".source}` makes each directory a
     build input, so a collision fails this check's build. Native pin:
     - **uwsm host:** `app-graphical.slice` must resolve (`readlink -f`)
       into a `-uwsm-` store path. `app-graphical.slice.d/10-omarchy.conf`
       must exist and contain both
       `Conflicts=omarchy-session-shutdown.target` and
       `Before=omarchy-session-shutdown.target`.
     - **reference:** `app-graphical.slice` must contain
       `Conflicts=omarchy-session-shutdown.target`, and
       `app-graphical.slice.d` must be absent.

     Tag pin: the reference must have no `app-graphical.slice`. Each
     failure prints `user-units-<case>: FAIL <why>` and sets `fail=1`, as
     the neighbouring scripts do.
   - Add `${userUnitsScript}` to the runCommand body after `${voiceScript}`.
   - Add a header bullet (lines 6-22): `hyprland-own-uwsm, user units`.

   → verify: on this branch's unfixed tree,
   `nix build .#checks.x86_64-linux.coexistence -L` fails, and the failure
   is the `user-units` derivation's `ln: … app-graphical.slice: File
   exists`. Record that as `1 red`.
   Deps: none.
   Traps:
   - §5: a new file is invisible to the flake until `git add`.
   - §1: read *why* it failed. The red must be the `ln` collision, not an
     evaluation error in the new code.
   - `${…}` inside `''` interpolates; `$x` does not (§5).
   - `readlink -f` follows the link chain; `-L` must come before content
     tests (§1, "a content test is not an ownership test").
   Skills: none.

2. `pkgs/omarchy/quattro-script-ports.sh:270-271` and
   `tests/session-units.nix:10-17`: the package stops installing the slice.
   - Drop `app-graphical.slice` from the `for unit in …` list.
   - Drop it from `manifest` in `tests/session-units.nix`.
   - In the native branch of the check, assert the upstream file
     `${omarchy}/share/omarchy/etc/systemd/user/app-graphical.slice` exists,
     and that it names neither `/usr/` nor `/bin/bash`. The module links it
     unrewritten.

   → verify: `checks.session-units` exits 0.
   Red proofs:
   - Put the slice back in the install loop only, and `session-units`
     fails on the manifest diff.
   - With step 2 applied and step 3 not yet, `checks.coexistence` fails on
     the reference case, "no app-graphical.slice". That shows step 3 is
     what supplies the slice.
   Deps: 1.
   Traps:
   - Edge's `omarchy` package rebuild is package-tier: wait for the §6 gate.
   - §5: a background build evaluates when it starts, so do not edit the
     tree during one.
   Skills: none.

3. `modules/nixos.nix:2227-2229`: link the slice by uwsm.
   - Bind `appGraphicalSlice` in the module's `let`, near `nativeSession`
     (line 127):

     ```nix
     pkgs.runCommand "nixarchy-app-graphical-slice" { } ''
       install -Dm444 ${cfg.package}/share/omarchy/etc/systemd/user/app-graphical.slice \
         $out/lib/systemd/user/${if config.programs.uwsm.enable then "app-graphical.slice.d/10-omarchy.conf" else "app-graphical.slice"}
     ''
     ```

   - Set `packages = lib.optionals nativeSession [ cfg.package appGraphicalSlice ];`.
   - Update the comment above to one line:
     `# The native session's user units; the slice yields to a host's uwsm (#2272).`

   → verify: `checks.coexistence` exits 0 and prints the two `user-units`
   ok lines. Then build the `session` VM check (its native subtest asserts
   apps land in `app-graphical.slice` and that logout clears it).
   Deps: 2.
   Traps:
   - §7: plain assignment on the list. No mkDefault on a merging type.
   - §5: an editor hook may reformat `.nix` files; run `nix fmt` and read
     `git diff --stat`.
   - Mode A (§7): nothing here runs off the native pin.
   Skills: none.

4. `data/etc-overlay.nix:777-781` and `tests/AGENTS.md:56-59`.
   - The ledger reason for `systemd/user/app-graphical.slice`: linked by
     `modules/nixos.nix` from upstream's tree. On a host with
     `programs.uwsm.enable` it is a drop-in on uwsm's slice, adding
     omarchy's shutdown target (#2272). A host that adds uwsm to
     `systemd.packages` without that option still collides.
   - The `checks.coexistence` paragraph in `tests/AGENTS.md` gains one
     sentence. A fixture that only evaluates cannot see two packages
     shipping one unit name, so it builds the fixture's
     `environment.etc."systemd/user".source` (#2272).

   → verify: `checks.etc-overlay` (or whatever the generated tier runs over
   `data/etc-overlay.nix`) and the generated tier exit 0.
   Deps: 3.
   Traps: none.
   Skills: none.

## Post-merge

1. Before pushing the carry, run the generated tier and `session` on the
   edge tree. Then run the generated tier again in a scratch tree set to
   main's pin (§8: copy both pin copies from `origin/main`'s `flake.nix`,
   then `nix flake update omarchy`). Both must exit 0.
2. Check `gh run list -w omarchy-edge.yml -L 1` is not in flight (§8).
   Fast-forward push the branch to `edge-candidate`, then dispatch with
   `from_candidate=true`. Wait for every job to pass.
3. Check the runner queue and announce on the bus. Then run
   `just update-commit-deploy p620 nixarchy`, then the same for razer (O5).
4. On p620, run
   `systemctl --user show app-graphical.slice -p Conflicts -p Before`. It
   must list both `omarchy-session-shutdown.target` and
   `wayland-session-shutdown.target` (O2). Tick both on #2272, and close it.

## Tests

- `nix build .#checks.x86_64-linux.coexistence -L`: red before step 3 (the
  `ln` collision), green after.
- `nix build .#checks.x86_64-linux.session-units`: green after step 2.
- `session`: green after step 3.
- Every target `.github/scripts/generated-checks.sh generated` prints: green
  on the edge tree and on the main-pin scratch tree.
- `nix fmt -- --ci`, `statix check .`, `deadnix --fail .`: clean.

## Rollback

Revert the carry commit on `edge-candidate` and dispatch. Edge then returns
to 3b4e5d24, which builds everywhere except on uwsm hosts, the state today.
p620 and razer stay on their current generation until a fixed edge exists.

## Deviations

None yet.

## Evidence

## Review triage
