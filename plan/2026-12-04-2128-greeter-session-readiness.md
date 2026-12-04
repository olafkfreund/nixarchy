---
status: approved
issue: 2128
spec: spec/2026-12-04-2128-greeter-session-readiness.md
tiers:
  1: standard # local test predicate and regression replay
reviewers:
  - claude (plan)
  - agy (diff)
files:
  - tests/greeter-theme.nix
  - plan/2026-12-04-2128-greeter-session-readiness.md
dependencies: []
---

# Greeter login readiness test

## Steps

1. In `tests/greeter-theme.nix`, make `login_and_logout` wait for the post-cursor SDDM session-start event and the active seat0 session with Name=omarchy, Class=user, and Type=wayland. Request logout only after those signals, and wait for that identity to disappear and the greeter to return. Keep the existing authentication and theme assertions. Verify the old failure with the hosted log and a fake node that logs startup after session registration and leaves a manager session after logout. Verify the fixed helper in the fake and the packaged check on razer.
   Deps: none.
   Traps: Authentication and registration can precede SDDM starting the desktop. `loginctl list-sessions` includes user manager entries. Keep the host's greeter unchanged.

## Rollback

Revert the test change. Runtime configuration and user data are unaffected.
