---
status: approved
issue: 2031
author: Olaf
---

# Intent: Ship the MicroVM panel changes with the sandbox CLI

## Problem

Nixarchy pins the default panel to a commit that predates the owner,
forwarding and operator controls required by the sandbox epic.

## Proposed outcome

The installed panel exposes the supported sandbox controls for the installed
CLI. Razer and p620 receive the matching package and CLI.

## Affected users and systems

Users of the default MicroVM panel, including razer and p620.

## Constraints

Pin a tested commit on the panel's public main. Preserve the default panel
id, capability gating and explicit confirmation for host actions.

## Open questions

None.
