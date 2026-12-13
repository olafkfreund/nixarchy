---
status: draft
issue: 2253
spec: spec/2026-12-13-2253-ppd-tlp-recursion.md
tiers:
  1: "standard — a module default that decides a power daemon, with a coexistence regression check added in step 2"
  2: "light — two fixtures and their assertions in the existing coexistence check"
  3: "light — documentation only"
reviewers:
  - codex (plan): agent-team plan review, since not every step is light
  - codex (diff): agent-team diff review, by a provider other than the implementer
files:
  - modules/nixos.nix
  - modules/AGENTS.md
  - tests/coexistence/fixtures.nix
  - tests/coexistence/default.nix
  - docs/manual/configuration.md
  - plan/2026-12-13-2253-ppd-tlp-recursion.md
dependencies: []
---

# Plan: Break the power-profiles-daemon and TLP default cycle with nixos-hardware laptops

Decisions carried over from the approved spec:
- nixarchy's power-profiles-daemon default reads `services.tlp.enable` only when the user set it above default priority (`options.services.tlp.enable.highestPrio < 1000`).
- The priority is read from the definitions alone, so the nixos-hardware laptop expression that reads ppd is never forced, and the recursion cannot form.
- nixarchy prefers ppd over nixos-hardware's default TLP, because Omarchy's power menu drives ppd. An explicit `services.tlp.enable = true` still turns ppd off with no assertion failure.
- A user's own `lib.mkDefault true` for TLP cannot be told apart from the laptop profile's. The manual says to write plain `true`.
- Mode A is unchanged: the line is under `cfg.enable`.

Probed before writing: the reference config plus `common-pc-laptop` gives `infinite recursion encountered` today. With the change it gives `{ppd=true; tlp=false}`, with `tlp.enable = true` added `{ppd=false; tlp=true}`, and with `ppd.enable = false` added `{ppd=false; tlp=true}`.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| nixarchy plus nixos-hardware's `common-pc-laptop` evaluates, with ppd on and TLP off | `checks.coexistence` (fixture `nixos-hardware-laptop`) | pre-merge |
| An explicit `services.tlp.enable = true` turns nixarchy's ppd off with no assertion failure | `checks.coexistence` (fixture `nixos-hardware-laptop-tlp`) | pre-merge |
| Mode A unchanged | `checks.options-system` | pre-merge |

## Steps

1. `modules/nixos.nix:1947`: replace the line with `power-profiles-daemon.enable = lib.mkDefault (!(options.services.tlp.enable.highestPrio < 1000 && config.services.tlp.enable));`. Shorten the comment above it to the old reason plus a `# Why: modules/AGENTS.md#<anchor>` pointer. Add the reasoning and the probe table to `modules/AGENTS.md` under a new heading. `options` is already a module argument (line 4). → verify with `nix build .#checks.x86_64-linux.why-pointers .#checks.x86_64-linux.options-system`, then `nix fmt -- --ci`.
   Deps: none
   Traps: §5, an editor hook may reformat `.nix`, so run `nix fmt` and read `git diff --stat`; §6, `options-system` is the VM tier, so the runners must be idle.
   Skills: none
2. `tests/coexistence/fixtures.nix`: add `nixos-hardware-laptop`, which imports `inputs.nixos-hardware.nixosModules.common-pc-laptop`, and `nixos-hardware-laptop-tlp`, which adds `services.tlp.enable = true`. `fixtures.nix` is a plain attrset of modules: if it cannot see `inputs`, `tests/coexistence/default.nix` adds the import when it calls `configOf`, the same way it already threads its other arguments. `tests/coexistence/default.nix`: assert `{ppd=true; tlp=false}` for the first, and `{ppd=false; tlp=true}` with every `config.assertions` true for the second, failing with the fixture's name in the message. → verify with `nix build .#checks.x86_64-linux.coexistence`; break proof: put the old line back, watch the check fail on infinite recursion, then restore step 1.
   Deps: 1 for the green run; the red run uses the old line
   Traps: §1, read why it failed (recursion, not a syntax error); §5, restore with `git checkout HEAD --`, never `git checkout --`; §14, coexistence fixtures are the standing home for this.
   Skills: none
3. `docs/manual/configuration.md`, the power section: one paragraph. nixarchy keeps power-profiles-daemon even when a nixos-hardware laptop profile is imported, `services.tlp.enable = true` chooses TLP, and a `lib.mkDefault true` cannot be told apart from the profile's own default. → verify with the docs checks that `generated-checks.sh` prints.
   Deps: 1
   Traps: none
   Skills: none

## Post-merge

1. None. A laptop with the profile now evaluates; its owner decides when to deploy.

## Tests

- `checks.coexistence`, `checks.why-pointers`, `checks.options-system` → exit 0.
- The generated cheap tier on main's pin → exit 0.

## Rollback

Revert the merge commit. The fixtures go with it, so nothing is left asserting the new behaviour.

## Deviations

None yet.

## Evidence

## Review triage
