---
status: approved
issue: 2350
tiers:
  1: "standard — two upstream unit templates added to the native session's install in quattro-script-ports.sh; checked by a new check"
  2: "standard — checks.session-units extended (manifest and bridge asserts), proven red without step 1"
  3: "light — one ledger reason and one docs paragraph"
reviewers:
  - "codex (plan) — agent-team plan review (standard steps)"
  - "codex (diff) — agent-team diff review"
files:
  - plan/2026-12-19-2350-tailscale-bridge-units.md
  - pkgs/omarchy/quattro-script-ports.sh
  - tests/session-units.nix
  - data/bin-ledger.nix
  - docs/internals/modules/nixos.md
dependencies: []
---

# Plan: Tailscale bridges get their user units

## Why

Quattro 2346d40 adds `omarchy-tailscale-bridge` (Settings › Tailscale,
`omarchy tailscale bridge add|remove|list`). A bridge is a second, userspace
`tailscaled` for another tailnet, run by two user unit templates that upstream
ships in `default/systemd/user/`:

- `omarchy-tailscale-bridge@.service`, which runs `/usr/bin/tailscaled
  --tun=userspace-networking …` with the bridge's `env` file;
- `omarchy-tailscale-bridge-receive@.service`, which runs
  `/usr/bin/omarchy-tailscale-receive --bridge %i` for Taildrop.

`default/systemd/user/` is not a systemd search path, and the module declares
only the units it names (`docs/internals/modules/nixos.md`). So `add`'s
`systemctl --user enable --now` fails, and `add_failed` tears the bridge back
down (#2281's ledger row).

## Proposed outcome

- **O1.** On a source that ships the bridge, the omarchy package installs both
  templates in `lib/systemd/user`, which the module already hands to
  `systemd.packages`. They keep upstream's `[Install]` sections, so
  `systemctl --user enable --now <unit>@<name>` links named instances. Their
  `ExecStart` and conditions name `/run/current-system/sw/bin/`, not `/usr/`.
- **O2.** Nothing links a bare template: the package has no `.wants`
  directory for them. On main's v4.6.1 tag, neither unit exists.
- **O3.** A bridge comes up on a real desktop: after an authenticated
  `omarchy tailscale bridge add`, both instances are enabled and active, and
  `tailscale --socket=$XDG_RUNTIME_DIR/omarchy-tailscale-bridge-<name>.sock
  status` answers.

## Design

`pkgs/omarchy/quattro-script-ports.sh` already installs a manifest of the
native session's user units into `$out/lib/systemd/user`. It then rewrites
`/usr/bin/` to `/run/current-system/sw/bin/` and `/usr/share/omarchy` to the
store tree in every file there (the `# The native session's user units` block,
#2258), and `modules/nixos.nix` puts the package in `systemd.packages`. Inside
that block, before the rewrite, the two templates are installed from
`$src/default/systemd/user/` when the source has them.

After the rewrite:

- `ConditionPathExists=/run/current-system/sw/bin/tailscaled` holds when
  the system profile carries `tailscaled`. Turning on `services.tailscale`
  does that, and so does installing `pkgs.tailscale` with the service off.
  This is upstream's own test: is the executable there? The bridge script
  needs `tailscale` and `tailscaled` on PATH for the same reason, and a
  bridge runs its own userspace daemon either way. No module option is
  needed (codex plan r2 F2).
- `ExecStart` runs `/run/current-system/sw/bin/tailscaled` and
  `…/omarchy-tailscale-receive`, both on PATH whenever the condition holds.
- `[Install]` stays upstream's. Units from `systemd.packages` get no static
  `.wants` links, so `enable` links only named instances in
  `~/.config/systemd/user`, as upstream intends
  (`bin/omarchy-tailscale-bridge`, `systemctl --user enable --now`).

Codex's plan review (r1) confirmed two things. The receiver's
`After=omarchy-hyprland.service` exists here. `ConditionEnvironment=OMARCHY_PATH`
holds, because `omarchy-system-session` imports the session's exports into
the user manager.

Rejected:

- Declaring them as `systemd.user.services."…@"` in
  `modules/services/tailscale.nix` (r0 of this plan). NixOS turns `wantedBy`
  into static `default.target.wants/…@.service` links to bare templates,
  which have no `DefaultInstance` (`nixos/lib/systemd-lib.nix:517-525`, codex
  plan r1 F1). Without `wantedBy`, there is no `[Install]`, and a bridge does
  not survive a restart.
- Linking all of `default/systemd/user`. That directory holds units this port
  deliberately leaves out (`omarchy-tailscale-receive`, `omarchy-migrate-notify`).

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 both templates in the package, with [Install] and no /usr/ | `checks.session-units` | pre-merge |
| O2 no bare-template links; absent on the tag | the same check, under edge's pin and under main's pin | pre-merge |
| O3 a bridge comes up on a real desktop | an authenticated `omarchy tailscale bridge add` on an edge machine with Tailscale on, then `systemctl --user is-enabled` and `is-active` for both instances, and `tailscale --socket=… status` | post-merge |

## Steps

1. `pkgs/omarchy/quattro-script-ports.sh`, the native session block, before
   its `sed`: install `omarchy-tailscale-bridge@.service` and
   `omarchy-tailscale-bridge-receive@.service` from `$src/default/systemd/user`
   when each exists
   → verify by step 2's check.
   Deps: none
   Traps: the `sed` rewrites only files present when it runs; the install
   phase budget is unaffected (sourced file).
   Skills: none
2. `tests/session-units.nix`: its exact manifest gains the two templates
   when `${omarchy.src}/default/systemd/user/omarchy-tailscale-bridge@.service`
   exists. Its existing scans then cover them for `/usr/` and `/bin/bash`.
   Then, for the bridge:
   - each template keeps an `[Install]` `WantedBy=`;
   - the bridge's `ExecStart` and `ConditionPathExists` name
     `/run/current-system/sw/bin/tailscaled`;
   - the receiver's `ExecStart` names
     `/run/current-system/sw/bin/omarchy-tailscale-receive`, which the
     package's `bin` has;
   - no `*.wants` entry names either template.
   → verify by `nix build .#checks.x86_64-linux.session-units`, red with
   step 1 removed; and under main's pin in a scratch tree (the manifest
   without them).
   Deps: 1
   Traps: §1 break first; carries.md step 2 (both pins); keep the comparison
   exact (codex plan r2 F1).
   Skills: none
3. `data/bin-ledger.nix` (`omarchy-tailscale-bridge`'s reason) and
   `docs/internals/modules/nixos.md` (the "deliberately absent" paragraph):
   say that the package installs the bridge templates
   → verify by `checks.bin-ledger`.
   Deps: 1
   Traps: none
   Skills: none

## Post-merge

1. The edge run publishes it; then O3 on a machine with Tailscale on, and
   close #2350.

## Tests

- `nix build .#checks.x86_64-linux.session-units` → green; red without
  step 1.
- The generated checks under both pins (carries.md step 2), and
  `readme-counts.sh --check`.

## Rollback

Revert the commit on edge-candidate.

## Deviations

None yet.

## Evidence

- 1: 59dc0f8e
- 2: `nix build .#checks.x86_64-linux.session-units` (quattro 2346d40) → green
- 2 red: step 1's install loop removed → `-omarchy-tailscale-bridge-receive@.service` `-omarchy-tailscale-bridge@.service` `FAIL: the installed user units are not the manifest`
- 2 red: `WantedBy=` deleted from the installed templates → `FAIL: omarchy-tailscale-bridge-receive@.service lost its [Install] WantedBy`
- 2 red: a bare template linked into `default.target.wants` → `FAIL: a bare bridge template is linked into a .wants directory`
- 3: `nix build .#checks.x86_64-linux.bin-ledger` → green
- O1: the built package's units → `ConditionPathExists=/run/current-system/sw/bin/tailscaled`, `ExecStart=/run/current-system/sw/bin/tailscaled --tun=userspace-networking …`, `ExecStart=/run/current-system/sw/bin/omarchy-tailscale-receive --bridge %i`, `WantedBy=default.target` / `graphical-session.target`
- O2: `nix build .#checks.x86_64-linux.session-units` under main's pin (v4.6.1, scratch tree) → green; that package has no `lib/systemd/user`
- 2: `nix build .#checks.x86_64-linux.session-units` at 9ec9c4d4 → green
- 2 red (codex-diff F1): `[Install]` header renamed, or `WantedBy=` emptied → `FAIL: omarchy-tailscale-bridge@.service's [Install] WantedBy is '', want default.target`
- generated checks (`.github/scripts/generated-checks.sh`, 9ec9c4d4, `--keep-going`) → edge pin 2346d40: 251 checks rc=0; main's v4.6.1 pin (scratch tree): 251 checks rc=0
- `patched-files`, `install-phase-budget`, `readme-counts.sh --check`, `nix fmt -- --ci`, statix, deadnix → green

## Review triage

- codex-plan r1: 3 findings
- codex-plan r1 F1 [blocker] NixOS wantedBy links bare templates into .wants => fixed (redesign: the package installs upstream's files; plan re-approved)
- codex-plan r1 F2 cfg.package without src throws in the module probe => fixed (no module probe in the redesign)
- codex-plan r1 F3 O3 must check the receiver and the socket, not only the daemon => fixed (O3 row)
- codex-plan r2: 2 findings
- codex-plan r2 F1 [blocker] checks.session-units' exact manifest would refuse the two templates => fixed (step 2 extends that check instead of adding one)
- codex-plan r2 F2 the condition tests the executable, not services.tailscale => fixed (Design wording)
- codex-diff r1: 2 findings
- codex-diff r1 F1 the WantedBy grep passes with an empty value or no [Install] header => fixed (9ec9c4d4)
- codex-diff r1 F2 the generated checks under both pins were not recorded => fixed (the Evidence line above)
