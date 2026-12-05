---
status: approved
issue: 1985
intent: intent/2026-12-01-1985-quattro-bootloader.md
---

# Preserve NixOS boot ownership and btop settings on Quattro

## Design

Target Omarchy `35a994f32124d84be5633a7d731f96bc94daebfb`. The retained
worktree lock selects `c3bc97e5a35245fc57e81048227e214a1ca64ee5`.
The separately approved `f0dc841c` carry and the launcher, icon and agy
work have their own scope. This carry does not require moving a pin.

- Make one exception in the generated menu. In `modules/apps.nix`, omit
  the upstream `update.bootloader` entry from the defaults assembled by
  `menuDefaults` before publishing the tree used by the shell. Its action
  launches the Arch migration in a terminal. Removing the whole entry
  eliminates its browse, shortcut and summon routes. Preserve user menu
  extensions. `data/menu-exceptions.nix` classifies Install rows and cannot
  remove an Update action. [Candidate menu](https://github.com/omacom/omarchy/blob/35a994f32124d84be5633a7d731f96bc94daebfb/default/omarchy/omarchy-menu.jsonc)
- Add `omarchy-update-secure-bootloader` and `omarchy-boot-partitions` to
  the existing file-presence loop in `pkgs/omarchy/quattro-boot-refuse.sh`,
  sourced by `pkgs/omarchy/default.nix`. Preserve command metadata.
  Both commands exit nonzero with declarative NixOS bootloader guidance on
  stderr. The first stops before probing the backend, prompting or calling
  switch. The second emits no path or device on stdout, including with
  `--fstab`, `--devices` and `--expect`. Older inputs gain no commands.
  Record both as Quattro-only patches in `data/bin-ledger.nix`.
- Keep #1964's direct refusals for backend, switch, rebuild, sync and
  sync-initcpio. Partition discovery alone cannot protect a caller that
  already has an ESP path or has acted before asking. Retain the NixOS
  snapshot and factory-reset replacements in `pkgs/omarchy/nix-bin/` and
  the bounded greeter publisher and Arch splash writer refusals in
  `pkgs/omarchy/greetd-script-ports.sh`. Boot confirmation reaches the
  switch and sync refusals via the service's two ExecStart commands. The
  ordinary update confirmation dialog is a separate command. The candidate
  asks ukify to sign the UKI with `--no-sign-kernel` for the embedded
  kernel. The sync refusal stops before either operation.
  [Boot confirmation unit](https://github.com/omacom/omarchy/blob/35a994f32124d84be5633a7d731f96bc94daebfb/default/systemd/system/omarchy-boot-confirm.service) · [Signing arguments](https://github.com/omacom/omarchy/blob/35a994f32124d84be5633a7d731f96bc94daebfb/bin/omarchy-boot-sync#L498-L504)
- In `data/omarchy-packages.nix`, classify `linux-omarchy-nvidia-580xx`
  with `edge = "only"` and a `skip` reason alongside
  `linux-omarchy-nvidia-open`. The module is built for Omarchy's Arch
  kernel. NixOS pairs its driver with the user's selected kernel.
- Record migration `1796159873` in `data/user-migrations.nix` as
  Quattro-only and `declined`. The runner in `pkgs/omarchy/user-migrations.nix`
  selects only ported and partial entries. Fresh seeds receive upstream's
  btop default. An existing empty or custom GPU selection remains intentional.
  [Candidate migration](https://github.com/omacom/omarchy/blob/35a994f32124d84be5633a7d731f96bc94daebfb/migrations/1796159873.sh)

## Alternatives rejected

Hiding the menu row with its upstream predicate leaves a callable action.
Refusing only the inner switch still lets the outer command print a migration
warning and enter Arch logic. Translating the switch into a rebuild would
choose a bootloader on the user's behalf. Adding link checks to the btop
migration would still overwrite a custom GPU list in an ordinary file.

## Coexistence

In `tests/coexistence/fixtures.nix`, supply a user-selected bootloader,
kernel and driver and a Home Manager-owned btop config. Assert under
`checks.coexistence` that the evaluated selections and config source survive.
The runtime migration fixture below checks the file and linked-directory
cases with writable targets so an accidental write is observable.

## Risks

A quiet detector failure can be swallowed by a shell pipeline. A missing
tool or empty boot store can also make an unsafe command appear harmless.
Exercise the actual packaged entrypoints with a recognizable boot layout.
Keep native home snapshots, factory reset, flake updates and generation
rollback available through their existing commands.

## Verification

Start with sandboxed runCommand fixtures. Run them on the exact candidate
and retained lock, checking command presence against each input. For each
negative control below, confirm the break landed, capture the named failure,
restore the guard and record the passing result (repository §1).

1. Extend `tests/menu-tree.py` on the generated defaults. Assert the ID is
   absent and no row action or shortcut/alias target dispatches the migration.
   Restore the upstream row and require the check to name it even when its
   visibility predicate is false.
2. Add a boot-guard runCommand check in `flake.nix`. Provide a temporary
   fstab naming a regular fixture file as a vfat ESP and stub mount/device
   queries. First run the unmodified candidate detector and require its exact
   mount and device output. Then require the shipped detector to refuse with
   empty stdout. Restoring the upstream detector must fail that assertion.
3. Run the shipped secure updater with recording stubs for backend, switch,
   gum and reboot. Require a nonzero exit, NixOS guidance and zero stub calls.
   Restoring its upstream body must record the first backend query. Exercise
   switch, sync (including an explicit ESP), rebuild, sync-initcpio and both
   confirm-service invocations. Cover snapshot restore, factory reset, splash
   colors and splash rebuild through their shipped entrypoints. Stub privilege,
   disk, UEFI, snapshot, initrd and signing tools before any mutation. Assert
   the native route or refusal for each and unchanged fixture boot files.
   Restore each relevant upstream caller in isolation and require the lost
   refusal, unexpected Arch call or changed fixture to identify that entrypoint.
4. Run `checks.bin-ledger`, `checks.omarchy-package-ledger` and
   `checks.user-migrations-ledger`. Drop each new row separately on the
   candidate and require the corresponding command, package or ID in the failure.
5. In `checks.user-migrations`, run the normal migration pass on a regular
   custom btop config, a file symlink, and a linked btop directory. Include a
   second setting. Compare all bytes and link destinations across two runs.
   Temporarily select the upstream migration and require each fixture to detect
   the appended GPU. For the coexistence fixture override one selected value
   in the port and require the evaluation assertion to fail.
6. Follow the cheap checks with the existing factory-reset, rollback-kernel
   and install checks. Verify the installed guest boots its NixOS generation
   and the native updater still invokes the flake rebuild route. Firmware and
   Secure Boot enrollment on physical hardware are outside these checks.
