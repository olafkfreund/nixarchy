---
status: approved
issue: 2096
intent: intent/2026-12-03-2096-launcher-duplicates.md
---

# Spec: Use one canonical launcher for each packaged app

## Design

The system package installs a canonical prefixed desktop entry so unrelated packages can ship the original basename. The refresh command subsequently copies that same stock desktop entry into the user data directory under the original ID. Skip the user copy when an installed canonical launcher already represents that bundled entry. Keep refresh's existing behavior for launchers with no packaged canonical entry, including downstream standalone use.

Use AppLibrary's existing desktop-entry scan and hidden-entry protocol to omit an old user alias only when it is a plain regular file matching the bundled original and the corresponding canonical desktop ID is present in the effective search path. Apply the XDG data-home path and precedence when scanning. Leave the user file, any user edits and Home Manager links intact. Only the redundant launcher row is hidden. Keep unrelated same-name and same-label applications visible.

## Alternatives rejected

Matching names alone would conflate the native and terminal Herdr actions. Removing legacy files would risk deleting a user or manager-owned launcher. Dropping the system prefix would bring back profile collisions with native application packages.

## Risks

The same display name can be intentional. A managed canonical override can point to a user-selected browser profile. The stock alias must never hide that canonical override, or a user's distinct personal alias. A package run outside a desktop profile still needs the manual refresh fallback.

## Verification

Exercise shipped refresh and scanner under an isolated redirected XDG home and explicit desktop paths. Cover existing system and user copies, old pristine files, edited files, Home Manager links, same-name different IDs, fallback when the canonical entry is absent, and repeated refresh. Prove the dock's canonical entry still exists. Verify the same behavior on RC3 and retained Edge.
