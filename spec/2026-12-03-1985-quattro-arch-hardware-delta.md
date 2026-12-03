---
status: approved
issue: 1985
intent: intent/2026-12-03-1985-quattro-arch-hardware-delta.md
---

# Spec: Classify the new Quattro Arch hardware update paths

## Design

Pin `c82aef5ea06b0bb53757085c5d377517be7c702b` and retain the reviewed
Quattro carry. Use the existing script-delegation mechanism for the direct
Apple graphics mutator and the legacy Mac repository advisory. Retain the
NixOS update entry point. Record both upstream Apple migrations as
unnecessary on NixOS and skip the new Arch Surface support package. Keep the
translations and the existing NixOS hardware configuration paths.

## Alternatives rejected

Running the Arch programs behind hardware detection would let them act on
NixOS machines with the matching hardware.

## Risks

The direct scripts and migrations are distinct entry points. Either can
reach package repositories or boot configuration if the NixOS disposition
is omitted.

## Verification

Record all new package and migration dispositions in the existing ledgers.
Use a recording fixture to reject the direct Arch entry points and prove
the packaged update does not reach them. Exercise both the new source and
the stable and retained fallbacks before publication.
