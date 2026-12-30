# Working on CI: workflows, scripts, runners and the cache

Read the root `AGENTS.md` first; this register adds the rules for `.github/`.
The incidents and measurements behind each rule are in
`docs/internals/lessons/04-checks-nothing-runs.md`,
`docs/internals/lessons/06-running-the-checks.md` and
`docs/internals/lessons/13-reading-tools.md`. A workflow change is a CI-gate
change: propose it, and a human merges it (root §11).

## A check has to run, and has to be able to fail

- **A new `checks.<name>` needs no workflow edit.** `build.yml`'s `omarchy` job
  builds everything `.github/scripts/generated-checks.sh` emits, which is every
  check not on its `claimed` or `exempt` list. Confirm it ran by reading that
  step's list in the run log. Touch a workflow only when the check needs a job
  it lacks (a VM, a runner label, the nightly's budget) (#164, #166, #1015).
- **A check that cannot run reads as a check that passes.** A
  `continue-on-error` step must fail loudly somewhere else, the nightly or the
  summary, or it is decoration.
- **A required check that concluded `skipped` passes the merge gate.** Jobs
  that need a gate run under `!cancelled()` and fail first when the gate did
  not succeed. Measure the merge state (`gh pr view --json mergeStateStatus`),
  not the conclusion (#1144, #1134).
- **A gate that evaluates a subset of what ships cannot see a break outside
  it.** The nixpkgs bump is gated on every output in
  `.github/scripts/cache-allowlist.sh` plus each probe in `data/pin-fix.nix`;
  a refusal opens a draft `update/nixpkgs-blocked` pull request rather than
  exiting quietly (#1457, #1459).
- **`tests/demo/` scenes are packages no workflow builds.** Grep them in every
  rename or deletion of a user-facing command.
- **After a deliberate change to how something works, ask what a red check
  asserts before asking what broke** (#436).

## Shell in workflows and scripts

- `mapfile < <(cmd)` cannot see that `cmd` failed: `out=$(cmd) || die`, then
  split. If an empty list is not a legitimate answer, say so.
- `set -e` does not reach inside `$(...)`: write `x=$(cmd) || return` (#1602).
- A variable named like an exported one stays exported, even `local`: no
  `out`, which every builder exports (#1942).
- `read` with a whitespace IFS drops an empty first field: split a field that
  may be empty by expansion (#1010).
- Widening a script's output format breaks whoever read the narrow one:
  `grep -rn <script> .github/` before changing what it emits (#742).
- A hand-maintained list fails open; a derived number measures a proxy; a
  guard can fail closed (`readme-counts.sh` needs the new number word in the
  same PR). Prefer a comparison that names the missing item.
- A check must not write into the caller's state: isolate `XDG_*` and the
  tool's own `*_HOME`, and assert the real file is untouched (#802).

## The cache

- nixarchy.cachix.org is the free tier, 5 GB, evicting what was downloaded
  longest ago. Every `cachix-action` has `skipPush: true`.
- Closures are pushed only from `main` and the newest `update/nixpkgs-*` bump
  branches, and only what `.github/scripts/cache-allowlist.sh` names.
  Adding something means adding it to the allowlist in the same PR;
  `.github/scripts/cache-budget.sh` fails `system-build` over 3 GB. Unfree
  packages stay off: the cache is public (#697, #1461, #1231).
- Upload an entry in the job that builds it: a check a pull request proved
  builds nothing on `main` (#2471, `checks.cache-budget`).
- Check results are pushed as single proof paths
  (`.github/scripts/cachix-push.sh --proof`), which is how
  `.github/scripts/build-unless-proven.sh` skips what already passed.
- The nightly `repush` job rebuilds allowlist entries the probe finds missing.
  Every job that can land on p620 runs `.github/scripts/root-flake.sh` right
  after checkout (`checks.root-flake`) (#1909).
- A 522 from the public cache means "ask the API": it cannot tell missing from
  broken (#767, #788). `cachix use` replaces the substituter list; count
  downloads per cache in the run log, not the config (#1294).

## Runners and concurrency

- Four self-hosted runners, all on p620, share one nix store.
  `gh api repos/olafkfreund/nixarchy/actions/runners` is the source of truth.
- The `nixarchy-install-vm-{1,2}` groups admit two installs at a time: two
  succeed, three or four fail (measured on an idle p620; a desktop in use is a
  third tenant). A ref's slot is `cksum(GITHUB_REF) % 2`.
- `.github/scripts/vm-host-free.sh` keeps an install and edge's `verify` from
  overlapping (#1365).
- **A deploy to p620 kills every install in flight**: check the queue and
  announce on the bus first.
- GitHub keeps one pending job per concurrency group, and a newcomer cancels
  the queued one. Eviction starts at the second pending job; it reads
  `cancelled`, disables auto-merge, and a re-run reaps itself. Re-trigger when
  nothing is queued, not when nothing is running (#548).
- **`cancelled` has three causes**: eviction ("Canceling since a higher
  priority waiting request"), `timeout-minutes` ("exceeded the maximum
  execution time"), and a p620 switch restarting the runners (no failed step,
  jobs ending at one second). Read
  `gh api repos/<o>/<r>/check-runs/<job-id>/annotations` and
  `gh run view <id> --json jobs`; `gh pr checks` prints `cancelled` as
  `fail`. A timeout can hide a real failure: read the log for failed builds.
- Cancel the runs of a draft PR, or of superseded commits after a merge, so
  they do not hold an install slot.

## Reading results

- A check summary can describe the commit before your push: compare
  `gh pr view <n> --json headRefOid` with what you pushed.
- An evaluation error aborts the whole batch: siblings that say "has no built
  result here" never ran.
- `nix log` also asks the substituters: filter logs by mtime against the job's
  window (#1856).
- When a timing changes, diff the toolchain lines of a fast and a slow log
  before the code (`nix-installer-action@main` moves) (#1150).
- The owner deletes failed runs by hand, so a run link can 404: the digest in
  the issue is the evidence (#1602).
- A commit message holding a skip-CI marker anywhere skips the push and PR
  workflows; a squash merge uses the PR body as the message (root §8).

## The API budget

The account has 5,000 core requests an hour, shared by every session, the
desktop's pollers and the schedule watchdog. `gh run watch` and
`gh pr checks --watch` need `--interval 60` or more; a loop around
`gh pr view` wants minutes between iterations (#1948).
