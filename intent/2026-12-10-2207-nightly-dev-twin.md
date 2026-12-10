---
status: approved
issue: 2207
author: x
---

# Intent: the nightly's dev twin boots again, and commit-independent passes

## Problem

The nightly of 2026-12-10 (`515b46fd`) failed two jobs.

1. `microvm-dev-twin-boot`: the dev twin, a single-vCPU TCG guest nested in the test VM,
   reached `Mounting /sysroot/run` about 300 s after its kernel started, against 24 s the
   night before. Its `/sysroot/nix/.ro-store` mount then gave up, and the boot failed after
   21 minutes. #2197 (`8633f58a`) gave every single-vCPU `-tcg` runner `-icount shift=auto`,
   and this is the first nightly with it.
2. `commit-independent`: `checks.contribute-skill` (#2196) passes `${inputs.self}`, the whole
   source tree, to its script, so its output moves with every commit.

## Proposed outcome

The dev twin boots in the nightly again, single-vCPU TCG guests stay protected from the PIT
calibration hang (#2193), and `commit-independent` passes.

## Affected users and systems

Every `-tcg` MicroVM runner, the dev twin, and the nightly. KVM runners are untouched.

## Constraints

No CI-gate change. No change to KVM runners.

## Open questions

None.
