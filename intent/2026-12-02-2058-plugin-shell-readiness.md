---
status: approved
issue: 2058
author: x
---

# Intent — Run the plugin enablement check after the shell restart

## Problem

The hosted plugin VM on #2055 found `remco.bar-toggle` in the live registry. As the fixture enabled it, Quickshell was exiting and the command failed with `Target not found.` The same fixture on #2054 passed enablement and failed later while taking screenshots.

## Proposed outcome

Identify what schedules the restart in the fixture. Establish that the shell handling the enable command has finished starting, then prove that the declarative plugin can be enabled through the packaged command. A persistent startup failure should give a clear diagnosis.

## Affected users and systems

The shared hosted plugin VM check and pull requests that depend on it.

## Constraints

- Keep the Home Manager no-write check and the assertions that enablement is initially off and persists after the command.
- Verify readiness with a bounded read-only observation. Invoke the state-changing enable command once.
- Keep the screenshot assertions and investigate the capture failure on its own evidence.
- Reproduce the early success followed by an unavailable IPC target before changing the fixture. Obtain hosted evidence on the final revision.

## Open questions

None.
