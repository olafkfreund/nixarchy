# tests: Evaluation, closures and repository state

Moved verbatim from `tests/AGENTS.md` (#2302), which indexes these sections.

## A drvPath in a derivation's environment is a build INPUT, not a note

`checks.sops-evaluates` (first written as `hypr-rdp-builds`, for the feature removed in #1462) was written to prove a configuration **evaluates**,
by forcing `config.system.build.toplevel.drvPath`. That is the natural way to
write it and it is wrong:

```nix
pkgs.runCommand "…" { drv = cfg.system.build.toplevel.drvPath; } ''…''
```

A `.drv` path in the environment makes that derivation a dependency, so nix
did not evaluate the closure -- it **built the whole system**. The `omarchy`
job went from its usual 6-13 minutes to 45 and a timeout, twice, and the
first read was "cold cache after a flake bump" because a pin had just moved.

Measured before blaming it, which is the only reason it was found:

| | step 9, "Build every check no other job claims" |
|---|---|
| three passing runs on `main` | 6m25s, 12m40s, 12m45s |
| the branch adding this check | 54m, cut at the 45m cap |

The fix is to force the evaluation and leave nothing for nix to chase:

```nix
{ proof = builtins.stringLength cfg.system.activationScripts.setupSecrets.text; }
```

An integer. Same catch -- 3 seconds green on a good pin, 2 seconds red on the
stale one -- against 45 minutes and a timeout.

**The rule:** when a check's subject is evaluation, put a *value* in the
environment, never a store path. A path is an instruction to build. If you
want proof the forcing still happens, assert on something derived from the
value (a length, a count) so a silent change to the shape makes the check
refuse rather than pass.

**It is the same when the path is interpolated into the script.**
`checks.install-seed-shape` (#1179) first compared six systems with
`if [ "${seed.drvPath}" = "${vm.drvPath}" ]` in the `runCommand` body. The
string context made all twelve systems build inputs, and the host load hit 101
before the build was stopped, twice. Compare in Nix (`equal = a == b`, which
ignores context), and print `builtins.unsafeDiscardStringContext` copies.
Print them in an assertion's message, not in `$out`: a path from `self`'s
closure changes with every commit, so in `$out` it ties the check's proof to
the commit and fails the nightly `commit-independent` job (#2276).
**Check before building:** `nix derivation show` on the check's `drvPath`
should list no `nixos-system`, `system-path` or `linux` among its
`inputDrvs`. For that check it lists only `stdenv` and `bash`.

**And a second trap found in the same hour:** `--override-input` does NOT
reach a `builtins.getFlake` inside `--expr`. It applies to installables.

```sh
nix eval --override-input sops-nix <old> --expr 'builtins.getFlake …'  # ignored
nix build --override-input sops-nix <old> .#checks.x86_64-linux.<name> # applies
```

The first form silently evaluates the *current* input, so an experiment that
means to test an old revision tests the new one and reports whatever the new
one does. Verified by printing `f.inputs.sops-nix.rev` and finding the new
hash, after twice concluding something from it.

## A check that reads the config tree cannot see a closure that will not build

The hypr-rdp feature (removed in #1462) was **unbuildable for twelve days**
behind a green suite (#1030). nixarchy pinned sops-nix at a revision whose
`sops-install-secrets` called `buildGo125Module`, which nixpkgs removed on
2026-09-15. The feature requires a sops secret, so every configuration with
it enabled died -- and the error named **Go**.

`tests/options.nix` was not thin about this. It had a sops fixture, an
`rdpOn` fixture enabling hypr-rdp **with a real `passwordSecret`**, and cases
for the unit, the template, the firewall and both refusals. It still could
not see it, for the reason written in its own comment:

> Read as a list of failed assertions rather than by forcing
> `system.build.toplevel`: the point is that THIS assertion fires, and a
> config that fails to build for some unrelated reason would look identical
> from outside.

That reasoning is right for what it was written about, and its consequence is
general. **The `options-*` checks read the evaluated config tree and never force
the closure.** A package that cannot be built -- or, as here, cannot be
*evaluated* -- is invisible to every case in it, however many there are.

`checks.sops-evaluates` closes that for sops-nix, the part that stayed, by forcing
`setupSecrets`'s text, and with it `sops-install-secrets`. Two things about
it worth copying:

- **It costs an evaluation, not a VM.** `buildGo125Module` is an alias that
  `throw`s, so the failure arrives while the activation text is computed. A check
  that needed a booted machine could not have caught this on the pull request
  that introduced it.
- **It is its own check, not a case in `checks.options`.** That check peaked at
  12.9 GB on the hosted runner (#747), before it was sharded (#1463). Its fixtures are tempting; a whole
  system closure evaluation does not belong in it.

**What it still cannot see.** It proves the closure is describable, and says
nothing about a daemon running. hypr-rdp's two live defects (#1031, a headless
output Hyprland 0.56 refused; #1033, an enable that took effect only at next
login) sat past it, which is why hypr-rdp, removed in #1462, is the worked
example. And since #1462 no check activates a sops secret at all:
`checks.session` lost its only one with hypr-rdp, `sops-evaluates` only
evaluates, and `secret-enroll` and `secret-new` drive the `sops` CLI. Anyone
using `nixarchy secret` relies on a decryption at boot that nothing here
runs.

The defects were found by a person configuring three real machines in an
afternoon. The generalisable rule is not about sops: **a feature whose tests
only read its configuration has never been built by anything, and a feature
nothing starts has never been run.**

## The agent-id comparison, and the two ways it could have been useless

`pkgs/omarchy/default.nix`'s menu check now asserts every
`setup.default.agent.*` row's `action` names an id `omarchy-default-agent`
accepts, parsed out of that script in the same derivation (#949). Before it,
the menu named 14 ids and the script accepted 10, and the four extra rows
printed a usage line into a detached terminal nobody sees.

**The parse is the risk, and it has two opposite tails.** Matching nothing
gives an empty set and flags every row -- loud and obvious. Over-matching gives
a set that accepts everything and passes having checked nothing -- a green
light, which is the failure this repository keeps rediscovering. So the check
**refuses an implausible count** (fewer than 10 accepted ids) rather than
reporting one, the way `readme-counts.sh` refuses at zero. Both halves were
seen failing:

    menu rows name agents omarchy-default-agent rejects: ['setup.default.agent.nosuch']
    the accepted-agent parse found 0 ids; ... This check is refusing rather than passing.

**What it cannot reach:** whether `openclaw` actually launches once installed,
and whether the six llm-agents.nix attribute names
(`kimi-code`, `minimax-code`, `freebuff`, `command-code`, `ori`, `hermes-agent`)
are still correct. The second is a claim about
another repository printed to users, and nothing here notices when it goes
stale -- a source of quietly wrong advice rather than a broken build.

## An inventory check cannot check its own reasons

`bin-ledger` and `etc-overlay` are the same shape: a table in `data/` claiming
something about upstream's tree, and a check that diffs the table's keys against
that tree in both directions. What each proves is narrow and worth stating —
**that every path is classified and no classification is stale.** Whether the
row's *reason* is true is prose, and nothing here reads it.

That is a documented hole rather than a fixable one: "`services.resolved` is not
enabled, so there is no second mDNS responder to silence" is a claim about the
whole module system, and a check strong enough to verify forty of those is the
module system. What the check does instead is force the sentence to be written
when upstream changes, and force it to be long enough to be checkable by a
person — `etc-overlay` throws on a reason under 80 characters for that reason
alone. Reasons go stale silently; the keys cannot.

The ledgers also print what to paste (#2299). `user-migrations-ledger` prints a
`decision = "FIXME"` row for each missing migration and a `follow = "FIXME"` row
for each missing command, with the lines that triggered them and a decided
neighbour, and `bin-ledger` prints seed rows gated by `upstreamFile`. A FIXME
fails the check, so a pasted proposal is red until a person decides it.
`user-migrations-ledger-propose` runs the check over a fixture tree and passes
only when it fails, prints both proposals, and each pasted proposal still
fails; `bin-ledger`'s `selftest` does the same for its seed.
`merge-counts` runs `.github/scripts/edge-merge-main.sh`, the step edge uses to
merge `main`, on real merges in a throwaway repository. A conflict in a file
`readme-counts.sh` writes is resolved to edge's side only when the two sides
differ in plain counts and number words; prose, a version such as
`nixos-26.05`, and any other file are refused and left for a person.

## etc-sysctl compares values; every other native row is still a name

`checks.etc-sysctl` reads the three `sysctl.d` files upstream ships, compares each key with
the rendered `60-nixos.conf`, and sweeps a sentinel `mkDefault` over every `native` key. A
key that differs needs a `differs` entry on its row in `data/etc-overlay.nix`, and that entry
goes red when upstream moves again or the configuration stops differing.

It compares the two `[OOM]` thresholds of `oomd.conf.d/10-omarchy.conf` with the rendered
`systemd/oomd.conf` too (#2460). Both keys are named in the check, so upstream dropping one is
red as well. `coexistence`'s `oomd-own` fixture sees the user's own values win.

The holes, by name:

- the other `native` rows, including the `key=value` drop-ins for systemd, logind,
  NetworkManager, sudo and Docker logs, map to differently shaped options and are classified
  by name only, so an edit to one of those files stays silent;
- a key upstream deletes is not noticed, because the rendered file also holds nixpkgs' keys
  and the user's, so only upstream's keys are walked. A dropped file is still `etc-overlay`'s;
- `session` reads `/proc/sys` for nixarchy's own kernel only, so a user's kernel without
  `tcp_bbr` runs `cubic` with one journal line and nothing here sees it.

## The branch guard: every caller run for real, and the one thing only root can show

`checks.branch-guard` (#1037) runs the helper through every rule against
throwaway repos with a local bare origin: on main, a feature branch, detached
at and away from `origin/main`, an `origin/HEAD` of `master`, an unset
`origin/HEAD`, no remote, not a repo, a `#attr` suffix, the override. Then it
runs the **real** `nixarchy-apply`, `omarchy-update` and `autoUpdate` unit
script against a checkout on a feature branch. Each refusal is proven by an
observable, not an exit code: apply leaves the checkout clean and never
reaches `nh` (with a positive control on main that does), and `autoUpdate`
leaves `flake.lock` alone and writes the doctor's note. `checks.session`
covers the `--detach` path the sandbox can't run: the parent starts the unit,
the unit refuses where the panel can see it, and `ALLOW_BRANCH_DEPLOY=1`
reaches it.

Three things it cost, all general:

- **An assertion about something that cannot happen here is a green light.**
  "`autoUpdate` leaves the lock untouched" passed with the guard deleted,
  because `nix` isn't in the sandbox and the update failed before it could
  move anything. It took a stub `nix` that edits the lock (the one
  `tests/options.nix` uses) to make that line able to fail. Before trusting
  a "nothing changed" assertion, ask whether anything *could* have changed.
- **Where a package's tools reach PATH is the property, not its closure.**
  omarchy's `runtimeDeps` are `passthru`, and its `bin/` is unwrapped, so a
  helper added there is absent from the package closure by design. It
  reaches a machine through the module's `systemPackages`, and that is what
  the check reads, passed in as a yes/no value.
- **`msg=$(cmd); rc=$?` dies under the builder's errexit** the first time
  `cmd` fails on purpose, and the check stops after its last green line with
  nothing said. `msg=$(cmd) && rc=0 || rc=$?`.

**What only a real machine showed:** a checkout owned by one user and read
by another. The sandbox has one uid. On p620, root with `SUDO_*` stripped
(as under systemd) gets `detected dubious ownership` from plain `git` on a
user-owned clone outside the system's `safe.directory`, and the helper's
`-c safe.directory` answers correctly there. `/etc/nixos` itself is trusted
system-wide by `modules/nixos.nix`, so the managed path never depended on it.

## A trust key is checked by a signature, not by comparing it with itself

A substituter key that is wrong stays silent when another cache serves the
same paths: the Hyprland key was wrong from the first commit (#1248) and no
build failed, because nixarchy.cachix.org held the same store paths under its
own signature. Six copies of the key agreeing with each other proved nothing,
so `cache-keys` also verifies a committed narinfo's `Sig` with the key found in
the tree. A narinfo does not expire, which a live fetch would. Changing a key
means refreshing the fixture in `tests/fixtures/cache-keys/` from the new
cache.

<a id="mise-free"></a>
## mise-free scans shipped code per line (#1625)

`checks.mise-free` runs `.github/scripts/check-mise-free.py` over the reference
configuration's `programs.nixarchy.tree` (`bin`, `default`, `install`, `shell`,
`config`, `applications`, minus `default/i18n` where French says "mise à jour"),
plus `pkgs/omarchy/zsh-rc`, `pkgs/omarchy/fish-rc` and `modules/*.nix`. It
also sources the shipped bash, zsh and fish rcs twice with a logging `mise` stub
first on PATH and asserts the log stays empty and `$OMARCHY_PATH/agent-dispatch`
appears on PATH once, and asserts no `mise/` row in `data/etc-overlay.nix` is
`installed`.

The allowlist (`data/mise-allow.nix`) records exact `#`-stripped lines per file
with a reason, rather than whole files: a per-file allowlist would let an
already-listed script gain a real `mise` call on a bump and stay green. Both
directions fail — an unrecorded match and a recorded line that no longer
matches — so a new upstream call or a stale row after an upstream cleanup is
answered in `data/mise-allow.nix` or by a patch, on edge (`edge-candidate`)
too.

**`cp -f` writes through a destination symlink whose target is writable.** It
unlinks the link only when the target refuses the write (coreutils 9.11). So a
fixture "home-manager link" pointing at a writable copy of the shipped file
survives `cp -f` as a link with identical bytes, and a check built on it cannot
go red. Make the target read-only, as a store link is, and give it content that
differs from what would be written (#1319's review).

## The edge report and carry checks (#1602)

- **`checks.edge-carry`** runs `.github/scripts/edge-carry.sh` in a real git
  repo across `none`, `carry` and `diverged`: absent refs, candidate equal to
  `edge`, bot-only commits, a bot candidate that merged a human commit from
  `main` (`--not origin/main` keeps it `none`), a human carry descending from
  `edge`, a human merge commit, and a human carry that `edge` has moved past. It
  cannot catch a hand-made commit written under `github-actions[bot]`'s email,
  because the script trusts the author.
- **`checks.edge-report`** runs `.github/scripts/edge-report.sh` against a stub
  `gh` for every row of the report outcome table (promoted on newest, promoted
  on an older pin via `from_candidate`, promoted on the fallback pin, skipped as
  current, and failed), plus `omarchy-edge-held` creation, signature
  deduplication across the body and all comments even after a human comment,
  classification-list wording versus `upstream candidate failed; investigate`,
  the single `held-escalated:` comment after 20 hours, the per-outcome failure
  digest fence, `cancelled` rendered as `timed out`, and `gh` failures failing
  the script. It also drives `.github/scripts/edge-build.sh` in a scratch repo
  with stubbed `nix`, `generated-checks.sh`, `build-unless-proven.sh` and
  `readme-counts.sh` to verify root-failure names from the log without
  duplicating `omarchy`, `failed=` on early exits, and `README.md` restored when
  `readme-counts.sh --fix` refuses.
- **`checks.nightly-digest`** drives `.github/scripts/nightly-digest.sh` against
  a stub `nix` that serves a case's local `log/`, `old-log/` (a file whose mtime
  falls outside the job's window) and `remote-log/` (only when substituters are
  not disabled), so root selection is tested against all three (#1856). The cap
  is in bytes, and every job heading is always kept.
  `checks.nightly-report-fit` runs the report step's real `run:` from
  `nightly.yml`, with its `${{ }}` expressions substituted and a `gh` stub.

**What neither check reaches:** `omarchy-edge.yml`'s wiring is asserted only by
variable name in the `report` step (and whether a timed-out job keeps its step
outputs cannot be tested locally). Its first real run is after merge.

## A build that is not reproducible keeps its path

Found on 2026-11-06, when `installer-refusal` failed with `curl` exit 60 on a pull request that had not touched it. Its stub certificate came from `openssl req` in a `runCommand`, so each build made a new key under the same store path. A garbage collection removed that path, the next build made a new certificate there, and the CA bundles already built from the old one stayed in the shared store and went on trusting only the old one. Nothing in the derivation graph can see that, so every run on that host fails until those bundles are collected too.

A test's key or certificate is a committed fixture. So is anything else that another derivation embeds by content and that a rebuild would change. It is test-only and trusted only inside that VM.

## Why pointers (#2065)

`checks.why-pointers` reads every `Why: <file>.md#<fragment>` outside
`intent/`, `spec/` and `plan/` (dated records, whose pointers are history),
including each target in a list such as `Why: spec/x.md, docs/y.md#z`. A
pointer inside a code span is an example and is skipped. It fails on:

1. a target file that does not exist;
2. a fragment that is neither an explicit `<a id>` nor a heading's GitHub
   fragment (lowercase, punctuation dropped, spaces to `-`, `-1`… for
   repeats; headings inside fenced code do not count);
3. an explicit anchor whose next non-blank line is not a heading -- one
   written *below* its heading reads fine in a browser and is still wrong;
4. an explicit anchor that labels the wrong section: its words are not all in
   its own heading's fragment, but are all in another heading's. That is the
   shape of a section inserted between an anchor and its heading, which is
   how `pkgs/AGENTS.md`'s splash-animation anchor came to open the wordmark
   section on Edge.

Rules 3 and 4 also run on anchors no pointer names yet, in every file a
pointer targets. Rule 4 needs that positive evidence because short ids are
deliberate: 32 explicit anchors share fewer than half their words with their
heading, so a heading can be reworded without moving every pointer. **The
hole:** a misplaced anchor whose words match no heading completely is not
judged; nor is one whose words fit both its own heading and a later one
(`boot-splash` above "Boot splash wordmark", with "Boot splash" below), since
its own heading already matches.

The script's own fixtures (`--self-test`, run first by the check) hold one
case per false result the diff review found: a backtick that hides a pointer,
a fence closed by the wrong character, duplicate-heading suffixes, a fragment
cut at a dot, a repeated anchor, and a link in a heading. Each that expects a
failure also holds a valid pointer, so "no pointers found" cannot satisfy it.
The script skips itself as a source for the same reason.
