---
status: approved
issue: 2319
author: x
---

# Intent: gnome-keyring survives a property read from a client it dropped

## Problem

gnome-keyring 50.0 aborts (SIGABRT) when a D-Bus caller it holds no client
entry for reads a property: `gkd_secret_service_get_pkcs11_session` returns
NULL, the getter returns no error, and GIO asserts. The user's secrets
service dies, and every app holding a secret loses it until the next login.
`checks.greetd` hit it in CI (#2171, then #2319). The daemon also drops a
client on any `NameOwnerChanged` signal naming it, from any sender, so any
process in the session can trigger the abort on purpose.

## Proposed outcome

- **O1.** The keyring daemon a nixarchy machine runs answers a property read
  from a client it has dropped, instead of aborting. A machine whose
  `nixpkgs.pkgs` is read-only is outside this: it gets a warning instead.
- **O2.** A configuration that imports nixarchy with `programs.nixarchy.enable
  = false` gets no overlay and an unchanged gnome-keyring.

## Affected users and systems

Every nixarchy machine (razer, p620, the reference and VM systems), and
Mode A configurations that enable nixarchy.

## Constraints

- nixpkgs' `services.gnome.gnome-keyring` has no `package` option. The owner
  chose a global `nixpkgs.overlays` entry over re-wiring the module
  (2026-12-17).
- Nothing is filed upstream without the owner's say-so (§11).

## Open questions

None.
