---
status: approved
issue: 2028
author: x
---

# Intent: Rebuild the owner's development environment inside a MicroVM

## Problem

An agent testing a project often depends on the owner's shell,
packages, aliases, and application settings. Mounting the owner's home
to obtain them also exposes unrelated credentials and session state.

## Proposed outcome

The owner can use selected parts of their declarative Home Manager
configuration for the guest's `dev` user. The guest builds its own
home and settings, with an explicit way to leave out modules that
depend on host hardware, sessions, or private state. Available package
paths can be reused through the guest's existing read-only Nix store.
Disposable VMs can select the dev-twin profile, and permanent VMs can
use it through their declared modules.

## Affected users and systems

Owners of disposable and permanent Nixarchy MicroVMs under #2031.
The dev twin complements read-only project shares, scoped credentials,
and per-run agent forwarding.

## Constraints

- Keep the host home, activation state, and live credential sources
  outside the guest. Rebuild the approved settings under the guest's
  own user and home directory.
- Use an owner-approved configuration boundary. A deny list alone
  cannot restrict what an arbitrary Home Manager module reads or
  adds to the guest closure.
- Keep credentials and agent forwarding explicit and independent of
  choosing a dev twin.
- Verify with a portable fixture and a host-only fixture. Confirm the
  selected settings are present and the excluded files, services,
  and host mounts are absent in both VM modes.

## Open questions

Approve selecting the portable parts of the owner configuration
explicitly, with opt-outs inside that selection. The spec will define
how the owner declares it and selects the corresponding guest runner.
