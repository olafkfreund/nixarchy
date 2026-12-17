---
status: approved
issue: 2337
tiers:
  1: "light — one new Python predicate and its cheap check, with the two OCR strings CI recorded as the cases"
  2: "light — three call sites switch from `if drawn` to the predicate; the cheap check plus an evaluation of each VM check"
reviewers:
  - "codex (diff) — agent-team diff review"
files:
  - plan/2026-12-17-2337-greeter-console.md
  - tests/greeter-drawn.py
  - tests/greeter-drawn.nix
  - tests/install.nix
  - tests/session.nix
  - tests/update-launch-vm.nix
  - flake.nix
  - tests/AGENTS.md
dependencies: []
---

# Plan: a greeter check that the boot console cannot pass

## Why

`checks.install` failed on #2330 (job 154333836124) after waiting 900 s for
SDDM to authenticate. The test's "the greeter drew something" loop passed on
its first attempt, but its OCR read the boot console (`'b\n\nStarted Hostname
Seruvice.\n\ng\n\nStarted Avahi mDNS/DNS-SD Stack. ...'`), not the greeter. A
passing run reads theme noise there (`'I\\IlllElﬂIHH'`). The password went to
the console.

A VM repro (comment on #2337) made the first weston start 20 s late: SDDM
logged `HELPER_SESSION_ERROR`, its second greeter drew, and the login worked.
So the restart alone is not the fault. What the starved CI guest showed after
the restart was the console, and the test could not tell.

`tests/session.nix` and `tests/update-launch-vm.nix` carry the same
`if drawn:` loop.

## Proposed outcome

- The three greeter checks accept a screen only when its OCR is not the boot
  console. On the failing run's screen they fail within their retry window,
  naming the console, instead of typing into it.

## Design

- `tests/greeter-drawn.py` defines `greeter_drawn(text)`: true when the text
  is non-empty and has no systemd boot-status line (`Started `,
  `Finished `, `Starting `, `Reached target`). That is what the console
  showed; the greeter never draws those words.
- Each test reads it with `builtins.readFile ./greeter-drawn.py` into its
  testScript and replaces `if drawn:` with `if greeter_drawn(drawn):`. The
  assertion message says when the last OCR was the console.
- `checks.greeter-drawn` (a `runCommand`) runs the predicate on the failing
  and passing OCR strings and on the empty string. The generated `omarchy`
  job builds it with no workflow change (§4).
- Rejected: retyping the password (as greetd's path does). Keys typed at a
  console cannot reach the greeter, and a user facing that console could not
  log in either, so the test should fail, just quickly and with the reason.

## Steps

1. tests/greeter-drawn.py, tests/greeter-drawn.nix, flake.nix (register next
   to greeter-theme) → verify by `nix build .#checks.x86_64-linux.greeter-drawn`;
   red by making the predicate `return bool(text)`.
   Deps: none
   Traps: §1 (prove the break landed); §5 (`git add` the new files).
   Skills: none
2. tests/install.nix:640-648, tests/session.nix:661-673,
   tests/update-launch-vm.nix:98-105: use the predicate → verify by the
   cheap check and `nix eval --raw .#checks.x86_64-linux.<name>.drvPath` for
   install, session and update-launch-vm; `checks.session` in a VM when the
   §6 VM tier is free (it boots the greeter this changes).
   Deps: 1
   Traps: §5 (an indented Nix string reindents an included file: the
   readFile goes at column 0 of its own line in the Python).
   Skills: none

## Tests

`nix fmt -- --ci`, pinned statix, `deadnix --fail .`,
`checks.greeter-drawn` (green, then red with the predicate reverted),
`checks.test-registration`, the three drvPath evaluations, and
`checks.session` in a VM.

## Rollback

Revert the commit; the loops go back to `if drawn:`.

## Deviations

None yet.

## Evidence

- 1: `nix build .#checks.x86_64-linux.greeter-drawn` → rc 0
- 1 red: `nix build .#checks.x86_64-linux.greeter-drawn` with the predicate reduced to `return bool(text)` → rc 1, `AssertionError: the boot console passed as a drawn greeter`
- 2: `nix eval --raw .#checks.x86_64-linux.<c>.config.testScriptString` for install, session and update-launch-vm → each parses with `ast.parse` and defines `greeter_drawn` once
- 2: `nix eval --raw .#checks.x86_64-linux.<c>.drvPath` for install (committed tree), session and update-launch-vm → each evaluates
- 2: `nix build .#checks.x86_64-linux.session` in a VM → rc 0 in 550 s; `attempt 0: greeter OCR 'I\\IlllElﬂIHH'` accepted by the predicate
- 2: `nix fmt -- --ci`, pinned statix, `deadnix --fail .`, `checks.test-registration`, `checks.register-size` → rc 0

## Review triage

- codex-diff r1: 2 findings
- codex-diff r1 F1 Step 2's VM evaluations and the session run were not in the evidence => fixed (the drvPath and session lines above)
- codex-diff r1 F2 update-launch-vm's failure message neither named the console nor logged the OCR => fixed (2a244464)
