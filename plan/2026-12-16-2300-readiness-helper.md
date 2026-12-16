---
status: draft
issue: 2300
spec: spec/2026-12-16-2300-readiness-helper.md
tiers:
  1: "standard — new logic (a deadline loop, failure message, scale) in tests/readiness.py, with a selftest run by a new cheap check"
  2: "standard — wires the helper and the scale into session.nix and moves the 9 explicit timeouts; regression check is checks.session"
  3: "standard — replaces four hand-rolled polling loops with ready(); regression check is checks.session"
  4: "standard — converts settling sleeps to named readiness conditions; regression check is checks.session"
  5: "standard — marks or converts the remaining absence sleeps; regression check is checks.session"
  6: "standard — routes in-guest budgets through scaled(); regression check is checks.session plus the #2264 re-run"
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
  43 `machine.sleep`/`time.sleep` calls; 82 `wait_until_succeeds`, 9 with an
  explicit `timeout=` (30-90 s); 3 `wait_until_fails`; 48 local helpers,
  several hand-rolled polls around `time.sleep(1)` (lines 995-1097,
  3369-3391, 3524, 3938-3951). The other VM checks hold about 60 more sleeps
  (`greetd.nix` 9, `vm-image.nix` 8, `keyboard-boot.nix` 6,
  `install-iso-net.nix` 6, `coexist.nix` 5, others). They move in a later
  task; this one holds their counts.
- **Three kinds of sleep.** (1) *Absence waits* — give a regression time to
  show, then assert nothing happened (lines 1302, 3874): only time can be
  waited on; they stay, with a reason, or become `ready_absent()`.
  (2) *Settling waits* — sleep then act (703 `sleep(75)`, 1473 `sleep(16)`,
  1552 `sleep(20)`, 3642 the shell's debounced save): these are the races;
  each becomes a wait on the condition the next line needs. (3) *Hand-rolled
  polls*: these become the helper.
- **The driver's default `wait_until_succeeds` timeout is 900 s**, so
  missing `timeout=` is not the problem. The problems are the bare
  "action timed out" message and in-guest budgets that scale with nothing
  (`OMARCHY_SHELL_IPC_TIMEOUT=10s` at line 1089; #2264's two-second budget).
- **The helper** is a new `tests/readiness.py`, prepended to a check's
  `testScript` with `builtins.readFile ./readiness.py + …`, exactly as
  `tests/session-journal.py` is today (`tests/session.nix:343`). No driver
  patch, no Python package.
  - `READINESS_SCALE = 1` (replaced by Nix); `scaled(s) = s * READINESS_SCALE`.
  - `ready(machine, what, cmd, timeout=60, interval=1)` runs `cmd` until it
    exits 0 and returns its output; at `scaled(timeout)` it raises
    `RequestedAssertionFailed('not ready: <what> after <s>s (<tries> tries); last exit <rc>; last output: <tail>')`.
    `what` is a reader's phrase; `<tail>` is the last 400 characters of the
    final try's stdout and stderr. Every call has a deadline; there is no
    unbounded form.
  - `ready_absent(machine, what, cmd, hold)`: `cmd` must keep failing for
    `scaled(hold)` seconds — the one place a timed wait is the point.
  - It never prints the environment: it runs only the given command, and a
    command that prints the environment is refused in review.
  - `python3 tests/readiness.py selftest` runs against a fake machine whose
    `execute` returns a scripted sequence (succeeds on the third try; times
    out with `what`, last exit and output in the message; honours the scale).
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

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 one helper waits for a named condition with a deadline and reports the condition and the last state | `checks.readiness` green, red with the deadline check removed; a booted `session` run with a deliberately wrong condition fails with `not ready: <what> … last output:` | pre-merge |
| O2 every time budget in the VM checks derives from one scale factor | `nix eval` of `session`'s test script shows `READINESS_SCALE = 2` with `tests/lib.nix` at 2 (then restored); `grep` finds no literal `timeout=` or in-guest `*_TIMEOUT=` in `session.nix` outside `scaled()` | pre-merge |
| O3 session.nix's waits use the helper; its bare sleeps are readiness waits or carry a reason | `checks.session` green after each group, on quattro and in the main-pin tree; the #2264 re-run in step 6 | pre-merge |
| O4 a cheap check refuses a new bare sleep | `checks.sleep-reasons` green; red when a bare `machine.sleep(3)` is added to `session.nix`; red when `greetd.nix`'s allowance stays at 9 after one sleep gains `# why:` | pre-merge |

## Steps

1. `tests/readiness.py` (new) and `tests/readiness-check.nix` (new),
   registered in `flake.nix` as `checks.readiness`: the helper and selftest
   above; the check is a `runCommand` running
   `python3 -I ${./readiness.py} selftest`.
   → verify by
   `flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.readiness --print-build-logs`
   green; red: remove the deadline comparison, `git diff` confirms, the
   selftest fails with "ready() did not raise"; restore with
   `git checkout HEAD -- tests/readiness.py`.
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
   Move the 9 explicit `timeout=` calls to `ready()` (with a `what`) or
   `timeout=scaled(N)`. No behaviour change at scale 1.
   → verify by `nix eval --raw .#checks.x86_64-linux.session.drvPath` once,
   visibly, then `nix build '<drv>^*'` (§5: a background build's evaluation
   is not pinned), under the §6 VM tier: no busy self-hosted runner
   (`gh api repos/olafkfreund/nixarchy/actions/runners -q '[.runners[]|select(.busy)]|length'`
   prints `0`, an API failure counts as busy) and no p620 system build
   (`pgrep -fc '^(nix build|nh os build|nixos-rebuild).*p620'` prints `0`).
   Also run the O2 eval with `readinessScale = 2`, then restore it.
   Deps: 1
   Traps: §5 nixfmt and the nixpkgs-fmt hook — run `nix fmt`, read
   `git diff --stat`; `''${` inside `''` strings; §6 at most two local VM
   checks, and never `pkill` by name; commit before a long build (#2270).
   Skills: nix-language

3. `tests/session.nix:995-1097, 3369-3391, 3524, 3938-3951`: replace the
   hand-rolled polls with `ready()`: the menu IPC helpers (995-1097),
   `owe_wait` (3524) and the typing waits (3938-3951). `shot_series`
   (3369-3391) samples change over time, so its sleep stays with
   `# why: samples the screen at an interval`.
   → verify by `checks.session` green under the VM gate (as step 2); plus a
   red run: change one converted condition to one that never holds, build,
   and confirm the failure reads `not ready: <what> … last output:` (O1's
   booted proof); restore with `git checkout HEAD -- tests/session.nix`.
   Deps: 2
   Traps: §1 read *why* it failed, not just the status; §5 commit a baseline
   before the red loop so there is something to check out of; the typing
   block is #2290's evidence code — keep its key logging intact.
   Skills: nix-language

4. `tests/session.nix:703, 1473, 1552, 3642` and the other kind-2 sleeps:
   convert each to `ready()` on the condition the next line needs, largest
   first (703 `sleep(75)`, 1552 `sleep(20)`, 1473 `sleep(16)`), naming the
   condition in `what`. Where no condition exists, keep the sleep with
   `# why: <reason>`.
   → verify by `checks.session` green under the VM gate, on quattro and in
   the main-pin scratch tree (§8: copy both pin lines from `origin/main`'s
   `flake.nix`, `nix flake update omarchy`).
   Deps: 3
   Traps: 703's `sleep(75)` exists to let `omarchy-launch-shell` exhaust its
   supervision budget (5 relaunches in a minute) — its condition is the
   supervisor having given up or stayed up, not "the shell answers"; a
   converted wait on the wrong condition passes now and races later, so each
   condition is written in the commit message for review.
   Skills: nix-language

5. `tests/session.nix:1302, 3874` and the remaining kind-1 sleeps: move each
   to `ready_absent(machine, what, cmd, hold)` where a command can express
   the absence, otherwise mark it `# why: <reason>`. After this step
   `session.nix` has no bare sleep.
   → verify by `checks.session` green under the VM gate, and
   `grep -nE '\bsleep\(' tests/session.nix` shows each match with `# why:` on
   its line or the line above.
   Deps: 4
   Traps: an absence wait that becomes a positive wait would stop proving the
   absence (§1, the property not the arrangement).
   Skills: nix-language

6. `tests/session.nix:709, 930, 1089` and every in-guest `*_TIMEOUT=` and
   `timeout N` inside a command: route through `scaled()`, e.g.
   `f"OMARCHY_SHELL_IPC_TIMEOUT={scaled(10)}s"`.
   → verify by `checks.session` green under the VM gate; O2's grep finds no
   literal in-guest budget left; then the #2264 re-run: set
   `readinessScale` so `scaled(10)` is 2 s (#2264's original budget), build
   `session`, record the result either way (the original failure needed a
   loaded host, so a pass here is recorded as "not reproduced at idle", not
   as proof), and restore the scale.
   Deps: 5
   Traps: a non-integer scale must still produce a valid duration string for
   the guest (`f"{scaled(10):g}s"`); §1 do not call a pass at idle a red
   proof.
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
   and `.github/scripts/readme-counts.sh --check` green.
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
- VM tier: `session` once per migration group (steps 2-6), plus the main-pin
  run in step 4; at most two local VM checks at once.
- `nix fmt -- --ci`, statix, deadnix, `checks.grep-q-pipefail`.

## Rollback

Revert the merge commit; the groups are separate commits, so one group can be
reverted alone if it introduced a race. The helper and the check are new files
and leave no state behind.

## Deviations

None yet.

## Evidence

## Review triage
