---
status: approved
issue: 2160
spec: spec/2026-12-15-2160-black-desktop-probe.md
tiers:
  1: "standard — new probe logic in a VM check's Python helper; its check is a scratch break that makes the desktop black on purpose"
reviewers:
  - codex (plan): agent-team plan review; the only step is standard
  - codex (diff): agent-team diff review by a fresh run
files:
  - plan/2026-12-15-2160-black-desktop-probe.md
  - tests/plugin.nix
dependencies: []
---

# Plan: checks.plugin says why plugins-desktop came out black

Decisions carried over from the approved spec:

- **O2 is settled.** The reproduction on 2026-12-15 (scratch check on `main`
  09a863a3, never committed) kept the desktop drawn in every sample; the
  hypothesis is refuted and recorded on #2160 (issuecomment-7732023569). No
  fix, nothing carried in `pkgs/apps/owe.nix`, nothing filed at omacom/owe.
  When a later failure names a cause in owe, it is carried here and filed
  upstream (owner's decision).
- **O1 is a probe in `shoot()`** (`tests/plugin.nix:618-636`), run only after
  the last black try and before the existing `AssertionError`. `shoot()` keeps
  its eight tries and its message. No retries are added, and nothing tries to
  repair the desktop.
- **The probe is `explain_black(name)`**, printing one block with four
  bounded sections, each run with `check=False` so a failing probe cannot
  replace the real error:
  1. Hyprland's layers: `hyprctl layers -j` reduced with `jq` to each
     monitor's level 0 and level 1 namespaces with their sizes.
  2. The running shell's `omarchy.background` row of `shell listPlugins`
     (`enabled`, `active`), asked of `nixarchy-shell-session pid` through
     `qs ipc --pid` under `timeout`, the pattern at `tests/plugin.nix:416-422`.
     If the shell does not answer, the section says so.
  3. The `omarchy.background` lines of `~/.config/omarchy/shell.json`
     (`grep -n -A3`), or "absent".
  4. The last 20 journal lines of `owed` and `owe-render`, and the last 30 of
     the shell, with monotonic timestamps.
- **When a later failure's log names a cause,** a new spec follows on #2160
  before it closes; a cause in owe is carried in `pkgs/apps/owe.nix` and filed
  at omacom/owe with the probe output as evidence.
- **Rejected:** committing the reproduction as a check, more tries or a
  longer wait, probing every screenshot, and a patch to owe now.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a black `plugins-desktop` logs the layers, the shell's plugin row and the disk state | step 1's scratch break: the check fails with `came out black after 8 tries` and all four sections, section 2 `enabled` false, no `omarchy-background` at level 0; the unmodified check is green with no probe output | pre-merge |
| O2 the reproduction ran, and its result is recorded | #2160 issuecomment-7732023569 | pre-merge |
| O3 `checks.plugin` stops failing this way, or the failure is explained | every failed `build.yml` run on `main` in the 7 days after the merge (`gh run list -w build.yml -b main -s failure --created ">=<merge date>" -L 200`), its `system-checks` job log searched for `came out black`; each hit carries the four sections | post-merge |

## Steps

1. `tests/plugin.nix:618-636`: add `explain_black(name)` above `shoot()`, and
   call it in `shoot()` after the loop, before the `raise`.
   - Each section prints a header line (`--- black-desktop probe: layers ---`
     and so on) and runs through `user(script, timeout=60, check=False)`,
     which returns `(status, output)`. Each call is wrapped in
     `try/except Exception`: `user()` writes its script with
     `machine.succeed` even when `check=False` (`tests/plugin.nix:249-265`),
     so a setup error would otherwise replace the screenshot assertion. A
     non-zero status or an exception prints `status N` or the exception and
     whatever output came back, and the probe moves on.
   - Every section prints something: a result, or a named failure
     (`no monitors in hyprctl reply`, `no current shell PID`, `IPC failed`,
     `no omarchy.background row`, `shell changed after reply`, `absent`,
     `no journal lines`). An empty section is not an answer.
   - Section 1: `hyprctl layers -j | jq -c '…'` keeping, per monitor, levels
     `"0"` and `"1"` as `namespace` plus `w`x`h`; a reply with no monitor
     object prints `no monitors in hyprctl reply`.
   - Section 2: the 416-436 pattern, including the PID recheck after the
     reply (`nixarchy-shell-session pid --pid "$pid"`, line 431), with
     `jq -c '.[] | select(.id == "omarchy.background") | {id, enabled,
     active}'`, prefixed with the PID; a failure prints its name in its place.
   - Section 3: `grep -n -A3 '"omarchy.background"' ~/.config/omarchy/shell.json
     || echo absent`.
   - Section 4: `journalctl --user -o short-monotonic --no-pager -n 20 -u owed
     -u owe-render`, and `journalctl -b -t omarchy-shell -o short-monotonic
     --no-pager -n 30` for the shell (the identifier `tests/session.nix:798`
     reads it by).
   - Each section's output is capped in Python (the last 40 lines and 4000
     bytes, keeping the status), so a failure adds about 80 lines; the cap
     does not hide the command's status.

   Verify by:
   - **red (scratch, uncommitted):** a copy of the check that, just before
     `shoot("plugins-desktop")`, first ends `owed.service` (its stop hands the
     background back to the shell and ends its renderer, `modules/home.nix`
     ~1630), then runs `shell setPluginEnabled omarchy.background false` over
     IPC, and asserts the current shell reports `enabled:false` before
     shooting. Evaluate its drvPath first and grep the derivation for the
     break (root AGENTS.md §5), then build it. Expected: the build fails with
     `came out black after 8 tries`; the log has all four headers, each with
     content; section 1 has a parsed monitor record and no
     `omarchy-background`; section 2 names the current PID and shows
     `"enabled":false`; section 4 has owed's shutdown lines.
   - **red, a raising section (scratch):** the same break with section 1's
     `user()` call replaced by one whose setup raises; the check still ends
     with `came out black after 8 tries`, and the section prints the
     exception.
   - **green:** `nix build .#checks.x86_64-linux.plugin` passes, and its log
     has no `black-desktop probe` line.
   - `nix fmt -- --ci`, statix, deadnix clean.

   Deps: none.
   Traps:
   - §5: a heredoc inside the Nix `''` string reindents the file; the
     scripts go through `user()`'s own heredoc, so write them as Python
     strings and run `nix fmt -- --ci` before committing.
   - §5: `''${` escapes interpolation in the Nix string; `$VAR` and `$(…)`
     are literal.
   - §1: prove the break landed (`nix derivation show` grep) before reading a
     red; a VM check is the VM tier of §6 (no busy self-hosted runner).
   Skills: none.

## Post-merge

1. Comment on #2160 with the O3 command and the merge date, then check every
   failed `build.yml` run on `main` in the window, daily for a week, reading
   each run's `system-checks` log for `came out black`.
2. A hit whose probe names a cause opens a new spec on #2160 (and, for owe,
   the carry plus the upstream issue). Tick O3 with what was found, and close
   #2160 only when it holds and no new spec is open.

## Tests

- The scratch break above: red with the four sections.
- `nix build .#checks.x86_64-linux.plugin`: green, no probe output.
- The driver's own lint of the test script runs inside the
  `checks.plugin` build above (`plugin` is a claimed check, built by
  `system-checks`); the generated cheap tier still runs before the push.

## Rollback

Revert the commit. The probe runs only on a path that already fails, so
removing it changes no passing run.

## Deviations

- Step 1: section 4 is two sections, `journal: owed, owe-render` and
  `journal: omarchy-shell`, five headers in all. The first red run put 20 +
  30 lines under one 40-line cap, which cut owed's lines and both headers
  off; split, each keeps the approved line count and its own cap.
- `tests/AGENTS.md`, outside `files:`: one section on the two journal traps
  the red runs found (root's `--user-unit` read nothing; one cap for two
  reads), per the root AGENTS.md rule to write back a general lesson in the
  same PR.

## Evidence

- 1: ca1c6891, 6a929133, 96566bb3, fee7c511 (the probe, then three fixes found by the red runs and the diff review)
- 1: `nix build <driver drv>^*` (lint, type check) → "All checks passed!", exit 0
- 1: `nix fmt -- --ci tests/plugin.nix`, statix, deadnix → exit 0
- 1 red: `nix build <checks.plugin with the scratch break>^*` at fee7c511 → exit 1, "plugins-desktop came out black after 8 tries"; five headers; `{"monitor":"Virtual-1","l0":[],"l1":["omarchy-bar-mist 1280x39"]}`; `PID 4685: {"id":"omarchy.background","enabled":false,"active":false}`; shell.json shows the row; owed's section ends `owed[2059] … main.c:1935: shutdown`; the shell's section holds `omarchy-shell[…]` lines
- 1 red: `nix build <the same break, section 1 raising>^*` at ca1c6891 → exit 1, "probe raised: RequestedAssertionFailed('command `false` failed (exit code 1)')", then the other sections and "came out black after 8 tries"
- 1 red: the first break run (ca1c6891) put 20 + 30 journal lines under one 40-line cap, so owed's lines were cut (Deviations); the second (6a929133) read owed's user unit as root and printed "-- No entries --"; both fixed above
- 1: `bash jtest.sh` (stub journalctl: fails, "-- No entries --", one line) → "journalctl failed: …" status 4; "no journal lines" status 0; the line, status 0 (before fee7c511 a failing query printed "no journal lines", status 0)
- 1: `nix build .#checks.x86_64-linux.plugin` at fee7c511 → exit 0, 0 "black-desktop probe" lines
- 1: `nix build` every target `generated-checks.sh generated` prints (232) at fee7c511 → exit 0
- O1: the red and green runs above
- O2: #2160 issuecomment-7732023569

## Review triage

- codex-plan r1: 5 findings
- codex-plan r1 F1 [blocker] the scratch break disables the plugin before owed's shutdown, which re-enables it => fixed (plan)
- codex-plan r1 F2 `user(check=False)` can still raise from its setup and replace the assertion => fixed (plan)
- codex-plan r1 F3 red proof accepts empty sections; shell journal needs `-t omarchy-shell`; no PID recheck => fixed (plan)
- codex-plan r1 F4 O3's `gh run list` default limit of 20, and no log reading; follow-up spec not carried => fixed (plan)
- codex-plan r1 F5 the generated tier does not run the plugin driver lint => fixed (plan)
- codex-diff r1: 2 findings
- codex-diff r1 F1 the plan's Evidence is empty; no VM output shows the final probe => fixed (Evidence above)
- codex-diff r1 F2 a failing journalctl reads as "no journal lines" with status 0 => fixed (fee7c511)
