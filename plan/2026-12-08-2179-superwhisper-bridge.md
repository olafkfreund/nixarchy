---
status: approved
issue: 2179
spec: spec/2026-12-08-2179-superwhisper-bridge.md
tiers:
  1: standard  # new shim logic, with its own runCommand check
  2: light     # one substituteInPlace line plus install, package build checks it
  3: standard  # activation that kills a process, guarded by parent exe
  4: standard  # reorders a removal script, covered by superwhisper-choice
reviewers:
  - codex  # diff review, a different provider from the implementer (Claude)
---

# Plan: Superwhisper's shortcut bridge must not freeze Hyprland on reload

Decisions are as in the spec: the shim detaches the bridge, `run.sh` is patched
with one line, the activation kills Hyprland-parented bridges, and the removal
script rebuilds first.

## Steps

1. `pkgs/apps/superwhisper-bridge.sh` (new). Kills the old bridge by pidfile
   and cmdline, runs `setsid -f` on the bridge, and exits.
   Verify: `checks.superwhisper-bridge`. Break: replace the shim with a direct
   `exec`.
2. `pkgs/apps/superwhisper.nix` installPhase. Install the shim, wrap it with
   coreutils and util-linux, and apply the one-line `--replace-fail`.
   Verify: `nix build .#packages.x86_64-linux.superwhisper`, then
   `bash -n` on `run.sh`.
   Traps: a multi-line string reindents the phase under nixfmt (§5), so keep
   it to one line.
3. `modules/home.nix`: `home.activation.nixarchySuperwhisperBridge`.
   Verify: `options-*` evaluation in CI.
4. `pkgs/omarchy/nix-bin/omarchy-remove-dictation-superwhisper`, plus its
   ledger row and `tests/superwhisper-choice.nix`.
   Verify: `checks.superwhisper-choice`, `bin-ledger` and `grep-q-pipefail`.
   Break: the script as on main.

## Tests

`superwhisper-bridge`, `superwhisper-choice`, `bin-ledger`, `grep-q-pipefail`,
and the package build.

## Rollback

Revert the commit. A bridge started by the shim keeps running until the next
login.

## Changes after Codex's diff review

Codex (gpt-6.2-sol) found these problems, and the design changed as follows:

- **`shortcuts.lua` names `run.sh` by store path**, so an old file keeps
  starting the unpatched bridge. The activation now rewrites that path to this
  package's `run.sh`. It runs only when `apps.superwhisper` is enabled, so an
  independent install is untouched.
- **Rollback is dropped.** `nixarchy-app-enable` restored only the home copy
  and not the flake copy, and it could enable an app the user had already
  turned off. A failed rebuild now changes nothing beyond the selection and
  says how to finish.
- **Markers must be exactly one BEGIN line followed by one END line** (checked
  with awk). Otherwise the file is left alone and a warning is printed.
- **Process identity.** Every kill (shim, activation, removal) requires a
  Superwhisper binary with exactly `shortcut-bridge` among its arguments, never
  a substring match.
- **The shim holds a lock and records `$!` itself**, so two quick reloads
  cannot both read the same old pid.
