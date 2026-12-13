---
status: approved
issue: 2253
intent: intent/2026-12-13-2253-ppd-tlp-recursion.md
---

# Spec: Break the power-profiles-daemon and TLP default cycle with nixos-hardware laptops

## Design

`modules/nixos.nix:1947` changes from

```nix
power-profiles-daemon.enable = lib.mkDefault (!config.services.tlp.enable);
```

to read TLP's value only when somebody set it above default priority:

```nix
power-profiles-daemon.enable = lib.mkDefault (
  !(options.services.tlp.enable.highestPrio < 1000 && config.services.tlp.enable)
);
```

The open question gets this answer: **nixarchy prefers power-profiles-daemon over nixos-hardware's default TLP**, and defers to TLP only when the user chose it. Omarchy's power menu and `omarchy-powerprofiles-set` drive power-profiles-daemon, so a laptop profile's `mkDefault` should not switch them off unasked. The NixOS laptop module computes `tlp.enable = mkDefault (!ppd.enable && !tuned.enable)`, so with ppd on, TLP comes out false and the nixpkgs assertion holds.

`highestPrio` is read from the definitions' priorities, so it never forces the nixos-hardware expression that reads ppd. That is what breaks the cycle. A one-line comment at the line points at `modules/AGENTS.md`, where the reasoning goes.

Probed on the reference configuration plus `nixos-hardware.nixosModules.common-pc-laptop`, before this was written:

| configuration | before | after |
|---|---|---|
| laptop profile only | `infinite recursion encountered` | ppd on, TLP off |
| plus `services.tlp.enable = true` | — | ppd off, TLP on |
| plus `services.power-profiles-daemon.enable = false` | — | ppd off, TLP on |

## Alternatives rejected

- **Defer to TLP whenever nixos-hardware is present.** Nothing in a configuration reliably says nixos-hardware is imported, and the result would silently turn off the power menu's daemon on every such laptop.
- **A different priority on our side.** Both expressions read each other's value whatever their priority, so no priority breaks the cycle.
- **Reading `definitionsWithLocations` for a nixos-hardware file.** It depends on a path naming convention outside this repository.

## Risks

- A user who writes `services.tlp.enable = lib.mkDefault true` is indistinguishable from the laptop profile, so ppd stays on and nixpkgs' assertion names the conflict. That was already a conflict with the laptop profile's own `mkDefault`; the fix is plain `true`. The manual's power section says so.
- Mode A: the line sits under `cfg.enable`, so with nixarchy off nothing changes. `checks.options-*` assert both states.

## Verification

- A fixture `nixos-hardware-laptop` in `tests/coexistence/fixtures.nix` imports the real `inputs.nixos-hardware.nixosModules.common-pc-laptop`, and `checks.coexistence` asserts ppd on and TLP off. A second fixture adds `services.tlp.enable = true` and asserts ppd off and TLP on, with no assertion failure. The first fails today with infinite recursion (§1 break proof in the PR).
- `checks.options-system` passes; the cheap tier passes on main's pin and edge's.
