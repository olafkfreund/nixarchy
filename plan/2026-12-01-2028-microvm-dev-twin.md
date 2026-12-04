---
status: approved
issue: 2028
spec: spec/2026-12-01-2028-microvm-dev-twin.md
coders:
  1: "codex — implement the guest import boundary and its evaluation control together"
  2: "codex — define the host registry and prove that its entries retain the runners"
  3: "codex — integrate profile resolution at the shared CLI launch path"
  4: "codex — exercise both guest entry points with the same isolation probes"
  5: "codex — document the verified owner workflow and the internal runner contract"
tiers:
  1: "heavy — importing an excluded module can put private inputs in a readable store closure"
  2: "heavy — the host registry determines which executable a profile authorizes and retains"
  3: "heavy — runner selection crosses a trust boundary and participates in the detached launch lock handoff"
  4: "heavy — guest isolation in both launch modes requires a runtime proof that has yet to be established"
  5: "standard — the manual, skills and internal reference must agree with two tested entry points"
reviewers:
  - "claude — review the draft plan against the approved spec, epic order and isolation controls"
  - "claude — use a fresh independent diff review because Codex implements all five steps"
files:
  - plan/2026-12-01-2028-microvm-dev-twin.md
  - tests/options.nix
  - flake.nix
  - modules/microvm/dev-twin.nix
  - modules/microvm/guest.nix # Enforce read-only access at the store exporter and backing mount.
  - modules/services/microvm.nix
  - pkgs/microvm.nix
  - tests/microvm-dev-twin.nix
  - tests/microvm-profiles.nix # Fold the private registry fixture into the generated dev-twin check.
  - tests/microvm-template.nix
  - tests/microvm-boot.nix
  - tests/microvm-dev-twin-boot.nix
  - tests/AGENTS.md
  - .github/scripts/generated-checks.sh
  - .github/workflows/nightly.yml
  - README.md
  - docs/manual/sandboxes.md
  - docs/internals/flake.md
  - pkgs/omarchy/skills/microvm-sandbox/SKILL.md
  - pkgs/omarchy/skills/nixos/SKILL.md
  - pkgs/omarchy/skills/ai-mirror/SKILL.md
dependencies: []
---

# Plan for #2028 — Rebuild the owner’s development environment inside a MicroVM

The owner names reviewed, portable Home Manager modules in the guest flake. A guest NixOS module removes explicit exclusions before constructing the imports for `home-manager.users.dev`. Both VM modes build and activate the resulting configuration in `/home/dev`. The owner supplies Home Manager at a revision compatible with the guest’s nixpkgs. The existing flake inputs and lock suffice.

## Dependency order

Follow epic #2031. Stage 1 is #2023. Stage 2 is #2024 and #2025. Stage 3 is #2026 and #2027. Stage 4 is #2029. At stage 5, start #2030, then run #2028 alongside it. Completion of #2030 is not a prerequisite. Use the integrated stage 4 tree for implementation and exercise its actual share, credential, forwarding and guest-command paths. The plugin follow-up belongs to its own issue.

Within #2028, steps 1 and 2 can proceed independently. Step 3 requires step 2. Step 4 requires steps 1–3. Step 5 uses the verified results of step 4. Line references identify the existing functions and sections so they can be located again on the stage 5 base.

## Steps

The isolated module-selection constructor in Step 1 and the host registry and direct evaluation in Step 2 can be rehearsed privately ahead of #2029. Step 1 accepts only explicit module values. Step 2 writes a root-owned registry distinct from #2088's built-in runner acceleration. Rehearse Step 3 privately against the integrated #2029 command and exporter preview, using existing fixture runners. Rehearse the pure constructor export, guest configuration evaluation, and option assertions privately against that integrated preview. Rehearse Step 4 in the private worktree on the same integrated base once Steps 1–3 pass, without enabling the new boot probes on public CI. Re-anchor the measured boot suite and publish only after #2029 lands with #2039, #2026 and #2027. Re-anchor the integrated delta to the shipped CLI before publication.

1. **Build the guest’s Home Manager selection before importing it.** Add `modules/microvm/dev-twin.nix` as a function the owner calls with the compatible Home Manager NixOS module, a named set of reviewed Home Manager module inputs, and an optional list of excluded names. Return a guest NixOS module. Reject unknown exclusions, remove excluded keys, then pass the remaining modules to `home-manager.users.dev.imports`. Use the guest’s `dev` account and `/home/dev`. Let the owner declare `home.stateVersion`, shell, packages and settings in the guest configuration. Follow the module composition in `flake.nix` around lines 930–946 and the guest account in `modules/microvm/guest.nix` around lines 73–86. Expose the constructor alongside `lib.mkMicrovm` around `flake.nix` line 1848.

   **Acceptance.** Add a shared fixture in `tests/microvm-dev-twin.nix` and wire its cheap evaluation and closure check beside `checks.microvm-template` around `flake.nix` lines 2999–3012. The portable module provides an executable with known output, a shell alias and an application setting. The synthetic host-only module installs a marked file and a user unit referencing a unique store object. Select both and exclude the host-only module. Filter excluded names before evaluating module values. Use a throwing module body in a separate exclusion probe to prove filtering precedes import. Remove the exclusion in a control and require the file, unit and object in the resulting configuration and guest toplevel closure. Evaluate a second owner selection using a supported guest nixpkgs/Home Manager pair and assert its distinct shell or package selection and setting under `dev`.

   **Traps.** Construct imports from explicit function arguments. Reading the invoking user’s home, active generation or live host configuration would make the build depend on who invoked it. Filtering activation output is too late. A selected module’s transitive imports, file sources, packages, services and activation actions all need owner review on change.

2. **Register prebuilt disposable runners in the host generation.** Extend `programs.nixarchy.services.microvm` in `modules/services/microvm.nix` around lines 40–53 and 182–207 with `profiles.<name>`, keyed by a path-safe profile name. Each entry supplies package-valued `kvm` and/or `tcg` runners. Require at least one variant and reject every collision with `data/microvm-templates.nix`. Materialize the root-controlled `/etc/nixarchy/microvm-profiles.json` registry from these values, preserving Nix store references to the runner outputs. Enable the registry when `programs.nixarchy.enable` is true and `profiles` is nonempty, independently of `services.microvm.enable`. Preserve the permanent service’s group policy. A disposable KVM user needs the host’s existing `/dev/kvm` access. Permanent twins use the existing `machines.<name>.modules` composition around lines 256–276.

   **Acceptance.** Add Mode A and enabled assertions to `tests/options.nix` covering a configured profile with the top-level flag off, a default empty registry with the flag on, and disposable profiles without the permanent service. In `tests/microvm-dev-twin.nix`, evaluate an empty registry, a single-variant profile and a two-variant profile. Check that the generated host registry resolves each declared path and that its closure includes both distinct runner outputs. Evaluate an invalid name, a built-in collision and an entry with no variant and require a diagnostic for each. A disposable-only host retains its runner with `microvm.host.enable` false.

   **Traps.** Registry values are references supplied by the owner’s host configuration. Preserve their string context through generation. Keep paths out of writable VM state as a source of authority. Registering a runner grants no share, credential, SSH or GPG agent access.

3. **Resolve the registered profile in the existing CLI launch path.** Extend listing and validation in `pkgs/microvm.nix` around lines 100–151 and the common `build_vm` function around line 298, near line 379 after the share changes. Read the host registry alongside the built-in catalogue. Give the package a test-build-only registry path argument defaulting to the production path, with no runtime environment override. List registered profiles in both template formats with their name as the label and a `Host profile` note, preserving existing JSON fields and built-in rows. Preserve the `templates --json` record shape, `create --template`, `set-template` validation and legacy state containing an ordinary template name. At run time read the saved name, classify it against the current catalogues and select the variant with the existing `/dev/kvm` preflight. For a registered profile, resolve the declared executable runner and register it through `nix-store --realise <runner> --add-root <vm-dir>/current` under the existing lock. Verify selection and the absolute out-link after realization. A removed profile, missing variant or unusable runner must fail by name before launch. Only a recognized built-in goes through the existing pinned flake build and fallback.

   **Acceptance.** Extend the packaged CLI tests in `tests/microvm-template.nix` around lines 419–485, 617–650 and 975–1017. Use distinguishable prebuilt fixture runners. Exercise both acceleration decisions deterministically, check `current` and which runner executed, and make a built-in flake lookup fail the profile test if attempted. Cover a single-variant profile on the wrong mode, a removed profile with an old `current`, and an ordinary template using its existing build and out-link. Exercise foreground and detached dispatch, including a second run during the detached handoff.

   **Traps.** `run --prebuilt` is the internal second half of detach. Keep it behind the existing lock and launch the `current` prepared by the parent. Preserve the stage 2–4 runtime setup around `exec_vm`, including explicit per-run grants. A plain symlink in the VM directory alone does not register a GC root.

4. **Boot the permanent and disposable fixtures and prove the isolation boundary.** Move the dev-twin probes into `tests/microvm-dev-twin-boot.nix`, using the existing TCG host and test SSH transport. Keep the existing ordinary boot, share restart and agent egress tests in `tests/microvm-boot.nix`. Import the Step 1 fixture through `machines.<name>.modules` for the permanent guest. Register the same selection as a disposable TCG profile built with `lib.mkMicrovm` and launch it through the packaged CLI. Run one permanent boot and three disposable boots in sequence, including the one unexcluded control and the project-share case. Keep the real daemon-root check.

   The combined rehearsal took more than 20 minutes before the first disposable guest reached SSH. Register the dedicated NixOS test as a third step in the existing self-hosted nightly MicroVM job. Add it beside the other MicroVM VM checks in both the claimed and nightly_only lists of generated-checks.sh and update tests/AGENTS.md. Give the new step a 50-minute wall limit and the job an 80-minute cap, subject to a measured passing run before promotion. On razer, the declared boot and the first two disposable cases took 31 minutes through teardown. The last disposable launch had only four minutes left under the original limit. Keep the two existing 1200-second quiet limits. Schedule the MicroVM job after install-iso-net so that it occupies that chain’s slot. Do not suppress the MicroVM job after an install failure. Keep the existing MicroVM failure report.

   **Acceptance.** Run the same assertions against both guests.

   - Wait for successful Home Manager activation. As `dev`, run the package, invoke the alias in the configured interactive shell and read the expected application setting. Check `$HOME`, ownership and a successful write under `/home/dev`. Compare the synthetic host home’s contents before and after.
   - Require the excluded file and user unit definition to be absent and the service inactive. Check the recursive references of the **guest system toplevel** for the unique store object. In one included TCG control, boot with the exclusion removed and positively identify the file, loaded unit and closure dependency. Establish a working user service manager before testing inactivity.
   - Seed synthetic host home, activation-state and credential directories, a project secret, and host-side agent sockets. Correlate the actual runner’s exported sources with the guest mount table, including parent-directory exports. Verify the backing `/nix/.ro-store` mount is read-only. With only the profile selected, verify the project secret and forwarded SSH/GPG endpoints are inaccessible. Repeat the secret probe with an explicitly shared project and its scoped credential grant omitted, using the stage 2–3 interfaces.
   - Capture a failing assertion with the exclusion deliberately removed, then restore it and run both modes successfully. Preserve the existing ordinary guest boot and egress probes.

   **Traps.** A guest 9p tag identifies a mount but cannot establish which host directory backs it. The shared store can expose an object retained by the test host even when the guest has no reference to it. Keep synthetic secret contents out of derivations and inspect the guest closure separately from host store visibility. Run one nested guest at a time. Measure each boot and keep the positive control to one variant. In the real daemon fixture build an isolated synthetic runner without a host registry reference, and before checking the GC root confirm `nix-store --gc --print-roots` reports the newly created `current`. Replace the registration with a plain symlink in the fail-first control and require that assertion to fail. Use `--print-roots` only.

5. **Document the owner workflow and internal runtime contract.** In `docs/manual/sandboxes.md` near the template catalogue around line 71 and permanent machines around line 317, show a complete owner-written portable Home Manager module, explicit selection and exclusion, compatible pins and `home.stateVersion`. Reuse the same guest module in a permanent `machines.<name>.modules` declaration and a disposable `lib.mkMicrovm` example with `system`, a real template module path and `modules`. Show registration of the available acceleration variant, `create --template` and ordinary `run`. Explain module review, guest-owned home, readable store and the separate grants for projects, credentials and agents.

   Put the registry format, closure retention, acceleration lookup, missing-runner handling and internal detached `--prebuilt` handoff in `docs/internals/flake.md` near lines 1270–1300 and 1414–1430. Update the Sandboxes entry near `README.md` line 505 and the stage 2 skill sources `pkgs/omarchy/skills/microvm-sandbox/SKILL.md` near line 11, `nixos/SKILL.md` near line 173 and `ai-mirror/SKILL.md` near line 38 at their existing VM guidance. Keep the graphical VM choice explicit. Check stage 5’s nixi guidance for a relevant in-repository reference and use the epic’s existing ownership boundary for upstream material.

   **Acceptance.** Evaluate the manual’s example declarations against the fixture pins and match the profile name and invocations to the passing step 4 path. Run the repository documentation checks and verify local links. The manual teaches an owner how to author and review their portable module, and the internal reference explains how the host starts the prebuilt runner.

   **Traps.** An edited host-only module may acquire a private transitive input. Document the need to review changes before including them. Keep the operator-facing examples on public commands.

## Tests

Run on the integrated stage 5 base, using Bash and preserving each command’s exit status.

```bash
nix fmt -- --ci
nix build -L .#checks.x86_64-linux.microvm-dev-twin
nix build -L .#checks.x86_64-linux.microvm-template
nix build -L .#checks.x86_64-linux.options-microvm
nix build -L .#checks.x86_64-linux.microvm-boot
nix build -L .#checks.x86_64-linux.microvm-dev-twin-boot
nix build -L .#checks.x86_64-linux.docs-lists
```

Use the existing KVM-capable boot-check environment for the nested TCG guests. Record the expected failing diagnostics and restored passing output for exclusion, runner selection and isolation. Verify the cheap new check appears in the generated PR check list, the new boot check is nightly-only, and the split shell and boot checks finish within the measured job and step budgets. The KVM selector test proves path selection. The nested runtime proofs boot TCG.

## Rollback

Restore the previous host declaration or generation to remove the registry and restore the previous CLI. Remove the twin guest module from affected permanent machine declarations and rebuild through the normal NixOS path. Revert the implementation steps together if withdrawing repository support. Preserve VM directories and volumes. Home Manager activation can leave user-created or application-written files in persistent homes, so compare those homes with their pre-change backup before any owner-directed cleanup.

## Deviations

The private Step 2 preview keeps its direct host evaluation in
`tests/microvm-profiles.nix`. Integrate that fixture with the shipped
checks when wiring the launcher.

Step 4 makes the backing store read-only both in QEMU and in the guest.
The existing read-only bind of `/nix/store` does not constrain the backing
9p mount. The fixture asks the Nix daemon for the roots of the specific
synthetic runner with `nix-store --query --roots`.
Home Manager needs the guest-local writable store overlay to activate. The
shared backing store remains read-only, and the upper layer stays in the
guest's root filesystem.

Step 4's nested L2 fixture uses QEMU's Q35 model with TCG to provide a
reference timer. The regular MicroVM machine model is covered separately
by the direct work-slot boot test. Its SSH server uses a NixOS test key.
Generating a fresh RSA key took over two minutes on one Q35 boot.

## Evidence

- 2 red: Direct registry evaluation on the baseline → the host module did not expose `profiles`.
- 2: Direct registry evaluation → checked disabled, empty, single-variant, dual-variant, malformed and built-in collision cases while preserving the permanent service behavior. The JSON retains both runner outputs in its derivation context.
- 3 red: Launch a removed host profile with a saved `current` on the integrated preview baseline → the regression probe observed attempts to build the pinned flake and `main`.
- 3: Run the profile and #2088 fixture cases through the updated CLI → a removed profile and unavailable variant refused, and the real Nix daemon listed the registered `current` root for each selected fixture runner.
- 4 red: Declared TCG guest at `3f21f97f` → SSH reached the guest, but the Home Manager service failed during activation with the guest Nix daemon unavailable.
- 4 red: Declared TCG fixture at `c355575a` → the daemon-root probe passed. The declared kernel then stalled after “Poking KASLR”. Its fixture specified the CPU without the shipped TCG timer options.
- 4 red: Declared TCG fixture with the shipped timer flags still stalled. Verbose boot at `e405dd60` reported “Unable to calibrate against PIT” and “No reference (HPET/PMTIMER) available” before SSH.

## Review triage

Claude confirmed that the split preserves both test matrices and nightly failure reporting. The plan now specifies both routing lists and test documentation, assigns the extended job to the network install chain, distinguishes step wall limits from existing quiet limits, and requires measured duration evidence before publishing. The owner preapproved CI changes in this work.
