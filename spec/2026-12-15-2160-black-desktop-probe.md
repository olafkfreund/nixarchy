---
status: approved
issue: 2160
intent: intent/2026-12-15-2160-black-desktop-probe.md
---

# Spec: checks.plugin says why plugins-desktop came out black

## What O2 already settled

The intent's reproduction ran on 2026-12-15, as a scratch check on `main`
09a863a3 that was never committed:
- the shell is frozen at login until owed takes its fallback;
- owed disables the shell's background;
- the shell is replaced in that state.

The desktop stayed drawn in every sample (`#873D5C`). Hyprland's level-0
layers held `owe-background` and then `omarchy-background`, and the new shell
reported `omarchy.background` enabled. The code refutes the hypothesis too:
`background setSuspended` is an IPC handler inside the plugin
(`Background.qml:391`), and `suspended` defaults to `false` in every new shell
(`Background.qml:15`). The result and the evidence are on #2160
(issuecomment-7732023569).

So the intent's O2 takes its second branch: the hypothesis is recorded as
refuted, no fix is made, and O1's probe waits for the next natural failure.
There is nothing to carry in `pkgs/apps/owe.nix` and nothing to file at
omacom/owe yet. The owner's decision stands for when a cause in owe is shown:
carry the fix here, then file it upstream.

## Design

### O1: a probe in `shoot()`, run only on the black outcome

`tests/plugin.nix:618-636`. `shoot()` keeps its eight tries and its message.
After the last black try, before raising, it calls a new
`explain_black(name)`, which prints one block with four sections. Each section
is bounded and runs with `check=False`, so a probe that fails cannot replace
the real error:

1. **Hyprland's layers:** `hyprctl layers -j`, reduced with `jq` to each
   monitor's level 0 (background) and level 1 (bottom) namespaces, with each
   layer's size. This says whether *anything* is on the Background layer, and
   whose it is (`owe-background`, `omarchy-background`, or nothing).
2. **The running shell's view of the plugin:** the `omarchy.background` row
   of `shell listPlugins` (`enabled`, `active`). It is asked of the current
   shell PID through `nixarchy-shell-session pid` and `qs ipc --pid`, the same
   pattern the registry probe uses (`tests/plugin.nix:416-422`), under
   `timeout`. If the shell does not answer, the section says so; that is
   itself an answer.
3. **The plugin state on disk:** the `omarchy.background` lines of
   `~/.config/omarchy/shell.json` (`grep -n -A3`), or "absent".
4. **The two daemons' last words:** the last 20 journal lines from `owed` and
   `owe-render`, and the last 30 from the shell (`omarchy-shell` and
   `quickshell`), with monotonic timestamps, so they line up with the
   screenshot attempts.

The black screenshot is already in `$out`. One failure then tells these apart:

| What the probe shows | Meaning |
|---|---|
| nothing at level 0 | nobody draws: owed parked, and the shell's layer is not mapped |
| `omarchy-background` at level 0, plugin enabled and active | the shell draws, and draws black: a shell or theme cause |
| plugin enabled, `active: false` | the plugin is loaded but not running |
| plugin disabled in the shell or on disk | something switched it off |
| `owe-background` only, renderer parked in owed's log | owed's handoff left its own layer empty |

There are no added retries: the intent forbids them, and a retry would hide the
very state the probe exists to read.

### What the probe does not do

It does not try to repair the desktop, and it does not decide the cause. It
records the state, and the next failure's log is read by a human. When that
log names a cause, a new spec follows on the same issue. If the cause is in
owe, the fix is carried in `pkgs/apps/owe.nix` and filed at omacom/owe, with
the probe output as the evidence (owner's decision, 2026-12-15).

## Alternatives rejected

- **Committing the reproduction as a check.** It passes, so as a regression
  test it guards a failure nobody has seen, at the price of a VM on every pull
  request.
- **More tries, or a longer wait in `shoot()`.** Ruled out by the intent. A
  longer wait would turn a real "nothing draws" into a pass.
- **Probing on every screenshot.** It is the black outcome that needs
  explaining. Probing every time costs four IPC and journal calls per frame,
  for output that a green run discards.
- **A patch to owe now.** No cause in owe is shown. A guessed patch would be
  re-applied at every owe bump, and it would change the timing the probe is
  waiting to see.

## Risks

- **A green run cannot reach the probe.** It is called only on the path that
  is about to raise, so a broken probe shows up only in a failure. The break
  proof below runs it on purpose.
- **A hung shell.** The IPC section is under `timeout` with the session's
  30 s budget, so the probe adds at most about 35 s to a run that is already
  failing.
- **Log size.** The sections are capped by line count, so a failure adds
  roughly 80 lines.
- **Hosts.** Only `checks.plugin` changes. Nothing ships to a machine.

## Coexistence

Not applicable: a test-only change, with no option, package or file installed
on a user's system.

## Verification

- **O1:** a break proof of `checks.plugin`. A scratch, uncommitted variant
  switches the background plugin off over IPC just before `shoot("plugins-desktop")`
  (`shell setPluginEnabled omarchy.background false`) and stops `owed`, so the
  desktop is really black. Expected:
  - the check fails with the existing `came out black after 8 tries` message;
  - the log carries all four sections;
  - section 2 shows `enabled` false, and section 1 shows no `omarchy-background`
    layer.

  Then the unmodified check runs green, with no probe output. The probe's text
  is also checked once at evaluation time, by the test driver's own lint of
  the script, which every `checks.plugin` build runs.
- **O2:** already settled. Recorded on #2160 (issuecomment-7732023569),
  together with the run's log; no check is added.
- **O3:** post-merge. For a week after the merge, look for `came out black` in
  `build.yml`'s runs on `main`:

  ```sh
  gh run list -w build.yml -b main --created ">=<merge date>"
  ```

  For each failed run, read its `system` job log. The outcome holds if there
  is no such failure, or if every one that occurs carries the probe's four
  sections.
