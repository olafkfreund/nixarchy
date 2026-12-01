---
status: approved
issue: 1985
spec: spec/2026-11-30-1985-current-quattro.md
coders:
  1: agy # Mechanical pin and inventory updates.
  2: codex # Packaging and menu behavior across different source shapes.
  3: codex # Migration ownership and regression fixtures.
  4: codex # The manager owns integrated checks and derived counts.
  6: claude # The fleet repo reserves host configuration commits and activation for its lead.
reviewers:
  - agy # Antigravity read-only plan review for the Codex manager before approval.
  - claude # Fresh read-only diff review from a provider distinct from the implementers.
files:
  - plan/2026-11-30-1985-current-quattro.md
  - flake.nix
  - flake.lock
  - README.md
  - data/omarchy-packages.nix
  - data/etc-overlay.nix
  - data/bin-ledger.nix
  - data/menu-exceptions.nix
  - data/user-migrations.nix
  - modules/apps.nix
  - pkgs/omarchy/default.nix
  - pkgs/omarchy/1625-no-mise-edge.patch
  - pkgs/omarchy/1659-system-authorise-first-cover.patch
  - pkgs/omarchy/user-migrations.nix
  - tests/options.nix
  - tests/menu-verbs.nix
  - tests/omarchy-system.nix
  - tests/home-links-quattro.nix
  - tests/user-migrations/run
dependencies:
  - flake.nix
  - flake.lock
---

# Plan: Resume promotion of current Omarchy quattro

Integrate the approved `5f40baeff9de62c7d67effa9006f3717a9067c5b` carry first and include current main. The candidate pins `885482ad0c17a54e8fdc4f4fe7998a21a911f14a`, observed on November 30. Main was `bd2fcbb4` and both remote edge refs were `89ab231e` at drafting. Published edge and main's `v4.6.0-rc1` tag input both resolved to `745271ccd293fc2e7a233b269004a9926a5c6cb4`. Refresh these facts before implementing and promoting. Preserve greetd as the current-quattro default and SDDM as the tag default, with both explicit backend selection and display-manager opt-out. Keep the existing fleet pin until the rollout target is verified.

## Steps

Source anchors below refer to the draft baseline. Use their surrounding definitions if current main moves the lines.

- Step 1 uses `flake.nix:83` and `flake.nix:438`, with ledger precedents at `data/omarchy-packages.nix:31`, `data/menu-exceptions.nix:58` and `data/etc-overlay.nix:207`.
- Step 2 uses the menu overrides near `modules/apps.nix:1025`, the extension and power changes near `pkgs/omarchy/default.nix:993` and `pkgs/omarchy/default.nix:1263`, and the ledger entries at `data/bin-ledger.nix:143` and `data/bin-ledger.nix:774`.
- Step 3 uses the edited-migration dispatch at `pkgs/omarchy/user-migrations.nix:69`, the edge-only examples at `data/user-migrations.nix:636` and the linked launcher fixture at `tests/home-links-quattro.nix:163`.

1. **Pin upstream and classify the new inventory.** In `flake.nix` set the full upstream URL revision and version `edge-20261130-885482a`. Run `nix flake update omarchy` and verify only the Omarchy node changed in `flake.lock`. Record `maplemono-nf-cn-basic` in `data/omarchy-packages.nix` as an edge-only omission. Classify the Maple Mono CN Install row in `data/menu-exceptions.nix`. NixOS retains its declarative font selection. In `data/etc-overlay.nix` record the key `initcpio/install/omarchy-kms` as an edge-only upstream hook covered by NixOS initrd and KMS configuration. Record the key `sudoers.d/omarchy-chromium-claude` as an edge-only Arch rule. Write a reason of at least 80 characters for each. Leave both inactive in the live system and keep any packaged upstream copy inert. Verify `omarchy-package-ledger`, `app-selection`, `etc-overlay` and `etc-overlay-sources`. Use a committed tree where checks need `self.rev`.

2. **Port the menu and packaged command behavior.** In `modules/apps.nix` disable the Global, China, Maple Mono CN install and browser process actions on the pins that expose those rows. Give each row an inert action because direct summon can bypass the disabled state. In `pkgs/omarchy/default.nix` make direct `omarchy-region-set` invocation refuse the Arch mirror and provisioning switch before any system change. Remove the automatic Claude Chromium extension invocation while retaining account linking and launchers. Make direct `omarchy-install-chromium-claude` give declarative Chromium extension guidance and exit before escalation. End 1Password extension setup at its existing declarative guidance. Keep Chromium configuration in its existing module or the user's declarative options.

   Keep the hidden-browser service inactive, and omit automatic browser restarts from sign-in, update and extension setup. Exclude the unused `omarchy-launch-browser-prewarm` executable with its hard-coded Arch browser paths from the deployed bin tree. Make a directly invoked `omarchy-restart-browser` inert before it can restart user services. Record both commands' final classifications in the bin ledger and keep the existing session check against `/usr/` paths in force. In the power path omit the stop of that service and retain authorisation before window close. Preserve compatible agent, bar, dock and greeter changes. Classify the shipped result in `data/bin-ledger.nix`. The active hunks in `1625-no-mise-edge.patch` and `1659-system-authorise-first-cover.patch` still match the observed source. Refresh them only if the exact candidate package proves a mismatch. Use source-shape guards so changes do not leak onto the tag or fallback pin.

   Verify the built package and `bin-ledger`, `menu-actions`, `menu-verbs`, `omarchy-system` and the system options shard. Extend `tests/menu-verbs.nix`, `tests/omarchy-system.nix` and the existing `tests/options.nix` fixtures where they can see the behavior. Prove disabled actions cannot execute, sign-in still links the selected Claude account and launcher, extension paths hand off without escalation or a browser restart, the system has no active sudoers grant or boot hook, browser prewarm is inactive, and power authorisation precedes closing windows.

3. **Port the user migrations.** In `data/user-migrations.nix` classify the four decisions as edge-only. Leave existing command-follow rows intact. Decline `1795602376`, the queued Chromium-to-Chrome offer. Preserve the default browser and declarative policy. In the edited path in `pkgs/omarchy/user-migrations.nix`, implement `1796064502` to remove only a regular user-owned file that matches the packaged launcher byte for byte when the agent is absent. Preserve links, edits and installed-agent launchers. In `1796068910` move the dock right only for a bottom bar and an implicit bottom dock position. Preserve explicit positions. In `1796068911` use upstream's workspace layout to select visibility only when visibility and legacy autohide are both unset.

   Use the existing shell configuration writer and ownership guards. Edit only a parseable, writable user-owned configuration. Preserve symlinks, missing or store-owned configuration, explicit settings, and unrelated JSON including pins. Leave upstream boot, system service and Chromium policy migrations outside the runner. NixOS configuration remains authoritative for those behaviors. In `tests/user-migrations/run` and `tests/home-links-quattro.nix`, verify both layouts, intended mutable-file changes and unchanged linked, missing, malformed and user-edited inputs. Include a byte-identical linked launcher and an installed agent. Verify `user-migrations-ledger`, `user-migrations` and `home-links-quattro` and record red results with a guard removed before restoring the fix.

4. **Verify the exact integrated tree.** In a clean committed worktree under `/mnt/data/vmtest/`, build `.#omarchy`, every target from `.github/scripts/generated-checks.sh` and each affected claimed check. Include `options-system`, `options-home`, `options-files`, `options-microvm`, `vm-toplevel`, `reference-toplevel`, `session`, `greetd`, `coexist`, `plugin` and `omarchy-package-ledger`. Capture the target list and exit status before splitting. Run statix, deadnix and `nix fmt -- --ci`. Regenerate and check the README counts with the candidate package.

   Create a committed scratch worktree of the same carry, restore main's Omarchy URL and version literal and change only the Omarchy lock node, following the workflow's main-pin step. Repeat generated and cheap checks, options shards, toplevels, lint and the affected display-manager and session checks. Confirm the two defaults, explicit backend selection and the display-manager opt-out. Check the package and changed ledgers under the verified fallback pin if it differs from the tag. Record exact revisions, pins, derivations, results and red/green output for the targeted check mutations. Verify the build status with Bash using `pipefail` if piping output. For excluded builds, name the scope and the reason.

   Before package-tier work on p620, require both `GITHUB_REPOSITORY=olafkfreund/nixarchy .github/scripts/vm-host-free.sh install` and the equivalent `edge` invocation to report `free`. Exit 2 means availability is unknown. Before local options and VM work, also verify that no self-hosted runner or conflicting VM or deployment is active. Run local VMs sequentially. Follow the agent bus rules before disruption. Run the fresh diff review before pushing.

5. **Promote the verified carry.** Check for queued or active Edge runs, current main and both edge refs. Confirm the candidate includes main and fast-forwards both edge refs. Reverify affected checks if integration changed the tested tree. Push the verified commit to `edge-candidate` and use `gh workflow run omarchy-edge.yml --ref main -f from_candidate=true`. Check `prepare`, `main-pin`, `verify`, the chosen upstream pin and whether fallback occurred. Match the `edge-promotion` artifact's candidate SHA to remote `refs/heads/edge` and inspect its locked Omarchy revision. Let the report close #1985 when it verifies and promotes current quattro. If upstream has advanced, finish verifying the named candidate and let the ordinary workflow test the new head. Leave the issue open if current upstream remains held. A further carry for a red newer head follows the review process.

6. **Roll out through the separately managed fleet.** Reuse fleet preparation `8dd65e7c2` after confirming it applies to current fleet main. It changes `hosts/razer/nixos/nixarchy.nix`, `hosts/p620/nixos/nixarchy.nix` and `hosts/common/nixos/omarchy-sddm.nix`. In the fleet `flake.lock` update only the nixarchy input and verify it equals the promoted SHA. Use the fleet's branch and review path. Show the rendered fleet diff, run `just validate`, and build each target with `just test-host razer` and `just test-host p620`. Use `just boot-space` for each target. Record the two intended toplevel store paths and previous bootable generations. Check the bus and p620 runner and VM availability before activation. From the approved fleet configuration, activate razer using `just deploy-via-p620 razer`. Verify its running target, intended login backend, working graphical login, service health and rollback generation. Repeat the availability check and activate p620 with `just p620`, then verify its running target, intended backend, graphical login, service health and rollback generation. Record both deployment revisions and runtime evidence.

## Tests

Record Step 4's exact-head results under both pins, including targeted red and green cases. Record Step 5's candidate and promotion evidence. Record Step 6's evaluated and running system paths, login and health verification, and rollback generation for each host.

## Rollback

Before promotion, keep published edge at its last verified commit. Drop an unpublished carry only through the existing edge procedure after checking that no run or other carry is using its scratch ref. Preserve edge's fast-forward history after promotion and use a verified corrective carry if needed. If activation or login fails, stop the rollout, select the recorded previous system generation, and revert the fleet pin through its normal review path. The migration guards preserve declarative settings and user-owned changes.

## Deviations

- Step 2 uses an inert replacement for the browser-prewarm launcher. This removes the Arch executable from the shipped tree while preserving the command name and the bin ledger's no-drop rule.
- Step 2 adds an `upstreamFile` row selector in `.github/scripts/check-bin-ledger.py`. The Claude helper itself already exists in the tag and fallback sources. Only the newer source contains the sudoers grant that triggers the refusal, so the ledger checks the change against that source shape without exempting its behavior classification. Verify the selected row on the candidate and the unselected row on the older pins, and capture the failures when the selector guard is removed.
- Step 4 found that an offset in the 1659 power patch left `omarchy-system.orig` in the shipped commands even at fuzz zero. Apply the existing no-backup flag to that patch and keep the bin ledger's rejection of unknown commands. The initial candidate `bin-ledger` check failed on that file.
- Step 4's menu scan found two new paths to a user-shell restart. Classify those user-session actions in `data/menu-actions.nix` and retain the source-shape gate in `tests/menu-actions.nix` so the classifications are active only where the actions exist.
- Step 4's plugin VM saw the shell exit during a Home Manager activation. The integrated carry showed that the exiting shell could still answer ping while the next plugin query returned empty output with status 0. In `tests/plugin.nix` wait for one valid plugin-list JSON array containing the declarative plugin and use the same response to verify that the plugin is disabled. Keep the no-change inotify assertion in place.
- Step 4's main-tag greetd VM counted a lingering logind user-manager session from the recovery TTY after PAM refused a blank password. In `tests/greetd.nix` read logind's structured session classes and exclude only the two user-manager classes. The PAM rejection and graphical-session checks stay in place.
- Step 4's Quattro greetd VM reached the recovery TTY check before logind had queued the getty. Use the existing bounded wait for the active service, active VT and visible login prompt together.
- Step 4 found that the command metadata check requires a summary even for a hidden launcher. Keep both fields on the inert prewarm command. The existing count updater also writes the matching application counts in `docs/index.md`, `docs/manual/getting-started.md`, `docs/manual/other-packages.md`, and `docs/manual/the-iso.md`.
