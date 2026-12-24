---
status: draft
issue: 2410
tiers:
  1: "light: one word in flake.nix and one line in a register, with an existing check"
  2: "standard: the same bound in three VM checks, with a forced slow greeter as the regression check"
reviewers:
  - "codex (plan): agent-team plan review"
  - "codex (diff): agent-team diff review"
files:
  - plan/2026-12-24-2410-nightly-and-greeter-wait.md
  - flake.nix
  - tests/AGENTS.md
  - tests/install.nix
  - tests/update-launch-vm.nix
  - tests/session.nix
dependencies: []
---

# Plan: hardware-gates stops following the commit, and a slow greeter gets time to restart

## Why

Three checks failed on the evening of 2026-12-23. None of them found a fault in what we ship.

| failure | run | cause |
|---|---|---|
| nightly `commit-independent` | 51424821921 | `checks.hardware-gates` (new in #2400) reads the real commit, so its output changes with every commit |
| nightly `microvm-dev-twin-boot` | 51424821921 | the first command-channel boot used up its 1200 s; host load went from 15 to 94 during the step |
| `install` on PR #2409 | 51440206270 | the greeter's compositor took more than 15 s to open its socket, twice; the test stopped looking after 40 s |

**`hardware-gates`.** In `flake.nix`, `self` inside the checks is the real flake and `inputs.self` is
the placeholder without a commit. The check takes `self.nixosConfigurations.reference` and puts that
machine's `/etc` in its build. Proven in two scratch worktrees at b55a8f19: with `self` the
output moved after an empty commit, with `inputs.self` it did not.

**The greeter.** `sddm-helper-start-wayland` kills a compositor that has not opened its socket in 15 s.
SDDM then starts another. In the failed run one round took about 21 s, so 40 s covers two
rounds at most. The log shows a starved guest: `clocksource: Watchdog remote CPU 2 read timed out`,
and Weston 14 s in before it loaded its renderer. #2337 was the same slow start; its fix made
the failure readable and left the 40 s alone. Seven other CI jobs ran on that host at some point during
the last five minutes. No load figure was logged for the moment itself, so load is the likely cause and not a proven one.

## Proposed outcome

- **O1.** `checks.hardware-gates` gives the same output for two commits that build the same thing.
- **O2.** A greeter that comes up on SDDM's third start passes, and one that never draws still fails
  with the message it has today.
- **O3.** The next scheduled nightly passes `commit-independent` and `microvm-dev-twin-boot`.

## Design

`hardware-gates` takes `inputs.self.nixosConfigurations.reference`, as its neighbours that build from the
reference machine already do. `tests/AGENTS.md` says that checks get a placeholder `self`,
which is only true of `inputs.self`; it gains that one line.

The three checks that log in through a greeter look 45 times instead of 10: at least 180 s, about eight
SDDM rounds. The loop ends at the first drawn greeter, so a passing run takes no longer. A greeter that
never draws costs about 2.5 minutes more before it fails. `session.nix` keeps its `scaled()`.

**The sandbox boot does not change.** Its three latest healthy nights reached the command channel in
648 to 754 s, against a limit of 1200 s. This nightly was started by hand at 19:57 UTC and
ran beside pull request jobs; the scheduled one starts at 03:05.

Rejected:

- **Wait for a quiet host before the sandbox boot.** The load rose about 18 minutes into the step, from
  15 to 94, so a wait at the start would have let it through.
- **Take the exclusive host lock for it.** Every pull request's VM job would wait, for about 35 minutes
  a night.
- **Raise the 1200 s.** Two boots at 1800 s do not fit the step's 50 minutes (#2356), and the step's own
  timeout prints no diagnostics.
- **Raise `readinessScale`.** It rebuilds and stretches every session wait, and `install` does not read it.

Risk: a change that makes the greeter fail twice and then draw would now pass. Each attempt is still
printed, and the SDDM restart is in the log. `tests/demo/default.nix` has the same 40 s loop; it is
not a pull request gate and stays as it is.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the output does not follow the commit | `commit-independent.sh hardware-gates`, red before and green after | pre-merge |
| O2 a third start passes, no start still fails | `update-launch-vm` with a delayed compositor, old bound red and new bound green; with a compositor that never starts, red | pre-merge |
| O3 the scheduled nightly passes both jobs | the first scheduled nightly on a `main` that has this | post-merge |

## Steps

1. `flake.nix:3113`: `self.nixosConfigurations.reference` becomes `inputs.self.nixosConfigurations.reference`.
   `tests/AGENTS.md`, at the paragraph on the placeholder `self`: in `flake.nix` a check that builds from a
   machine writes `inputs.self`; bare `self` is the real commit (#2410).
   → verify by `bash .github/scripts/commit-independent.sh hardware-gates`, before and after, and
   by building `checks.hardware-gates` and `checks.register-size`.
   Deps: none
   Traps: the script refuses a dirty tree, so commit first; the registers have byte limits (#2302).
   Skills: none
2. `tests/install.nix:642,650`, `tests/update-launch-vm.nix:100,108`, `tests/session.nix:663,672`: 10
   attempts become 45, and "40s" in each message becomes "180s".
   → verify by `checks.update-launch-vm` four ways: unchanged product with the new bound (green); a scratch
   compositor wrapper that sleeps 20 s on its first two starts, with the old bound (red) and the new one
   (green); a wrapper that never starts a compositor, with the new bound (red, today's message).
   Deps: none
   Traps: the wrapper is scratch only and is never committed; prove it landed by its line in the SDDM
   log. A VM check needs a free slot: no p620 system build and no busy runner, at most two at once
   (`AGENTS.md` §6). `session` does not run locally; CI covers it and `install`.
   Skills: none

## Post-merge

1. Read the first scheduled nightly. When both jobs pass, tick O3 on #2410 and close it.

## Tests

- `nix fmt -- --ci`, `statix check .`, `deadnix --fail .`
- `checks.hardware-gates`, `checks.register-size`, `checks.greeter-drawn`, `checks.test-registration`
- `checks.update-launch-vm`, as in step 2
- `install` and `session` in CI

## Rollback

Revert the squash commit. Nothing a user installs changes.

## Deviations

None yet.

## Evidence

## Review triage
