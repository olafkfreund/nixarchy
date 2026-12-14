---
status: approved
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
  session. Under main's tag pin nixarchy turns uwsm on itself
  (`modules/nixos.nix:1411`), so there both configurations carry uwsm's
  slice and no omarchy drop-in, and the check asserts that (§8).
  `coexistence` is not among the generated checks (the `system` job claims
  it), so it is built by name on both pins.
- Before the carry is pushed, the p620 and razer system toplevels build with
  the `nixarchy` input overridden to the branch (O1, spec Verification).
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
| O1 A configuration that enables uwsm beside the native session builds its system, user-units included | `checks.coexistence` builds the hyprland-own-uwsm fixture's user units (red on today's edge, green with the fix); the p620 and razer toplevels build with nixarchy overridden to the branch | pre-merge |
| O2 On such a host, app-graphical.slice stops at logout from either session | coexistence asserts the drop-in names omarchy-session-shutdown.target beside uwsm's slice; on p620, `systemctl --user show app-graphical.slice -p Conflicts -p Before` shows both shutdown targets in each of Conflicts and Before | post-merge |
| O3 A configuration without uwsm keeps today's slice | coexistence asserts the reference's app-graphical.slice is upstream's file with no drop-in directory; session-units and session pass | pre-merge |
| O4 checks.coexistence builds the hyprland-own-uwsm user units and fails when the slices collide | the red proofs of steps 1 and 3 | pre-merge |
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
     Let `up` be `${refHost.programs.nixarchy.package}/share/omarchy/etc/systemd/user/app-graphical.slice`.
     - **uwsm host:** `app-graphical.slice` must resolve (`readlink -f`)
       into a `-uwsm-` store path. `app-graphical.slice.d/10-omarchy.conf`
       must be a link (`-L`) and `cmp`-equal to `up`.
     - **reference:** `app-graphical.slice` must be a link, `cmp`-equal to
       `up`, and `app-graphical.slice.d` must be absent.

     Tag pin, for both configurations: `app-graphical.slice` resolves into
     a `-uwsm-` store path, and `app-graphical.slice.d` is absent. Each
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
   Red proof: put the slice back in the install loop only, and
   `session-units` fails on the manifest diff.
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
       dest=$out/lib/systemd/user/${if config.programs.uwsm.enable then "app-graphical.slice.d/10-omarchy.conf" else "app-graphical.slice"}
       mkdir -p "$(dirname "$dest")"
       ln -s ${cfg.package}/share/omarchy/etc/systemd/user/app-graphical.slice "$dest"
     ''
     ```

   - Set `packages = lib.optionals nativeSession [ cfg.package appGraphicalSlice ];`.
   - Update the comment above to one line:
     `# The native session's user units; the slice yields to a host's uwsm (#2272).`

   → verify: `checks.coexistence` exits 0 and prints the two `user-units`
   ok lines. Then build the `session` VM check. Its native subtest asserts
   that apps land in `app-graphical.slice`, then checks the compositor's
   shutdown and the environment cleanup. It does not inspect the slice
   after logout; O2's logout half is proven on p620.
   Red proof (O4): with this step applied, put the slice back in the
   package's install loop only, and `checks.coexistence` fails again with
   the `ln: … app-graphical.slice: File exists` collision. Record it as
   `3 red`, then restore with `git checkout HEAD --`.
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

1. Before pushing the carry:
   - On the edge tree, run the generated tier, `coexistence` and `session`.
   - In a scratch tree set to main's pin (§8: copy both pin copies from
     `origin/main`'s `flake.nix`, then `nix flake update omarchy`), run the
     generated tier and `coexistence` again.
   - Build the p620 and razer system toplevels from the host flake, with
     `--override-input nixarchy path:/mnt/data/vmtest/wt-2272` and
     `--no-link`, one at a time, under the §6 package gate. That is a p620
     system build, so nothing else package-tier runs beside it.

   Every one must exit 0 (O1).
2. Check `gh run list -w omarchy-edge.yml -L 1` is not in flight (§8).
   Fast-forward push the branch to `edge-candidate`, then dispatch with
   `from_candidate=true`. Wait for every job to pass.
3. Check the runner queue and announce on the bus. Then run
   `just update-commit-deploy p620 nixarchy`, then the same for razer (O5).
4. On p620, run
   `systemctl --user show app-graphical.slice -p Conflicts -p Before`.
   `Conflicts` and `Before` must each contain both
   `omarchy-session-shutdown.target` and `wayland-session-shutdown.target`
   (O2). Tick both on #2272, and close it.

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

- Step 1: `refHost` is `reference.config`, not `configOf { }`. Both are the
  reference machine; extending it with an empty module only evaluated it
  twice.
- Step 1: the uwsm-slice test reads `readlink -f` through a `case`, not a
  pipe into `grep -q`, which `checks.grep-q-pipefail` rejects.

## Evidence

- 1: fa1f2cd2
- 1 red: `nix build .#checks.x86_64-linux.coexistence` on the unfixed tree (bf1964d7) → exit 1, "user-units> ln: failed to create symbolic link '…-user-units/app-graphical.slice': File exists"
- 1: tests/coexistence/default.nix
- 2: fa1f2cd2
- 2: `nix build .#checks.x86_64-linux.session-units` → exit 0, "session units: 6 files, the manifest exactly"
- 2 red: the slice put back in the package's install loop → `checks.session-units` exit 1, "FAIL: the installed user units are not the manifest"
- 3: fa1f2cd2
- 3: `nix build .#checks.x86_64-linux.coexistence` on edge → exit 0, "user-units-reference: ok, app-graphical.slice is upstream's slice", "user-units-uwsm: ok, 10-omarchy.conf is upstream's slice"
- 3 red: the slice put back in the package's install loop → `checks.coexistence` exit 1, "ln: failed to create symbolic link '…-user-units/app-graphical.slice': File exists"
- 3: `checks.session` on edge (ac9bb2dc) → exit 0
- 4: fa1f2cd2
- 4: every generated check plus coexistence and session-units on edge (236 targets, ac9bb2dc) → exit 1 on `grep-q-pipefail` only, the pipe in step 1; after the rewrite (95986d9e) `grep-q-pipefail` → exit 0 and `coexistence` → exit 0
- 4: main's pin (scratch tree a4c3215c, 95986d9e with main's two pin copies and `nix flake update omarchy`): `grep-q-pipefail` → exit 0; `coexistence` → exit 0, "user-units: ok, uwsm's slice and no omarchy drop-in on the tag pin"; the generated tier at 75b69998 failed `grep-q-pipefail` only, the same pipe
- 4: `nix fmt -- --ci`, `statix check .`, `deadnix --fail .` → exit 0
- O1: the p620 and razer toplevels from the host flake with `--override-input nixarchy git+file://` this branch → exit 0 each; `checks.coexistence` → exit 0 on both pins
- O3: `checks.coexistence` reference case → "app-graphical.slice is upstream's slice" (link, `cmp`), no drop-in directory; `checks.session-units` and `checks.session` → exit 0
- O4: the 1 red and 3 red lines above
- 1: 55bd8a81
- 1 red: the module installs the drop-in with the omarchy-session-shutdown lines stripped → `checks.coexistence` exit 1, "user-units-uwsm: FAIL 10-omarchy.conf has no Conflicts=omarchy-session-shutdown.target", "… has no Before=omarchy-session-shutdown.target"
- 1: at 55bd8a81 `checks.coexistence` → exit 0 on edge and on main's pin (ae84962d); `checks.grep-q-pipefail` → exit 0
- 4: origin/main merged in (ccbeb9d7, both tests/AGENTS.md sections kept) with the #2260 edge carry (0007688c): `checks.menu-translations` on edge → exit 0, "67 new, 11 retitled, 3 user-retitled, 49 locales"; every generated check plus coexistence, session-units and menu-translations (238 targets) → exit 0 on edge and on main's pin (e0998d1e); `session` on edge → exit 0
- O2: `checks.coexistence` asserts the drop-in's Conflicts= and Before= each name omarchy-session-shutdown.target (55bd8a81); the runtime half is post-merge on p620

## Review triage

- codex-diff r1: not obtained (codex ran through agent-as, which had no nixarchy clone: "Codex MCP server discovery failed", three attempts; the owner chose to skip it)
- codex-diff r2: 1 finding
- codex-diff r2 F1 the drop-in test compares upstream's bytes only, so an upstream slice that dropped omarchy-session-shutdown.target from Conflicts= or Before= would still pass => fixed (55bd8a81)
- codex-plan r1: 5 findings
- codex-plan r1 F1 [blocker] the tag-pin case expects no slice, but nixarchy turns uwsm on under the tag, and coexistence is not a generated check => fixed (spec and plan: both configurations carry uwsm's slice and no drop-in on the tag pin; coexistence is built by name on both pins)
- codex-plan r1 F2 [blocker] O1 promises a system build but the pre-merge check builds only user-units => fixed (p620 and razer toplevels built with nixarchy overridden to the branch before the push)
- codex-plan r1 F3 O3's assertion is weaker than its criterion, and install copies where the plan says link => fixed (cmp against upstream's slice, -L, and the derivation symlinks)
- codex-plan r1 F4 the second O4 red proof exercises the wrong check => fixed (step 3 restores the package's duplicate and sees coexistence fail on the collision)
- codex-plan r1 F5 the session VM's logout coverage is overstated, and O2 must hold for each property => fixed (step 3 credits only what the VM asserts; O2 requires both targets in each of Conflicts and Before)
