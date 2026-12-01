---
status: approved
issue: 2023
author: x
---

# Intent: Make MicroVM help safe and validate names

## Problem

`nixarchy vm create --help` treats the flag as a guest name and creates
state. The CLI accepts dash-led names, while the MicroVM form requires a
leading letter. The same ambiguity makes legacy names hard to remove.

## Proposed outcome

Each MicroVM subcommand accepts `--help` and `-h`, prints its own usage,
exits successfully, and makes no changes. Name-taking commands apply the
form's leading-letter rule and explain invalid names. A user can explicitly
end options with `--` and remove a stopped legacy guest such as `-x`
without relaxing the rule for new names.

## Affected users and systems

Users of the packaged `nixarchy vm` CLI and tools that invoke it,
including the MicroVM plugin. The CLI is the first dependency of the
agent sandbox epic in issue #2031.

## Constraints

Preserve the documented command defaults, top-level help used for plugin
capability detection, and the existing foreground, detached, and managed
runner paths. Keep path-safe name validation and the lock that prevents
removal of a running guest. Test the packaged CLI with an isolated state
directory. Verify side-effect-free help, rejected invalid names, and
explicit removal of a legacy name.

## Open questions

The spec should define how a user can stop an already-running legacy guest
before removal while preserving the normal name rule and removal lock.
