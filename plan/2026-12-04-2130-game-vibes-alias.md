---
status: approved
issue: 2130
spec: spec/2026-12-04-2130-game-vibes-alias.md
tiers:
  1: standard # narrow scanner behavior and packaged regression
reviewers:
  - claude (plan)
  - agy (diff)
files:
  - pkgs/omarchy/2096-launcher-aliases.sh
  - pkgs/omarchy/default.nix
  - tests/provision-launchers.nix
  - plan/2026-12-04-2130-game-vibes-alias.md
dependencies: []
---

# Verify the historical Game Vibes alias on both pins

## Steps

1. Add an exact SHA-256 fallback only for `Game Vibes.desktop` in the installed scanner's existing alias path. Preserve the regular-file check and current effective canonical match. Generate the test's historical variant from the stock fixture, verify its digest against upstream 64c0b627, and show its alias assertion fails with the old scanner. Exercise the fixed scanner, edited and symlink inputs, the canonical visibility override, and unchanged legacy files through `checks.provision-launchers`. Run on stable and the retained Edge pin.
   Deps: none.
   Traps: The upstream migration used the unprefixed ID. Launchers can share a label intentionally. Preserve Home Manager links and effective XDG precedence.

## Rollback

Revert the scanner change. Legacy user files remain present under both revisions.

## Review triage

- Claude confirmed the stock digest on both pins and the location of the local fallback. The canonical and regular-file checks remain unchanged. The fixture includes the canonical entry being absent, a one-byte edit, and a symlink to exact historical bytes.

## Evidence

- 1 red: Run the installed scanner with upstream 64c0b627's old desktop file and a current packaged launcher → both IDs exist without a stock-alias record.
- 1: Run the scanner's alias function against the same private XDG files → the expected alias record appears and the old file's SHA-256 is unchanged.
