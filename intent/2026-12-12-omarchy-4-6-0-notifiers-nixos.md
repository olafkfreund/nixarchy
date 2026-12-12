---
status: draft
issue: none
author: TheDave94
---

# Intent: the Omarchy 4.6.0 onboarding and login notifiers reach the NixOS equivalents instead of the Arch install path

## Problem

Omarchy 4.6.0's onboarding and login notifiers call Arch tooling (`pacman`, `mise`-installed
CLIs, Arch paths that do not exist here). On nixarchy they either fail or tell the person to
install software through a route that does not exist on this system. Measured against the 4.6.0
vendored tree, 2026-12-06.

## Proposed outcome

The notifiers detect NixOS (`/run/current-system`, `/etc/NIXOS`, or a `/nix/store`
`OMARCHY_PATH`) and dispatch to the declarative equivalents: the config option and package name,
with the rebuild command, and onboarding left pending rather than a critical failure toast. The
Arch branch stays behind the else.

## Affected users and systems

`pkgs/omarchy/default.nix`, `pkgs/omarchy/nix-boot-notify.patch`,
`pkgs/omarchy/nix-migrate-notify.patch`, `pkgs/omarchy/nix-install-ai-cli.patch`,
`pkgs/omarchy/1625-no-mise-edge.patch`, `data/bin-ledger.nix`; first-run onboarding and login.

## Constraints

Mode A: a user who imports the module into a configuration they already run must be untouched.
Both Omarchy pins must still evaluate. The Arch path must remain reachable in the else branch.

## Open questions

Which of the three new ledger entries the maintainer wants as `patch` versus `vendor`.
