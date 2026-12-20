---
status: approved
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

- **O1.** The login shell that `Util.execArgv` and `Util.execDetached`
  start is handed the session's `QT_PLUGIN_PATH` and
  `NIXPKGS_QT6_QML_IMPORT_PATH`. A value the session set, even an empty one,
  is passed unchanged, and an unset one stays unset. The login profile then
  applies, exactly as for a terminal, which is what the issue shows working.
  This holds whether the shell started as `quickshell` or as `qs`, on main's
  pin and on edge's.
- **O2.** The shell itself keeps its wrapper's plugin paths, so
  `checks.shell-image-formats` still decodes a WebP.

## Design

Save the values before the wrapper changes them, and put them back at spawn
time. Upstream already does this for `QT_QPA_PLATFORMTHEME` in edge's
`Util.qml` (`childEnvPrefix()`, with `OMARCHY_CHILD_QT_QPA_PLATFORMTHEME`
saved by its launcher).

- **Save.** In `postFixup`, after Qt's `fixupOutputHooks` have written the
  compiled wrappers, the quickshell override in `flake.nix` moves
  `bin/quickshell` and `bin/qs` to `.quickshell-nixarchy` and
  `.qs-nixarchy`. In their place it writes a short bash script that saves
  and then `exec -a "$0"`s the compiled wrapper. It is written by hand,
  because `makeShellWrapper` would also redefine the `wrapProgram` the Qt
  hook uses. `qs`'s compiled wrapper re-enters `bin/quickshell`, so the
  save runs twice on that path, and the guard keeps the first save. If `NIXARCHY_CHILD_ENV_SAVED` is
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
| O2 the shell keeps its plugin path | `checks.shell-image-formats`, and `checks.shell-child-env`'s control child | pre-merge |

## Steps

1. `flake.nix` (the quickshell override, about lines 1382-1405) and
   `pkgs/omarchy/default.nix` (beside the `InputMethodState.qml` patch,
   about line 1005): the save wrapper, the `omarchy-child-env` helper, and the
   `Util.qml` substitution. `tests/shell-image-formats.nix` reads the
   `--prefix` lines from `bin/.quickshell-nixarchy`, the compiled wrapper
   that the public `bin/quickshell` execs. It first refuses unless
   `bin/quickshell` execs that file.
   → verify by `checks.shell-image-formats`, and by step 2's check.
   Deps: none
   Traps: §5. No `makeShellWrapper` hook (it redefines `wrapProgram`). In
   the `''` string, `''${` escapes. Both pins' `Util.qml` (carries.md: tell the
   pins apart by the source).
   Skills: none
2. `tests/shell-child-env.nix`, registered beside `shell-image-formats`.
   - It copies the built `share/omarchy/shell` and adds a probe `shell.qml`
     at its root (so `import qs.Commons` resolves). The probe spawns three
     children: `Util.execArgv`, `Util.execDetached` and, as the control,
     raw `Quickshell.execDetached`. Each writes `env -0` to its own file.
   - It runs the real public executable offscreen with an empty login
     profile (a `HOME` with no rc files, no `/etc/profile` in the sandbox):
     O1 is about the environment handed to the login shell.
   - It runs these cases, each through both `bin/quickshell -p` and
     `bin/qs -p`:
     - (a) `QT_PLUGIN_PATH=/session/fcitx` and
       `NIXPKGS_QT6_QML_IMPORT_PATH=/session/qml` → both Util children
       have exactly those values and no `NIXARCHY_CHILD_*`.
     - (b) both unset → both absent in both Util children.
     - (c) `QT_PLUGIN_PATH` set but empty → an empty value, not unset.
     - The control child, in every case, has qtbase's and
       qtimageformats' plugin dirs on `QT_PLUGIN_PATH`. So the leak is
       real in this setup, and the public executable reaches the
       WebP plugin (O2).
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

- The generated checks ran under main's pin only. Under edge's pin 950c0ec
  the omarchy tree builds only with edge-candidate's carries (main's tree
  fails on `omarchy-restart-terminal`'s ghostty patch), so edge's set runs in
  the next omarchy-edge run, after its Merge main step. The two checks this
  plan adds or changes did run on `origin/edge` with these commits
  cherry-picked.

## Evidence

- 1: 0a9c3eb6
- 1 red: `checks.shell-child-env` with `omarchy-child-env`'s restore disabled (`if false`) → `FAIL: out-quickshell-set/argv: QT_PLUGIN_PATH=…qtimageformats…:…qtwayland…:…qtdeclarative…:…qtsvg…` and `FAIL: quickshell/set/argv keeps NIXARCHY_CHILD_*`
- 2: 9b1fbc0d
- 2 red: `checks.shell-child-env` with the save guard removed (`if true`) → only the qs cases fail: `FAIL: out-qs-set/argv: NIXPKGS_QT6_QML_IMPORT_PATH=…quickshell-0.3.2/lib/qt-6/qml:…:/session/qml, want /session/qml`
- 2 red: `checks.grep-q-pipefail` at 0a9c3eb6 → flags `tests/shell-child-env.nix:79`; green at 9b1fbc0d
- O1: `nix build .#checks.x86_64-linux.shell-child-env` at 9b1fbc0d → main's pin v4.6.1: rc=0, 6 runs (quickshell and qs × set, unset, empty); `origin/edge` (quattro 950c0ec) with both commits cherry-picked: rc=0, 6 runs
- O2: `nix build .#checks.x86_64-linux.shell-image-formats` → `ready 64x64` on both pins; shell-child-env's control child has qtimageformats on every run
- `.github/scripts/generated-checks.sh` targets with `--keep-going` at 9b1fbc0d → main's pin: 249 checks rc=0

## Review triage
- codex-plan r1: 4 findings
- codex-plan r1 F1 [blocker] bash -lc applies the login profile after the restore => fixed (O1 now covers the environment handed to the login shell, as for a terminal; the check runs with an empty profile)
- codex-plan r1 F2 wrapProgramShell needs makeShellWrapper, which redefines wrapProgram, and the ordering after Qt's hooks => fixed (a hand-written outer script in postFixup)
- codex-plan r1 F3 the cases never set the QML path, skip qs and Util.execDetached, and lack set-but-empty => fixed (step 2 cases a-c, through both executables)
- codex-plan r1 F4 the image-formats plugin path could come from an unused wrapper => fixed (it reads the wrapper bin/quickshell execs, and the control child must show qtimageformats)
- codex-diff r1: 2 findings
- codex-diff r1 F1 [blocker] tr | grep -q in the new check trips checks.grep-q-pipefail => fixed (9b1fbc0d)
- codex-diff r1 F2 Evidence empty for both pins => fixed (O1, O2 and generated-check lines)
