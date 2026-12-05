---
status: approved
issue: 1985
spec: spec/2026-12-02-1985-quattro-dec2-delta.md
coders:
  1: manager # Establish the three source identities and capture the original failure.
  2: codex # Reconcile the shared notification patch and test activation through the packaged shell.
  3: codex # Implement and exercise the three migration decisions through the packaged runner.
  4: codex # Remove both Epic routes and test direct dispatch against disposable user data.
  5: manager # Verify the companion changes and the complete pin matrix.
tiers:
  1: "standard — a wrong source or package version label invalidates every later result"
  2: "standard — one shared QML activation path with a runtime regression check on three pins"
  3: "heavy — migration selection protects boot state, and seed failure must remain retryable"
  4: "heavy — the upstream removal path can delete the only copy of a game save"
  5: "heavy — the combined checks cover user-file ownership, privileged operations and boot safety"
reviewers:
  - claude # Read-only plan review against the spec approved at 93ad8b17, including the boundary with #2048.
  - claude # Fresh read-only diff review against the approved plan, with particular attention to false-green fixtures.
files:
  - plan/2026-12-02-1985-quattro-dec2-delta.md
  - pkgs/omarchy/903-notification-delegate.patch
  - data/user-migrations.nix
  - pkgs/omarchy/user-migrations.nix
  - pkgs/omarchy/user-migrations/1796163594.sh
  - tests/user-migrations/run
  - pkgs/omarchy/default.nix
  - pkgs/omarchy/quattro-script-ports.sh
  - data/menu-exceptions.nix
  - data/bin-ledger.nix # When vendored Epic entry points are changed
  - tests/menu-guidance.nix
  - tests/session.nix
dependencies: []
---

# Plan — Verify the December 2 Quattro delta for #1985

The sole candidate is upstream Omarchy `f0dc841c9926b495d07fe6abfa725425179f903f`. Published Edge at `885482ad0c17a54e8fdc4f4fe7998a21a911f14a` is the fallback and comparison pin. Stable at the approved spec commit is `v4.6.0-rc2`, locked to `c3bc97e5a35245fc57e81048227e214a1ca64ee5`. The deliverable is a tested compatibility change and evidence for these pins. Land the compatibility and test changes through a PR to `main`, without its scratch pin inputs. Publication and host activation are outside this plan.

## Ordering

#2048 owns merging `main` into published Edge at the retained Omarchy pin, including the conflicts in the package, migration ledger and session tests. Isolated reproduction and implementation can proceed while recovery is open. Use the recovered tree for the final combined Edge verification after #2048 independently confirms its published ancestry and retained pin. If recovery is pending, report the isolated results and mark combined verification pending. A successful #2048 recovery establishes the fallback only.

The earlier #1985 package, launcher, icon/theme, Antigravity and bootloader changes have their own artifacts. Consume their reviewed implementations for the combined check. Record the exact commits used. A draft artifact or an absent companion implementation leaves its corresponding acceptance check outstanding. Do not resolve #2048 conflicts or implement a missing companion under this delta.

## Steps

1. **Establish the inputs and reproduce the notification failure.** Use independent detached checkouts under `/mnt/data/vmtest/`, each with its own Git index. Record the Nixarchy base, Omarchy input URL, `omarchyVersion`, full locked revision and resolved source for each run. In the two disposable Edge checkouts, set both Omarchy fields in `flake.nix` using the Edge workflow’s URL and `edge-…-<short-sha>` convention, update only the `omarchy` lock entry, and verify the resulting full SHA. Use the checked-in stable URL, version and lock for stable. These scratch pin changes are test inputs and stay outside the deliverable.

   In the **upstream Omarchy** repository, verify that `31e1a0c32cf1e542606b4596efaf633f9b036060` is an ancestor of the candidate and that `git rev-list --count 31e1a0c32cf1e542606b4596efaf633f9b036060..f0dc841c9926b495d07fe6abfa725425179f903f` returns `29`. Read the three numbered migration scripts, both Epic menu rows and their dispatch targets, and `shell/plugins/notifications/Service.qml` at that SHA. Record exact row IDs, command arguments, seed paths, destructive paths and hardware predicates for the fixtures. Require all three migration sources and both Epic routes to exist in this input.

   Replay the package’s `902` then `903` notification patches in order on a disposable copy of the candidate source, with `patch -p1 --forward --fuzz=0`. Capture the failing `903` hunk in `activate(key, instant)`, its exit status and upstream’s surrounding urgency-reset code. An earlier failure on another SHA does not satisfy this step.

2. **Repair notification activation on all three pins.** In `pkgs/omarchy/903-notification-delegate.patch`, at the hunk beginning `function activate(key, instant)`, narrow the hunk to common, unambiguous context. Preserve the visible row lookup through `toasts.get(at)` and the delegated lookup through `liveKeys[key].row` when the key has no toast. Leave the upstream urgency reset in its original execution path on every pin that supplies it. Keep the package’s `902 → 903 → 904` ordering and `--fuzz=0` at `pkgs/omarchy/default.nix` around line 2229.

   Extend the notification block in `tests/session.nix` around line 1350. Exercise two distinct live keys through the shipped shell. For the visible key, establish that its toast exists before activating it. For the delegated key, take it under a live Nixi lease, observe the returned key and the absence of its toast, then invoke `notifications activateKey` before expiry. Use a harmless row-specific activation target whose observable effect requires the selected row. Verify which target ran and that it ran once. An IPC `ok`, a history entry, or the existing expired-key check alone cannot distinguish a missing delegated row. On a source carrying the urgency reset, establish pending urgency first, activate, then observe the reset through the packaged handler or its timer effect. Run a scratch negative control with only the reset suppressed to prove that observation is sensitive to it. Keep the existing close, lease, expiry, give-back, rich-action and history assertions.

3. **Classify the migrations and prove the packaged runner’s behavior.** Add three Edge-only rows beside the newest numeric entries in `data/user-migrations.nix`.

   | Migration | Decision | Packaged behavior |
   | --- | --- | --- |
   | `1795986613` | `declined`, no `run` | NixOS owns MacBookPro16,1 GPU and boot configuration. Exclude the Arch rewrite even on that model. |
   | `1796163594` | `ported`, `run = "port"` | Seed the shipped Cliamp defaults only when the user’s destination is absent. |
   | `1796165559` | `declined`, no `run` | NixOS owns the NVIDIA driver, kernel modules and boot image. Exclude the Arch 580xx DKMS replacement even when the legacy package is installed. |

   In the `port)` case of `pkgs/omarchy/user-migrations.nix`, install `pkgs/omarchy/user-migrations/1796163594.sh` using the existing numbered-port pattern. Reuse the runner’s completion marker and older-pin source filter. In the port, test destination existence **and** `-L` before creating anything. Preserve existing files, directories and links. For an absent destination, verify the shipped defaults under `OMARCHY_PATH` before creating the destination. Prepare the complete seed in the destination filesystem, publish it only while the destination is still absent, and clean up a failed copy. Return failure when the source is missing or copying fails so `omarchy-migrate-user` leaves `1796163594.sh` unmarked.

   Extend `tests/user-migrations/run`, using the packaged `MIGRATE_SCRIPT`, generated list and a fresh state directory per case. Pre-mark unrelated entries where needed to isolate these IDs. On the exact candidate require both declined IDs to be absent from the generated list and Cliamp to occur once. Run the unmodified packaged runner with matching MacBookPro16,1 and installed NVIDIA 580xx fixtures. Confirm the hardware and package fixtures satisfy the actual upstream predicates in a separate calibration run. Instrument migration entry, privilege escalation, package changes, GPU/driver operations and boot rebuilds. Require no entry or completion marker for either declined ID, zero forbidden calls, and identical boot and driver fixtures afterwards. Keep the calibration logs separate from the zero-call assertion.

   For Cliamp, cover an absent destination, an existing regular file, empty and populated directories, a managed link and a dangling link. Compare bytes, directory contents, link text and link targets as applicable. With an absent destination, withhold the source and assert runner failure, absent destination and absent marker. Restore the source in the same fixture, retry, compare the installed tree with the shipped defaults and require the marker. Edit a seeded file and run again to prove the edit survives. On an older pin missing the upstream migration, require that the generated list omits it.

4. **Omit Epic from the menu and refuse direct invocation.** At the packaged menu preparation in `pkgs/omarchy/default.nix` around line 1215, remove the candidate’s exact Epic install and remove entries from the shipped menu input before the NixOS menu and shortcut model are generated. Trace any independent shortcut or alias registration from step 1 and remove its Epic target at packaging time. Preserve neighboring gaming entries. Record the Arch-only install disposition in `data/menu-exceptions.nix` where the raw upstream mapping check requires it, using the existing Edge-only convention.

   In `pkgs/omarchy/quattro-script-ports.sh`, replace both packaged Epic dispatch implementations at their first executable action with a diagnostic directing the user to manage game software declaratively in their NixOS configuration, followed by a nonzero exit. Preserve dispatch metadata needed to reach the command. Apply the edits to the exact upstream files or case arms identified in step 1, with a checked match for each. Preserve unrelated dispatcher actions. Handle the older input that predates Epic without manufacturing either command there.

   Extend `tests/menu-guidance.nix` with separate install and remove runs through the public packaged dispatcher and arguments. Supply disposable `HOME`, XDG roots and Wine prefixes, including every default cleanup path named by the candidate, representative saves, and an unrelated sibling file. Make the package fixtures answer installed for removal and installable for installation. Snapshot the package fixture, files, directories and link targets before each invocation. Require nonzero status, the NixOS guidance, zero package-helper, package-manager and privilege calls, and identical snapshots. Verify that probes can see the helpers resolved by the packaged dispatcher. A missing command, failed `pacman`, or an unreachable stub cannot count as a refusal.

   In the existing menu block of `tests/session.nix` around line 1107, test the effective menu, shortcut lookup and `omarchy menu summon` for both exact row IDs. Require absent rows and unresolved routes, with no invocation of either Epic command. Resolve a neighboring gaming route as a positive control. On the held fallback, record whether each upstream path exists and test the corresponding packaged absence or refusal.

5. **Verify the inherited obligations and the combined tree.** Use the recovered #2048 base and the companion revisions identified under Ordering. Repeat steps 2–4 at the exact candidate and run the fallback and stable checks below. Make every candidate-only test assert that its upstream input exists before choosing its test branch. Record each of the following outcomes separately.

   | Inherited obligation | Required observation |
   | --- | --- |
   | Package ledger | The merged Apple Silicon decisions classify `asahi-bless` as retired and `aurora-bless` as Edge-only with its exclusion reason. The package ledger accepts the actual inventories. |
   | Launcher ownership | Packaged migrations `1796121281` and `1796123140` update eligible launchers once. Custom fields, modes, existing titlebar keys, managed and dangling links, and linked application directories survive. Run the companion replacement-race fixture. |
   | Icon and theme refresh | Run `1796124612` and `1796126326` with the packaged theme command. A known legacy fallback refreshes. A custom SVG sharing its rectangle, customized launchers, managed paths, links and the selected icon set survive both the first and second run. |
   | Antigravity refusal | With `agy` absent and present, `1796128215` invokes neither installer, creates no installation, and preserves user-owned and managed settings. Retain the existing OpenRazer exclusion. |
   | Bootloader refusal | `update.bootloader` is absent from browsing, shortcuts and summon. If shipped, `omarchy-update-secure-bootloader` returns declarative guidance and fails before touching UEFI, boot files, disks or snapshots, or requesting reboot. Existing NixOS update and rollback routes still resolve. |

## Tests

Before push build every applicable target from `.github/scripts/generated-checks.sh` and affected claimed checks under repository §6, including `bin-ledger`, `menu-conditions`, `menu-keys`, `menu-model-merge`, and `shell-session` where applicable. Classify changed vendored Epic commands in `data/bin-ledger.nix`. If the exact candidate has no corresponding vendored `bin/` entry, record the dispatch evidence and preserve the ledger for that command.

The manager runs Nix builds and VM acceptance checks after each implementation handoff.

- In each pin checkout build `.#omarchy` and the `omarchy-package-ledger`, `user-migrations-ledger`, `user-migrations`, `menu-actions`, `menu-guidance`, `menu-verbs` and `notification-store` checks. Use `nix build --no-link -L ".#checks.x86_64-linux.$check"` for each check. Run the repository’s `check-menu-mapping.py` invocation against the packaged menu and its app and service catalogues. Run `home-links-quattro` and the companion behavior fixtures on candidate and fallback. Record source-dependent absences on older pins.
- Run the complete `902 → 903 → 904` patch series at zero fuzz and `.#checks.x86_64-linux.session` in isolation on candidate, held fallback and stable. Record the two activation effects and, for each source carrying the reset, the observed timer behavior. Record the Nixarchy revision, full Omarchy revision, package version and check result together.
- Capture failure followed by success for each new protection in disposable copies. Remove only the delegated lookup, break only visible-toast lookup, suppress only the urgency reset, admit each declined migration to an intercepted runner, break the Cliamp link guard and source-before-create ordering, restore each Epic route, and bypass each direct refusal in turn. Confirm each deliberate break actually landed and that the corresponding assertion identifies it. Run destructive-path negative controls only against disposable fixtures with all privileged operations intercepted.
- Run `git diff --check` and `nix fmt -- --ci`. Follow repository §6 host-capacity rules for package and VM checks and serialize cheap local builds under `/mnt/data/vmtest/codex-build.lock`. Preserve command exit statuses and failing output. A blocked build, absent companion or unrun VM check is pending evidence. The notification failure remains a promotion blocker until both the patch and behavior checks pass.

## Rollback

For isolated proof, discard only the disposable checkouts and fixtures. If the compatibility changes later need reversal, revert the delta’s implementation and test commits together and rerun the held-fallback checks. Preserve #2048’s recovered ancestry and the separately reviewed companion work. Leave user launchers, Cliamp configuration, migration markers, Wine prefixes and saves in place. This plan performs no publication, host activation or fleet rollback.

## Deviations

- The exact candidate exposed a fixture bug in the Neovim oracle. Its local
  copy of one migration was assigned to the shared `oracle` variable and
  hid later migrations. Step 3 scopes that variable to the Neovim case so
  the Cliamp and driver cases read the pinned upstream source.
- Integration for the edge carry (`fix/1985-carry`): this delta was made on
  `7b575cd9`, which lacks edge. It was ported onto #2048's recovery base
  (`7b609a48`, then step 9 at `591e62da`) by Codex, inserting the Epic rows
  beside edge's gaming-tools and Retro Launcher rows and the session probes
  at the restructured testScript's indentation. The combined carry's own
  fixes for the 35a994f pin (`8f7b8b54`: a sudoers.d/omarchy-chromium-claude
  etc-overlay row and moving the splash wordmark comment out of the install
  phase) were dropped as redundant: edge already carries both, with its own
  bin-ledger patch for omarchy-install-chromium-claude. The install phase is
  121,834 of 123,000 bytes on the carry.
- Review of the carry found the splash animation's `Why:` anchor sitting
  above the wordmark section in pkgs/AGENTS.md, so the pointer opened the
  wrong section; the anchor moves to its own heading.
