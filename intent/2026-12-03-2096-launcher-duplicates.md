---
status: approved
issue: 2096
author: x
---

# Intent: Show each installed application once in the launcher

## Problem

The launcher displays both the system and user entries for the same preinstalled web app. Normal applications can also appear twice. Removing personal web apps leaves the declarative system entry in place, so the duplicates can return on activation.

## Proposed outcome

Show one launcher result for the same shipped application when both visible desktop entries represent that application. Keep intentional personal variants and managed desktop files working.

## Affected users and systems

Existing and new Nixarchy user homes, system dashboard launcher discovery and installed application links on stable and Edge.

## Constraints

Preserve Home Manager and custom launchers, XDG precedence and independent apps with the same display name. Do not delete user files based on labels. Preserve existing declarative removal behavior.

## Open questions

None.
