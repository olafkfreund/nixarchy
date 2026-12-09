---
status: approved
issue: 2193
spec: spec/2026-12-09-2193-tcg-multi-vcpu-tsc.md
coders:
  1: codex  # the owner asked for Codex and agy as a team; small tricky logic routes to Codex
  3: agy    # the owner asked for agy on the team; independent of step 1 once step 2's runner text is fixed
reviewers:
  - codex  # agent-team diff review
  - agy    # the owner asked for both; each reviews the other's step
tiers:
  1: standard  # new C logic with its own self-check
  2: light     # one module, about 15 lines, checked by step 3
  3: standard  # a regression check, which must be proven red
---

# Plan: multi-vCPU TCG MicroVM guests boot every time

Spec decisions: the host TSC rate is measured at launch and passed to the
guest as `tsc_early_khz` through a second `-append` added in `preStart`, for
`-tcg` runners with `microvm.vcpu > 1` only. If the helper fails, nothing is
added.

## Steps

1. `modules/microvm/tsc-khz.c` (new): `main` prints one integer, the host TSC
   rate in kHz, as the median of five samples. Each sample reads
   `CLOCK_MONOTONIC_RAW`, `__rdtsc()`, sleeps 20 ms, then reads both again in
   reverse order. It exits 1 with a message on stderr when the result is
   outside 100000 to 10000000, or on a non-x86 build (`#error` unless
   `__x86_64__`). No other output.
   → verify: compile with `cc -O2 -Wall -Werror`, run it 3 times, and check
   each value is within 0.5 % of the host's `tsc: Detected … MHz TSC`
   (2694.9 MHz here).
   Traps: none.
2. `modules/microvm/disposable-tcg.nix`: `microvm.preStart`, under
   `lib.mkIf (config.microvm.vcpu > 1 && config.microvm.qemu.serialConsole != null)`,
   built with `pkgs.runCommandCC` from step 1. It runs
   `khz=$(tsc-khz) && set -- -append "<cmdline> tsc_early_khz=$khz" "$@"`,
   with `|| true`, so that a failure keeps today's behaviour. `<cmdline>` is
   `lib/runners/qemu.nix`'s expression:
   `"${console} reboot=t panic=-1 ${toString config.microvm.kernelParams}"`.
   → verify: step 3.
   Traps: `set -eou pipefail` is in force in microvm-run. A heredoc in a `''`
   string reindents the file (§5). Run `nix fmt`.
3. `tests/microvm-template.nix`, beside the `-icount` block. For a `-tcg`
   runner without `-smp 1 `, `microvm-run` must contain `tsc_early_khz=$khz`,
   and the `-append` value inside the `set --` line, minus that suffix, must
   equal the runner's own `-append` value. For a one-vCPU runner and for every
   KVM runner, it must contain neither.
   → verify: red with step 2 removed; red with ` panic=-1` changed in the
   rebuilt cmdline; green.
   Traps: §1 (prove that each break landed), §5 (`git checkout HEAD --`).

## Tests

- Generated checks, `microvm-template`, `microvm-work-slots` (VM tier).
- Boot harness, 64 boots at four vCPUs, with the measured value.

## Rollback

Revert the commit: runners return to plain MTTCG.

## Deviations

- Step 2: the condition is `vcpu > 1`, guest x86-64 and host x86-64 (the
  helper is built from `microvm.vmHostPackages`, which runs `microvm-run`; agy
  review), not `serialConsole != null`. It is written as `if khz=$(…); then set -- …; fi`
  rather than `&& … || true`. `serialConsole` is a bool and only chooses the
  console part of the cmdline, and the helper builds only for x86-64 (Codex review).
- Step 3: the check compares the whole `set -- -append` line against the
  runner's own `-append` plus the suffix, not the first quoted fragment. It
  also asserts the `exec` line ends in `"$@"`, without which QEMU never sees the
  new `-append` (Codex review: a fragment compare passed with text inserted
  before the suffix).
- Steps 1 and 3 were done by Codex and agy in separate worktrees, because
  agent-mcp locks a worktree for one run at a time.
- After merge (Codex PR review, P2): step 3's multi-vCPU assertion is gated on
  x86-64, because `checks.aarch64-linux.microvm-template` builds runners that
  never get `tsc_early_khz`. Elsewhere the check requires that it is absent.
