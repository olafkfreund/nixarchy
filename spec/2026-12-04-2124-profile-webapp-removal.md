---
status: approved
issue: 2124
intent: intent/2026-12-04-2124-profile-webapp-removal.md
---

# Spec: Remove web apps supplied by a desktop profile

## Design

Extend the packaged removal commands to discover Omarchy web apps in
absolute XDG data directories and the Nix profile. Use the launcher
order, with the effective user data directory first, then the XDG data
directories, then the Nix profile fallback. Use desktop IDs, with nested
path separators mapped to hyphens, and let the first source claim each
ID even when it is native or hidden. Read regular files and resolved
profile links for discovery. Recognize the Omarchy web app command in
the main desktop entry and exclude explicitly hidden entries.

Use one profile discovery path for the Web App menu guard, single
removal, and default bulk removal. A profile web app is removed from
the current user's view with the existing atomic, no-overwrite
`Hidden=true` marker under its exact desktop ID. The original profile
desktop file and its icons remain intact. Existing user files and
managed links take precedence and the existing conflict diagnostic
applies if a user marker cannot be written.

Keep the existing bundled alias behavior for the package's stock files.
An exact profile desktop ID takes precedence over an ambiguous raw
stock alias. Quick Launcher passes the selected ID to the remover,
including the flattened ID for a nested profile web app. A removal
reported as successful must publish or find the intended user marker.

The existing local removal and explicit-directory bulk modes continue
to operate on their requested files. Default bulk removal can hide a
remaining profile web app after its removable user copy is deleted.

## Alternatives rejected

Copying a profile launcher to the user directory would copy its
command and create a second mutable entry. The existing marker is
enough to hide the effective desktop ID.

Deleting the provider file would break managed profiles and affect
other accounts. Profile discovery is read-only.

## Risks

Duplicate desktop IDs can represent different apps across data roots.
The shared lookup must preserve precedence and protect native and
managed user entries. The stock raw alias and a real raw profile ID
can also have the same name.

## Verification

Extend the packaged launcher check with a profile web app after its
user copy is deleted, a profile symlink, a nested ID, and a higher
priority native launcher shadowing a profile web app. Test the actual
Quick Launcher command, menu condition and bulk CLI. Verify the
profile's files and links are unchanged, stock aliases still behave
as before, and explicit bulk touches only its directory. Show a
failing profile check on the previous implementation. Build the
packaged launcher check for stable RC3 and the retained Edge pin.
