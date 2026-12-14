---
status: approved
issue: 2261
spec: spec/2026-12-14-2261-sshd-enable-race.md
tiers:
  1: "standard — new polling logic in a check that orders processes; route-outcomes.py suggest test standard printed 'standard no history'"
reviewers:
  - codex (plan): agent-team plan review, since the one step is not light
  - codex (diff): agent-team diff review, by a provider other than the implementer
files:
  - tests/sshd-enable.nix
  - plan/2026-12-14-2261-sshd-enable-race.md
dependencies: []
---

# Plan: checks.sshd-enable case 25 stops racing under load

Decisions carried over from the approved spec:

- The race is the worker's pre-lock `grep -qE "$live_row" "$file"` (`modules/apps.nix:2146`). If the test's edit lands first, the worker runs the key gate and exits 1 ("sshd needs a key from you first") instead of refusing with `changed while` (exit 75, `modules/apps.nix:2151-2153`).
- A worker blocked in `nx_lock`'s `flock -w 5 9` (`pkgs/writer-lock.sh:10`) has passed that `grep`. So case 25 orders on the kernel's lock table, `/proc/locks`, not on sleeps.
- The lock file is matched by device and inode, as `/proc/locks` prints it (`%02x:%02x:<inode>`, from `stat -c '%Hd %Ld %i'`), never by pid: the sandbox's pid namespace can show pid 0.
- `held`: a line for the lock without `->`. `waiting`: also a line with `->`, which the kernel writes only once it has queued the request.
- Each poll tries every 0.1 s for at most 20 s. On timeout it prints the state it waited for and the case fails. The holder still holds for 30 s; the worker's own `flock -w 5` still bounds its wait, so the test must see the waiter and release the holder within those 5 s.
- The holder becomes `flock -F "$lock" sleep 30 &`. The old `( exec 8>>"$lock"; flock 8; exec sleep 30 )` takes the lock in a `flock` subprocess that exits at once, and in a pid namespace `/proc/locks` can then omit the row, so `held` would never be seen (Codex plan review r1, reproduced). `tests/stall-watch.nix:79` already uses the `-F` form.
- Rejected: longer sleeps (rarer, not gone), `flock -n` plus a cmdline scan (the scan sees the waiter before the kernel queues it), and a test hook in the shipped worker.
- No shipped code changes. `coreutils` and `util-linux` are already in the check's `nativeBuildInputs` (`tests/sshd-enable.nix:21,28`).

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 Case 25 edits the file only after the holder holds the lock and the worker is queued for it; no fixed sleep orders them | `nix build .#checks.x86_64-linux.sshd-enable` → exit 0; case 25 has no `sleep 1` | pre-merge |
| O2 The case still fails when the refusal it guards is removed | break proof: refusal at `modules/apps.nix:2153` made a no-op → `case 25: FAIL` | pre-merge |
| O3 A slow worker check that failed the old case leaves the new case passing | break proof: an exported `grep` that sleeps 3 s, old case → exit 1 with "sshd needs a key from you first", new case → passes | pre-merge |

## Steps

1. `tests/sshd-enable.nix:244-260`, case 25. Above `case25()`, add two functions:
   - `lock_state <file>`: read the id with `stat -c '%Hd %Ld %i'` and format it with `printf '%02x:%02x:%s'`. Print `waiting` if a line of `/proc/locks` containing ` <id> ` also contains `->`; otherwise `held` if one without `->` contains it; otherwise `free`.
   - `await_lock <file> <state>`: poll `lock_state` every 0.1 s for at most 200 tries. Return 0 when it prints the state. Otherwise print `case 25: lock never reached <state>` to stderr and return 1.

   In `case25()`, replace the holder line with `flock -F "$lock" sleep 30 &` (keep `holder=$!`), replace the first `sleep 1` with `await_lock "$lock" held || { kill "$holder"; return 1; }`. Replace the second with `await_lock "$lock" waiting || { kill "$holder" "$worker"; return 1; }`. Nothing else in the case changes; the `mkdir -p` of the lock's directory stays, and `flock` creates the file.

   → verify with `nix fmt -- --ci`, `nix build .#checks.x86_64-linux.sshd-enable` (exit 0), and `grep -n 'sleep 1' tests/sshd-enable.nix` showing none inside `case25`. Then run the two break proofs, each on a committed baseline, restoring with `git checkout HEAD --`:
   - **O2:** at `modules/apps.nix:2153`, change `nx_refuse "services.nix changed while …"` to `:`, `git add`, and build: `case 25: FAIL`. Read why it failed: the worker commits, so the exit is 0 and not 75.
   - **O3:** in case 25, export `grep() { sleep 3; command grep "$@"; }` just before starting the worker, and `unset -f grep` right after, so only the worker inherits it. Build the new case: it passes. Build the same change on `origin/main`'s case in a scratch tree (`git worktree add --detach`): exit 1, with "sshd needs a key from you first" in its `result` (the worker prints it on stdout), which the failure log shows.

   Deps: none
   Traps: §1, read why each red run failed and prove the break landed (`git diff`). §5, `git add` before evaluating, and restore with `git checkout HEAD --`, never `git checkout --`; the scratch tree is `git worktree add --detach` under `/mnt/data/vmtest`. §5, in a Nix `''` string, `$(…)` and `$VAR` are literal and only `${` needs `''${`. §5, the editor hook may reformat `.nix`: run `nix fmt` and read `git diff --stat`. `checks.grep-q-pipefail`: no pipe into `grep -q`. §6, this is the cheap tier: under `flock /mnt/data/vmtest/codex-build.lock`, one at a time.
   Skills: none

## Post-merge

1. None. It is a check change.

## Tests

- `nix build .#checks.x86_64-linux.sshd-enable` → exit 0.
- `nix build --keep-going` of every target `.github/scripts/generated-checks.sh generated` prints → exit 0, on `main`'s pin and on an edge trial merge, since `sshd-enable` is in that set.
- `nix build .#checks.x86_64-linux.grep-q-pipefail` → exit 0.

## Rollback

Revert the commit. Case 25 returns to its two sleeps and its race.

## Deviations

- Step 1: the lock id comes from the holder's own record, `/proc/$holder/fdinfo/*`'s `lock:` line (`holder_locked`), not from `stat -c '%Hd %Ld %i'`. On a Btrfs subvolume `stat` reports the subvolume's device and `/proc/locks` the filesystem's, so the planned lookup would never match on a nixarchy install (`/` and `/nix` are Btrfs subvolumes, `installer/disk-config.nix`). The kernel prints both the fdinfo line and `/proc/locks` with the same function, so the ids are equal by construction. `held` becomes "the holder's fdinfo has a lock", `waiting` becomes "`/proc/locks` has a `->` line with that id"; the helpers are `holder_locked`, `worker_queued` and `await`. Found by the Codex diff review (r1 F1).
- Outside the plan's `files:`: `tests/AGENTS.md` gains "Order processes on a lock by the kernel's table, not by sleeps (#2261)", with the two general traps this step hit (a holder that is not the locking process, and Btrfs device numbers). The repository's rule puts a general lesson in the same PR as the fix (AGENTS.md, "Write back what cost you an hour"); `tests/AGENTS.md` is where somebody writing a check looks.

## Evidence

- 1: `tests/sshd-enable.nix` (`holder_locked`, `worker_queued`, `await`, the `flock -F` holder); `nix build .#checks.x86_64-linux.sshd-enable` → exit 0, `case 25: ok`; no `sleep 1` left in `case25`. Proofs below rerun on the fdinfo version, same results. Not run on a Btrfs build directory: none writable here.
- O1: `nix build .#checks.x86_64-linux.sshd-enable` → exit 0, `case 25: ok`
- 1 red: O2, refusal at `modules/apps.nix:2153` replaced by `:` → exit 1, `case 25: FAIL (exit 0)`, "enabled openssh in …/services.nix": the worker committed
- O2: refusal removed → `case 25: FAIL (exit 0)`
- O3: exported `grep() { sleep 3; command grep "$@"; }` for the worker only → new case exit 0 (`case 25: ok`); the same on `origin/main`'s case (f1c5100c) → exit 1, `case 25: FAIL (exit 1)`, "sshd needs a key from you first." (#2261's output)
- 1: at 9aec5f27 (merged with main 3ddf8a0e), `nix build --keep-going` of every `generated-checks.sh generated` target → exit 0, 231 targets; `grep-q-pipefail` and `why-pointers` → exit 0
- 1: edge trial merge c3c9c32b (9aec5f27 into edge f90fd988), the same set → exit 0, 233 targets

## Review triage

- codex-diff r1: 1 finding
- codex-diff r1 F1 On a Btrfs subvolume, `stat`'s device differs from the one `/proc/locks` prints, so the lookup reads `free` and case 25 fails => fixed (id read from the holder's fdinfo; see Deviations)

- codex-plan r1: 3 findings
- codex-plan r1 F1 [blocker] The kept holder takes the lock in a `flock` subprocess that exits, so a pid-namespaced `/proc/locks` can omit it and the `held` poll times out => fixed (holder becomes `flock -F "$lock" sleep 30 &`)
- codex-plan r1 F2 O3 looked for the prompt in `err25`; the worker prints it on stdout, into `result` => fixed (step 1 names `result`)
- codex-plan r1 F3 The tier test named only the command that lists targets => fixed (Tests name the `nix build` of them)
