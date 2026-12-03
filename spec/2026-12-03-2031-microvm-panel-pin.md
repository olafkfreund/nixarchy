---
status: approved
issue: 2031
intent: intent/2026-12-03-2031-microvm-panel-pin.md
---

# Spec: Pin the default MicroVM panel to the completed sandbox controls

## Design

Update the explicit `nixarchy-microvm` revision and only its lock node
once upstream main contains the forwarding, owner and batch controls.
Keep the inherited nixpkgs and existing default package registration.

## Alternatives rejected

A floating branch pin would let later panel changes ship without the
matching CLI compatibility checks.

## Risks

A newer panel can render successfully while invoking an unavailable verb.

## Verification

Check the exact source ancestry and manifest id. Build the panel and run
the existing help, menu, options and plugin checks with the current CLI.
Read back the configured panel and CLI on both deployed hosts.
