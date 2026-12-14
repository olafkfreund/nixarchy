---
status: approved
issue: 2261
intent: intent/2026-12-14-2261-sshd-enable-race.md
---

# Spec: checks.sshd-enable case 25 stops racing under load

## Design

What the case must order, read from `modules/apps.nix:2145-2154`: with the openssh row live, the worker's `grep -qE "$live_row" "$file"` finds it, skips the key gate, and blocks in `nx_lock`'s `flock -w 5 9` (`pkgs/writer-lock.sh:10`). Once it has the lock, the row is commented again, so it refuses with `changed while` (exit 75). The race is that `grep`: when the test's edit lands first, the worker runs the key gate and exits 1.

A worker blocked in `flock` has already passed that `grep`. So `tests/sshd-enable.nix` case 25 replaces both `sleep 1` calls with polls of the kernel's own lock table:

- `/proc/locks` lists each lock as `<dev major>:<dev minor>:<inode>`, and a blocked waiter's line carries `->`.
- A helper `lock_state` prints `held` when the lock file has a line without `->`, and `waiting` when it also has one with `->`. The id comes from `stat -c '%Hd %Ld %i'`, printed as `/proc/locks` prints it (`%02x:%02x:%s`).
- After the holder starts, poll for `held`. After the worker starts, poll for `waiting`. Then edit the file.
- Each poll tries every 0.1 s for at most 20 s. On timeout the case fails with a line naming the state it waited for, so a broken worker fails the check rather than hanging it.

The holder keeps `sleep 30`, and the worker's own 5-second `flock -w` still bounds how long it waits once the test edits the file. Both tools are already on the check's `PATH` (`coreutils`, `util-linux`).

## Alternatives rejected

- **Longer sleeps.** That makes the race rarer, not gone, and makes every run slower.
- **Polling `flock -n` for the holder, and a process scan for the worker.** `flock -n` answers only "is it held", not "is the worker waiting". A scan of `/proc/*/cmdline` for `flock -w 5 9` sees the process before it has asked for the lock, which is the same race in a smaller window. `/proc/locks` lists a waiter only once the kernel has queued its request.
- **A hook inside the worker that signals it has snapshotted.** That adds test-only code to a shipped script.

## Risks

- `/proc/locks` must be readable inside the build sandbox. Nix mounts `/proc` there. If it is not readable, every poll times out and the case fails loudly with its own message, never silently.
- In the sandbox's pid namespace, the pids in `/proc/locks` can be 0. The design matches the device and inode, never the pid.

## Verification

- O1: `nix build .#checks.x86_64-linux.sshd-enable` → exit 0, case 25 passes. The case's source has no `sleep 1` between the holder, the worker and the edit (`grep` of the case).
- O2: break proof. Make the worker's refusal at `modules/apps.nix:2153` a no-op, then watch case 25 fail with `case 25: FAIL`. Restore it.
- O3: break proof in the other direction. For the old case and the new one, export a `grep` function that sleeps 3 s before running the real `grep`, so the worker's check is slow, the way it is under load. The old case fails with exit 1 and "sshd needs a key from you first", which is #2261's output. The new case passes.
