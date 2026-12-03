---
status: approved
issue: 2058
spec: spec/2026-12-02-2058-plugin-shell-readiness.md
coders:
  1: lead # The parent manager can implement the single fixture change in one file.
tiers:
  1: "heavy — readiness crosses a concurrent shell restart; the controlled VM run must distinguish the two PIDs."
reviewers:
  - "Plan reviewer — Claude Code (Opus, medium). Check hook ordering, exact pin identity and the two-PID reproduction."
  - "Fresh diff reviewer — Claude Code (Opus, medium). Check the single mutation and the hosted VM evidence against the plan."
files:
  - tests/plugin.nix
  - plan/2026-12-02-2058-plugin-shell-readiness.md
dependencies: []
---

# Plan — Enable the declarative plugin on the shell that survives login

On the first guest, the packaged `omarchy-hook post-boot` runs the fragments in filename order. In `modules/home.nix:2650–2695`, `dock-pins` reads the seeded pins, finds the installed `omarchy-Game Vibes.desktop`, writes the corrected list through `omarchy-dock pinned` and calls `omarchy-restart-shell`. The outgoing process can already list `remco.bar-toggle` as disabled. The test must observe the completed repair and a live registry on the current PID before it enables the plugin.

## Implementation

1. **Gate the existing declarative enable in `tests/plugin.nix`.** Line references are against `9c634dc8`. Capture the red case below before making the lasting change.

   - At the first guest launch (lines 233–250), read `omarchy-dock pinned` as `omarchy` after the seeded `~/.config/omarchy/shell.json` exists and before `start_session()`. Read one ID per line with Python's `splitlines()`. Require one exact `Game Vibes` and zero `omarchy-Game Vibes`; print the actual list on failure and say that the fixture expects this pre-repair seed. Install one executable guest-only fragment, `~/.config/omarchy/hooks/post-boot.d/zz-plugin-test-ready`, sorting after every packaged fragment. Have it create `$XDG_RUNTIME_DIR/plugin-post-boot.$HYPRLAND_INSTANCE_SIGNATURE`, requiring both variables to be nonempty. Install it only on the first guest before launch. The packaged autostart runs the hooks in their normal order. The marker's signature ties it to that Hyprland launch across the Quickshell restart.
   - Immediately after the existing Home Manager restart and empty inotify event assertion (lines 348–362), use the existing `user(..., wait=True, timeout=360)` to wait for the marker for this guest's current, nonempty Hyprland signature. Read `omarchy-dock pinned` again as the guest user. Require zero exact `Game Vibes` entries and exactly one `omarchy-Game Vibes` entry among the other pins. Include the before and after lists on failure. A failed fragment can return control to the hook runner, so marker arrival alone cannot satisfy this assertion. The 360-second marker budget allows the dock restart and later synchronous hooks; expiry must name the post-boot hook sequence. A completed marker with an unrepaired pin has its own immediate diagnostic.
   - Replace the early registry wait (lines 363–378) with one read-only probe through the same `user` helper and 240-second wait. In each attempt, resolve `pid=$(nixarchy-shell-session pid)`, then run `LC_ALL=C.UTF-8 timeout --kill-after=1s "$OMARCHY_SHELL_IPC_TIMEOUT" qs ipc --pid "$pid" call -- shell listPlugins`. Check the command status and validate its stdout with the existing slurped `jq -ces` pattern. Require exactly one JSON document containing an array, with a row for `decl_id` whose `enabled` field is the boolean `false`. Preserve the disabled-state assertion on the accepted rows. After validation, require `nixarchy-shell-session pid --pid "$pid"` to succeed before accepting that sample. A retry starts again at PID resolution. Keep diagnostics out of the accepted JSON. Send the last attempted PID and a bounded condition/reply to stderr on each unsuccessful registry attempt. Identify the earlier marker and pin failures at their own call sites.
   - Keep the single existing `user(f"omarchy plugin enable {decl_id}")` outside the wait (lines 380–386) and the subsequent `omarchy-plugin-list --json` enabled assertion. A command error propagates on its first invocation. Keep the shared startup ping for its other callers, the later imperative and default-plugin checks, and all three existing `shoot` calls.

## Red and green acceptance

- **Red, old readiness.** In the disposable plugin guest, insert a temporary fragment sorting immediately before `dock-pins` that signals entry and waits for a bounded driver release. Confirm the hold was reached and the seed still contains the literal space in `Game Vibes`. After the Home Manager no-write assertion, let the original registry predicate pass on PID A. Record its disabled row and confirm A answers the PID-addressed query. Release the hold so the real hook performs the repair and restart. After A exits, run the same query addressed to A and require it to fail the registry predicate. Capture the actual IPC output/status and the failing assertion that A is still the current usable target. This exercises the timing window even when a newly resolved command would already find the replacement.
- **Green, corrected readiness.** Repeat with the same temporary hold. While A answers, confirm the current-session marker is absent and the new gate cannot admit A. Have the driver release the hold independently of the marker wait. Record both pin lists, A's exit, marker arrival, PID B distinct from A, B's disabled row, and B's successful identity recheck. The packaged enable runs once, succeeds, and its existing readback shows `enabled == true`. As a negative control, suppress the repair in a disposable run and allow the final fragment to finish. The pin assertion must fail with the stale ID before any enable. Keep the barrier, release, and negative-control edits out of the final revision.
- **Hosted acceptance.** Run the existing `.github/workflows/build.yml` job `system-checks`, step “Add third-party plugins from real repos”, for the final revision. Record the revision, run URL and build log for `.#checks.x86_64-linux.plugin`, including the single declarative enable, later plugin checks and the captures `plugins-desktop`, `plugins-menu` and `plugins-desktop-off`. Confirm the VM executed. Preserve the existing eight attempts and RGB-sum threshold of 60. If a capture stays black, retain its name, per-attempt RGB values and assertion, and report the hosted check as failed even if enablement passed.

For the PID recheck, use a test-only barrier between a valid per-PID reply and its identity check. Let the existing restart replace that PID before releasing the barrier. The changed fixture must reject the captured old response and retry against the replacement. Verify the same trace admits the stale response when the recheck is omitted. Keep the one enable invocation outside the retry and do not retain the barrier.

## Rollback

Revert the implementation change in `tests/plugin.nix` to restore the original launch and registry wait. The marker and the controlled-run barriers live in disposable guests. The packaged hooks and user sessions need no rollback.

## Deviations

The lasting fixture seeds the legacy Game Vibes pin before the first guest starts. The disposable home also contains a matching legacy desktop entry, which prevents the real hook from repairing the pin. A fixture-only fragment moves that entry aside before dock-pins runs so the next fragment exercises the actual packaged repair and restart. The system desktop entry remains intact.
