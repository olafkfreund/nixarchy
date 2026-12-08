---
status: approved
issue: 2170
author: olafkfreund
---

# Intent: a rename counts its old path in the build and install gates

## Problem

`pr-touches-build.sh` lists changed files with `.filename` only. A rename reports its old path in `previous_filename`, so a pull request or push that moves a build or install input to an excluded path (a module into `docs/`) reads as touching nothing relevant, and both `build.yml` and `install-check.yml` skip what they should run.

## Proposed outcome

A rename is relevant when either path is. Moving `modules/nixos.nix` to `docs/` runs the install; a rename inside `docs/` still does not.

## Affected users and systems

CI only: the build and install gates on pull requests and on pushes to main.

## Constraints

No workflow edit. The denylist and the fail-safe (empty list means run everything) are unchanged.

## Open questions

None.
