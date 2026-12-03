---
status: approved
issue: 2090
author: x
---

# Intent: stop the flake's nixConfig warning on every evaluation

## Problem

Every nix command on this flake, direnv included, prints two warnings for a user
who is not in `trusted-users`, which on NixOS is every ordinary user. The
`nixConfig` causing them offers two caches and their keys, and for those users
the daemon discards the keys, so it never gave them the caches it exists for.

## Proposed outcome

`nix develop` and `direnv` on this repository print no cache warning for an
untrusted user. Machines keep getting the caches from `programs.nixarchy.binaryCaches`.

## Affected users and systems

- Developers of this repository, on every evaluation.
- Anyone running `nix run github:olafkfreund/nixarchy#try`: only root, trusted
  users and single-user installs lose the cache offer, and they can pass `--option`.
- CI is unaffected: `setup-nix` sets the caches in the system `nix.conf`.

## Constraints

- No change to `programs.nixarchy.binaryCaches` or to any CI workflow.
- `checks.cache-keys` and `checks.why-pointers` stay green.

## Open questions

None. The owner chose this over trusting the user on the hosts (2026-12-03).
