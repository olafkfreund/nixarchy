---
status: draft
issue: none
author: TheDave94
---

# Intent: a bare `omarchy migrate` tells a person why nothing runs, and does not look like a failure

## Problem

`omarchy migrate` with no argument prints the NixOS explanation and then exits 1. Omarchy
presents that run in a terminal, so the person sees the explanation immediately followed by
"Failed (exit code 1)! Press any key to continue" — the text is right and the exit code
contradicts it. Measured on a nixarchy desktop, 2026-12-06.

## Proposed outcome

The bare run prints the same explanation and exits 0. The `--pending` path is unchanged.

## Affected users and systems

`pkgs/omarchy/nix-bin/omarchy-migrate` only; no module, no option, no check.

## Constraints

Must not change `--pending` or any migrating path. Nothing here is Opt-in (Mode A): the file is
packaged, not imported.

## Open questions

None.
