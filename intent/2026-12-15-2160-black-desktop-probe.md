---
status: approved
issue: 2160
author: x
---

# Intent: find why checks.plugin's desktop comes out black, and fix it

## Problem

`checks.plugin` fails on and off with `plugins-desktop came out black after
8 tries` (`tests/plugin.nix:618-636`). It failed three times in about a day:
- `main` (run 49224151435);
- #2263's branch (run 49348986396);
- the hey-cli bump #2277 (run 49468901444).

Every attempt reads a near-black average (`#040406`).

#2160 was closed on 2026-12-08 as not reproducible. Its reproduction replaced
the shell *after* owed had handed the wallpaper to the shell, and the desktop
stayed drawn.

The newest failure has a different timing:
- the shell is slow at login, so owed (owe's daemon) keeps its own
  renderer;
- the check replaces the shell (the old one exits at 98.4 s, the new one
  starts at 100.9 s);
- owed logs `shell background enabled` at 99.9 s, between the two, and parks
  its renderer at 101.9 s;
- nothing draws the background after that.

One hypothesis comes from owe 0.2.21's `owed_shell_plugin_set`. It tries
`background setSuspended`, which the running shell forgets when it exits,
then falls back to `shell setPluginEnabled`, which is saved. A disable that
took the saved fallback, followed by an enable that took the forgotten path,
would leave the new shell with the background plugin off. owed's log does not
say which path each call took, so one failure cannot confirm or refute this.

The check's own failure message also cannot say *why* the desktop is black:
nothing drawing, the plugin disabled, or the plugin drawing black.

## Proposed outcome

- **O1.** When `plugins-desktop` comes out black, the check's log says:
  - what is on Hyprland's Background layer;
  - whether `omarchy.background` is enabled and active in the running shell;
  - what the plugin state on disk records for it.

  One failure is then enough to tell the causes apart. The check still fails,
  with no added retries.
- **O2.** A VM check reproduces this timing on purpose: the shell is slow
  at login, then is replaced between owed's enable and its parked renderer.
  - If that check shows a black desktop, a fix makes it draw, and the check
    stays as its regression test.
  - If it draws, the hypothesis is recorded on #2160 as refuted, and O1's
    probe waits for the next natural failure.
- **O3.** `checks.plugin` stops failing this way. It is proven post-merge:
  no `came out black` failure in the `build.yml` runs on `main` over the
  following week, or one that, if it happens, O1's output explains.

## Affected users and systems

- Every pull request and `main`: `checks.plugin` is a required check, so a
  flake blocks merges and auto-merge.
- Users, if the cause is real outside the test: a desktop that stays black
  after the shell is replaced while owe hands over. The check replaces the
  shell the same way a plugin install or a Home Manager switch can.
- owe (packaged here as `pkgs/apps/owe.nix`) and Omarchy's background plugin.

## Constraints

- No masking: no more screenshot retries, no longer waits, and no skip on
  black. The probe reports; it does not turn red into green (CLAUDE.md §10).
- A fix in owe's behaviour belongs upstream at omacom/owe, and filing there
  needs the owner's OK (§11). A carried patch here is acceptable only with
  that decision recorded.
- VM checks run locally only within the §6 tiers: at most two at once, and
  no self-hosted runner busy.
- The old investigation worktree (`/mnt/data/vmtest/wt-2160`, with its
  uncommitted `tests/owe-shell-restart.nix`) is reused as a starting point,
  not discarded.

## Open questions

None. The owner decided (2026-12-15): if the fix is in owe, carry it here as a
patch to `pkgs/apps/owe.nix`, then file it upstream at omacom/owe with the
evidence. The patch drops when an owe release contains the fix.
