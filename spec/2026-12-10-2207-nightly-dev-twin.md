---
status: approved
issue: 2207
intent: intent/2026-12-10-2207-nightly-dev-twin.md
---

# Spec: the nightly's dev twin boots again, and commit-independent passes

## Design

1. `modules/microvm/disposable-tcg.nix`: drop `-icount shift=auto`, and apply #2203's
   `preStart` (the measured `tsc_early_khz`) at every vCPU count, not only above one.
   #2197 chose `-icount` over `tsc_early_khz` because a fixed rate differs between hosts
   (spec/2026-12-09-2193-tcg-icount.md). #2203 measures the rate on each boot, so that
   reason is gone, and #2197's own measurement gave `tsc_early_khz` 0 hangs in 48 boots.
2. `tests/microvm-template.nix`: no runner carries `-icount`; every x86-64 `-tcg` runner
   carries the `tsc_early_khz=$khz` preStart line, whatever its `-smp`.
3. `data/commit-bound-checks.nix`: `contribute-skill` reads the whole tree by design (the
   skill may name any path), as `why-pointers` does.

## Evidence

`checks.microvm-dev-twin-boot` on `0bc41d85`, run locally side by side:

| variant | result |
|---|---|
| main (`-icount` on the one-vCPU twin) | failed after 1278 s, the nightly's failure |
| main with `-icount` removed | passed (3039 s, sharing the host with the other run) |

`commit-independent.sh contribute-skill` on main: the output moved (`0gq5wacw…` to `f1cw9szj…`).

## Alternatives rejected

- Keep `-icount` and raise the twin's mount timeouts: the twin is slower in every step, so
  it hides the cost rather than removing it, and users' nested guests pay it too.
- `-icount` with `sleep=off` or another shift: unmeasured, and still single-threaded.
- Narrow `contribute-skill`'s source: the script must find any path the skill names.

## Risks

A single-vCPU guest whose `tsc-khz` measurement fails gets no `tsc_early_khz` and is back
to plain TCG, as multi-vCPU guests already are. Non-x86-64 hosts or guests get neither fix.

## Verification

- `checks.microvm-template`: red with `-icount` restored, red with the `vcpu > 1` gate
  restored, green with the change.
- `checks.microvm-dev-twin-boot` green; `checks.microvm-boot` (a one-vCPU `-tcg` boot) green.
- `commit-independent` no longer lists `contribute-skill`.
