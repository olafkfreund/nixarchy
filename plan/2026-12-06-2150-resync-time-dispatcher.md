---
status: draft
issue: 2150
spec: spec/2026-12-06-2150-resync-time-dispatcher.md
tiers:
  1: light — one version and hash, one JSON row; checked by update-launch-vm
  2: standard — new conditional config in modules/nixos.nix; regression check in step 3
  3: light — one options case and two data rows; checks.options-* and etc-overlay
coders: {}  # every step stays with the manager: the steps are sequential and small
reviewers:
  - codex: plan review (agent-team), then the diff review
---

# Plan: Resync the clock when a network connection comes up

All decisions are the approved spec's.
- The dispatcher is installed through `networking.networkmanager.dispatcherScripts`, only when `isEdge && config.services.timesyncd.enable`.
- The etc-overlay row becomes `native`, byte-identical on `main` and on edge.
- Folio goes to 0.8.6 with a GUI launch probe.

The work is one PR to `main`, merged with a merge commit, one commit per issue. After it merges, a carry on `edge-candidate` makes edge's two rows identical to `main`'s. Then edge is dispatched with `--ref main`, because a dispatch from any other ref never promotes.

## Steps

1. `pkgs/apps/folio.nix`: version 0.8.6 and its hash. `data/update-launch.json`: `"folio": {"kind": "gui", "class": "folio"}`.
   Verify: `NIXARCHY_LAUNCH_APPS='["folio"]' nix build --impure .#checks.x86_64-linux.update-launch-vm` passes. With the class set to `folio-wrong`, it fails.
   Traps: VM tier (§6): no busy runner and no p620 system build.
2. `modules/nixos.nix`, in the `networking.networkmanager` block (about line 1996): add a `dispatcherScripts = lib.optionals (isEdge && config.services.timesyncd.enable) [ { source = "${cfg.package}/share/omarchy/etc/NetworkManager/dispatcher.d/90-omarchy-resync-time"; } ];` entry, with a one-line `Why:` pointer. `modules/AGENTS.md`: one paragraph under the etc-overlay section, covering the timesyncd gate and the measured unit PATH.
   Verify: `nix eval` of the reference toplevel's `networking.networkmanager.dispatcherScripts`, under both pins.
   Traps: plain assignment on a list (§7). Run `nix fmt` afterwards, because the hook reformats with nixpkgs-fmt (§5).
3. `tests/options.nix`: add `etcNativeResyncTime` beside `etcNativeWifiPowersave`. "On" is true when the adopter's script presence equals its own `isEdge`. "Off" is true when the loader alone has no such script.
   `data/etc-overlay.nix`: add the row `"NetworkManager/dispatcher.d/90-omarchy-resync-time" = { edge = "only"; class = "native"; reason = ...; };`, before the wifi-powersave row.
   `data/user-migrations.nix`: add the row for 1796457399 with edge's text, updated to name Folio 0.8.6.
   Verify: the `options-*` shard holding the case, `options-shards`, and `etc-overlay`, each under both pins. Break proof (§1): drop the `isEdge` gate, and the case's "on" fails under the tag pin; remove the entry, and it fails under quattro.
   Traps: `git add` before evaluating (§5), `git checkout HEAD --` to restore (§5), and the options shards are VM tier (§6).

## Tests

- The cheap tier: every generated check, under both pins.
- The VM tier: `update-launch-vm` for Folio, and the `options-*` shard.
- Not run locally: `install`. CI runs it.

## Rollback

Revert the merge commit on `main`, and push a carry restoring edge's `divergent` row.
