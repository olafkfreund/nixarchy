---
status: approved
issue: 2350
tiers:
  1: "standard — one function added to a vendored script by quattro-script-ports.sh, two call sites; checked by step 2"
  2: "standard — tests/session-units.nix runs the built function against a stub systemctl, proven red without step 1"
  3: "light — one ledger reason and one docs paragraph"
reviewers:
  - "codex (plan) — agent-team plan review (standard steps)"
  - "codex (diff) — agent-team diff review"
files:
  - plan/2026-12-22-2350-bridge-links-survive-updates.md
  - pkgs/omarchy/quattro-script-ports.sh
  - tests/session-units.nix
  - data/bin-ledger.nix
  - docs/internals/modules/nixos.md
dependencies: []
---

# Plan: a Tailscale bridge survives an update

Follows `plan/2026-12-19-2350-tailscale-bridge-units.md`, which shipped the two
unit templates on edge. Its O3, a bridge on a real desktop, is still open.

## Why

`omarchy-tailscale-bridge add` ends with `systemctl --user enable --now` on
`omarchy-tailscale-bridge@<name>` and `omarchy-tailscale-bridge-receive@<name>`.
On NixOS `/etc/systemd/user/<unit>` is a symlink into the store, so systemd treats
it as a linked unit and writes the resolved store path into the user's own
`~/.config/systemd/user`: an instance link for each unit and a `.wants` link each.

Measured on p620 (edge 88171d0, systemd 262.2) with an instance that has no `env`
file, so nothing ran:

- After `enable`: four links to
  `/nix/store/…-omarchy-edge-20261222-88171d0/share/systemd/user/…`. The unit loads
  from the instance link, so it also stays on the old package's unit after an update.
- With those links pointing at a deleted store path, as after a garbage collection:
  `LoadState=not-found`, and `start` fails with `Unit … not found`.

So a bridge that works today stops coming up once the generation it was added under
is collected, and nothing says so.

## Proposed outcome

- **O1.** After `omarchy tailscale bridge add`, no link the command made in
  `~/.config/systemd/user` names a store path. Each `.wants` link points at
  `/etc/systemd/user/<template>`, and there is no instance link.
- **O2.** `add` still starts both units. When they do not start, it still calls
  upstream's `add_failed`, which tears down only a bridge this attempt created.
  `remove` still removes both links. A unit the user masked or replaced stays as it is.
- **O3.** On a real desktop, after an authenticated `add`, both instances are enabled
  and active and `tailscale --socket=$XDG_RUNTIME_DIR/omarchy-tailscale-bridge-<name>.sock
  status` answers. This replaces the earlier plan's O3.

## Design

`quattro-script-ports.sh` adds a function `enable_units` beside upstream's `units`,
and replaces the two `systemctl --user enable --now $(units "$name")` calls with
`enable_units "$name"`. It must fail loudly if either text is gone, like the file's
other ports. `|| add_failed …` stays as upstream wrote it.

`enable_units` makes the two `.wants` links itself, to `/etc/systemd/user/<template>`,
removes an old instance link, reloads, and starts both units, returning non-zero when
any step fails.

- It writes the links with `ln -sfn`, so an identical link is not an error. Two `add`s
  of one bridge can meet here, because upstream has released its lock by then.
- It removes an instance entry only when that is a symlink whose text matches
  `/nix/store/*/<template>`, dangling or not. That is what `enable` wrote. A mask
  (`/dev/null`), a regular file or any other link stays, and then decides what happens:
  measured, `start` fails on a mask, and `add` reports it as before.

 The function body is called on the left of
`||`, where `set -e` is off, so each step is chained with `&&`.

Measured on p620 for both units: with only a `.wants` link to `/etc/systemd/user/…`,
each loads from `/etc/systemd/user` and `is-enabled` says `enabled`. Upstream's
`systemctl --user disable --now` returns 0 and leaves no link. So upstream's
`teardown` needs no change.

The targets (`default.target`, `graphical-session.target`) repeat the templates'
`[Install]`. `checks.session-units` already pins both, so a change upstream goes red.

Rejected:

- `systemctl --user add-wants`: measured, it writes the same store links, and also
  linked `default.target` itself into the store.
- Shipping the templates as regular files: NixOS links every unit into
  `/etc/systemd/user`, so nothing changes.
- Repairing links at login: more code, and it would edit the user's units at a moment
  they did not ask for.

Not covered: a bridge added before this fix keeps its store links until it is
removed or added again. The command reached edge on 2026-12-19. p620 has no bridge;
others may.

The other commands that run `systemctl --user enable` write their own unit files
under `~/.config` (agent-resume, audio and camera tuning) or are replaced on NixOS;
step 3 confirms this for each one in the built package and names any exception in the
PR.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 no link names a store path | `checks.session-units` runs the built `enable_units` with a stub `systemctl` and reads the links | pre-merge |
| O2 start, failure and removal still work | the same check: both units started, a failing start returns non-zero, both callers keep `add_failed`; `disable --now` of both units measured on p620 | pre-merge |
| O3 a signed-in bridge runs on a real desktop | the owner signs in to a second tailnet on p620 or razer: `is-enabled` and `is-active` for each unit, `status` over the bridge's socket, then `remove` leaves no link | post-merge |

## Steps

1. `pkgs/omarchy/quattro-script-ports.sh`, beside the bridge block (~301): add
   `enable_units` and replace both `enable --now` calls, only when the source has
   `bin/omarchy-tailscale-bridge` → verify by `nix build .#checks.x86_64-linux.session-units`
   Deps: none
   Traps: the file is sourced from the install phase; `checks.install-phase-budget`; a
   replacement that matches nothing must fail the build; main's v4.6.1 has no such script.
   Skills: nixarchy-contribute
2. `tests/session-units.nix`, inside the `shipsBridge` block: extract `units` and
   `enable_units` from the built script and run them with a temporary
   `XDG_CONFIG_HOME` and a stub `systemctl` that records its arguments. Cases:
   - old links of all four kinds, to a store path that does not exist → exactly the two
     `/etc/systemd/user` links are left, and both units were started;
   - run twice, and twice at once → the same two links, both return 0;
   - an instance entry that is a mask, a regular file or a link elsewhere → unchanged;
   - the stub fails → non-zero.
   Also assert that the script has exactly two
   `enable_units "$name" || add_failed "$name" "$attempt"` lines and no
   `enable --now $(units` → verify red with: a link to the store path; one caller
   deleted; the ownership test removed; the final status swallowed
   Deps: 1
   Traps: `set -e` does not stop inside a function called with `||`; `grep -q` in a pipe.
   Skills: nixarchy-contribute
3. `data/bin-ledger.nix` (`class = "vendor"` becomes `"patch"`, the reason no longer
   says "Vendored unchanged", `allow` stays) and
   `docs/internals/modules/nixos.md` (the bridge paragraph): say what is changed and why.
   Check the other `systemctl --user enable` callers → verify by
   `nix build .#checks.x86_64-linux.bin-ledger`
   Deps: 1
   Traps: none
   Skills: none

## Post-merge

1. The edge run publishes it and p620 updates.
2. O3, with the owner signing in; then close #2350.

## Tests

- `session-units`, `bin-ledger`, `install-phase-budget`, `patched-files`, `grep-q-pipefail`.
- The generated checks under edge's pin and main's v4.6.1 pin (`carries.md`).
- the same 255 under main's pin v4.6.1, in a scratch tree → rc 0
- `nix fmt -- --ci`, statix, deadnix, `shellcheck`.

## Rollback

Revert the commit on `edge-candidate`. Links already made keep working: they point at
`/etc/systemd/user`.

## Deviations

- Step 1 (codex-diff F1): an old link counts as ours only when it names an omarchy
  package, `/nix/store/*-omarchy-*/share/systemd/user/<template>`, not any store path.
- Step 1 (codex-diff F2): the `.wants` link is made with `ln -s`, not `ln -sfn`. The
  same link is accepted, an old one of ours is replaced, and anything else makes `add`
  fail with a message and stays.

## Evidence

- 1: 6121b0a3
- 1: 411ed66d
- 2: `nix build .#checks.x86_64-linux.session-units` at 411ed66d → rc 0
- 2 red: the real check on copies of the built package with one edit each, a copy without an edit is green →
  - link to a store path → `FAIL: an old bridge's links are not replaced by the two /etc links`
  - one caller deleted → `FAIL: 1 of the bridge's 2 callers run enable_units and add_failed`
  - any store link counts as ours → `FAIL: enable_units replaced the user's own store`
  - `ln -sfn` over anything → `FAIL: enable_units does not report the user's own .wants entry (wmask)`
  - old instance links kept → `FAIL: an old bridge's links are not replaced by the two /etc links`
  - a failed start hidden → `FAIL: enable_units hides a unit that did not start`
  - an existing correct link refused → `FAIL: a second add fails on its own links`
- 3: `nix build .#checks.x86_64-linux.bin-ledger` → rc 0
- 3: other `systemctl --user enable` callers read: agent-resume, audio and camera tuning write regular unit files under `~/.config`; the rest enable units nixarchy does not ship → no exception
- O1: `nix build .#checks.x86_64-linux.session-units` → rc 0
- O2: the same check → rc 0; `systemctl --user disable --now` of both units on p620 → rc 0, no link left
- generated checks (`generated-checks.sh`, `--keep-going`, 411ed66d), edge's pin 88171d0 → 255 targets, rc 0
- the same 255 under main's pin v4.6.1, in a scratch tree → rc 0
- `nix fmt -- --ci`, statix, deadnix → 0; shellcheck on the built script → only upstream's own SC2088 and SC2174

## Review triage

- codex-plan r1: 4 findings
- codex-plan r1 F1 [blocker] the check passes with a caller deleted, and removal was measured for one unit => fixed (step 2 counts both callers; both units measured)
- codex-plan r1 F2 [blocker] no rule for which instance link may be replaced => fixed (only a symlink into the store naming the template)
- codex-plan r1 F3 two adds of one bridge can meet in the helper => fixed (`ln -sfn`, and a case that runs it twice at once)
- codex-plan r1 F4 the ledger class must become patch => fixed (step 3)
- codex-diff r1: 2 findings
- codex-diff r1 F1 any store link with the template's name counts as ours => fixed (411ed66d)
- codex-diff r1 F2 `ln -sfn` replaces the user's own .wants entry => fixed (411ed66d)
