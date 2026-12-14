---
status: draft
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

- The race is the worker's pre-lock `grep -qE "$live_row" "$file"` (`modules/apps.nix:2145`). If the test's edit lands first, the worker runs the key gate and exits 1 ("sshd needs a key from you first") instead of refusing with `changed while` (exit 75, `modules/apps.nix:2151-2153`).
- A worker blocked in `nx_lock`'s `flock -w 5 9` (`pkgs/writer-lock.sh:10`) has passed that `grep`. So case 25 orders on the kernel's lock table, `/proc/locks`, not on sleeps.
- The lock file is matched by device and inode, as `/proc/locks` prints it (`%02x:%02x:<inode>`, from `stat -c '%Hd %Ld %i'`), never by pid: the sandbox's pid namespace can show pid 0.
- `held`: a line for the lock without `->`. `waiting`: also a line with `->`, which the kernel writes only once it has queued the request.
- Each poll tries every 0.1 s for at most 20 s. On timeout it prints the state it waited for and the case fails. The holder keeps `sleep 30`; the worker's own `flock -w 5` still bounds its wait after the edit.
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

   In `case25()`, replace the first `sleep 1` with `await_lock "$lock" held || { kill "$holder"; return 1; }`. Replace the second with `await_lock "$lock" waiting || { kill "$holder" "$worker"; return 1; }`. Nothing else in the case changes.

   → verify with `nix fmt -- --ci`, `nix build .#checks.x86_64-linux.sshd-enable` (exit 0), and `grep -n 'sleep 1' tests/sshd-enable.nix` showing none inside `case25`. Then run the two break proofs, each on a committed baseline, restoring with `git checkout HEAD --`:
   - **O2:** at `modules/apps.nix:2153`, change `nx_refuse "services.nix changed while …"` to `:`, `git add`, and build: `case 25: FAIL`. Read why it failed: the worker commits, so the exit is 0 and not 75.
   - **O3:** in case 25, export `grep() { sleep 3; command grep "$@"; }` just before starting the worker, and `unset -f grep` right after, so only the worker inherits it. Build the new case: it passes. Build the same change on `origin/main`'s case in a scratch tree (`git worktree add --detach`): exit 1, with "sshd needs a key from you first" in its `err25`.

   Deps: none
   Traps: §1, read why each red run failed and prove the break landed (`git diff`). §5, `git add` before evaluating, and restore with `git checkout HEAD --`, never `git checkout --`; the scratch tree is `git worktree add --detach` under `/mnt/data/vmtest`. §5, in a Nix `''` string, `$(…)` and `$VAR` are literal and only `${` needs `''${`. §5, the editor hook may reformat `.nix`: run `nix fmt` and read `git diff --stat`. `checks.grep-q-pipefail`: no pipe into `grep -q`. §6, this is the cheap tier: under `flock /mnt/data/vmtest/codex-build.lock`, one at a time.
   Skills: none

## Post-merge

1. None. It is a check change.

## Tests

- `nix build .#checks.x86_64-linux.sshd-enable` → exit 0.
- The generated tier (`.github/scripts/generated-checks.sh generated`) → exit 0, on `main`'s pin, plus an edge trial merge, since `sshd-enable` is in that set.
- `nix build .#checks.x86_64-linux.grep-q-pipefail` → exit 0.

## Rollback

Revert the commit. Case 25 returns to its two sleeps and its race.

## Deviations

None yet.

## Evidence

## Review triage
