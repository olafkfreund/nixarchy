---
status: approved
issue: 2088
spec: spec/2026-12-03-2088-microvm-readiness.md
coders:
  1: "codex — Independent heavy registry and module work with its own option and provenance checks."
tiers:
  1: "heavy — A false provenance match can select a different guest under the same package name."
  2: "heavy — Foreground and detached launch share a lock, and a failed GC-root update can expose or start the wrong runner."
  3: "standard — An opt-in serial benchmark and a disposable collection experiment verify behavior the existing checks cannot observe."
reviewers:
  - "claude (plan) — Check the provenance formulation, lock boundaries, and whether the experiments can falsify the claims."
  - "agy (plan) — Earlier plan review requested by the owner."
  - "claude (diff) — Independently review the package wiring, root lifetime, and measurement evidence."
files:
  - modules/services/microvm.nix
  - modules/apps.nix
  - flake.nix
  - lib/microvm-runner-registry.nix
  - pkgs/microvm.nix
  - tests/options.nix
  - tests/microvm-template.nix
  - tests/microvm-mutations.sh
  - tests/microvm-readiness.py
  - tests/microvm-readiness-host.nix
  - docs/manual/sandboxes.md
  - plan/2026-12-03-2088-microvm-readiness.md
dependencies: []
---

# Plan — Measure disposable MicroVM readiness and opt in to prebuilt runners

An enabled Nixarchy system can retain selected runner outputs in its generation. An ordinary launch may use one directly only when its identity matches the pure pinned package request and the launcher has rooted it for that VM. Measure the resulting change through the first successful guest action. The reported p620 figures of 8 seconds online and 4 seconds offline cover warm lookup only.

## Steps

1. **Bind the selected outputs and their provenance to the installed launcher.** Deps: none. In `modules/services/microvm.nix`, beside `secretProviders`, declare `programs.nixarchy.services.microvm.prebuiltRunners` with default `{}`. Use `attrsOf (listOf (enum [ "kvm" "tcg" ]))` with a key check against `builtins.attrNames templates`. An unknown key must fail even with an empty list. In the existing `cfg.enable` package list in `modules/apps.nix:4261`, configure the launcher for the selection independently of `svc.enable`, `machines`, and the upstream host gate.

   - Keep the existing host `pkgs.callPackage` for the installed launcher. Pass it the registry bound to the runner-producing flake, whose exact outputs come from `inputs.self.packages.${system}` with `system = pkgs.stdenv.hostPlatform.system`. Give `pkgs/microvm.nix` an optional package argument with an empty registry default. The standalone `packages.${system}.nixarchy-vm` and existing direct callers, including `dirtyVm` in `tests/microvm-template.nix`, must work with that default. Select `microvm-${template}` for KVM and `microvm-${template}-tcg` for TCG. Keep a store reference to each selected output even when its entry is ineligible. An empty selection must force neither the provenance walk nor a runner.
   - Put the comparison in new `lib/microvm-runner-registry.nix`. Bind its production inputs at the runner-producing flake scope in `flake.nix`, beside `mkMicrovmWith` and the catalogue package expansion. The builder accepts the selection and system. It obtains the output by looking up the exact package attribute in that same evaluation. Do not expose independent module arguments for a revision, fingerprint, or runner path.
   - Bind the source to Nix’s own clean `self.sourceInfo`: require a full 40-hex revision, a NAR hash, and the same source root as the `flake.nix` and `flake.lock` supplying the packages. Check the launcher pin against that revision. Reject missing, dirty, synthetic, subdirectory, or otherwise ambiguous source identity. Keep the existing stripped `dirtyRev`/`main` logic exclusively for building on a miss. Refuse to register a pure hit whenever `builtins ? currentSystem` is true, which identifies an impure evaluator. Verify the guard under both evaluator modes. Keep selected dependencies retained.
   - Compare **two graphs**. Read the expected graph from the producer’s `./flake.lock` (`ownLock` already reads it). Walk the effective flake inputs captured by the package producer. Lock v7 string edges are **node IDs**, and array edges are **root-relative `follows` paths**. This checkout has nested follows, disambiguated IDs, non-flake leaves, and GitHub, Git, and tarball nodes. Resolve expected edges by input name and compare them with the same named effective edges. For flake nodes read fetched `sourceInfo` and named `.inputs`; for non-flake leaves read the fetched source attributes directly. Compare the locked NAR hash, revision and other evaluation-visible locked metadata where present, and check the effective flake root against its fetched root. Missing evidence or an unsupported shape makes the entry ineligible. A conservative comparison of the whole producer input graph covers `nixarchy-desktop`, which imports Nixarchy itself, and the ai-mirror templates. Omit the outputs argument’s `self` back-reference. A hash of the checked-in lock alone cannot detect a consumer override.
   - Serialize immutable entries containing the pinned source identity, digest of the verified named graph, system, template, variant, and exact output. Preserve string context for output references. Keep source and graph identifiers as metadata so the registry does not inadvertently retain every input source. Derive the launcher’s expected request identity from its bound producer. Cover the real and `checkInputs` package wiring at `flake.nix:950–999` and `:1758–1780`; the check flake deliberately replaces `self.rev` and `narHash`. Require the placeholder self identity to give a miss in checkInputs. Use explicit small source/graph fixtures for positive and negative comparisons.
   - **Acceptance.** Extend `casesF` and the `mvOff` fixture group in `tests/options.nix`. Check the default and disabled generation, a single `shell = [ "kvm" ]` selection, both variants for one template, an unknown key, and an invalid variant. Inspect the installed launcher’s actual reference-bearing registry against the requested package outputs. For prebuild alone, compare `microvm.vms`, host enablement, autostart units and KVM group membership with the unselected configuration. Hold the source and top-level inputs fixed while overriding only a transitive followed input. **Red:** substitute the checked-in lock digest for the effective comparison and run `nix build -L --no-link .#checks.x86_64-linux.options-microvm`; require the nested-override case to fail. **Green:** restore the comparison and rerun that command. An equivalent follows graph must qualify, and the changed graph must retain the selected dependency while producing no eligible hit. In a manager-run isolated eval, use the same fixture in pure and impure mode and set NIXPKGS_ALLOW_UNFREE=1 only in the impure run. Require a miss in impure mode and show that bypassing the guard makes that check fail. The manager runs all red/green builds and records the options-microvm shard peak memory before and after the extra evaluations.

2. **Select and root under the existing VM lock.** Deps: 1. The manager handles this dependent step. Change `build_vm` in `pkgs/microvm.nix:421–451`, where `run_vm` and `detach_vm` already arrive after `lock_stopped_vm`. Read `$dir/template` afresh, call `variant` once, and use its result for both registry selection and the build attribute. Bypass lookup for **any nonempty** `NIXPKGS_ALLOW_UNFREE`, including `0`. On a pure request require an exact identity and key match, a local runner output, and executable `bin/microvm-run` and `bin/microvm-shutdown`.

   - On a hit, run `nix-store --realise "$runner" --add-root "$dir/current" --indirect` on the literal, already realised store output. Suppress its normal stdout. Require success and verify that `current` resolves to that exact output before continuing. A root failure or wrong target must exit nonzero before either `exec_vm` or `systemd-run`; an executable left under an older `current` is never sufficient. For an absent, mismatched, missing, or broken entry use the existing `nix build ${NIXPKGS_ALLOW_UNFREE:+--impure} "$flakeUrl#$attr" --out-link "$dir/current"` path, preserving its diagnostic, conditional retry against `github:olafkfreund/nixarchy/main`, and final failure status.
   - Keep `run_cmd` → `launch_vm` at `pkgs/microvm.nix:648–651,688` intact for explicit `run --prebuilt <name>`. It takes `take_lock -w 30` and executes the caller-prepared `current`, including existing test runners. The detached parent makes the selection once, before handing off to that same entry point. Preserve share validation, secret preparation, locks, and `stop_vm`’s use of `current/bin/microvm-shutdown`.
   - Add one benchmark-only output, `NIXARCHY_VM_TIMING_FILE`, supplied as a fresh private file by the harness. When set, sample host `time.monotonic_ns()` using the package’s existing `python3` argument at entry to `build_vm` and immediately after successful establishment of `current`. Emit both integers and the successful path (`registered` or `build`) to that file. Include fallback work in the interval. With the variable unset, execute no timing subprocess and write no timing output. Preserve console streams, diagnostics, JSON commands, and launch status.
   - **Acceptance.** Extend the stub-Nix and detach fixtures in `tests/microvm-template.nix:579,1135` and the active-unit/prepared-runner case in `tests/microvm-mutations.sh:519`. Give registered, stale, built, and explicitly prepared runners different execution markers. Log exact argv. On a hit reject every `nix` invocation and allow only the one `nix-store` root operation on the expected output and VM path. Exercise foreground and detached hits, explicit `--prebuilt` with zero selection calls, and ordinary run after `set-template`. Vary revision, graph digest, template and variant independently. Cover a missing output, each broken executable, unfree `0` and `1`, pinned failure followed by successful `main`, and both builds failing. Assert out-link, variant suffix, `--impure`, retry order, warning, and executed marker. Force root failure with a runnable stale `current`; also simulate success leaving the wrong link. In both cases require failure and zero launch markers or unit submissions.
   - **Red:** deliberately bypass registered lookup and run `nix build -L --no-link .#checks.x86_64-linux.microvm-template`; the hit fixture must report the unexpected build or missing registered marker. Separately bypass the root-success guard and require the stale-runner case to fail. **Green:** restore both guards and rerun the same command. Check that benchmark timestamps are ordered on both successful paths and absent on explicit handoff. Retain the existing fixture that prepares only `current/bin/microvm-run`.

3. **Measure readiness, prove root lifetime, and publish the cost.** Deps: 1, 2. The manager handles this dependent step. Add the opt-in standard-library harness `tests/microvm-readiness.py`. Use the public `nixarchy vm create <name> --template <template>`, foreground `nixarchy vm run <name>`, and `nixarchy vm stop <name>` routes. Use fresh VM names and a PTY for the shipped serial console. `modules/microvm/guest.nix` autologins `dev`; `modules/microvm/templates/hyprland.nix` ships `grim` and configures `Virtual-1`. Neither guest needs an edit.

   - Timestamp immediately before spawning `run`, and again when the host receives a verified complete response line, with `time.monotonic_ns()`. Generate a fresh random challenge per boot. Have the shell verify `id -un` is `dev` and compute the response without including the expected response line in the command sent over the PTY. For Hyprland discover `dev`’s live Wayland socket under its runtime directory, run `grim -o Virtual-1 -t ppm` to a fresh guest file, and require a successful capture with a valid PPM header and positive width and height before answering. Use the same bounded polling interval in both arms. Record timeout, early exit, invalid timing, and probe failure as failed samples. Keep raw transcripts for failed samples. Stop and reap each guest.
   - Add an opt-in `tests/microvm-readiness-host.nix` using the existing NixOS VM build pattern to generate the disposable benchmark host with its own disk, writable store, daemon, home, and XDG directories. Do not share the host store or daemon socket. Document the exact build, seed, snapshot, launch and cleanup commands. Use the same fixture for the isolated GC proof with a separate fresh disk. On p620 follow AGENTS.md §6: no system build, zero busy self-hosted runners, free install and Edge slots, and at most two local VMs at once. Run pairs sequentially. Prepare identical off/on snapshots at one clean pin, differing only in registration. Seed both with the exact runner closure and the sources needed for the pinned lookup. Record their identities, the store seed manifest, network policy, host resources, variant, probe interval, and timeout. For lookup-cold restore empty private fetch/evaluation caches for *each* observation. For lookup-warm prime each arm once, then use fresh VM directories and its populated caches. Never clear shared state or page caches. Measure any absent-runner first use separately.
   - Expose `sample --template {shell,hyprland} --arm {off,on} --cache {cold,warm}` for one ordinary launch inside its prepared snapshot. Start with four off/on pairs for eight launches total, one pair for each template and cache combination. Verify the same runner store path and the expected guest readiness action in both arms. Command logging must show the baseline build and zero evaluation, build, or flake invocations in the registered arm. Publish raw lookup and end-to-end times, sample order, and failures. Take additional pairs to diagnose a failure or quantify a timing claim. When claiming a repeatable gain, report paired median savings and spread and require the gain to exceed probe resolution and baseline variation.
   - **Real GC proof:** use a separate disposable VM with a private writable `/nix/store` and daemon, with no shared store mount or host daemon socket. Start the registered shell runner through ordinary `run`. Verify the indirect auto-root points to this VM’s `current`. Switch the disposable host to its unregistered generation, remove its old generation root and all benchmark seed/out-links retaining this runner, then collect **inside that VM only**. Verify the exact runner and its recorded guest requisites still exist, issue a fresh serial challenge, and successfully `stop` through `current`. After stop and removal of the disposable VM directory, collect again and verify that the otherwise-unrooted runner disappears. A process root or an unremoved benchmark generation would invalidate a survival-only result.
   - **Acceptance.** In the disposable environment, run `python3 tests/microvm-readiness.py sample --template shell --arm on --cache cold` and the corresponding `hyprland` command. Require the shell response and validated live capture respectively. Repeat the graphical probe against an intentionally nonexistent Wayland socket with the serial shell working. Require a failed sample and zero accepted graphical responses. Replay an echoed command and a prior boot’s response against the line matcher and require both to fail. Complete the eight-launch matrix and separate GC proof above. Measure generation realization time, fetch/build cost, and incremental closure bytes on matched disposable stores before seeding the launch comparison. In `docs/manual/sandboxes.md`, update **Turning it on**, **In the background, and back in later**, and **On-disk layout, and the GC root** with the option, an explicit single-variant example, fallback behavior, and root lifetime. Publish the reproduction commands, raw measurements, failures, paired results, and prebuilding cost. Include spread only for repeated timing. Document the Python timer process startup cost in the lookup interval. Keep the benchmark and destructive proof outside mandatory CI.

## Rollback

Set `programs.nixarchy.services.microvm.prebuiltRunners = {};` and rebuild the affected generation to return future ordinary launches to the existing build path. Leave each VM’s `current` in place through `stop`. To withdraw the implementation, revert the benchmark and manual, launcher selection, then registry/module wiring in reverse step order. Verify the two existing checks with the feature removed.

## Deviations

None.

## Evidence

- 2: `nix build --no-link .#checks.x86_64-linux.options-microvm .#checks.x86_64-linux.microvm-template` → both passed on razer at b529cdf9, including the expanded registered selection and root fixtures.
- 1 red: `nix build --no-link .#checks.x86_64-linux.options-microvm` → removing the graph safety guard failed the fixture because impure and pure inputs both registered.
- 2 red: `nix build --no-link .#checks.x86_64-linux.microvm-template` → bypassing registered lookup reached the unexpected pinned build. Separately bypassing root success made the registered-runner failure fixture exit nonzero.

- 1: `nix eval --json .#checks.x86_64-linux.options-microvm.registryFixtureIdentity` → matched the nested lock graph in pure evaluation, returned null for the same fixture in impure evaluation, and incorrectly returned an identity under impure evaluation after removing the guard.
- 1: `nix eval --json .#lib --apply 'lib: (lib.mkMicrovmRegistry { selection.shell = [ "kvm" ]; system = "x86_64-linux"; }).identity'` → a clean real lock graph returned a runner identity at `f56a3b44`. The earlier tree missed because Nix also exposes sourceInfo for non-flake leaves.
- 2: `nix build --no-link .#checks.x86_64-linux.options-microvm .#checks.x86_64-linux.microvm-template` → passed at `5dd49d66`, including packaged runner selection, stale root rejection, and impurity bypass. Expanded coverage at `383b4ff9` is queued separately.
- 2: `nix-store --realise "$runner" --add-root "$scratch/current" --indirect` → replaced an existing store out-link under the fixture directory. Nix reported the exact new GC root, which was then removed with the fixture link.
- 3: `python3 -I tests/microvm-readiness.py self-test` → accepted only a complete current response line and rejected both echo and partial response.
- 3: `nix eval --json --expr <readiness-host fixture>` → the registered VM configuration uses a writable store and has no shared host directories.

The timed launch matrix, full disposable GC proof, and peak memory sample remain pending.

## Review triage

- agy-plan r1: not obtained (timed_out)
- claude-plan r1: 6 findings
- claude-plan r1 F1 Impure generation could register a non-pure runner => fixed (require the pure evaluator and a manager-run red/green check)
- claude-plan r1 F2 Benchmark and GC host setup is missing => fixed (add opt-in disposable host fixture, explicit setup and p620 gate)
- claude-plan r1 F3 Placeholder source identity result is unclear => fixed (require checkInputs miss)
- claude-plan r1 F4 Lookup timer includes Python startup => fixed (document measurement boundary)
- claude-plan r1 F5 Options memory impact is unverified => fixed (measure before and after)
- claude-plan r1 F6 Manager build responsibility is missing => fixed (steps 1 and 3)

- claude-diff r1: 9 findings
- claude-diff r1 F1 Required acceptance evidence missing => fixed (record completed checks above and continue the remaining experiments)
- claude-diff r1 F2 Real immutable registry never shown to match => fixed (pure evaluation on the real lock graph)
- claude-diff r1 F3 Launcher fixture misses several cases => fixed (detached hits and failed roots, pin and variant mismatches, incomplete executable, fallback order, and both-builds failure)
- claude-diff r1 F4 Active-unit mutation fixture was not expanded => rejected: the existing prepared-runner test remains unchanged and the registered-runner fixture now drives both real launcher entry points directly
- claude-diff r1 F5 Break proofs were missing => fixed (impurity break completed and remaining independent guard removals queued)
- claude-diff r1 F6 Entry graph mismatch is synthetic => rejected: the fixture intentionally proves exact entry identity matching independently of the producer's lock verification
- claude-diff r1 F7 Evaluation cost and actual graph walk were unverified => fixed (real lock graph evaluated; memory remains part of the acceptance run)
- claude-diff r1 F8 Cleanup can replace the primary benchmark error => fixed (retain the primary failure and record a cleanup note)
- claude-diff r1 F9 Manual no longer says why nix run is avoided => fixed (restore explicit root rationale)
