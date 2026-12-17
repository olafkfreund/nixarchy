---
status: approved
issue: 2312
tiers:
  1: "light — one substituteInPlace, one grep in an existing check, one tolerance removed; checks.qml is the check"
reviewers:
  - "codex (diff) — agent-team diff review by another provider"
files:
  - plan/2026-12-17-2312-elsewhen-probe-guard.md
  - pkgs/omarchy/default.nix
  - tests/qml.nix
  - tests/session.nix
dependencies: []
---

# Plan: carry a null guard on elsewhen's deferred probe call

## Why

Omarchy's elsewhen panel runs `Qt.callLater(function() { if (!root.probeQueued) return ...`
from `onStreamFinished`. If the panel is destroyed before the deferred call runs,
`root` is null and the shell logs `TypeError: Cannot read property 'probeQueued' of null`;
`checks.session`'s end-of-session QML assertion then fails (#2312). #2294 added a
tolerance for that one line in the assertion instead of removing the cause.

## Proposed outcome

- The built tree's `elsewhen/Panel.qml` reads `if (!root || !root.probeQueued) return`.
- `checks.session` no longer tolerates the line, so a regression is seen again.
- `checks.qml` goes red if the guard is lost.

## Design

A `substituteInPlace --replace-fail` in the `installPhase` of `pkgs/omarchy/default.nix`
(root and edge trees carry the same text, so one substitution serves every pin; a bump
that rewords it fails the build). Not reported upstream (owner decision, root section 11).
Drop it when upstream guards `root` in that `Qt.callLater`. No `data/bin-ledger.nix` row:
the ledger covers `bin/` commands, and this edits `shell/`.
`tests/qml.nix` already receives the built tree and is cheap: it greps the guard.

## Steps

1. pkgs/omarchy/default.nix: the substitution after the #1192 patch
   → verify by `checks.qml` and `checks.patched-files`
   Deps: none
2. tests/qml.nix: assert the guard in the built Panel.qml
   → verify red without step 1, green with it
   Deps: 1
3. tests/session.nix: drop the #2312 tolerance
   → verify by `checks.session` (VM tier; the manager runs it)
   Deps: 1

## Tests

`nix build .#checks.x86_64-linux.qml` red with step 1 reverted, green with it.

## Rollback

Revert the commit.

## Deviations

None yet.

## Evidence

- 1,2: `nix build .#checks.x86_64-linux.qml` with the fix -> rc 0, `every injected QML file parses`
- 2 red: same build with the substitution reverted -> rc 1, `FAIL: elsewhen/Panel.qml lost the #2312 null guard on root`
- `patched-files`, `bin-ledger`, `nix fmt -- --ci`, statix, deadnix -> rc 0
- 3: `checks.session` not run here (VM tier); the manager runs it

- manager, rebased on 936a9f84: `checks.session` rc 0 (535 s, the end-of-session QML assertion has no tolerance and found nothing); qml, patched-files, bin-ledger, fmt, statix (nixpkgs-pinned), deadnix rc 0
- manager red: guard substituted back to the original line, `checks.qml` rc 1, `FAIL: elsewhen/Panel.qml lost the #2312 null guard on root`; restored, rc 0

## Review triage

- codex-diff r1: 0 findings
