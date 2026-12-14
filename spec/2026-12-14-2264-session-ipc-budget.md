---
status: approved
issue: 2264
intent: intent/2026-12-14-2264-session-ipc-budget.md
---

# Spec: checks.session's shell IPC allows a busy shell

## Design

Set the IPC budget once, in the helpers that run commands as the desktop
user, instead of call by call.

`tests/session.nix` reaches the shell through four helpers. Between them they
carry 77 bare `omarchy-shell` or `omarchy-menu` calls, including the two that
failed:

| Helper | Line | Prefix style |
|---|---|---|
| `on_desktop` | 928 | assignments before the command |
| `as_user` | 1171 | assignments before the command |
| `aim` | 3174 | `export …;` |
| `desktop_user` | 3893 | `export …;` |

Each helper gains `OMARCHY_SHELL_IPC_TIMEOUT=10s` among the variables it
already sets. `omarchy-menu` reaches the shell by exec'ing `omarchy-shell`
(`bin/omarchy-menu` lines 21-33), and `omarchy-shell` reads
`${OMARCHY_SHELL_IPC_TIMEOUT:-2s}` (lines 81, 108), so the variable covers both
commands. A call that sets its own budget keeps it, because its own assignment
comes after the helper's: the 10s and 30s calls at lines 1085, 1119, 3187,
3455, 3508 and 3631 stay as they are.

The choice of 10s is the file's own: the plugin-list calls use it, and
`tests/plugin.nix` exports 30s for every call it makes. The budget stays
finite, so a shell that never answers still fails a `succeed` within 10
seconds. A `machine.fail` on a refused verb (line 1258) still gets the
refusal as soon as the shell sends it; only a call with no answer waits
longer.

This answers the intent's open question in favour of a budget over a retry. A
retry sends the request again, and `dismiss`, `dismissAll`, `delegate` and
`activateKey` change state, so a second delivery is not a no-op.

O2 is met by construction: every call goes through one of the four helpers.
The plan adds a `grep` that lists any `omarchy-shell` or `omarchy-menu` call
outside them, and records the result.

## Alternatives rejected

- **A budget on each of the 77 calls.** It is 77 edits that each say the same
  thing, and the next call someone adds starts on 2s again.
- **Wrapping the two failing calls in `wait_until_succeeds`.** That re-sends a
  call that changes state (above), and leaves the other 75 calls exposed to the
  same race.
- **Raising the product's default.** 2s is upstream's choice for a person at a
  keyboard, and the race exists only in a loaded VM.

## Risks

- **A failure now takes longer to surface.** A shell that has died is reported
  after 10s per call instead of 2s. `checks.session` runs well inside its
  timeout, and a dead shell fails at its first call, so this adds about 10
  seconds to a failing run.
- **A late answer could hide a regression where the shell got slower.** A
  shell that slows from under 2s to 9s would still pass. No check measured
  that before: the 2s budget was never a performance assertion, and the
  calls that pass it under load were already at 10s.
- **Hosts: p620 only, for the proofs.** Nothing ships.

## Verification

- O1: `tests/session.nix:1156-1157` run through `on_desktop`, which now sets
  the budget. `checks.session` passes alone.
- O2: the `grep` for `omarchy-shell` and `omarchy-menu` calls outside the four
  helpers prints nothing, or each line it prints is recorded with its reason.
- O3: `checks.session` passes with a second VM check (`greetd`) building
  beside it, the condition that failed it twice on 2026-12-14. For contrast,
  `main`'s `session` is run beside the same check; its result is recorded,
  whatever it is, since the race does not fire every time.
- Break proof (§1): with the helper budget set to `0.01s`, `checks.session`
  fails at its first IPC call with "omarchy-shell is not responding". That
  shows the helpers' variable is the one the calls read, since a budget set
  anywhere else would leave the call untouched.
