---
status: approved
issue: 2193
intent: intent/2026-12-09-2193-tcg-multi-vcpu-tsc.md
---

# Spec: multi-vCPU TCG MicroVM guests boot every time

## Design

The hang chain (Linux 6.18, QEMU 11.1, found by agy and confirmed by Codex):
`quick_pit_calibrate()` fails when a host stall separates the host-rate TSC
from QEMU's virtual-clock PIT. `microvm`'s reduced-hardware ACPI makes
`acpi_reduced_hw_init()` drop the timer and the legacy PIC, so `tsc_init()` has
no PIT, HPET or PM timer to retry with and leaves `tsc_khz` at 0. Then
`calibrate_APIC_clock()` waits for jiffies that never tick.

`tsc_early_khz=<kHz>` sets `tsc_khz` directly, which keeps the TSC deadline
timer and skips both retries. Under plain TCG the guest TSC is the host's
(`helper_rdtsc` → `cpu_get_host_ticks`), so the value is the host's TSC rate,
measured at launch:

- `modules/microvm/tsc-khz.c`: prints the host TSC rate in kHz, the median of
  five 20 ms `rdtsc` samples against `CLOCK_MONOTONIC_RAW`, or exits non-zero
  outside 100 MHz to 10 GHz.
- `modules/microvm/disposable-tcg.nix`, for `microvm.vcpu > 1`: a `preStart`
  that runs it and, on success, does
  `set -- -append "<the runner's own cmdline> tsc_early_khz=$khz" "$@"`.
  microvm.nix pastes `preStart` into `microvm-run` and passes `"$@"` after its
  own command, and QEMU keeps the last `-append`. `extraArgsScript` cannot carry
  it: its output is word-split.
- The cmdline is rebuilt the way `lib/runners/qemu.nix` builds it
  (`kernelConsole reboot=t panic=-1 kernelParams`).
  `tests/microvm-template.nix` fails if the two ever differ.

Measured, shipped kernel, `-M microvm`, `-cpu max`, four vCPUs, booting to
`Run /init`:

| variant | hangs |
|---|---|
| as shipped | 9/64 |
| `tsc_early_khz=<host>` | 0/64; 3 of those boots still failed the fast PIT calibration and booted |

## Alternatives rejected

- `-icount` at several vCPUs: one thread for all vCPUs (4.6 s to 19.5 s to
  `/init`).
- `-M q35`: has HPET and a PM timer (both reviewers' second choice), but it
  changes every device for these guests and needs every VM check re-proven. A
  single smoke boot passed.
- QEMU CPUID 0x15/0x16: stock 11.1 implements neither leaf under TCG.
- A fixed `tsc_early_khz` baked in: runners differ.
- `notsc`, `clocksource=`, `lpj=`, `nolapic_timer`: none keep `tsc_khz` non-zero.

## Coexistence

The guest's own `boot.kernelParams` and `microvm.kernelParams` are kept,
because the rebuilt cmdline is the runner's own, and the check proves it. User
arguments to `microvm-run` still come after the new `-append`.

## Risks

- A wrong measurement skews guest time by the same ratio. The bound refuses
  absurd values, and the median rejects one preempted sample.
- If microvm.nix changes how it builds `-append`, the check goes red.

## Verification

- `checks.microvm-template`: red with the preStart removed, and red with the
  rebuilt cmdline altered. Green with the change.
- The boot harness, as above.
- `checks.microvm-work-slots` and the generated checks green.
