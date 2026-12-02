---
status: approved
issue: 2058
intent: intent/2026-12-02-2058-plugin-shell-readiness.md
---

# Spec — Check plugin enablement after post-boot shell work

## Design

In `tests/plugin.nix`, give the fixture a completion marker emitted after the existing synchronous post-boot hook sequence. The dock-pins hook in `modules/home.nix` can repair a seeded desktop ID and restart Quickshell after the old registry has answered. Keep the packaged post-boot sequence. The marker belongs to the fixture and has no effect on normal sessions. Associate it with the current guest session so an earlier launch cannot satisfy it.

After the Home Manager no-write assertion and the post-boot marker, verify the fixture’s seeded `Game Vibes` pin became the single exact ID `omarchy-Game Vibes`. A final hook marker alone cannot prove an earlier hook succeeded. Then sample the active Quickshell PID with the packaged session resolver. Query the live plugin registry on that PID through read-only IPC. Accept a valid response that contains the discovered, disabled declarative plugin, and confirm the session resolver still identifies the same live process. Use bounded waits and report which condition never arrived. Then invoke the packaged enable command once and verify enablement through the existing check. Preserve the rest of the plugin checks and the screenshots.

## Alternatives rejected

A generic ping or registry result can come from the process about to exit. A fixed sleep depends on runner speed. Retrying an enable command can repeat a completed mutation and blur which process accepted it.

## Risks

If the fixture marker runs before a restarting hook or survives from an earlier launch, it can make the old race pass. A restart unrelated to the measured post-boot sequence remains a genuine failure and should report its IPC error.

## Verification

Capture the seeded and repaired dock IDs and shell PIDs on a controlled run. Hold the restart sequence in a disposable fixture to reproduce an early valid registry followed by the old process exiting, and prove the old readiness path admits it. Release the barrier and show the revised fixture uses the replacement registry and succeeds with a single enable. Run the existing hosted plugin VM on the final revision. Keep the black-screenshot failure visible if it recurs.
