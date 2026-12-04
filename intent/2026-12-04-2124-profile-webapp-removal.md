---
status: approved
issue: 2124
author: olafkfreund
---

# Intent: Remove web apps supplied by a desktop profile

## Problem

Quick Launcher can read a web app from a system or user profile after its
user-local desktop file has been removed. The launcher action delegates to
the web app remover, which only knows user files and bundled web apps. Its
menu and bulk command also miss that profile entry.

The bundled YouTube case already passes with an empty user applications
directory on the shipped package. The report does not name the remaining
desktop ID. An isolated profile entry reproduces the failure independently
of the reporter's installed generation.

## Proposed outcome

An Omarchy web app supplied by a visible profile can be hidden for the
current user through Quick Launcher, the Web App removal menu, and default
bulk removal. Removing that entry preserves the profile file, browser
data, and all other users' launchers.

## Affected users and systems

Users whose launchers come from an XDG data directory or their Nix profile.
This affects the packaged commands and menu on the stable and Edge pins.

## Constraints

Use the selected desktop ID and the launcher's directory precedence.
Preserve existing user files and managed symlinks, bundled aliases, native
launchers, and explicit-directory bulk removal.

## Open questions

None.
