---
status: approved
issue: 2026
author: x
---

# Intent: Scope credentials to one disposable MicroVM

## Problem

A test in a disposable MicroVM can need a credential. Sharing the
directory that holds it exposes unrelated files. Entering a credential
inside the VM gives the host CLI no way to account for it or clear it.

## Proposed outcome

An operator can set a named variable for one VM from standard input,
an authorized 1Password item, or an authorized agenix file. The host
keeps the values in the selected VM's private state outside its staging
share. The guest can read them at `/run/nixarchy-secrets` and use them in
its shell environment. The guest mount is read-only. Listing the VM
shows variable names only. Clearing secrets and removing the VM clean
up the corresponding host state.

## Affected users and systems

Operators and agents running disposable guests, including the agent
templates. This follows the host-share work in #2024 and #2025 under
#2031.

## Constraints

- Values enter only at runtime. Keep them out of Nix inputs, command
  arguments, status output, and migration or runner logs.
- Use a separate read-only mount. The normal staging and project
  shares must leave the secrets directory outside their reach.
- Failed imports must preserve an existing value. The caller retains
  ownership of the VM state. Scope any privileged read to the explicit
  file import.
- Explain that a credential given to a VM is readable by its workload,
  including through the guest environment where permitted. Use scoped
  short-lived credentials and preserve the agent egress policy.
- Verify two-VM isolation, read-only access, and cleanup with dummy data.

## Open questions

None. The spec will define update timing for running guests and the
supported file import boundary.
