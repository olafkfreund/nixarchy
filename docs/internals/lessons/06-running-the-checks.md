# §6. How to run the checks, and what each one costs: history and cases

Moved verbatim from the root [`AGENTS.md`](../../../AGENTS.md) (#2302). The rule
itself stays in the root's §6, in a line or two; this page keeps the
incidents, measurements and reasoning behind it. Section references below
("§N", "above", "this file") are to the root as it stood when the text
was written.

## 6. How to run the checks, and what each one costs

Checks are built one at a time by name — `nix flake check` is not how this
repo works:

```sh
nix develop                                     # nixd, statix, deadnix, qemu, gh
nix fmt                                         # CI runs `nix fmt -- --ci`
nix run nixpkgs#statix -- check .
nix run nixpkgs#deadnix -- --fail .
nix build .#checks.x86_64-linux.<name> --print-build-logs
```

Know the price before you pay it, and pick the cheapest check that can answer
your question:

| check | what it proves | cost |
|---|---|---|
| `options-system`, `options-home`, `options-microvm`, `options-files` | every option asserted in both states, as four parallel shards (#1463): three cut by fixture family, `files` is everything that is not a case | evaluation only; peak RSS per shard is measured, not guessed (the whole check was ~11.5 GB) |
| `options-shards` | every case is in exactly one shard | names only, seconds |
| `package-delta`, `config-delta`, `patched-files`, `release-notes`, `review-pins` | scripts against fixtures | seconds |
| `vm-toplevel`, `reference-toplevel` | the closures build | eval plus a fetch |
| `omarchy` (package) | the vendored tree assembles | minutes |
| `installer-ui`, `installer-wizard` | the installer's screens and questions | minutes |
| `session`, `coexist`, `integration`, `plugin` | booted VMs | ~10–20 min each |
| `install` | full install onto a blank disk, reboot, rebuild-builds-nothing | self-hosted, one of the two install slots |
| `free-space` | install beside an existing OS, which survives | same job, same nix invocation |
| `installer-refusal` | a dark substituter is refused, disk left intact | ~2–3 min, same job — a VM too |
| `install-iso-net`, `iso-budget` | the network ISO installs and fits | nightly only |

**What nixarchy.cachix.org holds is a list, not whatever CI built.** It is the
free tier: 5 GB, and when full it deletes what was *downloaded* longest ago. A
push is not a download. Every job used to push its whole store diff, pull
requests included, and on 2026-09-15 that evicted every KVM MicroVM runner and
31 of 34 check proofs. Every PR then rebuilt every check and could not finish
(#697). Now:

- every `cachix-action` has `skipPush: true`, and a guard fails otherwise;
- closures are pushed from `main`, and from the newest dated `update/nixpkgs-*` bump branches minus commit-specific paths (#1461; the free tier evicts by last download, so an unmerged bump goes first), and only what
  `.github/scripts/cache-allowlist.sh` names, each entry with the reason someone
  downloads it. One entry is there for availability rather than build cost:
  the box checks' pinned base images, because Docker Hub is not ours (#788, #800);
- check results are pushed from any ref by `cachix-push.sh --proof`, as a
  single path, which is how `build-unless-proven.sh` skips what already passed;
- `cache-budget.sh` fails the `system-build` job when the allowlist would cost more
  than 3 GB: a nixpkgs bump that needs the cargo carry pushes codex too, so a
  bump may now evict the previous commit's coldest paths (#1231, #1738).

Adding something to the cache means adding it to the allowlist in the same PR,
and the budget step tells you what it costs. Unfree packages stay off: the
cache is public.

`install`, `free-space` and `installer-refusal` are one job.
`install-check.yml` builds all three in a single `nix build --max-jobs 3`,
so they **overlap** rather than run in sequence — the old serial model, and
its "55 minutes of a 58-minute job" sum, no longer exists. What governs your
merge latency now: the build step took **16–19 minutes on a warm store**
(runs 34573539340, 34509257501, 2026-09-10/11) against a 90-minute timeout,
and a cold store can push it toward that limit (#434 timed out at the cap
three times). There are **four self-hosted runners, all on p620** —
p620-nixarchy, p620-nixarchy-2, -3 and -4 (2026-09-13; p510's runners are no
longer registered). `gh api repos/olafkfreund/nixarchy/actions/runners` is the
source of truth, not this sentence. They carry identical labels and **share
p620's one nix store** through its daemon, so a re-run starts warm. The
`nixarchy-install-vm-{1,2}` concurrency groups still admit **two relevant
install jobs at a time** (#555, #587), and with every runner on one host that
cap matters more, not less. Two is the measurement, not a guess: 2 concurrent
installs both succeed, 3–4 all fail at the in-guest timeout (2026-09-09).
**That measurement assumed an idle box, and p620 is not one** — it is also
somebody's desktop. On 2026-09-18 two installs ran concurrently, which the
line above says is fine, and both crawled: 5516 s and 2967 s against the 1526 s
the same job takes alone. The first hit the 90-minute cap having *finished* its
steps at minute 88. p620 was carrying a logged-in Hyprland session, k3s and a
browser at load 5, and an agent was running small `nix build`s alongside. Two
is the cap for two installs and *nothing else*; a desktop in use is a third
tenant that the number never counted.
**Four runners do not mean four installs** — the runners also serve the
install check, edge's `verify`, the nightly and releases, and raising the cap needs a new measurement on this
host, not a runner count. A ref is assigned its slot by
`cksum(GITHUB_REF) % 2`, so a pull request's re-runs queue behind themselves
rather than migrating. Every push to your branch cancels and restarts your own
run (deliberate — a PR only needs an answer about its current head), but
batching your pushes is a courtesy to everyone else's merge latency.

**A deploy to p620 kills every install in flight.** Switching the system
restarts the runner services, and each running job reports `failure` with
*"The operation was canceled"* and no failed step — which reads as neither an
eviction nor a timeout. On 2026-09-13 two installs, 28 and 78 minutes in, ended
at the same second, 25 seconds before all four services came back. Check the
queue and announce on the bus before switching p620; and when unrelated jobs
die at one timestamp, read the runner units' `ActiveEnterTimestamp` before
either log.

**The mechanism, because getting it wrong costs hours.** GitHub retains
**one PENDING job per concurrency group**, and `cancel-in-progress: false`
means a newcomer cancels the *queued* job, not the *running* one. So:

- a **running** job blocks nothing — `main` building plus one PR pending is
  fine;
- eviction begins at the **second pending** job in the same group;
- the evicted job reports `cancelled`, which renders as a failure and
  **silently disables auto-merge**, and a re-run reaps itself — the only
  escape is a new head commit (#548).

Three separate supervisor designs were written here on the assumption that a
*running* job was the blocker. All three waited for a condition that never
came, and achieved nothing across about ninety minutes. The rule that works:
re-trigger when nothing is **queued**, not when nothing is running.

And read the JOB's conclusion, never the column: `gh pr checks` prints
`cancelled` as `fail`, so an eviction and a real failure look identical in the
summary. `gh run view <id> --json jobs` tells them apart, and the difference
decides whether you re-trigger or read a log.

And `cancelled` has a second cause that looks exactly like the first: **a job
that hits its `timeout-minutes` also reports `cancelled`**, with no failed
step. Twice in one day a timed-out `omarchy` job was read as an eviction and
re-run; the re-run passed because the first attempt had warmed the cache, which
confirmed the wrong diagnosis. The annotation is the only thing that tells
them apart — `gh api repos/<o>/<r>/check-runs/<job-id>/annotations` says
*"exceeded the maximum execution time"* for one and nothing of the kind for
the other. The duration is a hint (a timeout ends at the limit), not proof.

**A check summary can describe the commit BEFORE your push.** `gh pr checks`
and `gh pr view` read the pull request's recorded head, and GitHub takes a
minute or two to move it after a push. In that window a fresh watcher exits
immediately on the PREVIOUS head's failures -- including ones you have just
fixed, and runs you cancelled yourself. That reads as "my fix did not work".
Check `gh pr view <n> --json headRefOid` against the commit you pushed before
reading any check result, and if the push output was filtered, confirm the
branch moved: `git ls-remote origin <branch>`.

**Do not build a VM check locally while CI has an install job in flight.**
The concurrency group in `install-check.yml` serialises GitHub *jobs*; it
knows nothing about a `nix build .#checks.x86_64-linux.session` you start by
hand on the same machine. All four runners are on p620, and so is your shell
whenever you work there.

What it looks like when you do is not "your build was slow" — it is somebody
else's check failing, on a line that has nothing to do with their change:

    installer # Startup finished in ... 6min 34.738s (userspace)
    installer # systemd-udevd: Worker [441] ... is taking a long time
    installer # systemd-udevd: Worker [441] ... killed
    installer # dhcpcd.service: start operation timed out
    RequestedAssertionFailed: command `udevadm settle` failed (exit code 1)

Six and a half minutes for a userspace boot that normally takes seconds.
`udevadm settle` did not break; it was starved. This is §6's own lesson from
the other side — **a guest-side timeout is a hidden concurrency limit**, and
host-side timeouts scale with the box while guest-side ones do not.

**And "I am only measuring it" is the same load.** The rule above reads as
being about VM checks, so six runs of `checks.options` (now four `options-*` shards) -- an *evaluation*
check, the cheap row in the table -- were filed under measurement rather than
under building, and started anyway. They peak at **11.5 GB of RSS each**.
What makes a local build disruptive is the memory and the cores it takes from
the guests, not which row of the table it sits in; a benchmark that has to be
run repeatedly is worse than a build, because one is a single cost and the
other is a loop.

**This paragraph originally blamed those runs for an install timeout, and the
evidence does not support it.** Written 2026-09-17 and checked the next day
against `/nix/var/log/nix/drvs` mtimes: the install job that timed out started
at 13:46:35, the last of those runs finished at **13:45:44**, and there is not
one `nixarchy-options` build inside its 90-minute window. Three sit in the 46
minutes before it. The causal claim was written from plausibility, at a moment
when owning a mistake felt like the rigorous thing to do, and plausibility is
not evidence in the direction that flatters you either.

It is corrected here rather than deleted, because that is the more useful
lesson: **a rule whose stated reason does not survive checking is a rule the
next reader discards entirely**, and this file's whole premise is that the
reason travels with the rule. The rule stands on its own -- 11.5 GB is 72% of
a hosted runner and a large bite out of this workstation, whoever it collides
with. What was never established is that it collided with anything that day.

And **"this one is small" is the same exemption wearing a different coat.** The
paragraph above was written on 2026-09-18 by an agent who, later the same day,
ran `skill-parity`, `actionlint` and `yq` while two installs were in flight, on
the grounds that they are seconds rather than minutes. Both installs then ran
2–3.5× slow and one died at the cap. The small builds were probably not the
largest weight — the desktop and the second install were — but "probably not
the largest weight" is a judgement made *after* starting, which is exactly the
reasoning the rule exists to stop. The check is `gh run list`, not an estimate
of your own footprint.

**The owner has since set the rule by tier (2026-10-01), and it replaces the
blanket check above.** Waiting for a fully idle CI before *any* local build
stalled every task for hours that day. The installs that did starve were
starved by full p620 system builds from a desktop session, not by
seconds-long checks. So:

| local build | when it may run |
|---|---|
| cheap: `runCommand`, static, evaluation-only, and their break proofs | any time, **one at a time** under `flock /mnt/data/vmtest/codex-build.lock` |
| a package build that is not cheap (the `omarchy` tree, say) | no p620 system build running, and the 1-minute load below 48, and no `install check` `install` job or `omarchy-edge` `verify` job in flight (#1365). Other in-flight CI does not block it |
| a VM check, or an options case shard or `options-files` (`options-shards` is cheap) | at most two at once, with no p620 system build and no self-hosted runner busy: `gh api repos/olafkfreund/nixarchy/actions/runners -q '[.runners[]\|select(.busy)]\|length'` prints `0`. Ask again when the slot is taken, not only before waiting for it, and read an API failure as busy |

"Is a p620 build running" has a trap of its own. `pgrep -f
'nixosConfigurations.p620'` also matches every `nixd` language server (its
`--nixos-options-expr` names the same attribute) and the script doing the
waiting, so it never reaches zero. Anchor it:
`pgrep -fc '^(nix build|nh os build|nixos-rebuild).*p620'`. Print what a gate
matches (`pgrep -af`) once before trusting it.

**The load limit was 12, and it measured the wrong thing (owner, 2026-11-19).**
On a 128-thread host, 12 is 9% of the threads. On 2026-11-19 it held local
package builds for hours at loads of 13 to 15 while CPU and memory pressure
(`/proc/pressure`) read zero; the load came from k3s, the desktop and other
agents' builds, none of which a guest notices. The stalls this tier exists for
came from VM jobs overlapping (#1365 below), which `vm-host-free.sh` guards,
not from load. 48 still leaves most of the machine to the guests.

**The load gate alone admitted a stall (#1365).** On 2026-10-21 a `main`
install froze for five minutes (`clocksource: Watchdog … read timed out`) and
timed out. It shared p620 with a pull request's install, with edge's `verify`,
which had finished booting VMs a minute earlier, and with agents' local builds
that had each passed the load check. Load is a sample: it cannot see a VM job
about to start. CI now enforces the rule on itself:
`.github/scripts/vm-host-free.sh` asks GitHub which VM job is running. An
install waits up to 30 minutes for edge's `verify`, and edge waits before each
VM check for an install. Before a package-tier build, ask both sides; each must
print `free`:
`nix shell nixpkgs#gh nixpkgs#jq -c bash -c 'for a in install edge; do GITHUB_REPOSITORY=olafkfreund/nixarchy .github/scripts/vm-host-free.sh $a; done'`.
Exit 2 means the API did not answer, which is not "free".

A p620 *switch* still kills every install in flight (see above). The tiers
govern builds, not deploys.

**Run the checks locally before you push, all of them (owner, 2026-11-04).**
CI is the confirmation, not the first run. A red found locally is rewritten
in a minute; a red found by CI costs a push, a queue and an install slot.
Before every push, including an `edge-candidate` carry, build every check the
change can reach:

- every target `.github/scripts/generated-checks.sh` prints, plus each claimed
  check whose files you touched. The runners share p620's store, so whatever
  CI already built is a cache hit, and "all" costs only what your change
  rebuilds;
- by the tiers above: cheap now, package tier when its gate is free, VM checks
  and options shards when no runner is busy. Wait for the gate rather than skip it
  and push;
- what cannot run here (the `install` job, a hosted runner's limits) is named
  in the PR as not run locally, with the reason.

The edge carry for #1589 was pushed with only the package ledger built; the
rest of edge's checks met the new quattro commit first in CI.

**The VM tier used to wait for all of CI, and most of CI is not on this machine
(owner, 2026-11-06).** It asked `gh run list` for nothing in flight, but every
job in `build.yml` runs on a hosted `ubuntu-26.04` runner, so each push held
local VMs for 20 to 26 minutes behind work that never touched p620. Only a
self-hosted runner shares it, so that is what the gate now asks. A local VM can
still be running when an install starts, which is why the limit is two rather
than what the 128 threads would allow: two installs is the measurement here, and
three or four failed. Two local VMs side by side is a choice awaiting the same
measurement, so drop to one if a guest starves. An install beside a local VM is
what a guest-side timeout looks like (above), and that failure is yours to read
first.

**Two ways a local VM outlives your attention, both from 2026-09-22.**

- **A wedged `nix build` looks exactly like a working one.** An
  `install-encrypted` build was reported "still running" for hours: it had
  printed `timeout reached; test terminating...`, then sat at 0% CPU for
  **11h17m** against an 85-minute `globalTimeout`, holding a qemu VM while a
  pull request's install check failed on a timing race beside it. The process
  table said alive. `ps -o etime=,%cpu= -p <pid>` against the check's own
  timeout, and the mtime of its log, say wedged. Killing the `nix build` does not
  reap its VM either: a sandbox child runs as a `nixbld` user outside your
  process group, so find it and kill it **by pid**.
- **Never `pkill` by process name on this host.** `pkill -x qemu-system-x86`,
  meant for one throwaway VM, also names every CI install VM on p620. It did no
  harm only because those run as `nixbld` users and the command ran without
  root. Kill the pid you started, and nothing else.

**Three of the four ways to measure parallel memory gave a wrong answer
(#1460).** `/usr/bin/time -f %M` reports the largest single process, not
the sum of the workers. `free` on a desktop also counts everything else the
user is running. A cgroup's `memory.peak` includes file cache, which is
reclaimable. And nix evaluation reads the store heavily, so the same run
read 16.4 GB there and 11.6 GB anonymous. What runs a runner out of memory
is the anonymous part. So run the measured command in its own scope
(`systemd-run --user --scope`), and sample `anon` from that cgroup's
`memory.stat`.

**The GitHub API budget is the account's, not the session's (#1948).** The
owner's account has 5,000 core requests an hour, shared by every agent session
on every host, the desktop's own pollers, and the schedule watchdog on p620
(#1942), which goes blind when it is spent. It ran out on 2026-11-24, 25 and
26. `gh run watch` polls every 3 seconds by default and `gh pr checks
--watch` every 10, several requests a tick, so one watcher costs about 40 a
minute. Pass `--interval 60` or more; fleet-guard refuses either below 30
(nixos_config #3227). A loop around `gh pr view` wants minutes between
iterations, not seconds. `gh api rate_limit` shows what is left.
Our own tools arrive in the daily `update/own-inputs` pull request (#2301);
open a single-input bump by hand only when a fix cannot wait a day.
