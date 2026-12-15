---
status: approved
issue: 2285
author: Ryan Mulligan
---

# Intent: omasnap is updated to 1.27.0 and tracked by the pinned-app updater

## Problem

`pkgs/apps/omasnap.nix` is pinned at `1.24.0` while upstream [omacom/omasnap](https://github.com/omacom/omasnap/releases) is at `v1.27.0`. Because `pkgs/apps/omasnap.nix` does not define `passthru.updateScript` (unlike sibling Omarchy apps in `pkgs/apps/`), the automated pinned-app updater skips it and it drifts behind Omarchy on Arch.

Staying on `1.24.0` leaves Nixarchy hosts without upstream reliability fixes from `v1.25.0`–`v1.27.0`, including:
- reaping timed-out child processes (`wl-copy`, `hyprctl`) with `waitForFinished(1000)` after `kill()` (`f2f9f89`, `v1.26.3`),
- moving OCR and eyedropper clipboard copies off the UI thread (`936e73a`, `v1.26.3`),
- fixing `ext-image-copy-capture` Wayland poll handling, constraint re-announcements, and uinput FD leaks (`d42dc35`, `v1.26.3`).

In addition, starting in `v1.26.3`, `CMakeLists.txt` derives `OMASNAP_VERSION` from `-DOMASNAP_VERSION` (falling back to `dev` in a Nix `source/` directory unless passed explicitly).

## Proposed outcome

- **O1.** `pkgs/apps/omasnap.nix` builds `omasnap 1.27.0` with `omasnap --version` reporting `omasnap 1.27.0`.
- **O2.** It exposes a `passthru.updateScript` matching the sibling apps in `pkgs/apps/`, so `nix run .#update` and the automated pinned-app updater keep `omasnap` current going forward.

## Affected users and systems

- `pkgs/apps/omasnap.nix` (packaged into `nixarchy-apps.omasnap` and `omarchy`'s runtime package set)
- Every Nixarchy desktop user taking or annotating screenshots

## Constraints

- Mode A coexistence: untouched; `omasnap` is part of the existing `omarchy` runtime package set.
- Both Omarchy pins (release and edge) must continue to invoke `omasnap` with compatible CLI flags (`--notify`, `--copy`, `--save`, targets).
- `passthru.updateScript` must follow the same `writeShellApplication` contract used by sibling apps in `pkgs/apps/`.

## Open questions

1. Should `pkgs/apps/omasnap.nix` also enable upstream's offscreen Qt smoke suite (`doCheck = true` with `QT_QPA_PLATFORM=offscreen`), or keep build checks scoped to the existing package build and `omasnap --version`?
