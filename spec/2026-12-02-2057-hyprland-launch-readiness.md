---
status: approved
issue: 2057
intent: intent/2026-12-02-2057-hyprland-launch-readiness.md
---

# Spec — Wait for a usable Hyprland client list

## Design

Keep the existing login, user session and socket checks in `tests/update-launch-vm.nix`. Inside the guest, run the readiness request through the same unprivileged desktop command used for the app probes. Consider the compositor ready after `hyprctl clients -j` exits successfully and returns a JSON list. An empty list is valid. Retry unsuccessful calls, malformed JSON and successful replies with a different shape within one bounded startup budget. Bound each request within that budget and report the last observed failure when it expires.

Use the successful readiness sample as the first application's window baseline. Once startup completes, preserve strict normal client-list reads and take a fresh baseline for each subsequent application. Keep the existing app dispatch and the checks for window address, class, child PID and survival through the settle period. Keep the workflow and its required statuses unchanged.

## Alternatives rejected

A socket check or a fixed delay cannot establish that the compositor answers IPC. Retrying every app action would hide failures after startup and could dispatch the same app more than once.

## Risks

A reply with no windows must pass. A slow command must not exceed the startup budget, and a permanently unavailable compositor must fail with a readiness diagnostic before any application is started.

## Verification

Use the readiness routine from the fixture in a deterministic check with a fake clock and controlled command results. Verify an exit-6 response, a malformed response and a non-list response followed by a valid empty list. Verify a permanently unsuccessful request fails with the expected diagnostic. Show the same evidence fails when startup makes just one request. Run the existing Omacut launch VM on the final revision and require its app verdict and hosted result.
