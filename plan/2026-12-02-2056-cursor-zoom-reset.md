---
status: approved
issue: 2056
spec: spec/2026-12-02-2056-cursor-zoom-reset.md
coders:
  1: "codex — implement the single VM probe beside the existing binding snapshot."
tiers:
  1: "standard — real keyboard input and asynchronous compositor state need a behavioral regression check."
reviewers:
  - "Claude Code (Opus, medium) — review the draft against the approved spec, especially the negative control and independent observations."
  - "Claude Code (Opus, medium) — fresh diff review against the plan, checking the key path, failure output and production scope."
files:
  - tests/session.nix
  - plan/2026-12-02-2056-cursor-zoom-reset.md
dependencies: []
---

# Plan — Measure cursor zoom and monitor scale in the stock session

Determine whether Super+Ctrl+Alt+Z restores cursor zoom to 1 while preserving the focused monitor’s scale. p620 lists both classes of binding. The rendererless headless namespace failed before Hyprland could accept input. The behavioral evidence must come from the disposable graphical guest.

## Steps

1. **Add one keyboard probe to the existing session check.** In `tests/session.nix`, immediately after the ai-mirror block around lines 3094–3130, reuse its parsed `binds` snapshot, `aim(cmd)` session helper and the driver’s `machine.send_key`. The guest already has SDDM login, a seat, a virtual display and software rendering (lines 277–303). Log the four matching bind rows with their descriptions, modifiers and key or keycode. The packaged defaults call them `Zoom in`, `Reset zoom`, `Monitor scaling up` and `Monitor scaling down`. Preserve the existing bounded retry for truncated `hyprctl binds -j` replies. Log binding rows before input, run the reset behavior even if its row is absent, and assert all four stock rows only after the behavior sequence. Place the red-only unbind and reload before the existing ai-mirror bind snapshot so its view is current.

   Read the numeric `float` from `hyprctl getoption cursor:zoom_factor -j` and the name, mode and numeric `scale` of the focused output from `hyprctl monitors -j`. Use one local observation routine for all four keys. Require a baseline factor of 1 and a guest mode with a distinct higher scale step and room to step back down. For each row below, log the chord and before pair, send the chord **once**, and poll both values on the same focused output for up to 10 seconds. Record the observed pair on success. On timeout, report the chord, expected transition and last observed pair. A missing JSON field or a change of focused output is a diagnostic failure. Let the stock keyboard handlers perform all writes.

2. **Run the negative control and stock sequence.** The parent manager runs the two cases below after plan approval and retains their logs. Record the tested Nixarchy commit, the Hyprland and Omarchy input revisions from its `flake.lock`, guest `hyprctl version`, and the packaged `omarchy version` already read at `tests/session.nix` lines 2871–2883. This draft’s lock pins Hyprland at `64bde62ee467d7fe56d15431e91eaa4bb47ddd14` and Omarchy at `c3bc97e5a35245fc57e81048227e214a1ca64ee5`.

## Tests and implementation acceptance

Use `nix build -L --no-link .#checks.x86_64-linux.session` for both runs. Capture the command’s exit status and the probe output. The four stock rows share one sequence so each setting is observed at a nondefault value while the other changes. Let `S` be the starting scale, `U` the measured higher scale and `Z` the measured increased cursor factor.

| Guest shortcut | VM keyboard chord | Required cursor factor | Required focused monitor scale |
|---|---|---|---|
| Super+Ctrl+Z | `meta_l-ctrl-z` | 1 → Z, with Z > 1 | S → S |
| Super+Slash | `meta_l-slash` | Z → Z | S → U, with U > S |
| Super+Ctrl+Alt+Z | `meta_l-ctrl-alt-z` | Z → 1 | U → U |
| Super+Alt+Slash | `meta_l-alt-slash` | 1 → 1 | U → a lower scale |

- **Red control.** In a throwaway run, temporarily add `hl.unbind("SUPER + CTRL + ALT + Z")` to the guest user’s `~/.config/hypr/bindings.lua` and reload before collecting the binding snapshot or pressing keys. Confirm the reset row disappeared and the other three remain. Let the reset keystroke reach the behavioral assertion even with its row absent. Capture the failure showing successful zoom-in and scale-up, followed by the reset deadline with factor still Z and scale still U. A listing assertion, boot failure or invalid IPC reply cannot establish this control. If a monitor scaling command changes cursor zoom, record that unexpected cross-effect. To isolate the reset control, repeat the Z pair in the same guest without a Slash step, retaining the original cross-effect as a separate finding.
- **Stock run.** Remove the temporary guest setup from the test driver and boot a fresh guest from the same pins. Require all four stock bind rows and all four observed transitions. Record the numbers and build result in the PR. The permanent diff contains only the stock probe. The existing `system-session` job already runs this check.
- **Issue outcome.** If stock passes, give the parent manager an issue-ready explanation with the measured values. The Z pair controls cursor magnification. The Slash pair changes the monitor’s persisted scale, which cursor reset preserves. If the reporter still sees a failure, request their Nixarchy and Hyprland pins and the four active binding rows. If stock reset fails after a measured zoom-in, retain the stock failure and identify the narrowest demonstrated failing layer. A shipped fix requires separate approval and the same failing stock sequence passing after the fix, with user overrides and persisted scale preserved. If the guest cannot render, accept keys or provide a valid scale step, report exactly which observation is missing and leave the diagnosis open.

## Rollback

Discard each disposable guest, including its temporary unbind and monitor settings. Remove any red-only setup before retaining the probe. To withdraw the diagnostic after it lands, revert the probe block in `tests/session.nix`. All runtime changes are confined to the guest.

## Deviations

None.
