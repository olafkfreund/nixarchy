---
status: draft
issue: 2432
author: olafkfreund
---

# Intent: Themes keep working on edge after Omarchy's move to Go

## Problem

On 27 December 2026 Omarchy moved its theme engine from shell scripts into one Go program,
`omarchy-theme-core` (omacom/omarchy#24936, quattro `8db5a22a4`). 18 `omarchy-theme-*` scripts are
now wrappers of 6 to 15 lines around it.

Our package adapts Omarchy to NixOS by editing the text of its scripts. For these commands that
text is gone, so the package build stops, and edge cannot move past `237a63e` until this is ported.
v4.6.3 and `237a63e` do not contain the change, so nobody is affected today.

The Go program needs no libraries beyond Go's own, and our nixpkgs already has the Go version it asks for.

## Proposed outcome

- **O1.** Edge builds from a quattro commit that contains the Go theme engine, and publishes it.
- **O2.** On that edge, changing the theme changes colours and wallpaper, for themes shipped with Omarchy and for the user's own.
- **O3.** On a slow machine the theme change still waits long enough to show the new wallpaper (#2303).
- **O4.** Zed follows the theme, as it does now.
- **O5.** Browser colours change only for users who turned that on; policy files owned by root are left alone.
- **O6.** The boot splash and login commands still point to the NixOS configuration.
- **O7.** The stable release builds from the same package code and behaves as before.

## Affected users and systems

- Users of the edge channel, at the first update after this lands.
- Stable users, only when Omarchy releases a version with the change.
- `pkgs/omarchy` and the checks that run or read theme scripts, among them `icon-theme`, `theme-set-zed`, `theme-backgrounds`, `retroarch-paths`, `omarchy-system`, `quattro-boot-refusals` and `session`.

## Constraints

- The same package code must build both the shell version (v4.6.3) and the Go version.
- A change that no longer fits must stop the build, as `--replace-fail` does today. It must not be skipped silently.
- The browser policy check decides whether files that apply to every user are trusted, so it must not become weaker. This makes the task heavy: intent, spec and plan.
- Changes that help every Omarchy user go upstream first. Two are requested in omacom/omarchy discussion 25169.
- It starts after `237a63e` is published (#2281).

## Open questions

1. **How far should edge move in this step?** 225 commits separate `237a63e` from quattro `f327c2db5`, and
   they change 36 files we also edit. Recommended: go to the newest quattro commit that passes CI, with the
   Go port as the main part. Stopping right after the Go change is smaller but means a second round soon.
2. **Should we wait for Omarchy's answer to the two requests?** Recommended: no. Carry the patches and drop each one when upstream has it.
