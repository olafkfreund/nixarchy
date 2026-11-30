---
status: approved
issue: 1991
author: x
---

# Intent for the greetd migration

## Problem

Omarchy quattro removed the SDDM greeter in `d0190471` and moved graphical login to greetd. Nixarchy still packages SDDM assets and uses SDDM for graphical login, first-boot handoff, and recovery after sleep. The existing Omarchy edge gate needs a verified NixOS login path before it can publish the newer tip.

## Proposed outcome

A Nixarchy machine can boot to a declaratively configured greetd login, authenticate using NixOS PAM, and enter the same Hyprland desktop. Logout returns to a working greeter. The installer retains its existing login behavior for both encrypted and unencrypted installations. A machine with its own display manager has no new service enabled. The old generation remains a usable rollback if graphical login fails.

## Affected users and systems

Fresh Nixarchy installs, existing Nixarchy-managed desktops, and users who provide their own display manager. The installer, session tests, greeter theming, and sleep recovery tests depend on the current login stack.

## Constraints

- Keep the NixOS initrd and Plymouth behavior during login validation. Upstream's separate boot-splash design changes the initramfs and requires its own review.
- NixOS retains ownership of PAM, LUKS, users, and display-manager service configuration. The greeter runs as a dedicated account and accepts theme data without inheriting a user's home environment or arbitrary code.
- Verify cold boot, wrong and correct passwords, logout and re-login, encrypted and unencrypted install behavior, sleep/resume at the greeter, and fallback to the previous generation before widening rollout.
- Preserve independently configured display managers and the existing ability to opt out. Keep host switches behind the existing rollout gates.

## Open questions

- Which compatibility period is appropriate for existing Nixarchy-managed SDDM installs before a default switch?
- Which login methods and theming features must be present in the first greetd rollout?

Source: [Omarchy quattro boot and login change](https://github.com/omacom/omarchy/commit/d0190471dc347c3ff84a16155d310e857f82296a). Related edge hold: [#1985](https://github.com/olafkfreund/nixarchy/issues/1985).
