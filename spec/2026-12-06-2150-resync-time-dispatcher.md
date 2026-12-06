---
status: approved
issue: 2150
intent: intent/2026-12-06-2150-resync-time-dispatcher.md
---

# Spec: Resync the clock when a network connection comes up

## Design

- **Dispatcher:** `modules/nixos.nix`'s `networking.networkmanager` block gains `dispatcherScripts`. It is a list, so the assignment is plain (see `modules/services/default.nix`). It holds the shipped `${cfg.package}/share/omarchy/etc/NetworkManager/dispatcher.d/90-omarchy-resync-time` only when `isEdge && config.services.timesyncd.enable`. The shipped file's shebang is already patched to a store path. Measured on p620: the `NetworkManager-dispatcher` unit's PATH carries systemd and coreutils, which covers the script's `systemctl` and `cat`.
- **Row:** `data/etc-overlay.nix`'s row becomes `class = "native"`, with a reason naming the option. It is written byte for byte identically on `main` and, through a carry, on `edge-candidate`, so edge's next merge of `main` is clean.
- **Folio:** `pkgs/apps/folio.nix` goes to 0.8.6. `data/update-launch.json` maps Folio to `{"kind": "gui", "class": "folio"}`, taken from its desktop file's `StartupWMClass` and proved by `checks.update-launch-vm`.
- **Ledger:** the row for 1796457399 lands on `main` (`edge = "only"`) with the same text as on edge, now naming the shipped Folio.

## Alternatives rejected

- `class = "installed"` through `environment.etc`: the installed rows cannot be conditional on timesyncd, and NetworkManager wants the root-owned 0544 copy that `dispatcherScripts` makes.
- Our own copy of the script: it would drift from upstream, and it exists only for quattro.
- Keeping `divergent`: the bug is real on NixOS.

## Risks

- Restarting timesyncd on every gateway-bearing "up" event. Upstream's own 10-second stamp covers that.
- Edge's merge of `main` conflicts if the rows differ. That is avoided by the identical carry.

## Verification

- `checks.options-*`: a new `etcNativeResyncTime` case. "On" holds the script exactly when the adopter runs quattro, and "off" (the loader alone) never holds it. Prove it fails (§1) by making the module unconditional, then by removing it.
- `checks.etc-overlay` under both pins.
- `checks.update-launch-vm` with `NIXARCHY_LAUNCH_APPS='["folio"]'` passes. It fails with a wrong class.
- `nix build .#folio`, and its binary references `/folio/bookmarks.json`.
