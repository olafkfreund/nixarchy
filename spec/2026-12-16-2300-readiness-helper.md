---
status: approved
issue: 2300
intent: intent/2026-12-16-2300-readiness-helper.md
---

# Spec: VM checks wait on readiness through one helper with one time budget

## Design

### What session.nix does today (surveyed on the branch base)

| Wait | Count in `tests/session.nix` (4,248 lines) |
|---|---|
| `machine.sleep(N)` / `time.sleep(N)` | 43 calls |
| `wait_until_succeeds` | 82; with the in-guest budgets, 77 `timeout=` values in all (corrected after the plan review, which counted them; the first survey said 9) |
| `wait_until_fails` | 3 |
| local `def` helpers | 48. Several are hand-rolled polling loops around `time.sleep(1)` (lines 995-1097, 3369-3391, 3524, 3938-3951) |

The other VM checks hold about 60 more sleeps: `greetd.nix` 9, `vm-image.nix` 8,
`keyboard-boot.nix` 6, `install-iso-net.nix` 6, `coexist.nix` 5, and others.

The sleeps fall into three kinds:

1. **Absence waits**: give a regression time to show itself, then assert
   nothing happened (line 1302, "a regression would need a moment to start the
   unit"; line 3874). Only time can be waited on here. They stay, with a reason.
2. **Settling waits**: sleep, then act or read (line 703 `sleep(75)`, 1473
   `sleep(16)`, 1552 `sleep(20)`, 3642 "the shell's own debounced save"). These
   are the races. Each becomes a wait on the condition the following line
   needs.
3. **Hand-rolled polls**: `time.sleep` in a loop with its own deadline. These
   become the helper.

The driver's own `wait_until_succeeds` defaults to 900 s, so the calls without
`timeout=` are not the problem. Two things are. A timeout fails with only
"action timed out", which does not say what was being waited for or what the
guest last answered. And budgets *inside* the guest command
(`OMARCHY_SHELL_IPC_TIMEOUT=10s`, line 1089, and the two-second IPC budget of
#2264) do not scale with anything.

### The helper (O1)

A new `tests/readiness.py`, prepended to a check's `testScript` the way
`tests/vm-cleanup.py` (8 checks) and `tests/session-journal.py` already are:
`builtins.readFile ./readiness.py + …`. No driver patch and no Python package.

```python
READINESS_SCALE = 1  # replaced by Nix, see O2

def scaled(seconds):
    return seconds * READINESS_SCALE

def ready(machine, what, cmd, timeout=60, interval=1):
    """Run cmd in the guest until it exits 0. Return its output.
    On the deadline raise RequestedAssertionFailed:
      'not ready: <what> after <s>s (<tries> tries); last exit <rc>; last output: <tail>'
    """
```

- `what` is a short phrase in the reader's terms ("the menu's IPC answers",
  "fcitx5 owns the keyboard"). It is the first thing in the failure, so a
  starved guest and a real hang read differently: "last exit 124" (a timeout
  inside the guest) and "last exit 1, last output: inactive" say different
  things.
- `last output` is the last 400 characters of the final attempt's stdout and
  stderr. It never includes the environment: the helper runs only the given
  command, and a command that prints the environment is refused in review
  (the standing rule).
- The deadline is `scaled(timeout)`, and every call has one. There is no
  unbounded form, so a longer budget can never become a hang (intent
  constraint).
- `ready_absent(machine, what, cmd, hold)` is the counterpart for kind 1: the
  command must keep failing for `scaled(hold)` seconds. It is the one place a
  timed wait is the point, with its reason in its name.

`readiness.py` has its own selftest. `python3 tests/readiness.py selftest` runs
it against a fake `machine` whose `execute` returns a scripted sequence: it
succeeds on the third try, times out with `what`, the last exit and output in
the message, and honours the scale. A cheap runCommand check,
`checks.readiness`, runs that test, so the helper is proven without booting a
VM.

### One scale factor (O2)

The test driver runs inside the Nix sandbox, so an environment variable set on
the host does not reach it. The factor is therefore a Nix value:
`readinessScale = 1;` in `tests/lib.nix`. Each check that prepends
`readiness.py` substitutes it into `READINESS_SCALE`
(`builtins.replaceStrings`). In-guest budgets use it too:
`f"OMARCHY_SHELL_IPC_TIMEOUT={scaled(10)}s"`. Raising it is a one-line change
in one file, and it rebuilds every VM check that uses the helper. That is the
honest cost, because the timings are part of what the check runs.

### Migration order for session.nix (O3)

One commit per group, so a failure points at a group:

1. Prepend `readiness.py`. Move all 77 `timeout=` values to `ready()` or
   `scaled()`. This changes no behaviour at scale 1.
2. Replace the hand-rolled polls (kind 3) with `ready()`: lines 995-1097
   (menu IPC), 3369-3391 (`shot_series`, sampled at an interval, which keeps
   its sleep with a `# why:` because it measures change over time), 3524
   (`owe_wait`), and 3938-3951 (typing).
3. Convert the settling sleeps (kind 2) to `ready()` on the condition the next
   line needs. Start with the largest (703 `sleep(75)`, 1552 `sleep(20)`, 1473
   `sleep(16)`). Each conversion names its condition. Where none exists, the
   sleep stays with `# why:`.
4. Mark each remaining sleep (kind 1) `# why: <reason>`, or move it to
   `ready_absent()`.
5. Route in-guest budgets (`*_TIMEOUT=`, `timeout N` inside commands) through
   `scaled()`.

The other VM checks move later, as the intent says. The check below holds
their counts so they cannot grow meanwhile.

### The check refusing new bare sleeps (O4)

`checks.sleep-reasons`, a runCommand with `python3 -I` over `tests/*.nix` and
`tests/*.py`:

- It matches `\bsleep\(` in Python (`machine.sleep(`, `time.sleep(`).
- A match is fine when the same line or the line above carries `# why:`.
- **Telling new from existing:** `data/sleep-allowance.nix` maps file → count
  of bare sleeps (`"greetd.nix" = 9;` …). `session.nix` and `readiness.py` get
  0. A file over its count fails and names the bare lines. A file under its
  count also fails, and says to lower the number. Without that, the allowance
  is a hand list that fails open (§4). A file absent from the map is allowed 0.
- Shell `sleep N` inside guest command strings is out of scope. Only Python
  waits are scanned, as O4 asks.

## Alternatives rejected

- **Patching the NixOS test driver** (a scaled default timeout, a richer
  `wait_until_succeeds` message). It touches every test, ours and nixpkgs', and
  is carried across every nixpkgs bump. A prepended file follows the existing
  repo pattern.
- **A runtime scale** (read the host's load, or time the first boot and scale
  by it). The sandbox hides the host. A measured scale makes a slow run pass
  silently and a fast run fail, which is a flake that cannot be reproduced.
- **A higher global timeout** with no helper. It leaves the failure message
  empty, and it is the "extend every timeout" fix the review argued against.
- **A baseline file of line numbers** for O4. Every edit above a sleep moves
  the numbers. Counts per file survive edits and still go down only on purpose.
- **Migrating every VM check now.** The intent scopes session.nix first; the
  allowance file holds the rest steady.

## Risks

- **A converted wait that waits on the wrong condition** passes where the old
  sleep did, and races later. Each conversion's condition is named in the code
  and in the plan step, and reviewed.
- **A check that stopped catching its bug** (§1). Where a moved wait guards a
  documented regression (#1876 keyboard device, #2171 keyring handover, #2264
  IPC budget), its red proof is re-run after the move.
- **VM runs cost the slots §6 governs.** Each migration group needs one green
  `session` run, under the VM tier's gate (no busy self-hosted runner).
- **`readinessScale` > 1 rebuilds every helper-using VM check.** That is
  expected, and it is why it lives in one place.

## Verification

- O1: `checks.readiness` (the selftest) is green. Red with the deadline check
  removed: the fake machine that never succeeds makes it fail ("ready() did not
  raise"). In a booted run, a deliberately wrong condition fails `session`
  with "not ready: <what> … last output: …" rather than "action timed out".
- O2: `nix eval` shows `READINESS_SCALE = 2` in `session`'s test script after
  `tests/lib.nix` is set to 2 (then restored), and `grep` finds no literal
  `timeout=` or in-guest `*_TIMEOUT=` left in `session.nix` outside `scaled()`.
- O3: `checks.session` is green on both pins after each group (§8, the
  main-pin tree). For each wait that guards #1876, #2171 or #2264, its break is
  reapplied and `session` fails at that wait with the helper's message.
- O4: `checks.sleep-reasons` is green. Red when a bare `machine.sleep(3)` is
  added to `session.nix` (names the line). Red when `greetd.nix`'s allowance is
  left at 9 after one of its sleeps gains `# why:` (says to lower it).

## Owner questions

None. Rolling the helper out to the other VM checks is a later task, as the
intent says.
