---
status: approved
issue: 2252
spec: spec/2026-12-13-2252-overlay-pkgs-dedup.md
tiers:
  1: "standard — changes how every caller's package set is built, with regression entries in step 2"
  2: "light — two entries in an existing proof that three checks force"
  3: "standard — a new check that the opt-in changes no built derivation"
  4: "light — documentation only"
  5: "light — internal notes and a measurement"
reviewers:
  - codex (plan): agent-team plan review, since not every step is light
  - codex (diff): agent-team diff review, by a provider other than the implementer
files:
  - flake.nix
  - tests/overlay-semantics.nix
  - tests/overlay-opt-in.nix
  - docs/manual/configuration.md
  - modules/AGENTS.md
  - plan/2026-12-13-2252-overlay-pkgs-dedup.md
dependencies: []
---

# Plan: Avoid redundant Nixpkgs overlay fixpoint evaluations in Nixarchy modules

Decisions carried over from the spec (revised after the Codex plan review, with the owner's choice of 2026-12-13):
- `overlays.default` adds `nixarchyOverlay = self.outPath`.
- `lib.overlayPkgs` returns a set unchanged when its marker equals this revision's `self.outPath`, and otherwise extends it as today. That covers sets with no marker and sets marked by another revision, and it keeps #2014's semantics.
- There is no automatic sharing with Home Manager. A configuration that lists `nixarchy.overlays.default` in `nixpkgs.overlays` gets one fixpoint for NixOS and every `useGlobalPkgs` user, because `modules/nixos.nix:423` and `modules/home.nix:16` already call `overlayPkgs` on the `pkgs` they receive.
- `modules/nixos.nix` and `modules/home.nix` do not change, so a user's own Home Manager `pkgs` keeps winning.
- This narrows the intent's outcome to an opt-in, by the owner's decision; the PR says so.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| `overlayPkgs` on a set with this revision's overlay returns it unchanged, keeping a later consumer override | `checks.options-system`, `checks.options-home`, `checks.stable-eval` (entry `laterOverride` in `overlay-semantics.nix`'s `systemProof`) | pre-merge |
| A set marked by another revision is extended again with this revision's overlay | the same checks (entry `otherRevision`) | pre-merge |
| #2014's consumer-overlay cases unchanged | the same checks (the existing entries) | pre-merge |
| Mode A unchanged | `checks.options-files` | pre-merge |
| With the opt-in, one fixpoint for NixOS and four Home Manager users | `NIX_SHOW_STATS` before and after, numbers in the PR | pre-merge |
| The opt-in changes no built derivation: the system `toplevel` and a Home Manager user's activation package are identical with and without the overlay in `nixpkgs.overlays`, and the overlay replaces no nixpkgs attribute | `checks.overlay-opt-in` | pre-merge |
| A user can find the opt-in, understand when it helps, apply it and confirm it worked | the manual section from step 3, linked from the Home Manager section and checked by the docs checks | pre-merge |

## Steps

1. `flake.nix:1414`, `overlays.default`: compose one more extension `(_: _: { nixarchyOverlay = self.outPath; })`. `flake.nix:1805`: `overlayPkgs = pkgs: if (pkgs.nixarchyOverlay or null) == self.outPath then pkgs else pkgs.extend self.overlays.default;`. → verify with `nix build .#checks.x86_64-linux.options-system .#checks.x86_64-linux.options-home .#checks.x86_64-linux.stable-eval`, which force the existing #2014 proofs.
   Deps: none
   Traps: §5, run `nix fmt`, read `git diff --stat`, and `git add` before evaluating; §12, grep every reader of `overlays.default` and `overlayPkgs` (`installer/`, `tests/`, `modules/`) first; §6, the options shards are the VM tier, so the runners must be idle, and `stable-eval` runs one at a time under the flock.
   Skills: nix-language
2. `tests/overlay-semantics.nix`, `systemProof` (line 113): add `laterOverride`, built from `extend` (line 4) applied to `nixos.pkgs` and then a consumer overlay `(final: prev: { omarchy = prev.omarchy.overrideAttrs { NIXARCHY_LATER = "kept"; }; })`, reading `(inputs.self.lib.overlayPkgs p).omarchy.NIXARCHY_LATER`, expected `"kept"`. Add `otherRevision`, built from `nixos.pkgs.extend (_: _: { nixarchyOverlay = "another revision"; })`, reading `(inputs.self.lib.overlayPkgs p).nixarchyOverlay == inputs.self.outPath` as a string, expected `"true"`. Both go into the `compare` that already fails with a named mismatch. → verify with the three checks above. Break proofs: undo step 1's `overlayPkgs` change and watch `laterOverride` fail by name; make the condition ignore the revision (`pkgs ? nixarchyOverlay`) and watch `otherRevision` fail. Restore each time with `git checkout HEAD --`.
   Deps: 1
   Traps: §1, read the mismatch line, not just the exit status; §5, restore with `git checkout HEAD --`.
   Skills: none
3. New `tests/overlay-opt-in.nix`, wired in `flake.nix` beside `stable-eval` (line 2418) as `checks.overlay-opt-in`. It takes the reference configuration with one Home Manager user (`home-manager.useGlobalPkgs = true`, `programs.nixarchy.enable = true`), and the same configuration extended with `nixpkgs.overlays = [ inputs.self.overlays.default ]`. It asserts three things, each with a message naming what differs:
   - the two `system.build.toplevel.drvPath` are equal;
   - the user's `home.activationPackage.drvPath` is equal in both;
   - `builtins.filter (n: pkgs ? ${n}) (builtins.attrNames (overlays.default pkgs pkgs))` is empty, so the overlay replaces nothing nixpkgs has. That held when this plan was written (`[]`). The first two can only hold while it does, and when they fail this one says why.
   This is the guarantee the manual gives users, and the reason the opt-in is safe. → verify with `nix build .#checks.x86_64-linux.overlay-opt-in`. Break proof: add `hello = prev.hello.overrideAttrs { NIXARCHY_BREAK = 1; };` to the overlay, and watch the check fail naming `hello`; restore with `git checkout HEAD --`.
   Deps: 1
   Traps: §5, `git add` the new file before evaluating (a flake sees only tracked files), and compare drvPaths within one tree, never across commits; §4, a new `checks.<name>` is built by the generated step with no workflow edit; §6, two `toplevel` evaluations are the options tier in memory, so the runners must be idle.
   Skills: nix-language
4. `docs/manual/configuration.md`: a new section, **"Faster evaluation with several Home Manager users"**, placed beside the Home Manager setup and linked from it. It must say, in this order:
   - **Who it is for:** a NixOS configuration with Home Manager under `home-manager.useGlobalPkgs = true`, especially with several users or many hosts. Standalone Home Manager and `useGlobalPkgs = false` gain nothing.
   - **What it costs today:** nixarchy builds its package set on top of your `pkgs` once for the system and once more for every Home Manager user, which is a full nixpkgs evaluation each time. Give the PR's measured numbers.
   - **The opt-in**, as a copyable block: `nixpkgs.overlays = [ inputs.nixarchy.overlays.default ];` in the NixOS configuration.
   - **What changes:** NixOS and every `useGlobalPkgs` user then share one evaluation. The packages are identical, so nothing on the machine changes.
   - **What it does not change:** a Home Manager `pkgs` you set yourself (`home-manager.extraSpecialArgs.pkgs` or a per-user `_module.args.pkgs`) is still used, and still gets its own evaluation. Your overlays listed after nixarchy's still override nixarchy's packages.
   - **How to check nothing changed:** the `toplevel.drvPath` before and after must be identical, and nixarchy's own `checks.overlay-opt-in` asserts the same on every pull request. Give the command as a copyable block. An identical drvPath means nothing will be rebuilt or changed on the machine.
   - **How to check it helped:** time the same `nix eval` before and after.
   - **Why it is not automatic:** nixarchy cannot tell from inside a module that your Home Manager `pkgs` is the system's, so it does not assume it.
   → verify with the docs checks `generated-checks.sh` prints (links, spelling and the manual's lists), and read the rendered page once with `nix run .#docs-serve` or the docs build.
   Deps: 1, 2, 3
   Traps: §4, a hand-maintained list fails open, so a new *page* would need every index; a section in an existing page needs none. The docs house style is in `docs/AGENTS.md`.
   Skills: none
5. `modules/AGENTS.md`, at the anchor `flake.nix:1804` points to: the marker, why it is keyed to `self.outPath`, and why sharing is opt-in (the Home Manager `pkgs` override, Codex plan review F1). Then take the measurement: the reference configuration extended with users `a`–`d` (Home Manager, `programs.nixarchy.enable = true`, `useGlobalPkgs = true`) and `nixpkgs.overlays = [ overlays.default ]`; `NIX_SHOW_STATS=1 nix eval --no-eval-cache` of a list holding the system's and the four users' `programs.nixarchy.package.drvPath`; on the parent commit and on this one; compare `cpuTime` and `nrThunks`. The numbers go in the PR and in step 3's section. → verify with `checks.why-pointers`.
   Deps: 1, 2
   Traps: §6, the measurement is evaluation, so it runs one at a time under the flock; it is for the PR, not a check.
   Skills: none

## Post-merge

1. None beyond the usual deploy, which the owner schedules.

## Tests

- `checks.options-system`, `options-home`, `options-files`, `stable-eval`, `overlay-opt-in`, `why-pointers` → exit 0, on main's pin and edge's.
- The generated cheap tier on main's pin → exit 0.

## Rollback

Revert the merge commit. Without the marker, `overlayPkgs` extends every set again, which is today's behaviour.

## Deviations

- Step 4: the manual no longer promises that the opt-in rebuilds nothing on every machine. It holds for the reference machine (`checks.overlay-opt-in`). An overlay of the consumer's own, listed after nixarchy's, that changes a nixarchy package now takes effect, where before nixarchy's second extension discarded it. That is `laterOverride`'s own case, and it changes the derivation. The section says so and gives the `drvPath` comparison as the consumer's check (Codex diff review F1).
- Step 4: the snippet uses the manual's own flake binding (`nixarchy.overlays.default`, in the inline module), not `inputs`, which that example never passes; the timed command adds `--no-eval-cache` (F2, F3).
- Done when: `options-home` forces only `homeProof`, so the new `systemProof` entries are reached by `options-system` and `stable-eval`, not by `options-home`, which still guards the existing Home Manager entries.

## Evidence

- 1: `flake.nix` (`overlays.default` carries `nixarchyOverlay = self.outPath`; `lib.overlayPkgs` returns a set carrying this revision's marker unchanged)
- 2: `nix build .#checks.x86_64-linux.stable-eval` → exit 0
- 2 red: `overlayPkgs = pkgs: pkgs.extend self.overlays.default` (idempotence removed), `nix eval .#checks.x86_64-linux.{stable-eval,options-system}.drvPath` → `laterOverride: got lost, expected kept`, both
- 2 red: `if pkgs ? nixarchyOverlay then pkgs else …` (any revision's marker accepted), same evals → `otherRevision: got false, expected true`, both
- 3: `nix build .#checks.x86_64-linux.overlay-opt-in` → exit 0
- 3 red: overlay also overrides `hello`, `nix eval .#checks.x86_64-linux.overlay-opt-in.drvPath` → `nixarchy.overlays.default replaces nixpkgs attributes, so the opt-in changes them too: hello`
- 4: `docs/manual/configuration.md` ("Faster evaluation with several Home Manager users", linked from the Home Manager setup); `nix build .#checks.x86_64-linux.docs-lists` → exit 0
- 5: `modules/AGENTS.md`; `nix build .#checks.x86_64-linux.why-pointers` → exit 0
- 5: measurement, reference configuration plus four Home Manager users with the opt-in, `NIX_SHOW_STATS=1 nix eval --impure --no-eval-cache`, all five package drvPaths identical within each tree → before (c7fe0ee3): cpuTime 8.68 s, nrThunks 6,019,109, GC heap 604 MB; after: cpuTime 3.64 s, nrThunks 2,826,618, GC heap 403 MB
- 2: `nix build .#checks.x86_64-linux.{options-system,options-home,options-files}` at 046b7cfb → exit 0, all three; f50db2ab after it changes only the manual, the plan and where `overlay-opt-in` sits in `flake.nix`
- 2: at f50db2ab, `nix build .#checks.x86_64-linux.{overlay-opt-in,why-pointers,docs-lists,stable-eval}` → exit 0, all four
- 2: edge pin, a trial merge of f50db2ab into `origin/edge` (merges clean), every target `generated-checks.sh` prints (233) → exit 0

## Review triage

- codex-plan r1: 6 findings
- codex-plan r1 F1 [blocker] `useGlobalPkgs = true` does not prove a Home Manager user's `pkgs` is the system's: `extraSpecialArgs.pkgs` or a per-user `_module.args.pkgs` overrides Home Manager's `mkDefault`, and automatic sharing would ignore that override => fixed (spec revised: no automatic sharing, an opt-in instead; owner's decision, 2026-12-13)
- codex-plan r1 F2 [blocker] `overlay-semantics` is a fixture, not a check; its proofs are forced by `options-system`, `options-home` and `stable-eval`, and Mode A's comparison is in `options-files` => fixed (Done-when and steps name those checks)
- codex-plan r1 F3 [blocker] The sharing assertion could not fail as written => fixed (sharing removed; the new entries go into `systemProof`'s `compare`, with a break proof each)
- codex-plan r1 F4 Step 2 named `nixos.nix:370`, a comment, outside the `cfg.enable` block => fixed (`nixos.nix` and `home.nix` no longer change)
- codex-plan r1 F5 A boolean marker accepts another revision's overlay => fixed (marker is `self.outPath`, with an `otherRevision` entry)
- codex-plan r1 F6 The measurement named no fixture, projection or statistic => fixed (step 3 names all three)
- codex-diff r1: 5 findings
- codex-diff r1 F1 [blocker] The manual promises that the opt-in rebuilds nothing, and an overlay of the consumer's own, listed after nixarchy's, that overrides `omarchy` is a counterexample => fixed (the promise is scoped and the case is described; Deviations)
- codex-diff r1 F2 The snippet takes `inputs`, which the manual's flake example never passes => fixed (it uses `nixarchy.overlays.default` in the example's own module)
- codex-diff r1 F3 The timed `nix eval` can hit the evaluation cache => fixed (`--no-eval-cache`)
- codex-diff r1 F4 [blocker] No results recorded for options-files, options-system, options-home, or on edge's pin => fixed (options shards at 046b7cfb, the cheap tier at f50db2ab, and the generated checks on a trial merge into edge; Evidence)
- codex-diff r1 F5 `overlay-opt-in` is declared beside `coexistence` and splits its comment from it => fixed (moved beside `stable-eval`)
