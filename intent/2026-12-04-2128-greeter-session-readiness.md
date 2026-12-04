---
status: approved
issue: 2128
---

# Wait for the SDDM login in the greeter test

## Problem

The greeter test can terminate the user while SDDM is still starting the desktop and then misread the user manager as a graphical session. The hosted test spent 900 seconds waiting for logout during #2125.

## Proposed outcome

The test proves the fallback greeter can log in to a fully started Wayland session and that the graphical session then logs out. Hosted failures identify the stage that timed out.

## Affected users and systems

The SDDM compatibility VM check used by the required `box` job.

## Constraints

Preserve theme and fallback coverage and make no changes to the shipped greeter or login defaults.
