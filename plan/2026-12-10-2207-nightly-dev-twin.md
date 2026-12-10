---
status: approved
issue: 2207
spec: spec/2026-12-10-2207-nightly-dev-twin.md
tiers:
  1: standard (boot behaviour of every -tcg runner; checked by step 2 and two VM checks)
  2: light (one assertion block in one check file)
  3: light (one table row)
reviewers:
  - codex: plan review (agent-team default; step 1 is standard)
  - codex: diff review (agent-team default; the manager implemented every step)
---

# Plan: the nightly's dev twin boots again, and commit-independent passes

Decisions: `-icount` goes from every runner; #2203's measured `tsc_early_khz` preStart
applies to every x86-64 `-tcg` runner at any vCPU count; `contribute-skill` is commit-bound.

## Steps

1. `modules/microvm/disposable-tcg.nix`: delete the `qemu.extraArgs` `-icount` block and its
   comments; change the preStart condition from `config.microvm.vcpu > 1 && …` to the two
   x86-64 tests alone; reword its comment to say every vCPU count.
   → verify: `nix eval` a one-vCPU runner's `microvm-run` shows the `set -- -append` line.
   Traps: §5 nixfmt reformat; run `nix fmt`.
2. `tests/microvm-template.nix` lines 232–281: drop the `-smp 1` branches; assert no `-icount`
   in either runner; assert the preStart line on every `-tcg` runner when x86-64, absence otherwise.
   → verify: §1 red/green as in the spec.
3. `data/commit-bound-checks.nix`: add `contribute-skill` with its reason (already on the branch).
   → verify: `contribute-skill` not in `all - bound`.

## Tests

`microvm-template` red/green; `microvm-dev-twin-boot` and `microvm-work-slots` green; the 32-boot loop; generated checks.

## Rollback

Revert the commit: one-vCPU runners get `-icount` back.

## Deviations

- After the plan review (Codex `gpt-6.2-sol`, no blocker): `modules/microvm/tsc-khz.c`'s first
  line no longer says multi-vCPU only; and a 32-boot loop of the one-vCPU `microvm-shell-tcg`
  runner under host load counts hangs, as #2193 measured its variants.
- `tests/microvm-secrets.py`: the first green run of `microvm-template` failed in
  `holds_files`, which read `/proc/<pid>/task/<pid>/children` after checking it exists; the
  process exited in between (`FileNotFoundError`). #2093 hardened the fd walk in the same
  function but not this read. It now returns False when the file is gone.
- After the diff review (Codex `gpt-6.2-sol`): `checks.microvm-boot` does not import
  `disposable-tcg.nix` (`tests/microvm-boot.nix` sets only `microvm.cpu`), so it is not
  evidence for this change. The boot evidence is `microvm-dev-twin-boot` and
  `microvm-work-slots`, which import it, and the 32-boot loop.
- The 32-boot loop did not run: a `-tcg` runner started outside its service exits at once,
  because its virtiofs sockets (`work0.sock`) do not exist. The one-vCPU boot evidence is the
  dev twin's three boots, each carrying the measured `tsc_early_khz`, and `microvm-work-slots`.
- `tests/microvm-dev-twin-boot.nix`: the first run with the fix failed on the third twin boot:
  `home-manager-dev.service` hit Home Manager's `TimeoutStartSec = "5m"` (302 s) on a loaded
  host. Its other boots, and all three in the passing no-`-icount` run, took 195-213 s to
  activate, at the same pace. The test's twin now allows 15 minutes; a real activation hang
  still fails.
