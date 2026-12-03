---
status: approved
issue: 1985
spec: spec/2026-12-01-1985-quattro-bootloader.md
coders:
  1: codex # Match existing ledger decisions and channel scope.
  2: codex # Remove one upstream default while preserving user overrides.
  3: codex # Extend the existing packaging-time refusal at both entrypoints.
  4: codex # Exercise the packaged boot commands against a recognizable fixture ESP.
  5: codex # Exercise the actual migration runner and evaluate user-owned settings.
  6: codex # Prepare pin comparisons for the lead, who owns integration and commits.
  7: codex # Collect check and workflow evidence for the lead, who owns publication.
tiers:
  1: "light — declarative rows validated by existing ledger checks"
  2: "light — one generated default and an existing menu model check"
  3: "heavy — a missing refusal admits privileged boot or firmware operations"
  4: "heavy — a false pass could conceal a destructive Arch command"
  5: "heavy — migration coverage protects managed files and their writable targets"
  6: "heavy — integrating independently approved carries can move a release pin"
  7: "heavy — publication requires exact revision and promotion evidence"
reviewers:
  - "Claude (plan) — check both pin paths and whether each failure control can reach its guard"
  - "Fresh Codex session (diff) — compare the packaged entrypoints and test evidence with this plan"
files:
  - data/omarchy-packages.nix
  - data/user-migrations.nix
  - data/bin-ledger.nix
  - modules/apps.nix
  - pkgs/omarchy/quattro-boot-refuse.sh
  - tests/menu-tree.py
  - tests/menu-verbs.nix
  - tests/quattro-boot-refusals.nix
  - tests/user-migrations/run
  - tests/coexistence/fixtures.nix
  - tests/coexistence/default.nix
  - flake.nix
  - flake.lock
  - plan/2026-12-01-1985-quattro-bootloader.md
dependencies:
  - flake.nix
  - flake.lock
---

# Plan: Preserve NixOS boot ownership and btop settings on Quattro

Prove the carry against candidate `35a994f32124d84be5633a7d731f96bc94daebfb`
and the retained `v4.6.0-rc2` lock at `c3bc97e5a35245fc57e81048227e214a1ca64ee5`.
Steps 1–5 change behavior and checks without advancing the released input.
The lead owns steps 6–7. Keep the approved `f0dc841c` carry, launcher, icon
and agy changes independently reviewable at integration.

## Steps

1. **Classify the candidate inputs.** Beside `linux-omarchy-nvidia-open` in
   `data/omarchy-packages.nix`, give `linux-omarchy-nvidia-580xx` an
   `edge = "only"` skip row. It supplies prebuilt modules for Arch's kernel.
   NixOS pairs the user's driver with their selected kernel. Append
   `1796159873` as an Edge-only `declined` decision in
   `data/user-migrations.nix`. The runner selects only ported and partial
   rows. Keep the upstream fresh btop seed and preserve existing GPU lists,
   including an explicitly empty list. Beside `omarchy-boot-backend` in
   `data/bin-ledger.nix`, add Edge-only `patch` rows for
   `omarchy-update-secure-bootloader` and `omarchy-boot-partitions`.
   Run `check omarchy-package-ledger` and `check user-migrations-ledger`;
   run `check bin-ledger` after step 3 supplies the classified edits. On
   the exact candidate remove each row individually, capture the failing
   package, migration ID or executable, and restore it (§1). An older
   Quattro source can legitimately lack a classified item (§5).

2. **Remove the Arch menu entry.** In `modules/apps.nix` at
   `menuDefaults`, remove `update.bootloader` from the upstream defaults
   before applying user entries. Preserve the extension file and explicit
   user overrides. The Install mapping ledger `data/menu-exceptions.nix`
   does not generate this menu. In `tests/menu-tree.py` check the shipped
   menu has no such ID, shortcut, alias/link route or action invoking the
   migration. Keep ordinary Update available. Extend the `tree_selftest`
   cases in `tests/menu-verbs.nix` with the upstream row under a false
   predicate and a second row dispatching the command. Require diagnostics
   naming each offender. Run `check menu-verbs`. Restore the original row
   on the candidate and capture its failure through the generated defaults
   (§1). Preserve the user's own menu configuration (§7).

3. **Refuse both commands before discovery or prompting.** Add both names
   to the existing file-presence loop in `pkgs/omarchy/quattro-boot-refuse.sh`,
   sourced from the Quattro install phase of `pkgs/omarchy/default.nix`.
   Keep executable metadata and upstream `# omarchy:` headers. Emit NixOS
   flake bootloader guidance on stderr and exit nonzero for any arguments,
   with empty stdout and no child boot commands. Skip absent files. Keep
   #1964's backend, switch, rebuild, sync and sync-initcpio refusals.
   Switching to an explicit ESP must still stop before ukify's UKI signing
   or the embedded-kernel `--no-sign-kernel` handling. Preserve the NixOS
   snapshot and factory-reset replacements and the splash ports in
   `pkgs/omarchy/greetd-script-ports.sh`. Run `check bin-ledger`, then
   `check quattro-boot-refusals` from step 4. Test what each input ships
   (§5) and fail on a prompt or child invocation even after a nonzero exit
   (§1). Reuse the existing wrapper and its runtime dependencies (§7).

4. **Prove the boot guards and native routes.** Add a sandboxed runCommand
   in `tests/quattro-boot-refusals.nix`. Register it under that name among
   the checks in `flake.nix`, passing the same upstream and packaged trees.
   Run `check quattro-boot-refusals`. Use an isolated home, state, boot
   store and fake fstab with a regular file representing a vfat ESP.
   Stub findmnt and lsblk consistently. Require the original candidate
   detector to return the expected mount and device columns, and accept
   the matching `--expect`. Run the shipped detector with bare arguments,
   `--fstab`, `--devices` and `--expect`; require the refusal on each.
   Require both new upstream files on the candidate. On older inputs
   compare upstream presence with shipped presence and test each one present.

   Run the secure updater with recording backend, switch, gum and reboot
   stubs. Require declarative guidance, failure and zero calls. Run the
   real packaged backend, switch, rebuild, sync and sync-initcpio separately,
   including sync with explicit ESP and boot paths. Run both commands in the
   candidate confirm unit: `omarchy-boot-switch confirm` and
   `omarchy-boot-sync windows`. Preserve the ordinary update confirmation.
   Exercise snapshot restore and factory reset through their NixOS paths,
   and theme splash publication, the privileged color writer and splash
   rebuild through theirs. Supply the expected native inputs and assert the
   specific recovery guidance, native operation, greeter publication or
   refusal. A missing tool or an early unrelated failure must fail the test.
   Also invoke the packaged normal updater with an owned fixture flake,
   confirm its prompt and require the recording nh stub to receive the
   flake path and update/rebuild arguments.

   Run without privileges or live devices. Record privilege requests and
   replace disk, firmware, snapshot, reboot, initrd and signing operations
   with stubs. Assert the permitted native calls, zero Arch mutations or
   reboot requests, and identical boot files before and after. Verify stub
   resolution from the actual entrypoints (§7). In separate scratch trials
   restore the upstream detector, updater and each protected caller or
   writer in turn. Require the detector's output, the updater's first
   backend query, or a named unexpected call, changed boot file or lost
   refusal to turn the proper assertion red. Restore and rerun (§1).

5. **Exercise btop ownership and module coexistence.** In the check branch
   of `tests/user-migrations/run`, reuse `setup` and `run_port` with the
   normal packaged migration list. Test a regular custom selection, an
   empty selection, a file link and a linked btop directory. Give each an
   unrelated setting and use writable targets outside the btop directory.
   Compare complete bytes and link destinations after each of two runs.
   Run `check user-migrations`. In the candidate scratch tree select
   `ported` with `run = "upstream"` temporarily and show the appended GPU
   fails each case independently, then restore `declined` (§1).
   Add a user module to `tests/coexistence/fixtures.nix` choosing its own
   bootloader, kernel, driver package and Home Manager btop source. In
   `tests/coexistence/default.nix`, use `configOf` to compare the user's
   selections and source against those evaluated with Nixarchy. Choose
   distinguishable values so an ignored setting fails. Run `check coexistence`.
   Override one selection temporarily and capture the failing assertion.
   Honor Mode A and keep evaluation separate from the writable-link proof
   (§§1, 7). Run checks by tier (§6).

6. **Lead integrates and validates the pins.** In separate worktrees under
   `/mnt/data/vmtest/`, use the Omarchy URL and `omarchyVersion` in
   `flake.nix` and its matching Omarchy node in `flake.lock`. For the
   candidate set its exact SHA and matching Edge version label and run
   `nix flake update omarchy`. Verify with
   `jq -r '.nodes[.nodes.root.inputs.omarchy].locked.rev' flake.lock`
   and inspect both flake literals. An input override alone can select the
   wrong packaging branch. Run the Tests matrix on the exact candidate and
   retained lock. At integration, fetch live main and Edge, record their
   pins/labels and repeat the named regressions for either supported pin
   that differs. Incorporate the separately reviewed carries on the lead's
   dedicated candidate branch. If Quattro has advanced, inspect the upstream
   delta and rerun the matrix on the combined candidate before publication.
   Compare `git diff --stat` and `git diff --check`; prove main and public
   Edge ancestry with `git merge-base --is-ancestor` for each. Use a
   separate Git index per worktree. New test files must be visible to the
   flake; installer checks need a committed tree (§5). Read logs from the
   build itself and respect the shared-host limits (§§1, 6).

7. **Lead verifies Edge.** Get the fresh Codex diff review. Recheck live
   refs and `gh run list --workflow omarchy-edge.yml` before taking the
   slot. Publish the reviewed candidate branch through the existing
   `.github/workflows/omarchy-edge.yml` path. Dispatch on main with
   `gh workflow run omarchy-edge.yml --ref main -f candidate_ref="$candidate_branch"`.
   Follow the matching run with `gh run watch "$run_id" --exit-status`.
   Inspect prepare, main-pin, verify and report, including which source
   actually built. Download `edge-promotion` with
   `gh run download "$run_id" -n edge-promotion`. Match its candidate
   commit and run attempt to that run; fetch public Edge and verify its
   head and locked Omarchy SHA. Record #1985 closure only on verified
   current-upstream promotion. A green fallback keeps the issue open
   with the candidate failure attached (§1). Enforce §6 runner limits;
   fleet rollout is a separate decision.

## Tests

Use the following Bash shorthand. Run each named check individually and
preserve its exit status and logs (§§1, 6).

```bash
check() { nix build --no-link --print-build-logs ".#checks.x86_64-linux.$1"; }
```

- First run omarchy-package-ledger, user-migrations-ledger, bin-ledger,
  menu-verbs, quattro-boot-refusals and user-migrations, then coexistence.
  Confirm the break landed in the scratch diff for each §1 trial and keep
  the failure and restored pass. Use Bash with pipefail for verification.
  Run cheap builds one at a time under `flock /mnt/data/vmtest/codex-build.lock`.
  If the package needs building, first confirm no p620 system build,
  one-minute load below 48 and both `vm-host-free.sh install` and
  `vm-host-free.sh edge` report free.
- Run `check rollback-kernel`, `check factory-reset` and `check install`
  after the cheap proofs. Confirm the guest boots its installed NixOS
  generation and the recovery checks pass. Local VM/option-shard checks
  require no busy self-hosted runner or p620 system build and at most two
  slots. Run `nix fmt -- --ci` and `git diff --check`. Physical firmware
  behavior and Secure Boot enrollment are outside the verification matrix.

## Rollback

If verification fails, keep the last-good Edge pin. For a published
regression, revert the affected carry on a reviewed fast-forward candidate
and repeat the Edge gates. Hosts can select their previous NixOS generation.
Declining the btop migration leaves no user data to undo.

## Deviations

None yet.
