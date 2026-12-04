---
status: approved
issue: 2134
spec: spec/2026-12-04-2134-forwarding-ordinary.md
tiers:
  1: "standard — repair a live test at the forwarding boundary"
files:
  - tests/microvm-agent-forwarding-live.sh
  - plan/2026-12-04-2134-forwarding-ordinary.md
dependencies: []
---

# Plan: Complete the live forwarding replay

## Steps

1. Update the ordinary-launch assertion and replay the exact published CLI and runner on an idle KVM host with disposable state and synthetic keys. Compare against the original failing assertion. Retain the separate ownerless shutdown evidence.
   Deps: none.
   Traps: The command channel can use the launch mount without enabling forwarding. Preserve the runtime and the remaining test assertions.

## Rollback

Revert the fixture change.
