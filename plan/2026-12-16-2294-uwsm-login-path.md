---
status: approved
issue: 2294
tiers:
  1: "light — two VM tests launch the session through a login shell, a few lines each; checked by checks.coexist and checks.plugin on the bump's nixpkgs"
  2: "light — one documentation paragraph in tests/AGENTS.md"
reviewers:
  - codex-diff  # agent-team diff review by a fresh run, given only this plan, git diff and the reviewer contract
files:
  - plan/2026-12-16-2294-uwsm-login-path.md
  - tests/coexist.nix
  - tests/plugin.nix
  - tests/AGENTS.md
dependencies: []
---

# Plan: coexist and plugin launch the session through a login shell, as a greeter does (#2294)

## Why

The nixpkgs bump in #2294 moves uwsm from 0.27.2 to 0.27.3. Its one code
change inverts `__LOAD_PROFILE__` (`main.py:2778`): uwsm now sources
`/etc/profile` only when it found **no** saved login-session variables. Before,
it sourced it only when it **did** find them.

`checks.coexist` starts the session with `systemd-run --uid=1000 … <Exec>`.
That unit's `PATH` has no coreutils. tty1 autologin has saved login variables,
so 0.27.3 skips the profile, and `prepare-env.sh` runs with the bare `PATH`.
The CI log shows it, with no "Loading shell profile." line:

```text
prepare-env.sh: line 151: rm: command not found
prepare-env.sh: line 21: tr: command not found
prepare-env.sh: line 219: exec: env: not found
Shell returned 127!
```

Hyprland gets no environment, the shell never starts, and the test times out
waiting for `pgrep -u 1000 -f quickshell` after 180 s.
0.27.2 passed only because its inverted flag made it source the profile, and
that supplied the `PATH`.

A greeter does not start a session this way: greetd and SDDM run the session's
`Exec` inside the user's login shell, which has the full `PATH`.
`checks.session` logs in through the greeter and passes on the bump.
So this is the test's launch differing from a greeter's, not a product
regression.

`tests/plugin.nix` launches the same way, also with tty1 autologin. It did not
run on #2294, because `system-checks` stopped at coexist's failure. It has the
same fault.

## Proposed outcome

- **O1.** `checks.coexist` passes on the bump's nixpkgs (uwsm 0.27.3).
- **O2.** `checks.plugin` passes on the bump's nixpkgs.
- **O3.** Both still launch the session from its `.desktop` `Exec`. That
  launcher is what coexist tests.

## Design

In both tests, wrap the launch in a login shell:
`systemd-run … /run/current-system/sw/bin/bash -lc <shlex.quote(exec)>`.
`bash -l` sources `/etc/profile`, which sources `set-environment`, so the
`PATH` is the one a greeter's login shell gives. The `Exec` string itself is
unchanged. Each test gets a one-line comment at the call naming the reason
(uwsm ≥ 0.27.3 no longer sources the profile when login variables are saved).

`tests/AGENTS.md` gets one short "Working here" bullet: a `systemd-run`
launch is not a greeter's. It has no login `PATH`, and since uwsm 0.27.3
nothing inside the session supplies one.

Rejected:

- `--setenv=PATH=…` on `systemd-run`: it hard-codes a `PATH` that drifts from
  what `set-environment` builds. A login shell gets it from the same source a
  real login does.
- Patching or pinning uwsm: 0.27.3's behaviour is upstream's intended fix, and
  real greeter logins are unaffected.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 checks.coexist passes on uwsm 0.27.3 | `nix build '<coexist drv>^*'` on this branch: green, after a red run without the step-1 change in coexist.nix | pre-merge |
| O2 checks.plugin passes on uwsm 0.27.3 | `nix build '<plugin drv>^*'` on this branch: green | pre-merge |
| O3 both launch from the .desktop Exec | `grep -n 'bash -lc' tests/coexist.nix tests/plugin.nix` shows the Exec passed through `shlex.quote`; the `sed -n 's/^Exec=//p'` read is unchanged | pre-merge |

## Steps

1. `tests/coexist.nix:123-136` and `tests/plugin.nix:239-243`: pass
   `/run/current-system/sw/bin/bash -lc {shlex.quote(exec)}` to `systemd-run`
   instead of `{exec}`, with `import shlex` where the script lacks it, and a
   one-line comment at each call.
   → verify by evaluating each check's drvPath first, then
   `nix build '<drv>^*'`, coexist then plugin, one at a time through the VM
   gate (no busy self-hosted runner). Red first: CI run 49741734474's
   `system-checks` job is coexist without the change, on the same nixpkgs.
   Deps: none
   Traps: a VM check is the VM tier (§6). The test driver type-checks the
   script, so an unused or missing import fails before boot. `pgrep -f`
   patterns are unchanged. Run `nix fmt` after editing a `.nix` file and read
   `git diff --stat`.
   Skills: none
2. `tests/AGENTS.md`, "Working here": one bullet with the cause above and the
   rule. Put a launched session's `Exec` inside a login shell, as a greeter
   does.
   → verify by `nix build .#checks.x86_64-linux.why-pointers` (no anchor
   moves) and reading the rendered bullet.
   Deps: 1
   Traps: none
   Skills: none

## Post-merge

1. #2294 merges by its own auto-merge once its checks pass on the pushed head.

## Tests

- `checks.coexist` and `checks.plugin` on this branch: green.
- `nix fmt -- --ci`, statix, deadnix: clean.

## Rollback

Revert the commit. On uwsm 0.27.3 coexist and plugin then fail again as in
run 49741734474.

## Deviations

- Step 2: `main` now keeps the long form of "Working here" in
  `docs/internals/tests/writing-checks.md` (#2302), so the full bullet went
  there, and `tests/AGENTS.md` got a one-line entry. `origin/main` was merged
  into the branch first, because the bump branch predated #2302.

- The diagnosis in `## Why` was corrected by the diff review (codex-diff r1). uwsm 0.27.3 skips `/etc/profile` because
  `uwsm start` saves its own environment as `env_login` (`main.py`), not because tty1 autologin saved one. greetd here
  is not a login shell either (`source_profile = false`, `modules/greetd.nix`); its service `PATH` has coreutils. The
  code change is unchanged; the test comments and both docs entries now say this.

- Owner-directed (2026-12-16): `checks.session`'s end-of-session QML assertion tolerates one line, Omarchy's
  elsewhen panel reading `probeQueued` of a null `root` from a `Qt.callLater` that outlived the panel (#2312). It
  failed #2294's rerun; the fix is upstream's, and every other TypeError still fails the check.
  `tests/session.nix` is outside the plan's `files:`.

## Evidence

- 1: tests/coexist.nix
- 1: tests/plugin.nix
- 1: `nix build '/nix/store/9kxmj23pr7fn4vv0zkvy15nwr4qmx31h-vm-test-run-nixarchy-coexist.drv^*'` → rc 0, "test script finished in 92.93s"
- 1: `nix build '/nix/store/sds9i8z90l5js5khcyrdfwadq6mqp2db-vm-test-run-nixarchy-plugin.drv^*'` → rc 0, "test script finished in 340.20s"
- 1 red: `gh run view 49741734474` (system-checks, the same nixpkgs without step 1) → coexist: "prepare-env.sh: line 151: rm: command not found", "Shell returned 127!", `pgrep -u 1000 -f quickshell` timed out after 180 s
- 2: docs/internals/tests/writing-checks.md
- 2: `nix build .#checks.x86_64-linux.why-pointers .#checks.x86_64-linux.register-size` → rc 0
- O1: `nix build '<coexist drv>^*'` → rc 0 on uwsm 0.27.3
- O2: `nix build '<plugin drv>^*'` → rc 0 on uwsm 0.27.3
- O3: `grep -n 'bash -lc' tests/coexist.nix tests/plugin.nix` → one launch each, `{shlex.quote(exec)}`, the `sed -n 's/^Exec=//p'` read unchanged

## Review triage
- codex-diff r1: 2 findings
- codex-diff r1 F1 the docs and test comments present `bash -lc` as how greetd starts a session, but greetd here runs the launcher with `source_profile = false` => fixed (writing-checks.md, tests/AGENTS.md and both test comments say the login shell only supplies a PATH)
- codex-diff r1 F2 uwsm 0.27.3 skips the profile because `uwsm start` saves its own environment, not because of tty1 autologin; `rm` at line 151 runs before the profile step => fixed (diagnosis corrected in the docs, comments and plan Deviations)
