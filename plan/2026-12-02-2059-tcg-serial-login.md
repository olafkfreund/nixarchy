---
status: approved
issue: 2059
spec: spec/2026-12-02-2059-tcg-serial-login.md
coders:
  1: "codex — Coordinate the two package definitions and their existing regression check in one change."
tiers:
  1: "standard — A bounded guest-unit change with a packaged regression check and a measured live control."
reviewers:
  - "Claude Code (Opus, medium) — Review the plan against the approved scope and the packaged-runner acceptance criteria."
  - "claude — Review the implementation diff for scope leaks and lost coverage after the guest closures diverge."
files:
  - modules/microvm/disposable-tcg.nix
  - flake.nix
  - tests/microvm-template.nix
  - docs/internals/flake.md
  - plan/2026-12-02-2059-tcg-serial-login.md
dependencies: []
---

# Plan — Restore serial login on disposable x86 TCG guests

When udev announces `ttyS0` after the original device-job deadline, the packaged disposable TCG guest must still start its stock serial getty and accept a command as `dev`. The disposable probe reached login past that deadline with a 180-second device-job timeout. The deadline runs from the start of the device job. A device that never arrives must still time out.

## Steps

1. **Share the TCG settings and replace the closure assertion in the same change.**

   - Create `modules/microvm/disposable-tcg.nix`. Move the existing `microvm.cpu = "max"` and `microvm.qemu.machineOpts` into it verbatim (`accel=tcg`, `acpi=on`, `mem-merge=on`, `pcie=on`, `pit=on`, `pic=on`, `rtc=on`, `usb=off`). In `flake.nix:989–1007` (check inputs) and `flake.nix:1786–1801` (published packages), replace just the inline TCG module with its path beside `work-slots.nix`. These two imports define the disposable TCG scope.
   - In that module alone, gate `systemd.units."dev-ttyS0.device"` with `lib.mkIf (pkgs.stdenv.hostPlatform.isx86 && config.microvm.qemu.serialConsole)`. Set `overrideStrategy = "asDropin"` and give `text` the two lines below, with a final newline. This uses the existing getty, account and CLI. The CPU and machine settings stay outside the serial guard.

     ```ini
     [Unit]
     JobRunningTimeoutSec=180s
     ```

   - In `tests/microvm-template.nix:129–270`, replace the unconditional system-path equality at lines 213–223. Follow each packaged runner's `share/microvm/system`, require its `etc/systemd/system` directory to resolve, and check `dev-ttyS0.device.d/overrides.conf` there. On the shipped x86 serial-enabled TCG variants, compare the file to the exact two-line payload above. Require the path to be absent on KVM. Keep equality for any covered pair where the drop-in is inapplicable. Name the template, variant and path on failure. For applicable pairs compare the resolved `sw`, `kernel`, `initrd` and `kernel-params` entries, and compare generated systemd unit trees with only the exact serial drop-in excluded. This preserves the previous agreement on unaffected parts. Add a negative case that supplies an extra harmless TCG-only unit and requires the new comparison to reject it. Update the success message at lines 1242–1245.
   - Preserve the runner, machine, console, work-slot and capability checks. Where equality previously made a KVM guest check cover TCG, run the same assertions on both guest roots. Reuse the variant loop at `tests/microvm-template.nix:296–450` for agent policy. Cover both roots for the agent-claude package and desktop power-key checks at lines 452–484. Keep each assertion body in one place.
   - For negative controls, assert the unit is absent from `allowedGuest.systemd.units` in the existing permanent fixture at `tests/microvm-template.nix:79–104`. At the check's argument list and `flake.nix:3032–3042`, reuse `mkMicrovmSystem inputs` to evaluate the shell template with the disposable module for two more cases: x86 with `microvm.qemu.serialConsole = false`, and `aarch64-linux` with it enabled. Inspect only membership in `config.systemd.units`. Pass only evaluated booleans for these controls into the check. They require neither a permanent guest build nor a cross-architecture build. Correct the description of both disposable runners in `docs/internals/flake.md`, and identify `tests/microvm-boot.nix` as an SSH check of declared guests. Its guest remains outside the disposable module and cannot certify serial login.

## Tests

Follow AGENTS.md §6 for builds and live boots. Before any package-tier work, check both install and Edge verify capacity and the p620 build/load gates. Before each VM, require no p620 system build and no busy self-hosted runner. Record the realized runner pin and its effective `JobRunningTimeoutUSec` in the guest.

1. **Runtime red evidence.** Retain the stock packaged `microvm-shell-tcg` serial transcript and runner identity. Include the timed-out `dev-ttyS0.device` job, the failed dependency for `serial-getty@ttyS0.service`, and the subsequent multi-user target. Keep the separate delayed-device probe as timing evidence. A harness timeout alone cannot identify this failure.
2. **Packaged red and green.** With both imports and the new assertions in place, temporarily omit just the unit definition. Confirm the omission in the diff. Run `nix build -L --no-link .#checks.x86_64-linux.microvm-template` under Bash and capture its nonzero status and missing TCG drop-in diagnostic for the PR. Restore the unit and rerun the identical command. Require exit zero, exact TCG file contents, and passing negative controls. The new module must be visible to the flake for both runs. A missing module source is an invalid red result. Also remove the serial guard temporarily and require rejection for serial-disabled and non-x86 configurations. In a separate throwaway mutation import the unit into the existing permanent fixture and require the permanent negative check to reject it, without building that guest. Restore the source before the green run.
3. **Published runner and KVM control.** Use two freshly created disposable shell VMs in private test state. Build `.#microvm-shell-tcg` and `.#microvm-shell` into their respective CLI `current` out-links and launch each with the packaged `nixarchy-vm run --prebuilt NAME`. This exercises the CLI's existing lock, share daemons and terminal while selecting the exact candidate. Record each resolved runner and verify pinned TCG or enabled KVM on its QEMU command line. On each serial session run `id -un` and `tty` and capture the guest replies `dev` and `/dev/ttyS0`. Capture `systemctl is-active serial-getty@ttyS0.service` returning `active`. Allow the TCG observation to run past the original device timeout; record elapsed time separately from the job deadline. If login fails, retain timestamped serial output through the device/getty outcome. Stop and remove only the two test instances with the CLI.
4. **Integrated #2027 acceptance.** Once #2027 includes this change, rerun its actual blocked TCG qualification with the integrated packaged runner, CLI and disposable forwarding fixtures. For its private-delivery probe, read the intended synthetic marker inside the guest and verify a guest-root write is refused and the host copy is intact. Run #2027's forwarding acceptance for its integrated stage and record the invoked harness, runner identity and result there. A working shell login establishes only #2059's login result; an unavailable integrated run remains pending.

## Rollback

Revert the implementation change as a unit. This restores both inline TCG definitions and their original closure-equality assertion, and removes the shared module and its scope checks. Rebuild the disposable runner and `checks.x86_64-linux.microvm-template` to verify the old package contract. Rolling back reintroduces the original deadline for late serial devices.

## Deviations

None.
