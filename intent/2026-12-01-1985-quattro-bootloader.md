---
status: approved
issue: 1985
author: x
---

# Intent: Preserve NixOS boot ownership and btop settings on Quattro

## Problem

The Quattro candidate is `35a994f32124d84be5633a7d731f96bc94daebfb`,
newer than the separately approved `f0dc841c` pin. The upstream
`update.bootloader` row offers to move Arch from Limine to systemd-boot for
Secure Boot. Its command can change UEFI entries, retire snapshots and
prompt for a reboot. [Upstream menu at f0dc841c](https://github.com/omacom/omarchy/blob/f0dc841c9926b495d07fe6abfa725425179f903f/default/omarchy/omarchy-menu.jsonc#L506),
[upstream command](https://github.com/omacom/omarchy/blob/f0dc841c9926b495d07fe6abfa725425179f903f/bin/omarchy-update-secure-bootloader#L23-L37).

The #1964 carry refuses underlying Arch boot commands.
That alone does not establish what the user can reach through other commands
that locate a boot partition or act on it.

At the candidate tip, boot sync requests signing for the unified kernel
image while disabling a separate signature on the embedded kernel.
[Candidate boot-sync signing arguments](https://github.com/omacom/omarchy/blob/35a994f32124d84be5633a7d731f96bc94daebfb/bin/omarchy-boot-sync#L498-L504).

Partition detection also matters to snapshot, factory reset, boot splash
and update confirmation: an Arch caller that recognizes a NixOS boot
partition can select it for a later operation. The candidate also lists
`linux-omarchy-nvidia-580xx`, an Arch kernel package that the exact-pin
package ledger flags as unclassified.

Migration `1796159873` appends `apple` to an existing btop `shown_gpus`
setting when the GPU list lacks it. It does so without checking the hardware
and follows symlinks when it writes. This can change a deliberate selection
or edit the target of a linked `btop.conf`. The upstream default for a fresh
config changed separately. [Candidate migration](https://github.com/omacom/omarchy/blob/35a994f32124d84be5633a7d731f96bc94daebfb/migrations/1796159873.sh)

## Proposed outcome

The NixOS update menu excludes the Arch migration. Shortcuts and summon
cannot invoke it. If Nixarchy ships `omarchy-update-secure-bootloader`,
direct invocation exits unsuccessfully with guidance to configure the NixOS
bootloader declaratively, before prompting or entering the Arch migration.
NixOS boot, update and generation rollback continue to work. The package
inventory accounts for the Arch NVIDIA kernel entry while preserving the
user's NixOS kernel and driver choices. Updating also preserves the user's
chosen btop GPU list and ownership of the config.

## Affected users and systems

Nixarchy users updating through the desktop or CLI, including users of the
retained build and users who manage btop through Home Manager.

## Constraints and observable acceptance

- On the exact candidate and the retained build, the menu, shortcuts, summon
  and direct CLI exhibit the behavior above wherever the command ships.
- In isolation, even when partition detection would find a boot partition,
  switch, sync, snapshot, reset, splash and confirm entrypoints cannot reach Arch
  operations that change boot files, the initrd, UEFI entries, disks or
  snapshots, or request a reboot. Verification requires no live device.
- Across an update, a regular btop config with a custom `shown_gpus` value
  retains that value and its other settings. A managed file link or linked
  config directory retains its destination and its target contents.
- Earlier launcher, icon and agy work and the approved `f0dc841c` carry
  remain separate.

## Open questions

None.
