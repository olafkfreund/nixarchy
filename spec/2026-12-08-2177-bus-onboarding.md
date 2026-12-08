---
status: approved
issue: 2177
intent: intent/2026-12-08-2177-bus-onboarding.md
---

# Spec: bus onboarding pointers

## Design

- `share/agent-bus/ONBOARDING.md` line 6: name "The room, in full" in `docs/internals/onboarding.md` instead of the README.
- `CONTRIBUTING.md` intro: one bullet after the AGENTS.md bullet naming `#nixarchy-agents`, linking `share/agent-bus/ONBOARDING.md`, and saying to read its warning first.

## Alternatives rejected

- Restoring the section to the README: #667 deliberately moved internals out of the front door.

## Risks

None; no check or build reads either file.

## Verification

The named heading exists (`grep -n "The room, in full" docs/internals/onboarding.md`); the linked path exists.
