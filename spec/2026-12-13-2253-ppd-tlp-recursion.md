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

The open question gets this answer: **nixarchy prefers power-profiles-daemon over nixos-hardware's default TLP**, and defers to TLP only when the user chose it. Omarchy's power menu and `omarchy-powerprofiles-set` drive power-profiles-daemon, so a laptop profile's `mkDefault` should not switch them off unasked. nixos-hardware's laptop module (at the locked input) computes `tlp.enable = mkDefault (!config.services.power-profiles-daemon.enable)`, so with ppd on, TLP comes out false and the nixpkgs assertion holds.

`highestPrio` is read from the definitions' priorities, so it never forces the nixos-hardware expression that reads ppd. That is what breaks the cycle. A one-line comment at the line points at `modules/AGENTS.md`, where the reasoning goes.

Probed on the reference configuration plus `nixos-hardware.nixosModules.common-pc-laptop`, before this was written:

| configuration | before | after |
|---|---|---|
| laptop profile only | `infinite recursion encountered` | ppd on, TLP off |
| plus `services.tlp.enable = true` | ppd off, TLP on | ppd off, TLP on |
| plus `services.power-profiles-daemon.enable = false` | ppd off, TLP on | ppd off, TLP on |
| no laptop profile, `services.tlp.enable = lib.mkDefault true` | ppd off, TLP on | ppd on, TLP on: NixOS's conflict assertion fails |

Either explicit override already broke the cycle before this change. The last row is the trade-off under Risks.

## Alternatives rejected

- **Defer to TLP whenever nixos-hardware is present.** Nothing in a configuration reliably says nixos-hardware is imported, and the result would silently turn off the power menu's daemon on every such laptop.
- **A different priority on our side.** Both expressions read each other's value whatever their priority, so no priority breaks the cycle.
- **Reading `definitionsWithLocations` or `files` to tell the laptop profile's definition from a user's.** Probed on 2026-12-14: both still recurse. The module system sorts definitions by `mkOrder`, which forces each value, the profile's included. Only `highestPrio` is readable without forcing a value. It would also depend on a path inside another repository.

## Risks

- **A configuration that works today stops evaluating.** With `services.tlp.enable = lib.mkDefault true` and no laptop profile, `main` gives ppd off and TLP on. After this change it gives both on, and NixOS's own assertion fails the build with its conflict message. A `mkDefault` is no longer read as the user's choice, because the laptop profile's own `mkDefault` cannot be told apart from it without the recursion. No nixos-hardware profile writes `mkDefault true` itself (at the locked input, the four that touch TLP set `false` or read ppd), so this reaches a user's own configuration or a third-party module. The owner accepted the trade-off on 2026-12-14, after Codex's diff review found it. The fix for such a user is plain `true`. The manual's TLP row says so, a coexistence fixture records it, the commit subject names it for the release notes, and the release's Discussions post carries the migration line (AGENTS.md §14).
- Beside the laptop profile, a user's `lib.mkDefault true` gets `conflicting definition values`: with ppd on, the profile's own `mkDefault` computes `false`. Without nixarchy, ppd is off, the profile computes `true` and the two merge. So the conflict comes from nixarchy's preference for ppd, and the fix is again plain `true`.
- Mode A: the line sits under `cfg.enable`, so with nixarchy off nothing changes. `checks.options-*` assert both states.

## Verification

- Three fixtures in `tests/coexistence/fixtures.nix` import the real `inputs.nixos-hardware.nixosModules.common-pc-laptop` (through the reference's `specialArgs.inputs`). `checks.coexistence` asserts: the profile alone gives ppd on and TLP off; plus `services.tlp.enable = true` gives ppd off and TLP on; plus `services.power-profiles-daemon.enable = false` gives ppd off and TLP on. The last two also assert every `config.assertions` holds. The first fails today with infinite recursion (§1 break proof in the PR).
- A fourth fixture without the laptop profile sets `services.tlp.enable = lib.mkDefault true` and asserts what the trade-off produces: ppd on, TLP on, and NixOS's power-daemon conflict assertion failing. It records the behaviour, so a later change to it shows up as a diff.
- `modules/AGENTS.md`'s table gets the measured "before" cells above, not recursion.
- The stable nixpkgs pin: `checks.stable-eval` extends its `stableVm` with the laptop profile and asserts ppd on and TLP off.
- Mode A: `checks.options-files` (the disabled-versus-unimported closure comparison) passes; the cheap tier passes on main's pin and edge's. `coexistence` is excluded from the generated set, so it is built by name.
