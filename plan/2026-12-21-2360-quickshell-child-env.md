---
status: approved
issue: 2360
tiers:
  1: "standard — a C++ change in quickshell's environment capture, which every child process inherits"
  2: "light — deletes #2359's Util.qml substitution and its helper, which step 1 makes redundant"
  3: "standard — the check grows a Process child and a raw execDetached child, and a new control"
reviewers:
  - "codex (plan) — agent-team plan review: two standard steps"
  - "codex (diff) — agent-team diff review"
files:
  - plan/2026-12-21-2360-quickshell-child-env.md
  - flake.nix                 # the quickshell override
  - pkgs/omarchy/default.nix  # drop childEnv and the Util.qml substitution
  - tests/shell-child-env.nix
dependencies: []
---

# Plan: every process the shell starts gets the session's Qt paths

## Why

#2359 restored the session's `QT_PLUGIN_PATH` and
`NIXPKGS_QT6_QML_IMPORT_PATH` for `Util.execArgv` and `Util.execDetached`
only. The shell has 30 more direct `Quickshell.execDetached([...])` calls
and 48 `Process {}` items. They still hand children the paths
quickshell's compiled Qt wrapper prefixed, Qt 6.12.1's qtbase among them.
Some of them start apps: the Tailscale panel's browser, Dropbox's `folio`,
and the fingerprint panel's terminal, which passes the paths on to
everything run inside it. A Qt AppImage started that way aborts the way
#2358's did.

All of them pass through one place. In quickshell,
`setupProcessEnvironment` (`src/io/processcore.cpp`) starts every child's
environment from `qs::Common::INITIAL_ENVIRONMENT`. Both
`QuickshellGlobal::execDetached` and `Process` call it. That copy is
taken once, at `src/launch/launch.cpp:176`:
`Common::INITIAL_ENVIRONMENT = QProcessEnvironment::systemEnvironment();`.
The line is the same in 0.3.1, the version the override fetches for
older nixpkgs, and in 0.3.2, nixpkgs' current version.

## Proposed outcome

- **O1.** Every child that the shell starts through quickshell's process
  APIs gets the environment quickshell's caller had. That covers
  `Quickshell.execDetached`, `Process {}` items, `Util.execArgv` and
  `Util.execDetached`, with the shell started as `quickshell` or as `qs`.
  Specifically:
  - `QT_PLUGIN_PATH` and `NIXPKGS_QT6_QML_IMPORT_PATH` are the caller's
    values: set, unset or empty.
  - No `NIXARCHY_CHILD_*` variable reaches the child.
  Out of scope: two `Qt.openUrlExternally` calls
  (`plugins/notifications/Security.js:47`,
  `plugins/panels/dropbox/Service.qml:162`). Qt starts `xdg-open` for
  them from quickshell's live environment, not from the copy. They are
  #2364. Quickshell's crash reporter and recovery exec of
  `/proc/self/exe` (`src/crash/handler.cpp`) and the PAM helper's fork
  copy the live environment. That is deliberate: a recovery exec skips
  the wrapper and needs its paths.
- **O2.** Quickshell's own process still runs with the wrapper's paths,
  qtbase and qtimageformats included, so its WebP backgrounds keep
  working (#1284).

## Design

Fix the copy, not the callers. Directly after line 176, a `postPatch`
`substituteInPlace --replace-fail` on that exact line adds a block. When
`NIXARCHY_CHILD_ENV_SAVED` is set in the copy, the block does this for
`QT_PLUGIN_PATH` and `NIXPKGS_QT6_QML_IMPORT_PATH`:
- if `NIXARCHY_CHILD_<var>` exists, insert its value, otherwise remove
  the variable;
- remove `NIXARCHY_CHILD_<var>`.

Then it removes `NIXARCHY_CHILD_ENV_SAVED`. This is the logic of
#2359's `omarchy-child-env`, moved into C++. It changes only the copy
that children start from: quickshell's own process environment, read by
Qt and by QML's `Quickshell.env`, keeps the wrapper's values. The
`--replace-fail` fails the build if a quickshell bump moves the line. It
goes in the outer `overrideAttrs`, so it reaches all three version
branches. #2359's save script in `bin/quickshell` and `bin/qs` stays as
it is: it records the caller's values before the compiled wrapper
overwrites them.

Once the copy is clean, #2359's `omarchy-child-env` has nothing left to
restore. Its `Util.qml` substitution and the helper are deleted.

Rejected:
- Prefixing each of the ~80 argv lists. That is 80 `--replace-fail`
  patches to carry across every Omarchy bump, and any new plugin
  regresses silently.
- Unsetting the variables in quickshell's own process after Qt starts.
  QML engines that a reload creates read the import path again, and the
  plugin path cache is Qt-internal.
- An `LD_PRELOAD` shim. It is heavier, and it reaches every child of
  every child.

Risks: any child that needed the wrapper's paths loses them. A child
that runs `qs` or `quickshell` by name goes through the wrapper again,
and the wrapper re-prefixes the paths. Quickshell's own re-execs of
`/proc/self/exe` (crash recovery) use the live environment, which the
change leaves alone. The `omarchy-*` helpers are bash
scripts, so their Qt tools are themselves wrapped. Edge carries the same
quickshell, so the change carries as is. On edge's pin, `Util.qml`'s
single `"env"` (inside upstream's `childEnvPrefix()`) is then left
unsubstituted, as it is upstream.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 every child gets the caller's Qt paths | `checks.shell-child-env`: four children (Process, raw execDetached, Util.execArgv, Util.execDetached) × quickshell/qs × set/unset/empty, green; red with the C++ block removed | pre-merge |
| O2 quickshell itself keeps the wrapper's paths | `checks.shell-child-env` reads the running shell's own `Quickshell.env` values; red when the block also unsets the live variable; `checks.shell-image-formats` green | pre-merge |

## Steps

1. `flake.nix`, the quickshell override's outer `overrideAttrs`
   (around line 1402): add a `postPatch` with `substituteInPlace
   src/launch/launch.cpp --replace-fail` on the line
   `Common::INITIAL_ENVIRONMENT = QProcessEnvironment::systemEnvironment();`,
   keeping that line and adding the restore block after it. Update the
   comment above `postFixup` to say where the restore now happens.
   → verify by building `quickshell` from the overlay, and by step 3's check.
   Deps: none
   Traps: in a Nix `''` string, `''${` escapes and `\$` is literal (§5).
   Use `QStringLiteral` and no `const char*` to `QString` conversions,
   which the build may forbid. Package tier: gate on no install or edge
   verify job in flight, no p620 build, and load below 48.
   Skills: none
2. `pkgs/omarchy/default.nix`: delete `childEnv` (lines 316–329) and the
   `Util.qml` `substituteInPlace` (lines 1020–1022). Check that `coreutils`
   and `writeShellScript` are still used, or leave the function arguments
   alone if they are (deadnix).
   → verify by `deadnix --fail`, `statix check`, and the `patched-files`
   and `omarchy` builds.
   Deps: 1
   Traps: none
   Skills: none
3. `tests/shell-child-env.nix`:
   - Drop the `Util.qml` refusal guard.
   - The probe adds a `Process { running: true; command: [...] }` child
     ("proc") next to `argv`, `detached` and a raw execDetached ("raw").
     All four are held to the set, unset and empty expectations and the
     no-`NIXARCHY_CHILD_*` rule.
   - New control: the probe passes its own live
     `Quickshell.env("QT_PLUGIN_PATH")` and `Quickshell.env("NIXPKGS_QT6_QML_IMPORT_PATH")`
     as arguments to a child, which writes them to a `self` file. Each
     must still carry the wrapper's entries: qtbase's and
     qtimageformats' plugin dirs, and a non-empty QML path. If either is
     missing, the check fails (O2).
   - The `empty` case sets both variables empty and expects `""` for
     both.
   → verify by building `checks.shell-child-env` green. Then remove the
   C++ block (`git diff --stat` shows it landed) and see `raw` and `proc`
   go red. Restore. Separately, break O2 by adding
   `qunsetenv("QT_PLUGIN_PATH")` to the block, and see `self` go red.
   Deps: 1, 2
   Traps: no pipe into `grep -q` (`checks.grep-q-pipefail`). Wait with
   bounded loops.
   Skills: none

## Post-merge

1. Carry onto `edge-candidate` and dispatch `omarchy-edge`, checking first
   under the edge pin.
2. Close #2360.

## Tests

- `checks.shell-child-env`: green, then red with the C++ block removed.
- `checks.shell-image-formats`, `checks.patched-files`, `checks.grep-q-pipefail`.
- The generated checks on main's pin.

## Rollback

Revert. That brings back #2359's narrower `Util.qml` fix, which still
covers the app menu.

## Deviations

None yet.

## Evidence

- 1: 5d41f984
- 1: `nix build .#checks.x86_64-linux.shell-image-formats` → green with the patched quickshell
- 2: 5d41f984
- 2: `nix build .#checks.x86_64-linux.patched-files` → green; `deadnix --fail .`, `statix check .`, `nix fmt -- --ci` → clean
- 3: tests/shell-child-env.nix
- 3: `nix build .#checks.x86_64-linux.shell-child-env` → green: 4 children × quickshell/qs × set/unset/empty; the shell's own QT_PLUGIN_PATH has 6–7 entries
- 3 red: `nix build .#checks.x86_64-linux.shell-child-env` with the restore block disabled (`false &&` in the condition) → rc=1, every child in every case: `FAIL: out-qs-set/raw: QT_PLUGIN_PATH=…qtimageformats-6.12.1/lib/qt-6/plugins:…qtwayland-6.12.1/…`
- O1: `nix build .#checks.x86_64-linux.shell-child-env` → green; red with the restore disabled (Process and raw execDetached children included)
- O2: `nix build .#checks.x86_64-linux.shell-child-env` with `qunsetenv("QT_PLUGIN_PATH")` added to the block → rc=1, `FAIL: quickshell/set: the shell's own plugin path lacks qtbase: null` in all six runs; `shell-image-formats` → green

## Review triage

- codex-plan r1: 4 findings
- codex-plan r1 F1 Qt.openUrlExternally bypasses setupProcessEnvironment => fixed (O1 scoped to quickshell's process APIs; #2364 for the two URL opens)
- codex-plan r1 F2 /proc environ shows exec-time env, not live => fixed (step 3 control reads Quickshell.env via a child's argv; O2 break added)
- codex-plan r1 F3 crash handler and PAM helper use live environ => fixed (recorded as deliberate in O1 and Risks)
- codex-plan r1 F4 empty QML path never exercised => fixed (empty case sets both variables empty)
- codex-diff r1: 0 findings
