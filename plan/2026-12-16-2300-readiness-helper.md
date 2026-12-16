---
status: approved
issue: 2300
spec: spec/2026-12-16-2300-readiness-helper.md
tiers:
  1: "standard — new logic (a deadline loop, failure message, scale) in tests/readiness.py, with a selftest run by a new cheap check"
  2: "standard — wires the helper and the scale into session.nix and routes all 77 timeout= lines through scaled() or ready(); regression check is checks.session on both pins"
  3: "standard — replaces four hand-rolled polling loops with ready(); regression check is checks.session"
  4: "standard — converts settling sleeps to named readiness conditions; regression check is checks.session"
  5: "standard — marks or converts the remaining absence sleeps; regression check is checks.session"
  6: "standard — routes in-guest budgets through scaled(); regression check is checks.session plus #2264's isolated red run"
  7: "standard — a new scanning check with an allowance file that fails both ways"
  8: "light — documentation in tests/AGENTS.md with existing checks"
reviewers:
  - "codex (plan) — agent-team plan review; seven standard steps change how the largest VM check waits"
  - "codex (diff) — agent-team diff review by a fresh run, given only this plan, git diff and the reviewer contract"
files:
  - plan/2026-12-16-2300-readiness-helper.md
  - tests/readiness.py          # new: ready(), ready_absent(), scaled(), selftest
  - tests/readiness-check.nix   # new: checks.readiness
  - tests/lib.nix               # readinessScale
  - tests/session.nix           # prepend, then the five migration groups
  - tests/sleep-reasons.nix     # new: checks.sleep-reasons
  - data/sleep-allowance.nix    # new: per-file bare-sleep counts
  - flake.nix                   # register readiness and sleep-reasons
  - tests/AGENTS.md             # the helper and the sleep rule, where check writers look
dependencies: []
---

# Plan: VM checks wait on readiness through one helper with one time budget

The approved decisions, carried over from the spec:

- **What `tests/session.nix` does today** (4,248 lines on the branch base):
  43 `machine.sleep`/`time.sleep` calls; 82 `wait_until_succeeds`; 3
  `wait_until_fails`; 48 local helpers, several hand-rolled polls around
  `time.sleep(1)` (lines 995-1097, 3369-3391, 3524, 3938-3951). **77 lines
  carry `timeout=`** (`grep -c 'timeout=' tests/session.nix`), not the 9 the
  spec counted (it counted only `wait_until_succeeds(… timeout=)` on one
  line): about 60 are wait timeouts (`wait_until_succeeds`/`wait_until_fails`,
  most wrapping `as_user`, `desktop_user`, `live_mentions` and
  `on_desktop`, 15-120 s, e.g. 2442's 120 s, 2788's 120 s, 2877's 15 s), and
  the rest are single-execution budgets (`succeed(…, timeout=300)` at 2954, a
  4 s probe at 4212). **Rule:** every wait timeout becomes `timeout=scaled(N)`
  or a `ready()`; every single-execution budget becomes `scaled(N)` and is
  never turned into a retry. Step 2 prints the inventory
  (`grep -n 'timeout=' tests/session.nix`) into the plan's Evidence before
  the edit and after it, and the after-list must show every line through
  `scaled(`. **Scope exception:** `tests/session-journal.py:8`'s
  `timeout=30` stays literal: the file is also prepended by
  `tests/session-journal-race.nix`, and it moves with the other checks' later
  task. The other VM checks hold about 60 more sleeps
  (`greetd.nix` 9, `vm-image.nix` 8, `keyboard-boot.nix` 6,
  `install-iso-net.nix` 6, `coexist.nix` 5, others). They move in a later
  task; this one holds their counts.
- **Three kinds of sleep.** (1) *Absence waits* — give a regression time to
  show, then assert nothing happened: only time can be waited on; they stay,
  with a reason, or become `ready_absent()`. (2) *Settling waits* — sleep
  then act: each becomes a wait on the condition the next line needs, or,
  where the elapsed time is itself the thing under test, stays a reasoned
  hold. (3) *Hand-rolled polls*: these become the helper.
- **Every sleep in `session.nix`, classified** (line on the branch base →
  what it becomes; `# why:` means the sleep stays with that reason, its
  budget through `scaled()` where it has one):

  | Lines | Kind | Becomes |
  |---|---|---|
  | 680, 995, 1020, 1033, 1060, 1097, 3195, 3438, 3500, 3530 (`owe_wait`), 3546, 3566, 3602, 3620, 3639 | poll on a guest command's result | `ready(machine, what, cmd, timeout)`; the condition is the loop's own `if` |
  | 1073, 2873 | poll for something to go away | `ready()` on the negated command |
  | 810 (inside the 120 s deadline loop at 791) | poll for the polkit agent's registration | `ready()`; the loop's 120 s becomes its `timeout` |
  | 3938, 3951 | typing focus and typed text | `ready()`; #2290's key logging around them stays as it is |
  | 660, 3152, 3660 | screenshot retries (a host-side observation) | loop kept, deadline through `scaled()`, `# why: screenshots are observed on the host` |
  | 3308-3314, 3362, 3379 (`shot_series`) | host-side predicate polls and interval sampling | loop kept, deadline through `scaled()`, `# why:` naming the sampled thing |
  | 3810-3816 | journal-length stabilisation (compares successive observations) | loop kept, `settle_deadline` through `scaled()`, `# why: compares two successive reads` |
  | 3613 | repeated `shift` to wake the lock screen (a safe, repeatable action) | loop kept, `# why: one key press per attempt` |
  | 703 | the shell supervisor's one-minute budget must elapse | hold kept: `machine.sleep(75)` with `# why:` (elapsed time is the point; never scaled below 1) |
  | 1473 | a drained row's 12 s expiry | hold then one probe, as today: `activateKey` closes a live row, so polling it would pass with expiry broken |
  | 1552 | the 30 s hold counted from the hand-over | hold then one probe, as today: an early success would lose "still works after 20 s" |
  | 1496 | the lease lapses (time is the point) | hold kept, `# why:` |
  | 1494, 1302, 2863 | absence after an action (no popup lands; no rebuild starts; the client does not crash) | `ready_absent(machine, what, cmd, hold)` with the old sleep as `hold`: 1494 on `live_mentions("lapse-133")`, 1302 on `nixarchy-rebuild-state` not idle, 2863 on `pgrep` failing |
  | 1624 | the count stays at 6 | `ready_absent()` on the count differing from 6, hold 2 |
  | 851, 3642, 3672, 3700, 3874, 4157, 4164 | settling with no observable condition (dialog draw, the shell's debounced save, theme set, restored file read, the Tailscale fallback's async errors, polkit's async rule reload) | sleep kept with the reason already in its comment as `# why:` |

  A line whose kind turns out wrong when it is edited is a deviation,
  recorded under `## Deviations` with its new condition before the commit.
- **The driver's default `wait_until_succeeds` timeout is 900 s**, so
  missing `timeout=` is not the problem. The problems are the bare
  "action timed out" message and in-guest budgets that scale with nothing
  (`OMARCHY_SHELL_IPC_TIMEOUT=10s` at line 1089; #2264's two-second budget).
- **The helper** is a new `tests/readiness.py`, prepended to a check's
  `testScript` with `builtins.readFile ./readiness.py + …`, exactly as
  `tests/session-journal.py` is today (`tests/session.nix:343`). No driver
  patch, no Python package.
  - `READINESS_SCALE = 1` (replaced by Nix); `scaled(s) = s * READINESS_SCALE`.
  - Time comes from module-level `_now = time.monotonic` and
    `_sleep = time.sleep`, so the selftest can replace both with a fake clock.
  - `ready(machine, what, cmd, timeout=60, interval=1)` runs `cmd` until it
    exits 0 and returns its output. Each try is
    `machine.execute(cmd, timeout=<remaining budget, at least 1 s>)`, so one
    guest command that never returns cannot outlive the deadline (step 1
    confirms the driver's `execute` takes `timeout`). At `scaled(timeout)` it
    raises
    `RequestedAssertionFailed('not ready: <what> after <s>s (<tries> tries); last exit <rc>; last output: <tail>')`.
    `what` is a reader's phrase; `<tail>` is the last 400 characters of the
    final try's stdout and stderr. Every call has a deadline; there is no
    unbounded form.
  - `ready_absent(machine, what, cmd, hold)`: `cmd` must keep failing for
    `scaled(hold)` seconds — the one place a timed wait is the point.
  - It never prints the environment: it runs only the given command, and a
    command that prints the environment is refused in review.
  - `python3 tests/readiness.py selftest` runs against a fake machine and a
    fake clock: each `execute` advances the clock by its interval and records
    the `timeout` it was given; the fake raises "polled past the deadline"
    after 1,000 calls, so a broken deadline fails the selftest instead of
    hanging it. Cases: succeeds on the third try; never succeeds → raises
    with `what`, last exit and output; scale 2 doubles the budget; every
    `timeout` passed to `execute` fits the remaining budget;
    `ready_absent()` where the command keeps failing → returns;
    `ready_absent()` where the command succeeds midway through the hold →
    raises (an implementation that always reports absence goes red).
- **One scale factor** is a Nix value, `readinessScale = 1;` in
  `tests/lib.nix`, because the sandbox hides host environment variables.
  Each check that prepends the helper substitutes it into `READINESS_SCALE`
  with `builtins.replaceStrings`. In-guest budgets use it:
  `f"OMARCHY_SHELL_IPC_TIMEOUT={scaled(10)}s"`. Raising it is one line and
  rebuilds every helper-using VM check — the honest cost.
- **Migration order**, one commit per group so a failure points at a group:
  wire and timeouts; polls; settling sleeps; absence sleeps; in-guest budgets.
- **`checks.sleep-reasons`**: `python3 -I` over `tests/*.nix` and
  `tests/*.py`, matching `\bsleep\(`. A match is fine when the same line or
  the line above has `# why:`. `data/sleep-allowance.nix` maps file → count of
  bare sleeps; `session.nix` and `readiness.py` get 0; an absent file gets 0.
  Over the count fails and names the bare lines; *under* the count also fails
  and says to lower the number (otherwise the allowance fails open, §4). Shell
  `sleep N` inside guest command strings is out of scope.
- **Rejected:** patching the NixOS test driver (carried across every nixpkgs
  bump); a runtime or measured scale (unreproducible flakes); a higher global
  timeout (leaves the message empty); a baseline of line numbers (every edit
  moves them); migrating every VM check now (out of the intent's scope).
- **Regression red proofs.** Of the three regressions the intent names,
  only #2264 (the shell IPC budget, `session.nix:709` and `:930`) has a wait
  in `session.nix`. #1876's wait is in `keyboard-boot.nix` and #2171's in
  `greetd.nix`; neither file is migrated here, so their checks and red
  proofs are untouched by this plan.
- **#2264's red proof is isolated and deterministic.** It does not lower the
  global scale (that would fail some other converted wait first). It sets
  only the IPC budget in `on_desktop` (line 930's helper) to `0.05s`, far
  below the shell's answer time on an idle host, so the first state-changing
  shell IPC call through `on_desktop` times out without any host load. The
  red run must fail at that call, with the shell's IPC timeout in the log,
  and the call must have run once (no retry: `on_desktop` callers use
  `machine.succeed`, which does not repeat). If the shell does answer within
  0.05 s at idle, the step records that and the red proof is owed, not
  claimed (§1).

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 one helper waits for a named condition with a deadline and reports the condition and the last state | `checks.readiness` green, red with the deadline check removed; a booted `session` run with a deliberately wrong condition fails with `not ready: <what> … last output:` | pre-merge |
| O2 every time budget in the VM checks derives from one scale factor | `nix eval` of `session`'s test script shows `READINESS_SCALE = 2` with `tests/lib.nix` at 2 (then restored); `grep` finds no literal `timeout=` or in-guest `*_TIMEOUT=` in `session.nix` outside `scaled()` | pre-merge |
| O3 session.nix's waits use the helper; its bare sleeps are readiness waits or carry a reason | `checks.session` green after each group (steps 2-6), on quattro and in the main-pin tree; #2264's isolated red run in step 6 fails at the first state-changing `on_desktop` call | pre-merge |
| O4 a cheap check refuses a new bare sleep | `checks.sleep-reasons` green; red when a bare `machine.sleep(3)` is added to `session.nix`; red when `greetd.nix`'s allowance stays at 9 after one sleep gains `# why:` | pre-merge |

## Steps

1. `tests/readiness.py` (new) and `tests/readiness-check.nix` (new),
   registered in `flake.nix` as `checks.readiness`: the helper and selftest
   above; the check is a `runCommand` running
   `python3 -I ${./readiness.py} selftest`.
   → verify by
   `flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.readiness --print-build-logs`
   green; red 1: remove the deadline comparison, `git diff` confirms, the
   selftest fails with the fake's "polled past the deadline" (it cannot
   hang); red 2: drop the `timeout=` passed to `execute`, the
   "fits the remaining budget" case fails; red 3: make `ready_absent()`
   return without polling, the "succeeds midway" case fails; restore each
   with `git checkout HEAD -- tests/readiness.py`. Also confirm the driver's
   `Machine.execute` signature takes `timeout`
   (`grep -n 'def execute' $(nix eval --raw nixpkgs#nixosTests.login.driver)/…`
   or the nixpkgs source of `test-driver/src/test_driver/machine.py`).
   Deps: none
   Traps: §1 a break that stays green may never have applied — check
   `git diff`; §5 `git add` the new files before evaluating; the module the
   driver runs is Python inside a Nix string, so the selftest must import
   nothing the driver lacks.
   Skills: none

2. `tests/lib.nix` and `tests/session.nix:341-344`: add `readinessScale = 1;`
   to `tests/lib.nix`; prepend
   `builtins.replaceStrings [ "READINESS_SCALE = 1" ] [ "READINESS_SCALE = ${toString readinessScale}" ] (builtins.readFile ./readiness.py)`
   before `session-journal.py`. `session.nix` does not import `tests/lib.nix`
   today: add `inherit (import ./lib.nix { }) readinessScale;` to its `let`
   (`lib.nix` takes `inputs ? null`, so `{ }` is enough).
   Move every `timeout=` in `session.nix` (77 lines; the inventory rule
   above) to `ready()` (with a `what`) or `scaled(N)`, recording the before
   and after `grep -n 'timeout=' tests/session.nix` in Evidence. No behaviour
   change at scale 1.
   → verify by `nix eval --raw .#checks.x86_64-linux.session.drvPath` once,
   visibly, then `nix build '<drv>^*'` (§5: a background build's evaluation
   is not pinned), under the §6 VM tier: no busy self-hosted runner
   (`gh api repos/olafkfreund/nixarchy/actions/runners -q '[.runners[]|select(.busy)]|length'`
   prints `0`, an API failure counts as busy) and no p620 system build
   (`pgrep -fc '^(nix build|nh os build|nixos-rebuild).*p620'` prints `0`).
   **Each migration group (steps 2-6) is complete only with two green
   `session` runs: on quattro and in the main-pin scratch tree** (§8: copy
   both pin lines from `origin/main`'s `flake.nix`, `nix flake update
   omarchy`, commit there, never push).
   Also run the O2 eval with `readinessScale = 2`, then restore it.
   Deps: 1
   Traps: §5 nixfmt and the nixpkgs-fmt hook — run `nix fmt`, read
   `git diff --stat`; `''${` inside `''` strings; §6 at most two local VM
   checks, and never `pkill` by name; commit before a long build (#2270).
   Skills: nix-language

3. `tests/session.nix`, the polls and loops of the classification table:
   the guest-command polls become `ready()` (680, 791-810, 995-1097, 1073,
   2873, 3195, 3438, 3500, 3530, 3546, 3566, 3602, 3620, 3639, 3938, 3951);
   the host-side loops (660, 3152, 3660, 3308-3314, 3362, 3379, 3613,
   3810-3816) keep their loop with their deadline through `scaled()` and a
   `# why:` on the sleep. A `# why:` never stands in for a private deadline:
   every loop's deadline or attempt count is either the helper's or
   `scaled()`.
   → verify by `checks.session` green under the VM gate, on both pins (as step 2); plus a
   red run: change one converted condition to one that never holds, build,
   and confirm the failure reads `not ready: <what> … last output:` (O1's
   booted proof); restore with `git checkout HEAD -- tests/session.nix`.
   Deps: 2
   Traps: §1 read *why* it failed, not just the status; §5 commit a baseline
   before the red loop so there is something to check out of; the typing
   block is #2290's evidence code — keep its key logging intact.
   Skills: nix-language

4. `tests/session.nix`, the settling rows of the classification table: 703,
   1473, 1496 and 1552 stay holds (1473 and 1552 keep their single probe
   after the hold) and gain `# why:` from their existing comments; 851,
   3642, 3672, 3700, 3874, 4157 and 4164 gain `# why:` from theirs. No
   settling sleep is converted to a poll in this plan: none has a
   non-mutating observation of the thing its next line needs.
   → verify by `checks.session` green under the VM gate, on quattro and in
   the main-pin scratch tree.
   Deps: 3
   Traps: 1473's `activateKey` closes a live row and 1552's assertion is
   about elapsed time — polling either would manufacture the result (§1);
   703's minute is the shell supervisor's own budget, so it is never scaled
   below 1.
   Skills: nix-language

5. `tests/session.nix`, the absence rows of the classification table: 1302,
   1494, 1624 and 2863 become `ready_absent(machine, what, cmd, hold)` with
   the commands named there. After this step `session.nix` has no bare sleep.
   → verify by `checks.session` green under the VM gate, on both pins, and
   `grep -nE '\bsleep\(' tests/session.nix` shows each match with `# why:` on
   its line or the line above.
   Deps: 4
   Traps: an absence wait that becomes a positive wait would stop proving the
   absence (§1, the property not the arrangement).
   Skills: nix-language

6. `tests/session.nix:709, 930, 1089` and every in-guest `*_TIMEOUT=` and
   `timeout N` inside a command: route through `scaled()`, e.g.
   `f"OMARCHY_SHELL_IPC_TIMEOUT={scaled(10)}s"`.
   → verify by `checks.session` green under the VM gate, on both pins; O2's
   grep finds no literal in-guest budget left; then #2264's red proof as
   decided above: only `on_desktop`'s budget set to `0.05s` (`git diff`
   shows that one change), build `session`, and it must fail at the first
   state-changing `on_desktop` call with the shell's IPC timeout; restore
   with `git checkout HEAD -- tests/session.nix`.
   Deps: 5
   Traps: a non-integer scale must still produce a valid duration string for
   the guest (`f"{scaled(10):g}s"`); §1 read why it failed — a failure at any
   other line is not the red proof; a pass means the proof is owed, not
   claimed.
   Skills: nix-language

7. `tests/sleep-reasons.nix` (new), `data/sleep-allowance.nix` (new),
   `flake.nix`: `checks.sleep-reasons` as specified above. The allowance file
   is generated once from the current tree (each file's bare-sleep count) and
   then held by the check in both directions.
   → verify by
   `flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.sleep-reasons --print-build-logs`
   green; red 1: add a bare `machine.sleep(3)` to `session.nix`, `git diff`
   confirms, the check names the line; red 2: add `# why: x` to one
   `greetd.nix` sleep, the check says to lower its allowance from 9.
   Deps: 5
   Traps: §4 a hand list fails open — hence the both-ways rule; `find` does
   not follow `result` (use `find -L` if scanning a build output); python as
   `python3 -I`.
   Skills: none

8. `tests/AGENTS.md`: a short section on waiting in VM checks: use `ready()`,
   never a bare sleep; the `# why:` rule and the allowance file; the scale in
   `tests/lib.nix` and its rebuild cost.
   → verify by `flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.contribute-skill`
   green, and the section's three statements are present:
   `grep -c 'ready(' tests/AGENTS.md`, `grep -c 'sleep-allowance' tests/AGENTS.md`
   and `grep -c 'readinessScale' tests/AGENTS.md` each print at least 1
   (each was 0 before this step).
   Deps: 7
   Traps: if #2302's register split has merged first, the section goes where
   that split puts test-writing lessons, inside its 22,000-byte cap.
   Skills: none

## Post-merge

1. Watch the next five `install`/`session` CI runs on `main` for a
   `not ready:` failure; read each one's `what` and last output before any
   re-run (§10: no retry-until-green).

## Tests

- Cheap tier under the lock: `readiness`, `sleep-reasons`,
  `contribute-skill`, `options-shards`, and every target
  `.github/scripts/generated-checks.sh generated` prints that this reaches.
- VM tier: `session` twice per migration group (steps 2-6), on quattro and
  in the main-pin tree, plus step 3's wrong-condition run and step 6's
  #2264 red run; at most two local VM checks at once.
- `nix fmt -- --ci`, statix, deadnix, `checks.grep-q-pipefail`.

## Rollback

Revert the merge commit; the groups are separate commits, so one group can be
reverted alone if it introduced a race. The helper and the check are new files
and leave no state behind.

## Deviations

- Step 1, red 3: the planned break (`ready_absent()` returning at once) fails
  the "keeps failing → returns" case first, not "succeeds midway". A second
  break (wait out the hold without polling) fails "succeeds midway" alone, so
  both are recorded. The red runs call the selftest directly, the same
  command `checks.readiness` runs.
- Step 1: `checks.readiness` is an explicit entry in `flake.nix` beside
  `text-size-managed`, not in `uniformChecks`, because uniform names map to
  `tests/<name>.nix` and the file is `tests/readiness-check.nix`.
- Step 2: the branch carries `main`'s tag pin (`omarchyVersion = "4.6.1"`),
  so the branch itself is the main-pin run, and the second tree is the
  quattro one: `git worktree add --detach` at `origin/edge`, this task's
  staged diff applied (`git apply -3`, clean), a scratch commit never pushed.
- Step 2: edge's `tests/session.nix` has one `timeout=` that `main` lacks
  (`timeout=90` at its line 4334). It stays literal in the quattro scratch
  tree; edge's next merge of `main` has to route it through `scaled(`.
- Step 2: `tests/readiness.py` binds `_Failed` once with a type annotation
  and overwrites it from the driver import, instead of a `try`/`except` that
  binds it to two classes, because session's test script is type-checked by
  the driver. The selftest and `checks.readiness` pass on the new form; the
  old form was not put through the type checker on its own.
- Step 2: the driver type-checks the whole prepended file, the selftest's
  fake machine included. The first `session` runs on both pins failed there,
  before any VM booted: `missing-union-attribute: total_seconds … on None`
  at the fake's `execute(self, cmd, timeout=None)`. The fake's `timeout` is
  now a required `datetime.timedelta` (one line); `ready()` always passes it.
- Step 2: `tests/session.nix` bound its own `scaled` (the zoom-and-scale
  block, then line 3327) to a tuple, so every `timeout=scaled(…)` after it
  raised `TypeError: 'tuple' object is not callable`. That stopped both pins'
  runs at about 391 s, past every earlier `scaled()` use. The local is now
  `rescaled` (three lines). The driver's type checker accepted the
  rebinding, so only a booted run could see it. Later steps that prepend
  `readiness.py` elsewhere need a search for `scaled`, `ready` and
  `ready_absent` bound as names in that script. On 2026-12-16 nothing under
  `tests/` other than this line bound one of them.
- Step 3, 2873: the screensaver loop sends one Esc per attempt (a key sent
  before the overlay has focus is lost), which `ready()` cannot do, so it is
  a kept loop like 3613: `range(scaled(5))` and a `# why:`.
- Step 3, 3379 (`shot_series`): it has no deadline. Its count and interval
  are the span the video's colour is sampled over, which is what the check
  measures, so neither is scaled; the sleep has a `# why:`.
- Step 3, 680 and 3620: each poll sits inside an attempt loop that retypes
  the password. The poll is a `ready()` inside `try`/`except
  AssertionError` (`RequestedAssertionFailed` subclasses it) that goes on to
  the next attempt, and 3613's attempt count is `scaled(4)`.
- Step 3, 791-810: one `ready()` succeeds on either log line, and the
  "not registered" refusal still raises at once. The per-pid "watching"
  print became one print of the pid that answered.
- Step 3: the asserts after each converted poll were its timeout branch, so
  they went and their wording moved into `what`. Asserts on anything outside
  the poll's own condition stay (`render_alive` after 3500, the background
  plugin after 3438). `aim()` is split into `aim_cmd()` and `aim()` so a
  command can go to `ready()`. `aim_ready()` and `owe_wait()` put the reply
  in the last output, `border_size_is()` replaces `border_size()`, and
  `owe_status()` and two `import time` lines became unused and went (the
  driver's lint failed on the imports).
- Step 3: the red run is restored from a saved copy, not with
  `git checkout HEAD -- tests/session.nix`, because HEAD is step 2 and would
  drop step 3. The break was never staged: the flake reads a tracked file
  from the working tree.
- Step 3, 3639: a loop counted in tries ran longer than its sleeps add up
  to, by the time each try took, while `ready()` counts wall time. This poll
  waits for a parked renderer to go cold, which takes a minute by design: the
  old 30 tries took about 69 s and passed, and `ready()` at 60 s failed at
  417 s (`render_alive: true`; owed parked it at guest time 359 s). It now
  has `timeout=90` with that reason. The other converted polls wait for a
  state that arrives promptly, so wall time against tries only shortens
  how long they take to fail.
- Step 2 rewrote four allowlisted `grep -q` lines in `tests/session.nix` (`timeout=N` to `timeout=scaled(N)`), and `tests/grep-q-allowlist.txt` keys entries by line text, so `checks.grep-q-pipefail` failed with four NEW and four STALE entries from step 2's commit on. Found at step 3; the four entries now carry the new text with their reasons unchanged. `tests/grep-q-allowlist.txt` is outside the plan's `files:`.
- Step 5, 1494: `ready_absent()` scales its hold, and that hold has to end
  inside the 8 s lease taken just before it. At scale 3 a 9 s hold would
  outlast the lease, and the popup would appear for the right reason. The
  lease is now `delegate scaled(8000)`. The wait for the popup afterwards is
  already `scaled(30)`.
- Step 5: each `ready_absent()` command succeeds only when its state was
  read and is the regression (`out=$(…) && ! grep -q idle`,
  `n=$(…) && test "$n" != 6`). A failed read counts as still absent, so the
  positive line after each hold stays to prove the state was readable
  (1302's `grep -q idle`, 1624's count assert, 2863's `pgrep`; 1494's popup
  wait follows). An extra booted red, not in the plan, proves a probe sees
  the real state.
- Step 6: O2's grep still lists `timeout=` arguments to `ready()`,
  `aim_ready()` and `owe_wait()` (and the last two's defaults). `ready()`
  scales them itself, so they already derive from the scale. The grep
  finds no in-guest `*_TIMEOUT=N`, no `timeout N` command, and no driver
  `timeout=N` outside `scaled()`.
- Step 6, #2264's red proof: the first state-changing `on_desktop` call is
  `omarchy-menu summon install` inside `wait_until_succeeds` (#1203's
  retry), not a single `machine.succeed`. So it runs until its 60 s
  budget, failing each time with the shell's own message, `cannot resolve
  the running Omarchy shell`. That message is `omarchy-shell`'s session
  lookup under `timeout "$ipc_timeout"` (`pkgs/omarchy/default.nix`, the
  `ipcNew` block). The restore uses a saved copy, because
  `git checkout HEAD` would drop step 6.
- Step 7: `tests/readiness.py` held one match, its selftest's fake
  `def sleep(s):`, which is not a wait. The spec gives the file 0, so that
  line now carries `# why: the fake clock's sleep, not a wait`, and the
  selftest still holds.
- Step 7: the check also fails on an allowance row for a file not in
  `tests/`, and refuses when it finds fewer than 50 files, so a scan of
  nothing cannot pass. Only top-level `tests/*.nix` and `tests/*.py` are
  read, as specified.

- Step 8: #2302 split the registers after this branch was cut, so `tests/AGENTS.md` gets one bullet under "Working here" (naming `ready()`, `sleep-allowance` and `readinessScale`, so the step's greps hold) and the full section, "Waiting in a VM check", is appended to `docs/internals/tests/writing-checks.md`. The coordinator merged `origin/main` first (6fa1d939).

- Codex diff review r1 found the helper's timing semantics wrong in three places, and two scaling mistakes in session.nix; all five fixed after step 8:
  `ready()` slept a full interval past a nearly spent budget and raised early (now it sleeps only the time left and raises
  only after the deadline); `ready_absent()` returned up to an interval before its hold ended and counted a guest
  `timeout` (124) as absence (now its last probe runs at or after the hold, and 124 raises); `range(scaled(N))` took a
  float at a non-integer scale (now `math.ceil`, with `import math` in readiness.py); and step 5's `scaled(8000)` lease
  passed the patch's 10 s cap (`Math.min(ms, 10000)`), so the lease is 8000 unscaled and its hold uses the new
  `ready_absent(..., scale=False)`. Four selftest cases were added; the old helpers fail them.

## Evidence

- 1: tests/readiness.py
- 1: tests/readiness-check.nix
- 1: `flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.readiness .#checks.x86_64-linux.test-registration --print-build-logs` → rc 0, "readiness selftest: all cases hold", "test registration: 262 imports, 266 files, 4 exempt"
- 1: `grep -n 'def execute' -A6 nixos/lib/test-driver/src/test_driver/machine/__init__.py` (the flake's nixpkgs) → `timeout: Duration | None = dt.timedelta(minutes=15)`; a bare number warns, so the helper passes a timedelta
- 1 red: `python3 -I tests/readiness.py selftest` with the deadline comparison replaced by `if False:` (git diff: 1 line) → "RuntimeError: polled past the deadline"
- 1 red: `python3 -I tests/readiness.py selftest` with execute given a fixed 900 s timeout (git diff: 1 line) → "AssertionError: (0.0, 900.0)"
- 1 red: `python3 -I tests/readiness.py selftest` with ready_absent() returning at once (git diff: 1 line) → "AssertionError: 0.0"
- 1 red: `python3 -I tests/readiness.py selftest` with ready_absent() sleeping out the hold without polling (git diff: 2 lines) → "ready_absent missed a success midway"
- 1: `cmp` against the saved copy after each red, `nix eval --raw .#checks.x86_64-linux.readiness.drvPath` → the built xdmdiblm…-nixarchy-readiness.drv, output valid; `nix fmt -- --ci` → 0
- 2: tests/lib.nix (`readinessScale = 1;`), tests/session.nix, tests/readiness.py
- 2 before: `grep -n 'timeout=' tests/session.nix` → 77 lines, every one a literal (`timeout=30` ×40, `=60` ×27, `=90` ×2, `=4` ×2, `=120` ×2, `=45`, `=300`, `=20`, `=15`); none inside a longer word or flag
- 2 after: `grep -n 'timeout=' tests/session.nix` → 77 lines, `grep -vc 'timeout=scaled('` → 0, `grep -cE 'timeout=[0-9]'` → 0. Every value became `scaled(N)` with the same N (each is a single-execution or driver-wait budget; retries are steps 3-6)
- 2: the evaluated test-script derivation (`dhzpbyi4…-test-script.drv`) carries `READINESS_SCALE = 1`, `def ready(` and 77 `timeout=scaled(`
- 2 O2: `readinessScale = 2` → `nix eval` gives a different drv (`igzvagd1…`) whose test script reads `READINESS_SCALE = 2`; restored from a saved copy, `git diff --quiet tests/lib.nix`, drv back to `j7r4g9ig…`
- 2: `flock … nix build .#checks.x86_64-linux.readiness .#checks.x86_64-linux.test-registration` → rc 0, "readiness selftest: all cases hold", "test registration: 262 imports, 266 files, 4 exempt"; `nix fmt -- --ci` → 0
- 2 red (both pins, run together): the driver's type check → `missing-union-attribute: total_seconds … on None` (the fake machine's `timeout=None`); then `TypeError: 'tuple' object is not callable` at about 391 s (session's own `scaled` variable); then `omarchy-restart-shell` exit 1, "cannot list Quickshell instances", at about 470 s on both pins, host load 431 during a p620 build. That last one is `nixarchy-shell-session`'s 2 s `qs list` limit, filed by the coordinator and outside this plan
- 2: session test-driver build (type check and lint, no VM) → "All checks passed!"
- 2 main pin (the branch, `omarchyVersion = "4.6.1"`), alone, gate clear, load 13: `nix eval --raw .#checks.x86_64-linux.session.drvPath` → `ffa0b7vn…`, `nix build '<drv>^*'` → rc 0, "test script finished in 538.14s"
- 2 quattro (scratch tree at `origin/edge` plus this diff, `edge-20261216-02e7623`), alone, gate clear, load 14: drv `yaljqcxb…`, `nix build '<drv>^*'` → rc 0, "test script finished in 582.98s"
- 3: tests/session.nix (28 edits from the table, then `owe_status()` and two `import time` removed)
- 3: session test-driver build (type check and lint, no VM) → "All checks passed!" on both pins
- 3 red: `border_size_is(7,` → `border_size_is(77,` (`git diff`: 1 line; the evaluated test script holds `border_size_is(77,`), drv `3d5fwk44…`, alone under the gate → "RequestedAssertionFailed: not ready: #1059: general:border_size 7 from the saved ~/.config/hypr/hyprforge.lua (saved but never loaded) after 30s (27 tries); last exit 1; last output: {"option": "general:border_size", "int": 7, "set": true }"; restored from the saved copy, `git diff --quiet tests/session.nix`
- 3 red (not planned): the first green attempt on the main pin, drv `qm3wnj1j…` → "not ready: owe hands the still back after the lock test, background plugin enabled after 60s (26 tries); last exit 1; last output: …"render_alive":true…"engine":"shell"…"; fixed as the deviation above
- 3 main pin (the branch), alone, gate clear: drv `0jd1vywj…`, `nix build '<drv>^*'` → rc 0, "test script finished in 531.69s"
- 3 quattro (scratch tree plus this diff), alone, gate clear: drv `q4ah02l3…`, `nix build '<drv>^*'` → rc 0, "test script finished in 567.03s"

- 3: `nix build .#checks.x86_64-linux.grep-q-pipefail` → rc 0 after the allowlist follows step 2 (red before: 4 NEW, 4 STALE)
- 4: tests/session.nix, 11 lines: a `# why:` on 703, 1473, 1496, 1552, 851, 3642, 3672, 3700, 3874, 4157 and 4164 (base numbering), each from the comment already there; no value changed, and 703's `machine.sleep(75)` stays unscaled. `git diff --stat` → 11 insertions, 11 deletions
- 4: `flock … nix build .#checks.x86_64-linux.grep-q-pipefail` and the session test driver → rc 0, "59 pipes into grep -q, each one allowlisted with its reason", "All checks passed!"
- 4 main pin (the branch), alone, gate clear: drv `0b1xb46g…`, `nix build '<drv>^*'` → rc 0, "test script finished in 543.65s"
- 4 quattro (scratch tree plus this diff), alone, gate clear: drv `w3is5dj8…`, `nix build '<drv>^*'` → rc 0, "test script finished in 572.21s"
- 5: tests/session.nix: 1302, 1494, 1624 and 2863 (base numbering) are `ready_absent()` with holds 5, 3, 2 and 2; the lease at base 1491 is `scaled(8000)`
- 5: `grep -nE '\bsleep\(' tests/session.nix` → 20 matches, every one with `# why:` on its line or the line above (checked by script)
- 5: `flock … nix build .#checks.x86_64-linux.grep-q-pipefail` and the session test driver → rc 0, "59 pipes into grep -q, each one allowlisted with its reason", "All checks passed!"
- 5 red (not planned): the 1302 probe inverted to `&& grep -q idle` (`git diff`: 1 line; the evaluated script lacks `&& ! grep -q idle <<<`), drv `4qp6h8my…`, alone under the gate → "RequestedAssertionFailed: not absent: a rebuild started by opening the panel appeared within 5s; output:"; restored from the saved copy, `git diff --quiet tests/session.nix`
- 5 main pin (the branch), alone, gate clear: drv `ggh6rqss…`, `nix build '<drv>^*'` → rc 0, "test script finished in 535.42s"
- 5 quattro (scratch tree plus this diff), alone, gate clear: drv `zlb3065g…`, `nix build '<drv>^*'` → rc 0, "test script finished in 563.54s"
- 6: tests/session.nix, 18 lines: every `OMARCHY_*_TIMEOUT=Ns` and `timeout N` command now uses `f"{scaled(N):g}"` (the IPC prefix in five helpers, plugin-list ×5 and lock status ×2 at 10 s, row 30 s, system 5 s, gliff 120 s, qs probe 15 s, speedtest 20 s ×2)
- 6 O2: `grep -nE '_TIMEOUT=[0-9]|\btimeout [0-9]|\btimeout=[0-9]' tests/session.nix` → no in-guest literal; only `ready()`-family arguments, which `ready()` scales (deviation above). The quattro tree gives 0 for the in-guest part
- 6: `flock … nix build .#checks.x86_64-linux.grep-q-pipefail` and the session test driver → rc 0, "59 pipes into grep -q, each one allowlisted with its reason", "All checks passed!"
- 6 red (#2264): only `on_desktop`'s budget set to `0.05s` (`git diff`: 1 line; the evaluated script holds `OMARCHY_SHELL_IPC_TIMEOUT=0.05s` once), drv `3ziw84zx…`, alone under the gate → the first state-changing `on_desktop` call, `omarchy-menu summon install` at 114 s, failed with the guest's "cannot resolve the running Omarchy shell" (the IPC budget firing), and the run ended "AssertionError: #1203: the shell did not answer IPC within 60 s of a hyprctl reload"; restored from the saved copy, `git diff --quiet tests/session.nix`
- 6 main pin (the branch), alone, gate clear: drv `hndvr330…`, `nix build '<drv>^*'` → rc 0, "test script finished in 533.44s"
- 6 quattro (scratch tree plus this diff), alone, gate clear: drv `k3mvps8w…`, `nix build '<drv>^*'` → rc 0, "test script finished in 561.56s"
- 7: tests/sleep-reasons.nix, data/sleep-allowance.nix (generated from the tree: 28 files with 85 bare sleeps, plus `session.nix` and `readiness.py` at 0; `greetd.nix` = 9), flake.nix (`sleep-reasons` in the uniform list), tests/readiness.py (one `# why:`)
- 7: `flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.sleep-reasons .#checks.x86_64-linux.readiness .#checks.x86_64-linux.test-registration --print-build-logs` → rc 0, "sleep reasons: 295 files, 85 bare sleeps, each within its allowance", "readiness selftest: all cases hold", "test registration: 263 imports, 267 files, 4 exempt"; `nix fmt -- --ci` → 0, statix (tree) → 0, deadnix → 0
- 7 red 1: a bare `machine.sleep(3)` added to `session.nix` (`git diff`: 1 line; drv `nj03wl8r…` → `6igk6n2z…`) → rc 1, "tests/session.nix: 1 bare sleeps, allowance 0. … 1275: machine.sleep(3)"; restored from the saved copy, `git diff --quiet`
- 7 red 2: `# why: x` on `greetd.nix:193`'s `node.sleep(2)` (`git diff`: 1 line; drv `b4nv1vsz…` → `jk1gravs…`) → rc 1, "tests/greetd.nix: 8 bare sleeps, allowance 9: lower it to 8 in data/sleep-allowance.nix"; restored, `git diff --quiet`, the green drv rebuilt → rc 0

- Step 8: on the merged tree (6fa1d939 plus this step), `python3 -I tests/register-size.py .` passes ("7 registers, each whole in every agent tool"; tests/AGENTS.md is 10,317 bytes); `checks.why-pointers` (`g62isbc9`) and `checks.contribute-skill` (`qg0j84x3`) build, rc 0; `grep -c` on `ready(`, `sleep-allowance` and `readinessScale` in tests/AGENTS.md each prints 1 (0 before).

## Review triage

- codex-plan r1: 7 findings
- codex-plan r1 F1 [blocker] the timeout inventory counts 9 where `grep -c 'timeout=' tests/session.nix` finds 77, incl. 2442's 120 s, 4212's 4 s and session-journal.py:8's 30 s => fixed (decisions: the 77-line inventory and its wait/single-execution rule, session-journal.py as a scope exception; step 2 moves all 77 and records before/after; the spec's "9" is a counting error, flagged to the owner, design unchanged)
- codex-plan r1 F2 [blocker] converting 1473's and 1552's holds to polls would manufacture their results => fixed (decisions: every sleep classified with its condition; step 4 keeps 703, 1473, 1496, 1552 as holds, 1473 and 1552 with their single probe)
- codex-plan r1 F3 [blocker] the deadline red proof can hang, and one guest command can outlive the deadline => fixed (decisions and step 1: fake clock, 1,000-call guard, per-try `execute(timeout=remaining)`, a ready_absent case that must raise; three red proofs)
- codex-plan r1 F4 [blocker] lowering the global scale does not isolate #2264 and a green run was accepted => fixed (decisions and step 6: only on_desktop's budget set to 0.05s, must fail at the first state-changing call; a pass leaves the proof owed)
- codex-plan r1 F5 [blocker] steps 5 and 6 had no main-pin run although O3 requires both pins per group => fixed (step 2: every group needs both runs; steps 3-6, Done when O3 and Tests updated)
- codex-plan r1 F6 step 3 omitted the loops at 791, 3308 and 3810, and a `# why:` could hide a private deadline => fixed (classification table and step 3: each loop classified, every deadline through scaled() or the helper)
- codex-plan r1 F7 step 8's checks do not verify the documentation => fixed (step 8: grep for the three statements, each 0 before)
- codex-diff r1: 5 findings
- codex-diff r1 F1 [blocker] `ready_absent()` returns before the hold ends (1.2 s of a 2 s hold with 0.1 s probes) => fixed (final probe at or after the hold; selftest case, red on the old helper)
- codex-diff r1 F2 `ready()` raises with budget left (at 1.2 s of 2 s) => fixed (sleep min(interval, left), raise only past the deadline; selftest case, red on the old helper)
- codex-diff r1 F3 a timed-out absence probe (124) counts as absence => fixed (raises "the probe timed out"; selftest case)
- codex-diff r1 F4 `range(scaled(N))` raises TypeError at a non-integer scale => fixed (`range(math.ceil(scaled(N)))`, six sites)
- codex-diff r1 F5 the scaled lease passes the patch's 10 s cap, so a scaled hold can outlast it => fixed (lease 8000 unscaled, hold `scale=False`; selftest case)
