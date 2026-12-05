---
status: approved
issue: 2132
spec: spec/2026-12-04-2132-quattro-hosted-ledgers.md
tiers:
  1: "standard — upstream inventory classifications and stale-entry check"
files:
  - data/etc-overlay.nix
  - tests/mise-free.nix
  - plan/2026-12-04-2132-quattro-hosted-ledgers.md
dependencies: []
---

# Plan: Clear the hosted Quattro inventory failures

## Steps

1. Record both divergent files in the /etc inventory. Select the existing Mise description allowance from the immutable upstream source line. Repeat etc-overlay and mise-free on stable, retained, and the newest exact Quattro candidate. Use the hosted run's two red check logs before the fix.
   Deps: none.
   Traps: Do not install either upstream rule, change device access, or infer an allowance from the packaged output.

## Rollback

Retain the previously published pin.

## Evidence

- 1: Edge preparation run 47367291251 failed `etc-overlay` with both new paths unclassified and `mise-free` with the stale router description.
- 1: `nix build --no-link .#checks.x86_64-linux.etc-overlay .#checks.x86_64-linux.mise-free` → both passed on stable, retained c7e5070, and the new Quattro tip 8b52200e. The latest pin also passed boot refusals, bin ledger, menu actions, migrations, sleep locking and launcher provisioning.
- 1: A direct scanner control with a synthetic new Mise invocation still failed for the unrecorded line.

## Review triage

- claude-plan r1: 0 findings
- agy-diff r1: 0 findings
