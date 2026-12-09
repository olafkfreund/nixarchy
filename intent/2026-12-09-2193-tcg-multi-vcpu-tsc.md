---
status: approved
issue: 2193
author: olafkfreund
---

# Intent: multi-vCPU TCG MicroVM guests boot every time

## Problem

#2197 fixed the early-boot hang for single-vCPU TCG guests with `-icount`. The
k3s and nixarchy-desktop templates run several vCPUs, where `-icount` would
serialise them, so they still hang. Measured on the shipped kernel at four
vCPUs: 9 hangs in 64 boots.

## Proposed outcome

A multi-vCPU `-tcg` runner boots past TSC and APIC timer calibration every
time, and stays multi-threaded.

## Affected users and systems

`nixarchy vm` users without KVM, and the checks that boot `-tcg` runners with
more than one vCPU. KVM runners are untouched.

## Constraints

One runner closure must work on hosts with different TSC rates. No new
privileges at launch. If the measurement fails, the runner behaves as today.

## Open questions

None. Pre-approved by the owner.
