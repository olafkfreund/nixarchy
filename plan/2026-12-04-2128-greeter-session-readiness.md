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

1. In `tests/greeter-theme.nix`, make `login_and_logout` wait for the post-cursor SDDM session-start event and successful Hyprland IPC under the test user. Only then run the existing `terminate-user` command and ensure all user sessions disappear. Keep the authentication and theme assertions and give each wait a 60-second limit. Use the hosted log and a fake node that starts the compositor after logind registers the session to show the old ordering failed. Verify the fixed helper in the fake and the packaged check on razer.
   Deps: none.
   Traps: Authentication and registration can precede SDDM starting the desktop. `loginctl list-sessions` includes user manager entries. Keep the host's greeter unchanged.

## Review triage

- Claude found that ending only the graphical session could leave its UWSM services alive, and that a greeter presence check can match a stale session. The revision keeps the existing full logout and proves the desktop can answer IPC first.

## Deviations

- Once the real desktop starts, its automatic theme sync can publish over the fixture palette. After a successful login on razer the oversized-file case failed its colour check, and a second run captured the same palette replacement in the FIFO case. Give the VM login environment a separate unused sync directory. The system publisher, greeter, and test still use the real fixture inbox. The existing sync and overlay checks retain direct coverage of the automatic producer.

## Rollback

Revert the test change. Runtime configuration and user data are unaffected.
