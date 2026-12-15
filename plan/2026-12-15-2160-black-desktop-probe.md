---
status: draft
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
     the shell (`omarchy-shell`, `quickshell`), with monotonic timestamps.
- **Rejected:** committing the reproduction as a check, more tries or a
  longer wait, probing every screenshot, and a patch to owe now.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a black `plugins-desktop` logs the layers, the shell's plugin row and the disk state | step 1's scratch break: the check fails with `came out black after 8 tries` and all four sections, section 2 `enabled` false, no `omarchy-background` at level 0; the unmodified check is green with no probe output | pre-merge |
| O2 the reproduction ran, and its result is recorded | #2160 issuecomment-7732023569 | pre-merge |
| O3 `checks.plugin` stops failing this way, or the failure is explained | `gh run list -w build.yml -b main --created ">=<merge date>"` for a week; every `came out black` failure carries the four sections | post-merge |

## Steps

1. `tests/plugin.nix:618-636`: add `explain_black(name)` above `shoot()`, and
   call it in `shoot()` after the loop, before the `raise`.
   - Each section prints a header line (`--- black-desktop probe: layers ---`
     and so on) and runs through `user(script, timeout=60, check=False)`,
     which returns `(status, output)`; a non-zero status prints the status
     and whatever output came back, and the probe moves on.
   - Section 1: `hyprctl layers -j | jq -c '…'` keeping, per monitor, levels
     `"0"` and `"1"` as `namespace` plus `w`x`h`.
   - Section 2: the 416-422 pattern with `jq -c '.[] | select(.id ==
     "omarchy.background") | {id, enabled, active}'`; "no current shell PID"
     or "IPC failed" printed in its place.
   - Section 3: `grep -n -A3 '"omarchy.background"' ~/.config/omarchy/shell.json
     || echo absent`.
   - Section 4: `journalctl --user -o short-monotonic -n 20 -u owed -u
     owe-render` and `-n 30` for the shell units, with `--no-pager`.
   - Each section's output is capped (`head -c 4000`), so a failure adds about
     80 lines.

   Verify by:
   - **red (scratch, uncommitted):** a copy of the check that, just before
     `shoot("plugins-desktop")`, runs `shell setPluginEnabled
     omarchy.background false` over IPC and `systemctl --user stop owed
     owe-render`. Evaluate its drvPath first and grep the derivation for the
     break (root AGENTS.md §5), then build it. Expected: the build fails with
     `came out black after 8 tries`, the log has all four headers, section 2
     shows `"enabled":false`, section 1 has no `omarchy-background`.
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

1. Comment on #2160 with the O3 command and the merge date, then check
   `build.yml` runs on `main` daily for a week; tick O3 with what was found,
   and close #2160 when it holds.

## Tests

- The scratch break above: red with the four sections.
- `nix build .#checks.x86_64-linux.plugin`: green, no probe output.
- The generated cheap tier (`.github/scripts/generated-checks.sh`), for the
  driver's own lint of the script.

## Rollback

Revert the commit. The probe runs only on a path that already fails, so
removing it changes no passing run.

## Deviations

None yet.

## Evidence

## Review triage
