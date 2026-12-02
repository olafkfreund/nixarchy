---
status: approved
issue: 2049
author: x
---

# Intent for blocked PR #2049

## Problem

The nixpkgs candidate `c5553051` updates Podman from 6.1.4 to 6.2.1 and ships Distrobox 1.8.2.5. On that candidate, hosted `box-boot` job `143291405589` fails on the malformed mount option `:ro:rslave`. Distrobox 1.8.2.6 includes the upstream fix. Nixpkgs PR #595737 is open.

On the same candidate, `greetd` job `143291405599` reports that an empty password opened a session. PAM logged a rejection, and the previous recovery TTY session was still present. The guest check needs to identify the session it counted.

## Proposed outcome

The candidate boots, accepts valid logins, rejects empty passwords, and starts Boxes successfully. Both required checks pass with evidence for each behavior.

## Affected users and systems

Users who log in through greetd or run Distrobox Boxes, and the hosted guests that test those paths.

## Constraints

Keep the current pin functional. Preserve authentication behavior and keep the login guard fail-closed. Use the supplied packages and preserve unrelated package behavior. Verify any local fix on both the current and candidate pins.

## Open questions

- Did the empty-password attempt create a new session in the exact `greetd` guest?
- Which exact upstream pin or scoped fallback should the spec select for Distrobox?
