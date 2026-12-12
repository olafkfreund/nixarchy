---
status: draft
issue: none
author: TheDave94
---

# Intent: the idle inhibit helper runs on a python that actually has PyGObject

## Problem

The idle inhibit helper's shebang selects a python on PATH; on nixarchy that python has no
PyGObject, so the helper fails at import and idle inhibition silently does not work. Measured
2026-12-06.

## Proposed outcome

The helper runs under a python that carries PyGObject, so inhibiting idle succeeds on a packaged
desktop.

## Affected users and systems

`pkgs/omarchy/default.nix`; the screensaver and idle behaviour that depends on the helper.

## Constraints

Must not introduce an unversioned python onto a user's PATH.

## Open questions

None.
