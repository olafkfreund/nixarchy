---
status: approved
issue: 2074
intent: intent/2026-12-03-2074-folio-titlebars.md
---

# Spec: Refresh Folio and the titlebars plugin

## Design

Bump only versions and recursive source hashes in `pkgs/apps/folio.nix` and `pkgs/apps/omarchy-hyprland-titlebars.nix`. Folio 0.8.2 resolves to `693c4e861794a515e75da370d978bc44a42d7dd3`. Titlebars 0.7.4 resolves to `7e901cb8f3e9b5c04fac26ffc36a93f209307521`. Use the existing recipe, package install check and matched Hyprland build API.

## Alternatives rejected

Using a branch tip would introduce source changes beyond the named releases. Replacing the runtime checks with file-presence assertions would miss a broken Folio chooser or an incompatible titlebars library.

## Risks

Folio can build while its portal window fails. A plugin binary can install while Hyprland refuses to load it. Existing install, session and plugin checks cover those distinctions.

## Verification

Match tags, commit IDs and recursive hashes. Build the packaged artifacts. Confirm the Folio install check, the session’s live Folio portal client and cancelled-request response, and titlebars loading in the floating workspace on the same Hyprland package. Follow the GitHub-required checks and rerun the nightly review after merge.
