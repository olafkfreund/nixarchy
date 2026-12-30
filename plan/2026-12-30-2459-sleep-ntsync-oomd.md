---
status: approved
issue: 2459
tiers:
  1: "light: one module name, one options case and one assertion, with an existing check"
  2: "standard: new logic around sleep, with a regression check that freezes a real VM"
  3: "standard: two values and a new comparison in an existing check"
  4: "light: notes only, no behaviour"
reviewers:
  - "codex (plan): agent-team plan review"
  - "codex (diff): agent-team diff review"
files:
  - plan/2026-12-30-2459-sleep-ntsync-oomd.md
  - modules/nixos.nix
  - modules/gvfs-sleep.nix
  - tests/gvfs-sleep.nix
  - tests/options.nix
  - tests/session.nix
  - tests/etc-sysctl.nix
  - tests/coexistence/fixtures.nix
  - tests/coexistence/default.nix
  - tests/AGENTS.md
  - flake.nix
  - .github/workflows/build.yml
  - .github/scripts/generated-checks.sh
  - data/etc-overlay.nix
  - docs/internals/modules/nixos.md
  - docs/internals/tests/evaluation.md
  - docs/internals/tests/vm-boot.md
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

- **O1.** With nixarchy enabled, a kernel that has the `ntsync` module loads it, and `/dev/ntsync` exists.
- **O2.** The gvfs mount is gone while the machine sleeps and is back after it resumes.
- **O3.** systemd-oomd uses upstream's values, a user's own value wins, and a check fails when upstream
  changes or drops either of them.
- **O4.** With nixarchy imported and not enabled, none of these settings appears.

## Design

**ntsync.** `boot.kernelModules = [ "ntsync" ];` in the enabled block. A list, so it merges. NixOS accepts a
failed load (`SuccessExitStatus = "0 1"` on `systemd-modules-load`), so an older kernel without it only logs a
line. A user turns it off with `boot.blacklistedKernelModules`.

**gvfs.** A oneshot of our own, `nixarchy-gvfs-sleep`, present only while `services.gvfs.enable` is on. It is
wanted by `sleep.target`, ordered before it, and stops when the target does, like NixOS's `sleep-actions`:

- start: `umount -a -l -t fuse.gvfsd-fuse`, which does what upstream's loop over `/proc/mounts` does;
- stop: `systemctl --user --machine=<uid>@ --no-block try-restart gvfs-daemon.service` for each
  `/run/user/<uid>` with a bus. `try-restart` leaves a user whose gvfs is not running alone.

Each command ends in `|| true`: a failure here must never stop a machine from sleeping. The unit lives in
`modules/gvfs-sleep.nix`, so the VM check runs the same code as the desktop.

**oomd.** 60% and 10 s, at the `mkDefault` they have now. `tests/etc-sysctl.nix` already parses upstream's
files; it also compares both `[OOM]` keys of `oomd.conf.d/10-omarchy.conf` with the machine's
`/etc/systemd/oomd.conf`, and fails when either key is missing on either side.

Rejected:

- `powerManagement.powerDownCommands`: it also runs at shutdown, where it would take an open share away from
  programs that are still closing.
- Upstream's hook file: its paths and its `fusermount` lookup are Arch's.
- A kernel version guard for ntsync: NixOS tolerates the miss.
- Correcting the Kyber note on `main`: edge already has the right text, and it arrives with edge's next merge.

Risks: restarting gvfs drops open network shares (SMB, SFTP) in the file manager at resume, as on Omarchy.
The suspend failure was never reproduced here. The check proves that the mount is gone when the kernel
freezes processes, not that a broken suspend is cured.

**This adds one line to a CI workflow**: the new check joins the existing `box` suite in `build.yml`, because
it needs KVM.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 ntsync is loaded and its device exists | `checks.options-system`, `checks.session` | pre-merge |
| O2 the gvfs mount is gone for sleep and back after | `checks.gvfs-sleep` | pre-merge |
| O3 oomd matches upstream and a user's value wins | `checks.etc-sysctl`, `checks.coexistence` | pre-merge |
| O4 nothing appears when nixarchy is not enabled | `checks.options-system` | pre-merge |

## Steps

1. `modules/nixos.nix`, the `boot` block (~2703): `kernelModules = [ "ntsync" ];`. `tests/options.nix`,
   `casesC`: a case that is on for the desktop machine and off in Mode A. `tests/session.nix`: assert
   `test -c /dev/ntsync` → verify by `checks.options-system`, red with the line removed. `session` runs in CI
   only; its red state is today's desktop, where the device is missing.
   Deps: none
   Traps: §7 plain assignment on lists
   Skills: none
2. `modules/gvfs-sleep.nix` and its import in `modules/nixos.nix`. `tests/options.nix`: on with gvfs, off with
   `services.gvfs.enable = false`, and off in Mode A with gvfs on. `tests/gvfs-sleep.nix`, a one-node VM: a
   lingering user starts `gvfs-daemon` and the mount appears; `/sys/power/pm_test` is set to `freezer`, so a
   real `systemctl suspend` freezes and thaws every process without powering off; a test unit between
   `sleep.target` and `systemd-suspend.service` records that user's mounts. Assert that the record has no gvfs
   mount, that the suspend succeeded, and that the mount returns. Register it in `flake.nix`, `build.yml` and
   `generated-checks.sh` → verify by `checks.gvfs-sleep`, red once with the unmount removed and once with the
   restart removed.
   Deps: none
   Traps: §1 read why it went red; read mounts from `/proc/<pid>/mountinfo`, because touching the path can
   start gvfs; §6 VM checks only with no busy runner
   Skills: none
3. `modules/nixos.nix` (~2270): `60%` and `10s`. `tests/etc-sysctl.nix`: the comparison.
   `tests/options.nix`: `etcNativeOomd` expects `60%`, and a second case covers `10s`.
   `tests/coexistence/`: a fixture with other values for both keys, which must stand.
   `data/etc-overlay.nix`: the row's reason → verify by `checks.etc-sysctl`, red with the old values and red
   with one key removed from a copy of upstream's file; `checks.coexistence`, red with `mkForce`.
   Deps: none
   Traps: §1 an empty comparison passes everything
   Skills: none
4. `docs/internals/modules/nixos.md`: drop the paragraph saying the oomd thresholds were not carried over.
   `docs/internals/tests/evaluation.md`, `docs/internals/tests/vm-boot.md` and `tests/AGENTS.md`: the two
   checks → verify by `checks.why-pointers` and `checks.register-size`.
   Deps: 2, 3
   Traps: none
   Skills: none

## Post-merge

None. The settings reach edge with the next merge of `main`.

## Tests

`nix fmt`, `statix check .`, `deadnix --fail .`, then one at a time: `options-system`, `etc-sysctl`,
`etc-overlay`, `coexistence`, `why-pointers`, `register-size`, `test-registration`, `sleep-reasons`,
`grep-q-pipefail`, and `gvfs-sleep` when no runner is busy. `session` in CI. All green.

## Rollback

Revert the commit of the setting at fault; each is separate. On a machine: boot the previous generation.

## Deviations

- Step 2: the check starts `systemd-suspend.service` with `--wait` instead of calling `systemctl suspend`, which
  returns before the sleep. It is the same unit, and it pulls in `sleep.target` the same way.

## Evidence

- 1: `nix build .#checks.x86_64-linux.options-system` → `ntsyncLoaded: on=1 off=`
- 1 red: `options-system` without the `kernelModules` line → `these options do not take effect both ways: gvfsSleep ntsyncLoaded`
- 2: `nix build .#checks.x86_64-linux.gvfs-sleep` → passes in 18s; the mount is absent before the freeze and back after
- 2 red: `gvfs-sleep` without the unmount → `AssertionError: gvfs was still mounted at the freeze`
- 2 red: `gvfs-sleep` without the restart → `action timed out after 60.77 seconds`, waiting for the mount to return
- 2 red: `options-system` with the unit always on → `these options do not take effect both ways: gvfsSleep ntsyncLoaded`
- 3: `nix build .#checks.x86_64-linux.etc-sysctl`, `etc-overlay`, `coexistence` → pass
- 3 red: `etc-sysctl` with the old values → `DefaultMemoryPressureLimit: upstream's ... says 60%, this configuration says 50%`
- 3 red: `etc-sysctl` with one key missing upstream, or its section renamed → `upstream's ... says nothing`
- 3 red: `coexistence` with `mkForce` → `oomd-own: FAIL the user's own setting did not stand`
- 4: `nix build .#checks.x86_64-linux.why-pointers`, `register-size` → pass

## Review triage

- codex-plan r1: 6 findings
- codex-plan r1 F1 [blocker] Starting `sleep-actions` alone proves nothing, because it stops when unneeded => fixed (own unit, and a VM check with a real suspend request)
- codex-plan r1 F2 [blocker] `checks.options` does not exist, and `session` cannot run locally => fixed (`options-system`; the new check runs locally)
- codex-plan r1 F3 The oomd comparison can miss one dropped key => fixed (both keys required on both sides; gates tested separately)
- codex-plan r1 F4 `powerDownCommands` also runs at shutdown => fixed (a unit tied to sleep only)
- codex-plan r1 F5 The file list misses the register and a coexistence fixture => fixed (added; the Kyber change is dropped)
- codex-plan r1 F6 O1 promises a device on kernels that lack the module => fixed (O1 says which kernels)
- codex-diff r1: 3 findings
- codex-diff r1 F1 A lazy unmount also detaches a user's bind mount beneath the gvfs mount => rejected: no such mount can exist, because the FUSE mount refuses root (`sudo stat /run/user/1000/gvfs` gives "Permission denied")
- codex-diff r1 F2 An app can start gvfs between the unmount and the freeze => rejected: the gap is a moment long and that suspend then behaves as it does today; the limit is written in docs/internals/tests/vm-boot.md
- codex-diff r1 F3 The oomd comparison ignores which section a key stands in => fixed (90e5b632)
