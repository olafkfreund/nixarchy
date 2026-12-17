---
status: approved
issue: 2160
tiers:
  1: "standard — a three-line logic change in owed's shell call, carried as a patch to owe, with a new regression test inside owe's own suite"
  2: "light — owe.nix carries the patch and names the new test in its allowlist"
reviewers:
  - codex-diff  # agent-team diff review by a fresh run, given only this plan, git diff and the reviewer contract
files:
  - plan/2026-12-16-2160-shell-background-race.md
  - pkgs/apps/owe.nix
  - pkgs/apps/owe-shell-release.patch
dependencies: []
---

# Plan: owed never saves a background release that timed out (#2160)

## Why

`checks.plugin` on #2294 (run 49843315545, job 153601890406) came out black.
The probe added in #2288 showed:

```text
78.37  owed WARN  shell.c:60: shell background disable failed: omarchy-shell is not responding
84.35  omarchy-shell[2055]: INFO: Exiting due to IPC request.
88.69  owed INFO  shell.c:64: shell background enabled
89.78  omarchy-shell[4884]: INFO: Launching config ...
probe: PID 4884: {"id":"omarchy.background","enabled":false,"active":false}
probe: shell.json line 123 lists "omarchy.background"
```

The source shows how that happens. `owed_shell_plugin_set` in owe 0.2.21
(`src/daemon/shell.c:58`) sends `background setSuspended <x>` first. If that
fails for any reason, it sends `shell setPluginEnabled omarchy.background <y>`.
The two calls keep state in different places:

- `setSuspended` (`Background.qml:391`) is a property in memory. It dies with
  the shell.
- `setPluginEnabled` (`shell.qml:2085`, `PluginRegistry.setEnabled`) is
  written to `shell.json` as `disabledPlugins`. The next shell reads it.

`omarchy-shell` states in its own comment that a call which times out after
the request went out "may already have run", and it does not retry it. owed
does retry it, with the saved toggle. At 70–78 s the old shell 2055 was busy.
Both of owed's release calls timed out, and both still reached the shell. The
log shows it answering them late: `PeerClosedError` at 78.44 and 78.56 s. So
`omarchy.background` went into `shell.json` as disabled.

At 84 s the test replaced the shell. owed's enable at 88.69 s was answered
before the new shell 4884 launched (89.78 s), so it never reached a shell that
saved it. 4884 started from the saved `disabledPlugins`. owed believed the
shell drew the still and parked its renderer, so nothing drew the desktop.

The hypothesis in the last issue comment holds, with one refinement. The late
call that does the damage is the *saved* fallback, `setPluginEnabled false`.
A late `setSuspended true` cannot outlive its shell. Within one shell, calls
run in the order they arrive, so a later enable still wins.

## Proposed outcome

- **O1.** A release that timed out leaves nothing in `shell.json`, so a
  replaced shell starts with its background plugin on.
- **O2.** When the shell says the background plugin is not loaded ("Target
  not found."), owed still switches the plugin itself, in both directions. A
  machine whose plugin was saved off gets its still back.
- **O3.** A test in owe's own suite fails without the fix and passes with it.
  It runs in every owe build.
- **O4.** `checks.plugin`'s black-desktop path can no longer be reached this
  way, because its owed is built with the fix.

## Design

`owed_shell_plugin_set` sends `setPluginEnabled` only when the
`setSuspended` reply contains "not found". That covers qs's "Target not
found." (plugin not loaded) and "Function not found." (a shell without
`setSuspended`). After a timeout, "not running" or "cannot resolve", the call
fails as before. The callers' existing retry and resync paths then apply:
`switch_to_shell`'s 1 s or 30 s retry, `activate_renderer`'s `shell_resync`,
and `resync_shell`. The fix is one condition in shell.c, carried as
`pkgs/apps/owe-shell-release.patch`. It says when to drop: when
omacom/owe#71 ships the fix.

The test `test/shell_restart_handoff.py` is added to owe's meson suite by the
same patch, and to `mesonCheckFlags`. It reuses owe's own harness
(`daemon.py`'s mock renderer and `call`, as `busy_shell_handoff.py` does). Its
stub `omarchy-shell` keeps the suspend in memory and the plugin switch in a
saved file. While busy, it applies every call but answers "not responding".

1. A video is set while the shell is busy. owed's release times out.
2. The shell is "replaced": the memory is cleared and the saved file read.
   The saved file must still say on.
3. A still is set again, and the shell must take it.
4. With the plugin saved off, a video and then a still must switch it off and
   back on (O2).

The stub's shebangs are rewritten to `sys.executable` and `bash` from `PATH`,
because the build sandbox has neither `/usr/bin/env` nor `/bin/bash`.

Rejected:

- Dropping the `setPluginEnabled` fallback altogether. A plugin saved off,
  by an older owe or by hand, would then never draw a still again.
- Having owed read back `shell listPlugins` on every shell ping. That is more
  code, and it still races a shell that is exiting.
- A change in `checks.plugin`, such as retries or waiting for owed. The
  defect is in owed, and the check found it as it should.
- A new VM check. The race needs a shell that is busy past owed's timeout and
  then replaced. owe's harness reproduces that deterministically in 0.3 s; a
  VM could only wait for it.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 | owe build: `owe:shell-restart-handoff OK`, and red without the shell.c hunk | pre-merge |
| O2 | the same test's third section, red when the fallback is removed | pre-merge |
| O3 | `mesonCheckPhase flags:` in the owe build log lists `shell-restart-handoff` | pre-merge |
| O4 | `checks.plugin` builds against the patched owe and passes | pre-merge, VM tier |

## Steps

1. `owe-shell-release.patch`: the shell.c condition, the test, and its
   `test/meson.build` entry.
   → verify by owe's suite in a dev shell: green with the fix, red without it
   (a timed-out release saved off), and red with the fallback disabled.
   Deps: none
   Traps: the stub needs sandbox-safe shebangs; the `daemon.py` import must
   not run its `__main__`.
2. `pkgs/apps/owe.nix`: `patches = [ ./owe-shell-release.patch ];` with a
   CARRIED comment, and `"shell-restart-handoff"` in `mesonCheckFlags`.
   → verify by `nix build '<owe drv>^*'`: the test runs and passes. Then the
   same build with the shell.c hunk removed from the patch fails on it.
   Deps: 1
   Traps: package tier (§6). The new file needs `git add`.

## Tests

- owe's build (`doCheck`): `shell-restart-handoff` green; red without the fix.
- `checks.plugin` (VM tier) against the patched owe.
- `nix fmt -- --ci`, statix, deadnix: clean.

## Rollback

Revert the commit. owe goes back to 0.2.21 as upstream ships it, and the race
in #2160 can come back.

## Deviations

- codex-diff r1 F1: the guard now covers a release only. An enable that times
  out keeps upstream's `setPluginEnabled` fallback: if it runs late it saves
  the state owed wants, and at shutdown (`src/daemon/main.c`) there is no
  later retry to recover a skipped enable.
- codex-diff r1 F2: `patchFlags = [ "-p1" "--fuzz=0" ]`, so an owe bump that
  moves the context fails the patch instead of applying it loosely
  (pkgs/AGENTS.md).

## Evidence

- 1: in a dev shell (`nix develop .#owe`, meson), with the fix: `1/1 owe:shell-restart-handoff OK 0.26s`, all three
  `ok:` lines. Without the shell.c hunk: `FAIL: a timed-out release saved the background plugin as off for the next
  shell`. With the fallback forced off (`(1 ||`): `FAIL: a video takes over from a shell with no background plugin`.
  Upstream's `busy-shell-handoff` passes with the fix (37.6 s); it is not in the allowlist, and this plan leaves it out.
- 2: `nix build '/nix/store/dl95vv7905a7zk733xrhqk0rgk5llrrb-owe-0.2.21.drv^*'` → rc 0,
  `12/16 owe:shell-restart-handoff OK 0.26s`, `Ok: 14 Fail: 0`, out `/nix/store/1f0sxbl6xhw8cr403dbhr3rqrwr9bqy0-owe-0.2.21`.
- 2 red: the patch cut to its test hunks only, drv `/nix/store/g16m0c9vq9xfwpr86as5jxpqxdkpczrs-owe-0.2.21.drv` →
  rc 1:

  ```text
  owe> 17:49:29.424 owed[1245] WARN ../src/daemon/shell.c:60: shell background disable failed: omarchy-shell is not responding
  owe> background setSuspended false
  owe> background setSuspended true
  owe> shell setPluginEnabled omarchy.background false
  owe> FAIL: a timed-out release saved the background plugin as off for the next shell
  owe> 12/16 owe:shell-restart-handoff FAIL 0.23s exit status 1
  ```

  The patch was then restored, and `cmp` matched the saved copy. The drv is back to `dl95vv79…`.
- statix, deadnix, `nix fmt -- --ci`: clean. No `generated-checks.sh` target reads owe.
- 2 (manager rerun): `nix build <owe drv>^* --rebuild` → `13/16 owe:shell-restart-handoff OK 0.25s`, `Ok: 14 Fail: 0`;
  in a scratch worktree with the shell.c hunk removed → rc 1, `FAIL: a timed-out release saved the background plugin
  as off for the next shell` after `shell setPluginEnabled omarchy.background false`
- O1: owe build log → `owe:shell-restart-handoff OK` (evidence 2), red without the shell.c hunk (2 red)
- O2: dev-shell run with the fallback forced off → `FAIL: a video takes over from a shell with no background plugin` (evidence 1)
- O3: owe build log → `mesonCheckPhase flags:` lists `shell-restart-handoff` (evidence 2)
- O4: `nix build '/nix/store/sn92an9lj7a1a0mxprgii2w25khy0d5n-vm-test-run-nixarchy-plugin.drv^*'` → rc 0, test script finished in 374.48s
- 2 (after review): owe drv rebuilt with both review fixes → `patching file src/daemon/shell.c` (no fuzz), `13/16 owe:shell-restart-handoff OK 0.30s`, `Ok: 14`
- final tree: 239 generated checks and `vm-toplevel` → rc 0; statix, deadnix, fmt clean; `checks.plugin` (drv `rzs3d47r…`) → rc 0, 349.97 s

## Review triage

- codex-diff r1: 2 findings
- codex-diff r1 F1 [blocker] the guard also drops the enable fallback, so a shutdown during a shell restart can leave the background off => fixed (deviation)
- codex-diff r1 F2 the carried patch applies with stdenv's default fuzz => fixed (deviation)
