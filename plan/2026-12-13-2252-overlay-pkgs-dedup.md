---
status: draft
issue: 2252
spec: spec/2026-12-13-2252-overlay-pkgs-dedup.md
tiers:
  1: "standard — changes how every caller's package set is built, with a regression case in step 3"
  2: "standard — shares the system set with Home Manager users, with a regression case in step 3"
  3: "light — two cases in the existing overlay-semantics check"
  4: "light — documentation only"
reviewers:
  - codex (plan): agent-team plan review, since not every step is light
  - codex (diff): agent-team diff review, by a provider other than the implementer
files:
  - flake.nix
  - modules/nixos.nix
  - modules/home.nix
  - modules/AGENTS.md
  - tests/overlay-semantics.nix
  - plan/2026-12-13-2252-overlay-pkgs-dedup.md
dependencies: []
---

# Plan: Avoid redundant Nixpkgs overlay fixpoint evaluations in Nixarchy modules

Decisions carried over from the approved spec:
- `overlays.default` adds `nixarchyOverlay = true` to the set it builds.
- `lib.overlayPkgs` returns its argument unchanged when the argument has that attribute, and otherwise extends it as today. That keeps #2014's `pkgs.extend` semantics, and it keeps the overrides of a consumer overlay listed after ours.
- With `home-manager.useGlobalPkgs = true`, `modules/nixos.nix` hands its own `nixarchyPkgs` to every Home Manager user through a shared module's `_module.args.nixarchySharedPkgs`.
- `modules/home.nix` reads it through `config._module.args.nixarchySharedPkgs or …`, because a module argument cannot have a `?` default (§5).
- With `useGlobalPkgs = false`, or in standalone Home Manager, nothing is shared.
- Mode A is unchanged: the shared module is added only under `cfg.enable`.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| `lib.overlayPkgs` on a set that already has the overlay returns it unchanged, keeping later overrides | `checks.overlay-semantics` (case "already applied") | pre-merge |
| Under NixOS with `useGlobalPkgs = true`, Home Manager users reuse the system's set; with `false` they do not | `checks.overlay-semantics` (case "shared with Home Manager") | pre-merge |
| Mode A and the existing #2014 cases unchanged | `checks.options-system`, `checks.options-home`, `checks.overlay-semantics` | pre-merge |
| Evaluation cost falls on a four-user fixture | `NIX_SHOW_STATS` before and after, numbers in the PR | pre-merge |

## Steps

1. `flake.nix:1414`, `overlays.default`: compose one more extension that adds `nixarchyOverlay = true;`. `flake.nix:1805`: `overlayPkgs = pkgs: if pkgs ? nixarchyOverlay then pkgs else pkgs.extend self.overlays.default;`. → verify with `nix build .#checks.x86_64-linux.overlay-semantics`.
   Deps: none
   Traps: §5, run `nix fmt`, read `git diff --stat`, and `git add` before evaluating; §12, grep for every reader of `overlays.default` (`installer/`, `tests/`) before changing what it builds.
   Skills: nix-language
2. `modules/nixos.nix`: beside the existing `home-manager.sharedModules` under `cfg.enable` (around line 370), add `lib.optional config.home-manager.useGlobalPkgs { _module.args.nixarchySharedPkgs = nixarchyPkgs; }`. `modules/home.nix:16`: `nixarchyPkgs = config._module.args.nixarchySharedPkgs or (inputs.self.lib.overlayPkgs pkgs);`. → verify with `checks.overlay-semantics`, `checks.options-home` and `checks.coexistence`. The coexistence fixtures `home-pkgs-other-conflict` and `home-extra-special-args` cover Home Manager's own `pkgs`.
   Deps: 1
   Traps: §5, a module argument cannot have a `?` default; §7, plain assignment on the list. If reading `config._module.args` inside `home.nix`'s `let` recurses, read it the way `home.nix` already reads its other `_module.args`, and record that under Deviations.
   Skills: nix-language, home-manager
3. `tests/overlay-semantics.nix`: case "already applied": `pkgs` with `nixarchy.overlays.default` and then a consumer overlay setting `omarchy = prev.omarchy.overrideAttrs { NIXARCHY_LATER = "kept"; }`; assert `(lib.overlayPkgs p).omarchy.NIXARCHY_LATER == "kept"`. Case "shared with Home Manager": the existing NixOS fixture with two users and `useGlobalPkgs = true` asserts each user's `config._module.args ? nixarchySharedPkgs`, and a `useGlobalPkgs = false` copy asserts that neither has it. → verify with `nix build .#checks.x86_64-linux.overlay-semantics`; break proof for each case: undo step 1 or step 2, watch the case fail by name, restore with `git checkout HEAD --`.
   Deps: 1, 2
   Traps: §1, both directions, and read why it failed; §5, restore with `git checkout HEAD --`.
   Skills: none
4. `modules/AGENTS.md`, at the anchor `flake.nix:1804` points to: one paragraph on the marker and the sharing, and why a set without the marker is still extended. Measure `NIX_SHOW_STATS=1 nix eval` of a four-user `useGlobalPkgs` fixture before and after, for the PR rather than for a check. → verify with `checks.why-pointers`.
   Deps: 1, 2
   Traps: §6, the measurement is evaluation, so it runs one at a time under the flock.
   Skills: none

## Post-merge

1. None beyond the usual deploy, which the owner schedules.

## Tests

- `checks.overlay-semantics`, `options-system`, `options-home`, `coexistence`, `why-pointers` → exit 0, on main's pin and edge's.
- The generated cheap tier on main's pin → exit 0.

## Rollback

Revert the merge commit. Without the marker, `overlayPkgs` extends every set again, which is today's behaviour.

## Deviations

None yet.

## Evidence

## Review triage

- codex-plan r1: 6 findings
- codex-plan r1 F1 [blocker] `useGlobalPkgs = true` does not prove a Home Manager user's `pkgs` is the system's: `extraSpecialArgs.pkgs` or a per-user `_module.args.pkgs` overrides Home Manager's `mkDefault`, and step 2 would ignore that override for nixarchy's packages => deferred: spec reopened, sharing design back to the owner
- codex-plan r1 F2 [blocker] `overlay-semantics` is a fixture, not a check; its proofs are forced by `options-system`, `options-home` and `stable-eval`, and Mode A's closure comparison is in `options-files` => open, carried into the revised plan
- codex-plan r1 F3 [blocker] The sharing assertion cannot fail as written: `_module` is stripped from the exported config, the fixture has one user, and reverting `home.nix` alone stays green => open, carried into the revised plan
- codex-plan r1 F4 Step 2 named `nixos.nix:370`, a comment; the `cfg.enable` block starts at line 1149, and `home.nix` has no existing `_module.args` read to copy => open, carried into the revised plan
- codex-plan r1 F5 A boolean marker accepts another nixarchy revision's overlay and would keep its recipes => open: key the marker to the flake revision
- codex-plan r1 F6 The performance measurement names no fixture, projection or statistic => open, carried into the revised plan
