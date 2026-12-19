---
status: approved
issue: 2350
tiers:
  1: "standard — two new template user units in modules/services/tailscale.nix, gated on the source; checked by a new eval check"
  2: "standard — a new eval-only check, proven red without step 1"
  3: "light — one ledger reason and one docs paragraph"
reviewers:
  - "codex (diff) — agent-team diff review"
files:
  - plan/2026-12-19-2350-tailscale-bridge-units.md
  - modules/services/tailscale.nix
  - tests/tailscale-bridge-units.nix
  - flake.nix   # registers checks.tailscale-bridge-units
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

- **O1.** With `services.tailscale.enable` on a quattro source that ships
  the bridge, both templates are installed user units. Their `ExecStart`
  names a store `tailscaled` and the package's `omarchy-tailscale-receive`,
  and no `/usr/` path.
- **O2.** Without `services.tailscale.enable`, or on a source without the
  bridge (main's v4.6.1 tag), neither unit exists, so Mode A and main change
  nothing.
- **O3.** A bridge comes up on a real desktop: `omarchy tailscale bridge add`
  starts `omarchy-tailscale-bridge@<name>.service`.

## Design

`modules/services/tailscale.nix` gains a second `mkIf`:
`cfg.enable && config.services.tailscale.enable && shipsBridge`, where
`shipsBridge` is `builtins.pathExists
"${cfg.package.src}/default/systemd/user/omarchy-tailscale-bridge@.service"`.
That is the source test carries.md step 3 asks for (`modules/nixos.nix:1890`
does the same). It declares `systemd.user.services."omarchy-tailscale-bridge@"`
and `"omarchy-tailscale-bridge-receive@"` with upstream's bodies:

- the same descriptions, ordering (`after`, `wants`, `bindsTo`, `partOf`)
  and restart policy;
- the same `[Install]` targets;
- the same conditions, except `ConditionPathExists=/usr/bin/tailscaled`,
  which can never hold here and is replaced by the module gate;
- `ExecStart` from `config.services.tailscale.package`'s `tailscaled`, and
  `${cfg.package}/bin/omarchy-tailscale-receive`;
- `path = [ "/run/current-system/sw" ]`, as every other declared omarchy
  unit has (the receiver calls `tailscale` and omarchy commands).

The gate is `services.tailscale.enable`, not nixarchy's `services.tailscale`
toggle: the bridge script needs `tailscale` and `tailscaled` on PATH, which
any Tailscale-enabled system has, whoever turned it on.

Rejected:

- Linking upstream's unit files out of the package and rewriting `/usr/bin`
  with sed. The module declares units rather than links them, because the
  bodies name store paths and the package is not the module's to patch
  (`docs/internals/modules/nixos.md`).
- Declaring them without the Tailscale gate. Without `tailscale` on PATH, the
  bridge script fails anyway, and an always-present unit is noise.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 both templates installed with store ExecStarts | `checks.tailscale-bridge-units` | pre-merge |
| O2 absent without Tailscale and on the tag | the same check's off case; the check under main's pin | pre-merge |
| O3 a bridge comes up on a real desktop | `omarchy tailscale bridge add` on an edge machine with Tailscale on, then `systemctl --user is-active omarchy-tailscale-bridge@<name>` | post-merge |

## Steps

1. `modules/services/tailscale.nix`: the second `mkIf` from Design
   → verify by step 2's check.
   Deps: none
   Traps: `${PORT}` in a Nix string is `\${PORT}`; root §7 priorities (plain
   assignment for attrsets); Mode A (`cfg.enable` gates it).
   Skills: none
2. `tests/tailscale-bridge-units.nix`, registered in `flake.nix`: evaluate
   `nixosConfigurations.vm` with `services.tailscale.enable = true`. Assert
   that both unit texts exist, that `ExecStart` names a store `tailscaled`
   and a receive binary that exist, and that there is no `/usr/`. Assert that
   neither unit exists with Tailscale off. Under a source without the bridge,
   assert absence.
   → verify by `nix build .#checks.x86_64-linux.tailscale-bridge-units`, red
   with step 1 removed; and under main's pin in a scratch tree.
   Deps: 1
   Traps: §1 break first; carries.md step 2 (both pins);
   `checks.test-registration`.
   Skills: none
3. `data/bin-ledger.nix` (`omarchy-tailscale-bridge`'s reason) and
   `docs/internals/modules/nixos.md` (the "deliberately absent" paragraph):
   say the bridge templates are declared by `modules/services/tailscale.nix`
   → verify by `checks.bin-ledger`.
   Deps: 1
   Traps: none
   Skills: none

## Post-merge

1. The edge run publishes it; then O3 on a machine with Tailscale on, and
   close #2350.

## Tests

- `nix build .#checks.x86_64-linux.tailscale-bridge-units` → green; red
  without step 1.
- The generated checks under both pins (carries.md step 2), and
  `readme-counts.sh --check`.

## Rollback

Revert the commit on edge-candidate.

## Deviations

None yet.

## Evidence

## Review triage
