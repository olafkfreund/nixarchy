---
status: approved
issue: 2264
spec: spec/2026-12-14-2264-session-ipc-budget.md
tiers:
  1: "light — one variable added to four helper prefixes in one file, checked by checks.session and a break proof"
  2: "light — documentation, a short section in tests/AGENTS.md, checked by why-pointers"
reviewers:
  - codex (diff): agent-team diff review, by a provider other than the implementer; no plan review, since both steps are light with a check
files:
  - tests/session.nix
  - tests/AGENTS.md
  - plan/2026-12-14-2264-session-ipc-budget.md
dependencies: []
---

# Plan: checks.session's shell IPC allows a busy shell

Decisions carried over from the approved spec:

- The budget goes in the helpers, not on each call. `tests/session.nix` reaches
  the shell through `on_desktop` (line 928), `as_user` (1171), `aim` (3174) and
  `desktop_user` (3893), and between them they carry 77 bare `omarchy-shell` or
  `omarchy-menu` calls. Each helper gets `OMARCHY_SHELL_IPC_TIMEOUT=10s`.
- `omarchy-menu` execs `omarchy-shell`, which reads
  `${OMARCHY_SHELL_IPC_TIMEOUT:-2s}`, so one variable covers both commands.
- A call that already sets its own budget keeps it: its assignment comes after
  the helper's. Those are lines 1085, 1119, 3187, 3455, 3508 and 3631.
- The budget stays finite (10s), so a shell that never answers still fails. A
  retry was rejected because `dismiss`, `dismissAll`, `delegate` and
  `activateKey` change state. A per-call budget was rejected because the next
  call added would start on 2s again, and the product default stays upstream's.
- Nothing ships; the change is test-only.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 The calls at tests/session.nix:1156-1157 allow a busy shell | `checks.session` passes alone, with on_desktop setting the budget | pre-merge |
| O2 Every other bare shell IPC call has the allowance, or is recorded as not needing it | the grep in step 1 for calls outside the four helpers prints nothing, or each line is recorded | pre-merge |
| O3 checks.session passes with a second VM check running beside it | `checks.session` built beside `checks.greetd`, two VMs at once | pre-merge |

## Steps

1. `tests/session.nix`: add `OMARCHY_SHELL_IPC_TIMEOUT=10s` to each helper's
   prefix:
   - `on_desktop` (928) and `as_user` (1171) use assignments before the
     command, so add `" OMARCHY_SHELL_IPC_TIMEOUT=10s"` to the assignment list;
   - `aim` (3174) and `desktop_user` (3893) use `export …;`, so add it to the
     export list.

   Add one comment line above `on_desktop` saying why: a loaded host answers
   late, and a call that changes state cannot be retried.

   Then verify:
   - O2: `grep -nE '(omarchy-shell|omarchy-menu) [a-z]' tests/session.nix`.
     Check that each hit sits inside a call to one of the four helpers, in a
     string passed to one, or in a comment or message. Record any hit that does
     not.
   - Break (§1): set the helpers' value to `0.01s`. `checks.session` must fail
     at its first IPC call with "omarchy-shell is not responding". Restore with
     `git checkout HEAD -- tests/session.nix`, then `git diff` to confirm the
     restore.
   - O1: `checks.session` alone exits 0.
   - O3: `checks.session` and `checks.greetd` built together
     (`--max-jobs 2`). For contrast, `main`'s `session` beside `greetd` too;
     record its result whatever it is.

   Deps: none
   Traps:
   - §5: evaluate the drvPath, check it, then build `'<drv>^*'`.
   - §6: VM runs need no busy self-hosted runner and no p620 system build, at
     most two VMs at once. O3 is exactly two.
   - §1: read *why* the break fails, not only that it does.
   - The helpers are inside a Nix `''` string, where only `${` interpolates.

   Skills: none
2. `tests/AGENTS.md`: append a short section saying a shell IPC call in a VM
   check goes through a helper that sets `OMARCHY_SHELL_IPC_TIMEOUT`. A
   guest-side timeout is a load limit (§6), and a state-changing call cannot be
   retried. Name #2264. Verify with `checks.why-pointers` and `nix fmt -- --ci`.

   Deps: 1
   Traps: append the section, never insert one in the middle (the numbering
   rule in CLAUDE.md applies to that file's references too).
   Skills: none

## Post-merge

1. None. The next PR or edge run that builds `checks.session` beside another VM
   is the field test.

## Tests

- `checks.session` alone → exit 0.
- `checks.session` with `checks.greetd` beside it → exit 0.
- `checks.session` with the budget at `0.01s` → exit 1, "omarchy-shell is not
  responding".
- `checks.why-pointers`, `nix fmt -- --ci`, statix, deadnix → clean.
- Every target `generated-checks.sh generated` prints, on main's pin, before
  the push.

## Rollback

Revert the commit. The helpers go back to the 2s default and nothing else
changes.

## Deviations

- Step 1: a fifth helper, `seed220_user` (line 709), runs `omarchy-shell notifications dismissKey`, which changes state, so it gets the same budget. The spec named four helpers.
- Step 1, O2: two calls stay off the helpers, at lines 3575 and 3607: `omarchy-shell lock status` inlined in an `export …;` string. They were first left on the 2s default as reads under a 20s retry, but `unlocked_cmd` (3607) is also run once more by a single `machine.succeed` (3624), with no retry (codex-diff r1 F1). Both now export `OMARCHY_SHELL_IPC_TIMEOUT=10s` inline, and tests/AGENTS.md's section says a read in a retry loop still gets the budget.

## Evidence

- 1: 637933f2, 48806bfa, e8338507 (tests/session.nix)
- 1 red: `nix build '<session drv>^*'` with every OMARCHY_SHELL_IPC_TIMEOUT=10s set to 0.01s (12 lines, all 12 in the derivation closure) → exit 1, `RequestedAssertionFailed: command su omarchy -c '… OMARCHY_SHELL_IPC_TIMEOUT=0.01s … omarchy-shell notifications dismissKey live-220-fresh' failed`, the first IPC call made through a helper
- 2: 3b82718d (tests/AGENTS.md); `nix build .#checks.x86_64-linux.why-pointers` → exit 0
- O1: `nix build '<session drv>^*'` alone at e8338507 → exit 0
- O2: a scan of every on_desktop, as_user and seed220_user argument found no shell IPC after a separator (two `logger -t omarchy-shell` tags only); the only calls outside the helpers are the two inline `lock status` reads, which export the budget themselves (Deviations)
- O3: `nix build '<session drv>^*' '<greetd drv>^*' --max-jobs 2` at e8338507 → exit 0; for contrast, main 0a6be59b's session beside greetd → exit 0 as well this time (the failure is load-dependent)
- the pre-push tier: all 232 targets `generated-checks.sh generated` prints, plus why-pointers, at e8338507 → exit 0; `nix fmt -- --ci` → exit 0

## Review triage

- codex-diff r1: 1 finding
- codex-diff r1 F1 tests/session.nix:3624 runs unlocked_cmd's `lock status` once more with machine.succeed, on the 2s default and with no retry, so the Deviations' exemption is wrong => fixed (tests/session.nix)
- agy-diff r1: not obtained (agent-mcp run c7270033 failed: reason `denied_actions`; agy's plan mode denied run_command, so it could not run git)
- agy-diff r2: 1 finding
- agy-diff r2 F1 seed220_user, on_desktop and as_user set the budget as a prefix, which a future compound cmd (&&, ;, |, $(...)) would not reach => fixed (tests/session.nix): a comment at on_desktop says to put shell IPC first; every current call already does (a scan of the three helpers' arguments found none after a separator). Switching them to export was rejected: it changes every call's environment, beyond the approved design
