---
status: approved
issue: 2014
spec: spec/2026-11-30-2014-overlay-semantics.md
coders:
  1: codex # the regression must hit the real NixOS and Home Manager consumers
  2: codex # module argument laziness and package set scope need careful evaluation
  3: codex # update the module guidance where it explains the implementation
reviewers:
  - agy # verify the draft covers the approved design and can prove each criterion
  - agy # review the completed diff independently of the Codex implementer
files:
  - flake.nix
  - modules/nixos.nix
  - modules/apps.nix
  - modules/services/agent-local.nix
  - modules/AGENTS.md
  - modules/services/default.nix
  - tests/options.nix
  - tests/stable-eval.nix
  - tests/overlay-semantics.nix
  - plan/2026-11-30-2014-overlay-semantics.md
dependencies: []
---

# Plan: Preserve Nixpkgs overlay semantics in Nixarchy modules

Use the consumer's own `pkgs.extend` in the existing flake helper. Share a lazy result between the NixOS module, app module and local-agent service. Home Manager resolves its own package set, including standalone and per-user configurations. Keep global `nixpkgs.overlays` and the package option override contract as they are.

## Steps

1. `tests/options.nix:4117`, `tests/stable-eval.nix:37` and `flake.nix:2418`. Replace the tests that prohibit `extend` with a consumer overlay that collides on `gliff`, using `gliff = prev.hello` and giving ImageMagick an input from `final.gliff`. Share the small fixture in `tests/overlay-semantics.nix` where both checks need it. Pass `stableInputs` explicitly to that fixture on the stable check so both the modules and Home Manager use the right pin (#1200). Compare the enabled NixOS greeter publisher's full `ExecStart` with the same package set's `pkgs.extend inputs.self.overlays.default`. Resolve `gliff` via `newScope` and compare its derivation with the same reference. Use a consumer `callPackage` override whose observable result appears in an Omarchy derivation and compare against the reference. Keep the app and local-agent coverage by comparing their resolved package derivations with the shared package set, and verify that an explicit `programs.nixarchy.package` override still wins. Instantiate Home Manager with its own package set and compare the resolved Omarchy derivation with the result of extending that set. Keep the greeter hook comparison as a scope check, since it has no ImageMagick dependency. Force derivation paths and discard string context at the boundary to the evaluation-only check. Run the existing disabled/import-absent comparison in `options-files` to verify the full system derivation. Run collision checks on unstable and stable with today's helper and capture the expected red output. A new test file must be tracked for a Git flake to see it.
2. `flake.nix:1830`, `modules/nixos.nix:14` and `:382`, `modules/apps.nix:11`, `modules/services/agent-local.nix:5` and `:56`, and `modules/services/default.nix:68`. Replace the shallow merge with `pkgs: pkgs.extend self.overlays.default`. Give the root module one unconditional lazy `_module.args.nixarchyPkgs` definition outside the existing feature-gated body at `modules/nixos.nix:1029`. An inline module in the import list can declare the argument while keeping its value lazy. Route the app and service consumers through that binding and remove their unused parameters and import arguments. Keep `modules/home.nix`'s single local binding and preserve consumers' configured package overrides. The helper must preserve the Nixpkgs fixpoint, wrapped callPackage and newScope semantics. Leave global overlay registration to the consumer. Rerun the failing comparison, option shards and stable evaluation, and confirm all affected consumers resolve the shared binding.
3. `modules/AGENTS.md:148` and `modules/services/default.nix:55`. Replace the description of the shallow merge and anti-extend assertions with the real extension and shared argument scope. On the same host, evaluator and pins, measure the same enabled greeter/app/service selection using the tree before #2013 and the repaired tree. Force the same outputs with the evaluation cache disabled, record elapsed time and available evaluation counters, and inspect the source to confirm NixOS instantiates one extended set. Compare the disabled and import-free system derivations within each test tree.

## Tests

Run `checks.x86_64-linux.options-system`, `options-home`, `options-files`, `options-shards`, and `stable-eval` on the committed tree. Record the unfixed and fixed regression outcomes, same-tree Mode A comparison, and comparable evaluation measurements. Verify the complete generated pre-push set and any other claimed checks reached by the diff according to the repository load tiers. Run `nix fmt -- --ci`, statix and deadnix.

## Rollback

Revert the overlay repair commit to restore the prior implementation. A rollback also restores the known consumer-overlay mismatch from #2014. A host rollout can fall back to its previous known-good generation.

## Deviations

- The generated registration check flags every top-level test file without a direct flake check entry. Register the shared fixture in the existing helper exemption in `tests/test-registration.nix`. The options and stable checks already import and execute it.
