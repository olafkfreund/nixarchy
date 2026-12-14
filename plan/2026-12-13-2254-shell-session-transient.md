---
status: approved
issue: 2254
spec: spec/2026-12-13-2254-shell-session-transient.md
tiers:
  1: "light — one flag in one script, one assertion in its existing check"
reviewers:
  - codex (diff): agent-team diff review, by a provider other than the implementer
files:
  - pkgs/omarchy/nix-bin/nixarchy-shell-session
  - tests/shell-session.sh
  - plan/2026-12-13-2254-shell-session-transient.md
dependencies: []
---

# Plan: Send nixarchy-shell-session update reminders as transient notifications

`nixarchy-shell-session`'s restart reminder gets `--transient`, so it stays out of the shell's notification history. `-u normal`, `-r`, `-p` and `--exec` stay as they are. Both pins' `omarchy-notification-send` turn the flag into the freedesktop `transient` hint. The check asserts that the flag is passed.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| The reminder is sent with `--transient`; replace, print-id, urgency and click-to-restart are unchanged | `checks.shell-session` | pre-merge |

## Steps

1. `pkgs/omarchy/nix-bin/nixarchy-shell-session:14`: add `--transient` after `-p` in the `deliver` call. `tests/shell-session.sh:84`, the first-notice `notices` assertion: add `and index("--transient") != null`. → verify with `nix build .#checks.x86_64-linux.shell-session`; break proof: drop the flag, watch `FAIL: a different tree did not offer a restart into it`, restore.
   Deps: none
   Traps: §1, prove the break landed (`git diff`) before reading a green result; §6, cheap tier under `flock /mnt/data/vmtest/codex-build.lock`.
   Skills: none

## Post-merge

1. None. The next switch on a desktop shows the reminder, and it is gone from history once the shell restarts.

## Tests

- `nix build .#checks.x86_64-linux.shell-session` → exit 0.
- The generated cheap tier on main's pin → exit 0.

## Rollback

Revert the commit.

## Deviations

None yet.

## Evidence

- 1: e22453b6
- 1: `nix build .#checks.x86_64-linux.shell-session` → exit 0
- 1 red: `--transient` removed from the `deliver` call, same build → `FAIL: a different tree did not offer a restart into it`, exit 1
- 1: `.github/scripts/generated-checks.sh` targets on main's pin, built locally → 230 checks, exit 0 except `sshd-enable` case 25, a timing race that also exists on `main` (#2261); the same derivation then passed on a plain rebuild

## Review triage
- codex-diff r1: 0 findings (READY; model not reported)
