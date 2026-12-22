---
status: draft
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
- **O2.** `add` still starts both units and still tears down when they do not start;
  `remove` still removes every link.
- **O3.** On a real desktop, after an authenticated `add`, both instances are enabled
  and active and `tailscale --socket=$XDG_RUNTIME_DIR/omarchy-tailscale-bridge-<name>.sock
  status` answers. This replaces the earlier plan's O3.

## Design

`quattro-script-ports.sh` adds a function `enable_units` beside upstream's `units`,
and replaces the two `systemctl --user enable --now $(units "$name")` calls with
`enable_units "$name"`. It must fail loudly if either text is gone, like the file's
other ports. `|| add_failed …` stays as upstream wrote it.

`enable_units` makes the two `.wants` links itself, to `/etc/systemd/user/<template>`,
removes an instance link left by an earlier `add`, reloads, and starts both units,
returning non-zero when any step fails. The function body is called on the left of
`||`, where `set -e` is off, so each step is chained with `&&`.

Measured on p620 for the main unit: with only a `.wants` link to
`/etc/systemd/user/…`, the unit loads from `/etc/systemd/user`, `is-enabled` says
`enabled`, `start` returns 0, and `systemctl --user disable` removes the link. So
upstream's `teardown` needs no change.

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
| O2 start, failure and removal still work | the same check: both units started, a failing start returns non-zero; `disable` measured on p620 | pre-merge |
| O3 a signed-in bridge runs on a real desktop | the owner signs in to a second tailnet on p620 or razer | post-merge |

## Steps

1. `pkgs/omarchy/quattro-script-ports.sh`, beside the bridge block (~301): add
   `enable_units` and replace both `enable --now` calls, only when the source has
   `bin/omarchy-tailscale-bridge` → verify by `nix build .#checks.x86_64-linux.session-units`
   Deps: none
   Traps: the file is sourced from the install phase; `checks.install-phase-budget`; a
   replacement that matches nothing must fail the build; main's v4.6.1 has no such script.
   Skills: nixarchy-contribute
2. `tests/session-units.nix`, inside the `shipsBridge` block: extract `units` and
   `enable_units` from the built script, run them with a temporary `XDG_CONFIG_HOME`,
   an old store-path instance link in place and a stub `systemctl` that records its
   arguments. Assert the two exact links, no other link, both units started, and a
   non-zero return when the stub fails. Also assert no `enable --now $(units` is left →
   verify red with step 1 removed, and red with a link to the store
   Deps: 1
   Traps: `set -e` does not stop inside a function called with `||`; `grep -q` in a pipe.
   Skills: nixarchy-contribute
3. `data/bin-ledger.nix` (the row says "Vendored unchanged") and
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
- `nix fmt -- --ci`, statix, deadnix, `shellcheck`.

## Rollback

Revert the commit on `edge-candidate`. Links already made keep working: they point at
`/etc/systemd/user`.

## Deviations

None yet.

## Evidence

## Review triage
