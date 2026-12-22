---
status: approved
issue: 2293
tiers:
  1: "light — three changed lines in two files, checked by update-launch-vm"
reviewers:
  - "codex (diff) — agent-team diff review by a fresh run"
files:
  - plan/2026-12-21-2293-plain-launch-probe.md
  - pkgs/apps/plain.nix
  - data/update-launch.json
dependencies: []
---

# Plan: plain moves to 0.4.3, with a launch probe that checks its window

## Why

The updater holds every `plain` bump for manual review (#2342), because
`data/update-launch.json` lists it as `manual`: its window class was never
verified. Nothing we run opens its window.

## Proposed outcome

- **O1.** `plain` is 0.4.3, upstream's latest release.
- **O2.** The launch probe opens `plain` in a desktop and finds its window, so later bumps are not held for this reason.

## Design

Take #2342's version and hash, and map `plain` to `{"kind": "gui", "class": "plain"}`,
as Folio was in ff5f4246. Upstream 0.4.3 calls `setDesktopFileName("plain")`, and
its desktop file has `StartupWMClass=plain`.

Rejected: merging #2342 alone. It works, but the next bump is held again.

Risk: 0.4.3 sets `QT_QPA_PLATFORMTHEME=generic` itself, so it ignores the
session's Qt theme by upstream's choice. A wrong class would fail the updater's
probe, not a user's desktop.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 plain is 0.4.3 | the package build, whose install check compares `--version` | pre-merge |
| O2 the probe finds plain's window | `update-launch-vm` passes with class `plain` and fails with class `not-plain` | pre-merge |

## Steps

1. `pkgs/apps/plain.nix:12,20`: version 0.4.3 and its hash. `data/update-launch.json:20`: the `gui` row → verify by the commands under Tests.
   Deps: none
   Traps: CLAUDE.md §1 (prove the probe fails), §6 (package builds wait for install jobs, VM checks for idle runners)
   Skills: none

## Post-merge

1. Close #2342 as superseded. #2293 is the standing nightly review and stays open.

## Tests

- `nix fmt -- --ci`, `statix check .`, `deadnix --fail .`
- `nix build .#plain`
- `nix build .#checks.x86_64-linux.update-launch`
- `NIXARCHY_LAUNCH_APPS='["plain"]' nix build --impure .#checks.x86_64-linux.update-launch-vm`: passes; with class `not-plain` it fails with "no new app-owned window".

## Rollback

Revert the commit.

## Deviations

None yet.

## Evidence

- 1: `nix build .#checks.x86_64-linux.update-launch`, `nix fmt -- --ci`, `statix check .`, `deadnix --fail .` → all rc 0
- 1 red: `update-launch-vm` for plain with class `not-plain` → rc 1, "launch-verdict plain FAIL: no new app-owned window within 45 seconds", with plain's window open in the client list
- O1: `nix build .#plain` → rc 0; the built `plain --version` prints "plain 0.4.3"
- O2: `NIXARCHY_LAUNCH_APPS='["plain"]' nix build --impure .#checks.x86_64-linux.update-launch-vm` → rc 0, "launch-verdict plain PASS"

## Review triage

- codex-diff r1: 1 finding
- codex-diff r1 F1 the package and window-probe results are not recorded => fixed (Evidence 1 red, O1 and O2)
