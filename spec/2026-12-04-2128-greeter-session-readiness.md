---
status: approved
issue: 2128
intent: intent/2026-12-04-2128-greeter-session-readiness.md
---

# Greeter session readiness

## Design

Keep each existing login and theme assertion. Wait for successful SDDM authentication and session startup after the journal cursor, and require a responsive user compositor. Keep the existing whole-user logout and verify that the user sessions disappear, including the user manager. The next test case already starts a fresh greeter. Bound each wait.

## Alternatives rejected

A longer timeout or an arbitrary sleep leaves the ordering race intact. A username match cannot distinguish the graphical session from the user manager.

## Verification

Check the recorded failing event order, exercise the helper with a simulated late startup and lingering user manager, then run `checks.greeter-theme` on the exact fix.
