---
status: draft
issue: 2459
tiers:
  1: "light: one module name and one options case, with an existing check"
  2: "standard: new logic around sleep, with a regression check in a booted desktop"
  3: "standard: two values and a new comparison in an existing check"
  4: "light: two notes, no behaviour"
reviewers:
  - "codex (plan): agent-team plan review"
  - "codex (diff): agent-team diff review"
files:
  - plan/2026-12-30-2459-sleep-ntsync-oomd.md
  - modules/nixos.nix
  - tests/options.nix
  - tests/session.nix
  - tests/etc-sysctl.nix
  - data/etc-overlay.nix
  - docs/internals/modules/nixos.md
  - docs/internals/tests/evaluation.md
dependencies: []
---

# Plan: three small system settings from Omarchy: ntsync, gvfs before sleep, and the memory-pressure limit

Closes #2458, #2459 and #2460. One commit per issue.

## Why

- **#2458.** Omarchy loads `ntsync`, which Wine and Proton can use. Our kernel builds it as a module and
  nothing loads it, so `/dev/ntsync` does not exist.
- **#2459.** Omarchy unmounts `fuse.gvfsd-fuse` before sleep, because such a mount can block the kernel's
  process freeze and make suspend fail silently. We enable gvfs and have no such hook.
- **#2460.** We set systemd-oomd to 50% for 20 s and record it as upstream's value. Upstream says 60% for
  10 s, on `main`'s tag and on quattro. No check compares it.

## Proposed outcome

- **O1.** A machine with nixarchy enabled loads `ntsync`, and `/dev/ntsync` exists.
- **O2.** The gvfs mount is gone when the machine sleeps and is back after it resumes.
- **O3.** systemd-oomd uses upstream's values, a user's own value wins, and a check fails when upstream
  changes them.
- **O4.** With nixarchy imported and not enabled, none of these three settings appears.

## Design

**ntsync.** `boot.kernelModules = [ "ntsync" ];` in the enabled block. A list, so it merges. NixOS accepts a
failed load (`SuccessExitStatus = "0 1"` on `systemd-modules-load`), so an older kernel without it only logs a
line. A user turns it off with `boot.blacklistedKernelModules`.

**gvfs.** NixOS has one sleep service, `sleep-actions`: `powerManagement.powerDownCommands` runs before
`sleep.target`, `resumeCommands` after it. We already restart fprintd there. Both additions apply only while
`services.gvfs.enable` is on:

- before: `umount -a -l -t fuse.gvfsd-fuse`, which does what upstream's loop over `/proc/mounts` does;
- after: `systemctl --user --machine=<uid>@ --no-block try-restart gvfs-daemon.service` for each
  `/run/user/<uid>` with a bus. `try-restart` leaves a user whose gvfs is not running alone.

Each command ends in `|| true`: a failure here must never stop a machine from sleeping. Upstream delays its
restart with a timer, because its hook runs while `user.slice` is frozen. `sleep-actions` stops after the
sleep service has thawed it.

`powerDownCommands` also runs at shutdown, where unmounting is harmless.

**oomd.** 60% and 10 s, at the `mkDefault` they have now. `tests/etc-sysctl.nix` already parses upstream's
files; it gains upstream's `oomd.conf.d` file against the machine's `/etc/systemd/oomd.conf`.

Rejected: installing upstream's hook file (its paths and its `fusermount` lookup are Arch's); a kernel version
guard for ntsync (NixOS tolerates the miss).

Risks: restarting gvfs drops open network shares (SMB, SFTP) in the file manager at resume, as on Omarchy.
The suspend failure was never reproduced here, so the check proves the unmount, not a cured suspend.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 ntsync is loaded and its device exists | `checks.options`, `checks.session` | pre-merge |
| O2 the gvfs mount is gone for sleep and back after | `checks.session` | pre-merge |
| O3 oomd matches upstream and a user's value wins | `checks.etc-sysctl`, `checks.options` | pre-merge |
| O4 nothing appears when nixarchy is not enabled | `checks.options` | pre-merge |

## Steps

1. `modules/nixos.nix`, the `boot` block (~2703): `kernelModules = [ "ntsync" ];`. `tests/options.nix`, next to
   `etcNativeOomd`: a case that is on for the desktop machine and off in Mode A → verify by `checks.options`,
   red with the line removed.
   Deps: none
   Traps: §7 plain assignment on lists
   Skills: none
2. `modules/nixos.nix`, beside the fprintd lines (~2205): the two command blocks. `tests/options.nix`: on with
   gvfs, off with `services.gvfs.enable = false` and in Mode A. `tests/session.nix`, after `as_user` is defined
   (~1235): assert `/dev/ntsync` exists; start `gvfs-daemon`, wait for the mount; start `sleep-actions` and
   assert the mount is gone; stop it and wait for the mount → verify by `checks.session`, red once with the
   unmount removed and once with the restart removed.
   Deps: 1
   Traps: §1 read why it went red; the session check is a VM check (§6: no busy runner, at most two)
   Skills: none
3. `modules/nixos.nix` (~2270): `60%` and `10s`. `tests/etc-sysctl.nix`: compare the `[OOM]` keys.
   `tests/options.nix`: `etcNativeOomd` expects `60%`, plus a case where a user's own value wins.
   `data/etc-overlay.nix`: the row's reason → verify by `checks.etc-sysctl`, red with the old values, and red
   when no OOM key is found.
   Deps: none
   Traps: §1 an empty comparison passes everything
   Skills: none
4. `data/etc-overlay.nix`: the Kyber row takes edge's wording exactly, so the next merge does not conflict.
   `docs/internals/modules/nixos.md`: drop the paragraph saying the oomd thresholds were not carried over.
   `docs/internals/tests/evaluation.md`: name the oomd comparison → verify by `checks.etc-overlay`.
   Deps: 3
   Traps: none
   Skills: none

## Post-merge

None. The settings reach edge with the next merge of `main`.

## Tests

`nix fmt`, `statix check .`, `deadnix --fail .`, then one at a time: `options`, `etc-sysctl`, `etc-overlay`,
`coexistence`, `grep-q-pipefail`, `session`. All green.

## Rollback

Revert the commit of the setting at fault; each is separate. On a machine: boot the previous generation.

## Deviations

None yet.

## Evidence

## Review triage
