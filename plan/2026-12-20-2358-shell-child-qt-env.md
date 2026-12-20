---
status: draft
issue: 2358
tiers:
  1: "standard — a new wrapper layer on quickshell and a restore helper in the shell's two spawn helpers, with a new check"
  2: "standard — a new check that runs the real quickshell headless"
reviewers:
  - "codex (plan) — agent-team plan review: two standard steps"
  - "codex (diff) — agent-team diff review"
files:
  - plan/2026-12-20-2358-shell-child-qt-env.md
  - flake.nix               # the quickshell override; the check's registration
  - pkgs/omarchy/default.nix  # the Util.qml patch and the restore helper
  - tests/shell-child-env.nix
  - tests/shell-image-formats.nix  # reads the wrapper that moves
  - docs/internals/tests/*.md
dependencies: []
---

# Plan: apps the shell launches get the session's Qt environment, not quickshell's wrapper's

## Why

nixpkgs wraps quickshell with `wrapQtAppsHook`. Its compiled wrapper
prefixes `QT_PLUGIN_PATH` with six Qt 6.12.1 plugin directories, qtbase's
among them, and also prefixes `NIXPKGS_QT6_QML_IMPORT_PATH`. Every app the
shell starts inherits both, the app menu included: AppLibrary →
`Util.execArgv` → `uwsm-app -- gtk-launch`. A Qt AppImage that bundles
another Qt then loads the system's xcb platform plugin and aborts on the
private-ABI mismatch (#2358, from a user's eudic 26.9.1 AppImage, Qt
6.12.0). Started from a terminal, the same app runs.

Reproduced on main: `quickshell -p` offscreen with `QT_PLUGIN_PATH=/session/fcitx`,
and a child started through `Quickshell.execDetached`, sees
`qtimageformats:qtwayland:qtdeclarative:qtsvg:qtbase…` in front of
`/session/fcitx`.

## Proposed outcome

- **O1.** A process the shell starts through `Util.execArgv` or
  `Util.execDetached` gets the session's `QT_PLUGIN_PATH` and
  `NIXPKGS_QT6_QML_IMPORT_PATH`. Where the session set them, they keep that
  value. Where it did not, they are unset. This holds on main's pin and on
  edge's.
- **O2.** The shell itself keeps its wrapper's plugin paths, so
  `checks.shell-image-formats` still decodes a WebP.

## Design

Save the values before the wrapper changes them, and put them back at spawn
time. Upstream already does this for `QT_QPA_PLATFORMTHEME` in edge's
`Util.qml` (`childEnvPrefix()`, with `OMARCHY_CHILD_QT_QPA_PLATFORMTHEME`
saved by its launcher).

- **Save.** The quickshell override in `flake.nix` adds an outer shell
  wrapper, `wrapProgramShell --run`, on `bin/quickshell` and `bin/qs`. It
  runs before the compiled Qt wrapper. If `NIXARCHY_CHILD_ENV_SAVED` is
  unset, it sets it to 1. Then, for each of `QT_PLUGIN_PATH` and
  `NIXPKGS_QT6_QML_IMPORT_PATH` that is set, it exports
  `NIXARCHY_CHILD_<var>` with that value. The guard keeps the first,
  session-side values. The shell's own `qs ipc` children inherit the flag
  and do not overwrite them with the prefixed ones.
- **Restore.** `pkgs/omarchy` adds `omarchy-child-env`, a
  `writeShellScript`. When the flag is set, it restores each saved variable,
  or unsets it if nothing was saved, and removes the `NIXARCHY_CHILD_*`
  variables. Then it runs `exec ${coreutils}/bin/env "$@"`.
  `substituteInPlace --replace-fail '"env"'` points `Util.qml`'s `env` at
  this helper. That token occurs exactly twice on main's pin (`execDetached`
  and `execArgv`) and once on edge's (`childEnvPrefix()`), and nowhere else
  in the file. Every other argument stays in place, so edge's own `-u` and
  `QT_QPA_PLATFORMTHEME` handling runs unchanged after the restore.
- `XDG_DATA_DIRS` is left as is. The wrapper only adds quickshell's own
  share dir in front of the session's, and `gtk-launch` needs the session's
  entries, which stay.

Rejected:
- Removing the wrapper's directories by pattern (`/nix/store/*-qt*`). The
  session's own fcitx5 entry is a store path too, which the issue warns about.
- Unsetting the variables. That drops the fcitx5 input-method plugin.
- Patching quickshell's C++ to restore the variables after Qt has read them.
  QML engines read `NIXPKGS_QT6_QML_IMPORT_PATH` again on every reload.
- Overriding `uwsm-app`. That changes a package the user's own
  configuration shares, while `Util` is the shell's single choke point.

Not covered, stated in the PR and filed as a follow-up: about 30 direct
`Quickshell.execDetached([...])` calls and the `Process {}` items in
plugins. Most of them run `omarchy-*` helpers. A few launch apps: the
Tailscale panel's browser, Dropbox's `folio`, and the fingerprint panel's
terminal.

Coexistence (§14): a user's own `qt` module or `i18n.inputMethod` sets
`QT_PLUGIN_PATH` session-wide. That value is exactly what is saved and
restored.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 shell children get the session's Qt variables, on both pins | `checks.shell-child-env` under main's pin and edge's | pre-merge |
| O2 the shell keeps its plugin path | `checks.shell-image-formats` | pre-merge |

## Steps

1. `flake.nix` (the quickshell override, about lines 1382-1405) and
   `pkgs/omarchy/default.nix` (beside the `InputMethodState.qml` patch,
   about line 1005): the save wrapper, the `omarchy-child-env` helper, and the
   `Util.qml` substitution. `tests/shell-image-formats.nix` reads the
   `--prefix` lines from every wrapper layer in `bin/`, not only from
   `bin/quickshell`.
   → verify by `checks.shell-image-formats`, and by step 2's check.
   Deps: none
   Traps: §5. `wrapProgramShell`, not `wrapProgram`: `wrapQtAppsHook`
   brings `makeBinaryWrapper`, and `--run` needs the shell wrapper. In the
   `''` string, `''${` escapes. Both pins' `Util.qml` (carries.md: tell the
   pins apart by the source).
   Skills: none
2. `tests/shell-child-env.nix`, registered beside `shell-image-formats`.
   - It copies the built `share/omarchy/shell` and adds a probe `shell.qml`
     at its root (so `import qs.Commons` resolves). The probe calls
     `Util.execArgv(["sh", "-c", "env > $PROBE_OUT"])`.
   - It runs the real `bin/quickshell -p` offscreen.
   - It runs three cases:
     - (a) `QT_PLUGIN_PATH=/session/fcitx`, `NIXPKGS_QT6_QML_IMPORT_PATH`
       unset → the child has exactly `/session/fcitx`, no
       `NIXPKGS_QT6_QML_IMPORT_PATH`, and no `NIXARCHY_CHILD_*`.
     - (b) both unset → both absent.
     - (c) a control through `Quickshell.execDetached` directly, not
       through `Util` → the child has qtbase's plugin dir, so the leak is
       real in this setup.
   - It refuses to pass if `Util.qml` still has a bare `"env"` token or
     lacks the helper path.
   → verify by `nix build .#checks.x86_64-linux.shell-child-env`, red with
   the substitution removed (§1), then green. Run it under both pins.
   Deps: 1
   Traps: §1 prove the break landed (`git diff`). §6: package tier, and
   it waits for the build gate.
   Skills: none

## Post-merge

1. Comment on #2358 thanking the reporter, and ask them to confirm the
   eudic AppImage starts from the app menu after updating.

## Tests

- `checks.shell-child-env` and `checks.shell-image-formats`, under both
  pins.
- The generated checks under both pins (carries.md step 2), since the
  quickshell wrapper changes on both.

## Rollback

Revert the PR. The shell's children then inherit the wrapper's paths again.

## Deviations

None yet.

## Evidence

## Review triage
