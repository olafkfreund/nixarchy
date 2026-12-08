---
status: approved
issue: 2179
intent: intent/2026-12-08-2179-superwhisper-bridge.md
---

# Spec: Superwhisper's shortcut bridge must not freeze Hyprland on reload

## Design

1. **Shim** (`pkgs/apps/superwhisper-bridge.sh`). `run.sh shortcut-bridge` now
   execs a shim. The shim:
   - kills the previous bridge (recorded pid, checked against its cmdline);
   - starts the real bridge with `setsid -f` on the same stdin;
   - exits at once.

   Hyprland's `pclose()` then waits only on the shim, which has already exited,
   and events still reach the bridge through the inherited pipe. The bridge
   ignores SIGTERM, so the shim sends KILL.
2. **Package** (`pkgs/apps/superwhisper.nix`). Installs the shim with coreutils
   and util-linux, and adds a one-line `substituteInPlace` to `run.sh` before the
   release `exec` (`--replace-fail`, so a changed upstream fails the build).
3. **Upgrade** (`modules/home.nix`, activation `nixarchySuperwhisperBridge`,
   before `writeBoundary`). Kills any bridge whose parent is Hyprland, so the
   switch that ships the fix cannot itself freeze. Hyprland ignores SIGPIPE
   (SigIgn bit 12, measured on p620), so this is safe.
4. **Removal script**. Order: disable, then rebuild. On failure, print the
   reason and exit 1, without re-enabling (see below). On success:
   - stop the service and kill the bridge;
   - strip the BEGIN/END block, only when both markers are present and the
     file is not a symlink;
   - clear the selection;
   - reload.

## Alternatives rejected

- **Kill the bridge before every reload.** Only our wrapper reloads that way; a
  plain `hyprctl reload` still freezes.
- **Rewrite the Lua.** Superwhisper regenerates it.
- **FIFO forwarder.** The forwarder has the same EOF problem.
- **Patch Hyprland's popen to use close-on-exec.** That is an upstream change.

## Risks

- A future Superwhisper that changes `run.sh` breaks the build loudly
  (`--replace-fail`).
- If the bridge relies on being Hyprland's child, shortcuts would stop working.
  It reads only stdin, which it still has.

## Coexistence

No option is shared with a user's own config. `bindings.lua` is edited only
between Superwhisper's own markers.

## Verification

- New `checks.superwhisper-bridge` (runCommand). A Python parent stands in for
  Hyprland's popen and pclose, with a sibling holding the write end. It must:
  - see its wait return;
  - see the event delivered;
  - see the next start kill the old bridge.

  Break: a shim that execs the bridge directly.
- `checks.superwhisper-choice`, extended: block stripped, other bindings kept.
  A failed rebuild leaves `bindings.lua`, the service and the app as they were.
  Break: the script as on main.
- The package builds, and the patched `run.sh` parses.
- Not run: a live Hyprland reload with real Superwhisper (no VM has the app;
  unfree binary).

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
