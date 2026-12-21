# Testing: what to run, what it costs, and how to trust the result

Checks are built one at a time by name. `nix flake check` is not how this repository works.

```bash
nix build .#checks.x86_64-linux.<name> --print-build-logs
```

`tests/AGENTS.md` has the table of what each check proves and where it runs. This file is
how to use them.

## Which checks your change can reach

```bash
.github/scripts/generated-checks.sh            # the checks CI builds on every PR, one per line
.github/scripts/generated-checks.sh claimed     # checks a specific job builds (VMs, big runners)
```

Build every generated check, plus each claimed check whose files you touched. Whatever CI
already built is a cache hit from `nixarchy.cachix.org`, so "all of them" costs only what your
change rebuilds. One evaluation error aborts the whole batch, and the other checks then report
"no built result" without having run (§13 (Reading what a tool is actually telling you)):

```bash
set -o pipefail
checks=$(.github/scripts/generated-checks.sh) && [ -n "$checks" ] || { echo "no check list" >&2; exit 1; }
nix build --no-link --keep-going $checks
```

Capture the list first: an empty `$(...)` leaves `nix build` with no targets, and it then
builds the flake's default package and reports success.

Then the linters CI runs:

```bash
nix fmt -- --ci
nix run nixpkgs#statix -- check .
nix run nixpkgs#deadnix -- --fail .
```

## Tiers, by cost

| tier | examples | needs | run it |
|---|---|---|---|
| cheap | `runCommand` checks, evaluation checks, linters | any machine | always, before every push |
| package | `omarchy` (the vendored tree), large packages | minutes of CPU, a few GB | when your change touches the package |
| options shards | `options-system`, `options-home`, `options-microvm`, `options-files` | several GB of RAM each | when you touch an option; one at a time on a small machine |
| VM | `session`, `coexist`, `integration`, `microvm-*` | KVM (`/dev/kvm`), 10-60 minutes | when you touch what they boot; see `environment.md` |
| install | `install`, `free-space`, `installer-refusal` | the project's self-hosted runners | CI runs these; say in the PR you did not |

What cannot run on your machine is named in the PR as not run, with the reason. That is a
complete answer; silence is not.

## Prove the check fails (§1 (Prove your check fails))

A check that has never been seen failing has never been seen working. For every check you
write or rely on for your fix:

1. Commit a known-good baseline, so there is something to restore.
2. Break the thing: revert the fix, reintroduce the bug. Confirm the break landed with
   `git diff`; a `sed` that matched nothing is a silent no-op (§1).
3. Build the check. Watch it fail. Keep the output.
4. Restore with `git checkout HEAD -- <path>` (not `git checkout -- <path>`, which restores the
   index, and the index holds the break once a flake needs it staged (§5 (Git and flake mechanics that bite))).
5. Build it again. Watch it pass. Paste the red output in the PR.

Traps that produced fake green results here:

- `nix build ... | tail` exits with tail's status. Use `set -o pipefail`, or do not pipe.
- Run verification loops as bash scripts. zsh does not word-split, so a loop over `$names`
  iterates once.
- `--impure` reads your shell's environment: `NIXPKGS_ALLOW_UNFREE=1` answers for the config
  you passed. `env -u NIXPKGS_ALLOW_UNFREE` before concluding anything about unfree packages.
- A green break may be a property provided twice. Grep the whole tree for a second place that
  already does the thing.
- A `runCommand` check runs under `set -e`: a probe that fails ends the build at that line,
  before your message or the cases after it. Capture its status with `cmd || rc=$?` (#2367).
- A break that leaves a variable unused fails ShellCheck (SC2034) in the package build, so the
  red you see is the linter's, not the check's. Break with a pattern that never matches
  instead of deleting the line that uses the variable (#2367).

## Both Omarchy pins

A change to `edge-candidate`, or one that `main` and edge both carry, runs its checks twice:
once on the commit edge adopts, once in a scratch worktree set to `main`'s tag pin (copy the
omarchy `url` and `omarchyVersion` from `origin/main`'s `flake.nix`, then `nix flake update
omarchy`). §8 (Commits and pull requests) has why: edge's own CI rebuilds every cheap check
under the tag too.

## Reading a red CI run

- Read the job's conclusion, not the summary column. `gh pr checks` prints `cancelled` as `fail`.
  `gh run view <id> --json jobs` tells them apart.
- `cancelled` has three causes: a timeout (the check-run annotation says "exceeded the maximum
  execution time"), an eviction from a concurrency group, and a queue cancel ("higher priority
  waiting request"). Only the first is about your code. §6 (How to run the checks, and what each one costs).
- A check summary can describe the commit before your push. Compare `gh pr view <n> --json
  headRefOid` with the commit you pushed.
- Is `main` red too? Then it is probably not yours. §10 (When a check fails for reasons unrelated to your change).
- Poll GitHub at 60 seconds or more. The API budget is shared by everyone working on the
  account's repositories.

## Flaky or broken

Do not retry until green. A flaky pass is a bug report you deleted (§10).

1. Run the failing check alone, on an otherwise idle machine. VM guests have their own
   timeouts, and a busy host turns "slower" into "failed" (§6).
2. Compare with `main`: build the same check on `origin/main` with `--rebuild`.
3. If it fails on both, or only sometimes, capture where it stops (a scratch copy of the check
   that prints the guest's log is fine; never commit fixture contents to a log) and file it.
   #2193 is the example: a TCG guest hanging in early kernel boot, separated from the pin bump
   that first showed it by five runs and a diff of the runner.
4. If it fails only on your branch, it is yours. Find the cause before retrying; after two
   failed attempts, ask.

The incidents behind each check-writing rule (§1, §3, §4) are kept whole in
[`docs/internals/lessons/`](../../../docs/internals/lessons/), one page per section of the root.
