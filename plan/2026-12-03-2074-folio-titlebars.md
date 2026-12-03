---
status: approved
issue: 2074
spec: spec/2026-12-03-2074-folio-titlebars.md
tiers:
  1: "light — two version and hash updates with existing package and session checks"
files:
  - pkgs/apps/folio.nix
  - pkgs/apps/omarchy-hyprland-titlebars.nix
  - plan/2026-12-03-2074-folio-titlebars.md
dependencies:
  - pkgs/apps/folio.nix
  - pkgs/apps/omarchy-hyprland-titlebars.nix
---

# Plan: Refresh Folio and the titlebars plugin

## Steps

1. Set Folio to `0.8.2` with `sha256-POF0L9lMv6FZHt5bzO5QzOzGckYC497BUC6F8T8PHQM=` and titlebars to `0.7.4` with `sha256-dDeuwS5SNIgst/1QZt0ODJAHJYfAWHsWmgdLawtKix4=`. Build both packages. Verify the packaged Folio install check and match the titlebars library to the selected Hyprland ABI. Run generated checks and the hosted `checks.session` assertions for the Folio portal and the active floating-workspace titlebars plugin. Use a disposable Qt offscreen launch as supplemental evidence. Deps: shipped RC3. Traps: no desktop restart or plugin load on the user's active session.

## Rollback

Revert the two version and hash pairs to restore the packages that passed RC3 CI.

## Evidence

- 1: `nix flake prefetch --json github:omacom/folio/v0.8.2` and the corresponding titlebars tag prefetch matched an independent GitHub archive tree hash for each release.
