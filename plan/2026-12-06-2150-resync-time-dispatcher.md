---
status: approved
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
- The dispatcher is installed through `networking.networkmanager.dispatcherScripts`, only when `config.services.timesyncd.enable` holds and upstream's source ships the file. The spec said `isEdge`. The plan review showed that `is-quattro.nix` is also true for `main`'s 4.6.0 tag, which lacks the file, so the gate is `builtins.pathExists "${inputs.omarchy}/etc/NetworkManager/dispatcher.d/90-omarchy-resync-time"`. `default-display-manager.nix` already reads `inputs.omarchy` the same way. Deviation, from the diff review: the path asked is `${cfg.package.src or inputs.omarchy}`, so a swapped `programs.nixarchy.package` is asked about its own source. For the default package, `src` is the input's own store path, so this is no import from derivation, and the test's `ships` reads the adopter's `package.src`.
- The etc-overlay row becomes `native`, byte-identical on `main` and on edge.
- Folio goes to 0.8.6 with a GUI launch probe.

The work is one PR to `main`, merged with a merge commit, one commit per issue. After it merges, a carry on `edge-candidate` makes edge's two rows identical to `main`'s. Then edge is dispatched with `--ref main`, because a dispatch from any other ref never promotes.

## Steps

1. `pkgs/apps/folio.nix`: version 0.8.6 and its hash. `data/update-launch.json`: `"folio": {"kind": "gui", "class": "folio"}`.
   Verify: `NIXARCHY_LAUNCH_APPS='["folio"]' nix build --impure .#checks.x86_64-linux.update-launch-vm` passes. With the class set to `folio-wrong`, it fails. Then `nix build .#folio`, and `grep -aFc /folio/bookmarks.json result/bin/.folio-wrapped` prints at least 1.
   Traps: VM tier (§6): no busy runner and no p620 system build.
2. `modules/nixos.nix`, in the `networking.networkmanager` block (about line 1996): add a `dispatcherScripts = lib.optionals (config.services.timesyncd.enable && shipsResync) [ { source = "${cfg.package}/share/omarchy/etc/NetworkManager/dispatcher.d/90-omarchy-resync-time"; } ];` entry, with a one-line `Why:` pointer, where `shipsResync = builtins.pathExists "${inputs.omarchy}/etc/NetworkManager/dispatcher.d/90-omarchy-resync-time"` sits in the `let`. `modules/AGENTS.md`: one paragraph under the etc-overlay section, covering the timesyncd gate and the measured unit PATH.
   Verify: `nix eval` of the reference toplevel's `networking.networkmanager.dispatcherScripts`, under both pins.
   Traps: plain assignment on a list (§7). Run `nix fmt` afterwards, because the hook reformats with nixpkgs-fmt (§5).
3. `tests/options.nix`: add `etcNativeResyncTime` beside `etcNativeWifiPowersave`. Let `has c` be whether any of `c.networking.networkmanager.dispatcherScripts` has a source ending in `/90-omarchy-resync-time`, and let `ships` be the same `pathExists` on `inputs.omarchy`.
   - `on = has adopter.config == ships && !has noTimesyncd.config`, where `noTimesyncd = adopter.extendModules { modules = [ { services.timesyncd.enable = false; } ]; }`.
   - `off = has loaderOff`.
   `data/etc-overlay.nix`: add the row `"NetworkManager/dispatcher.d/90-omarchy-resync-time" = { edge = "only"; class = "native"; reason = ...; };`, before the wifi-powersave row.
   `data/user-migrations.nix`: add the row for 1796457399 with edge's text, updated to name Folio 0.8.6.
   Verify: the `options-*` shard holding the case, `options-shards`, and `etc-overlay`, each under both pins. Break proof (§1), each run on its own:
   - drop the `shipsResync` gate: "on" fails under the tag pin;
   - drop the timesyncd gate: "on" fails under quattro;
   - remove the entry: "on" fails under quattro.
   Traps: `git add` before evaluating (§5), `git checkout HEAD --` to restore (§5), and the options shards are VM tier (§6).

## Tests

- The cheap tier: every generated check, under both pins.
- The VM tier: `update-launch-vm` for Folio, and the `options-*` shard.
- Not run locally: `install`. CI runs it.

## Rollback

Revert the merge commit on `main`, and push a carry restoring edge's `divergent` row.
