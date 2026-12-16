# tests: Writing checks

Moved verbatim from `tests/AGENTS.md` (#2302), which indexes these sections.

## A sourced function does not check its package (#1112, #1124)

Extracting or sourcing a function in a `runCommand` exercises its behavior but
skips `writeShellApplication`'s build-time ShellCheck. A function check passed
while the packaged `nixarchy-verify` failed SC1007 on `local a= b=`. Build the
package itself as well as the function check after changing its shell source.

## A check that dies before its first echo tells you nothing at all

The section below says the floor is what catches an unparseable dispatch. It
does -- eventually. What it did first was worse, and it cost six rounds of
diagnosis on #1016.

`verbs_of` ends in `grep -oE ... | ... | sort -u`. On a dispatch it cannot
parse the `grep` matches nothing and exits 1, and under the builder's `set -e`
that killed the whole check **before a single line was printed**. The reader
got:

    error: Cannot build '...-nixarchy-menu-verbs.drv'.
           Reason: builder failed with exit code 1.

and `nix log` returned an empty log. A correct red, for an unreadable reason,
on a check whose name says "menu verbs" when the cause was a shell `case`
block three files away. Twice I read that emptiness as the check not running.

Two things fixed it, and they only work as a pair: `|| true` on the pipeline,
so an empty result is a value rather than a death, and a `floor` helper that
says which CLI came back empty and why that matters. Either alone is useless
-- `|| true` without the floor is a silent pass, and the floor without
`|| true` never executes.

The general form, which is not about this file: **a guard that aborts before
it can explain itself is only half a check.** When you add `set -e` or
`pipefail` to something that runs assertions, ask what the first failing
command prints, and whether the answer is "nothing".

## A test file in tests/ is not a check, and the coverage gate cannot see that

`tests/shell-ipc-resolve.nix` shipped with #963 and `flake.nix` named it
**nowhere**. It had never run. Found only because #982 tried to register a
sibling beside it and the anchor was not there.

The gate in `build.yml` asserts that every entry in `checks` is built by some
workflow. It cannot assert the other direction -- that every file in `tests/`
is in `checks` -- so a test that is written, reviewed and merged without a
`flake.nix` entry is invisible to it. That is AGENTS.md section 4's headline
failure arriving through the one door the guard does not watch.

Both are registered now, and `checks.test-registration` (#1000) is the
comparison section 4 asks for: every `tests/*.nix` is imported by some `checks`
entry, or is named exempt with its reason. One exemption today --
`with-vm-cleanup.nix`, a helper four install tests import.

It matches `import ./tests/<name>.nix`, not the bare filename: a grep for the
name passes if it appears in a **comment**, and whether the file is imported is
the property. It misses a check that built its path dynamically; nothing does.

And it **refuses** rather than reports when fewer than 50 imports parse -- a
regex matching nothing would otherwise flag all 88 files, and one that
over-matched would accept everything and pass having checked nothing. Same
floor as #949's agent-id comparison and `readme-counts.sh`'s refusal at zero.

**What it still cannot reach:** a registered check that no workflow builds.
That is the existing gate's direction, and it holds.

## A fixture that quotes an error is a fixture that goes stale

`explain` recognises Nix error messages, and the obvious way to test that is a
directory of captured traces. It is the wrong way, and the reason generalises
past this check.

An error message is not ours. nixpkgs reworded the buildEnv collision from
``collision between `a' and `b'`` to `two given paths contain a conflicting
subpath` — same failure, different words — and Nix reworded the untracked-file
error from `path '…' does not exist` to `Path '…' is not tracked by Git`, which
is a better message and matches nothing the old matcher looked for. A captured
trace keeps passing through both rewordings, because the fixture and the
matcher agree with each other while both have stopped describing the machine in
front of the user. That is §1's green light with a different coat on.

So `tests/explain.nix` produces every error inside the check, from the real
producer: a real git repository with a real untracked file, `lib.evalModules`
with two definitions of one option, nixpkgs' own `buildenv/builder.pl` against
two colliding trees, `stdenvNoCC.mkDerivation` with an unfree licence. Nothing
is quoted. If nixpkgs rewords one again, the fixture changes under the check
and the check goes red — which is the whole point.

Two mechanics that make this possible, and one that nearly stopped it:

- **Nested `nix` evaluation works in a build sandbox.** Point `NIX_STORE_DIR`,
  `NIX_STATE_DIR` and `NIX_LOG_DIR` at `$PWD`, and `nix-instantiate --eval`
  and `nix eval` both run. Full nixpkgs evaluation is available offline
  because `${pkgs.path}` is already an input. Nothing is built, so this stays
  a seconds-long check.
- **A failing derivation cannot be a check's dependency**, so a build-time
  error has to be produced by running the builder rather than by building.
  `buildenv/builder.pl` reads its arguments from `NIX_ATTRS_JSON_FILE`; hand
  it a JSON file naming two trees and it prints the real collision.
- **`NIXPKGS_ALLOW_UNFREE` is read through `builtins.getEnv`.** A nixarchy
  desktop exports it, so the unfree fixtures succeed when you run them by hand
  and fail correctly in the sandbox. Every fixture that depends on nixpkgs
  policy asserts the raw Nix message before asserting anything about our
  output — a fixture that quietly starts succeeding otherwise leaves the thing
  under test reading an empty string, and "recognised nothing" is
  indistinguishable from "there was nothing to recognise".

## The cheap ones, which is where new checks usually belong

`installer-ui`, `installer-wizard`, `installer-refusal`, `installer-lock`,
`installer-store-space`, `try-preflight`, `doctor-graphics`, `dashboard-clock`,
`options`, `review-pins`, `patched-files`, `doc-options`, `explain`,
`input-methods`.

These are `runCommand`s that finish in seconds and drive one decision with a
stubbed environment. Prefer one of these over extending a VM test: they are the
only way to reach a branch a VM cannot produce.

Two branches only these can reach, as illustration:

- `installer-store-space` — a live ISO's store is a RAM overlay at half the
  machine's memory. `install` cannot see it filling, because it installs onto a
  machine whose store fits.
- `dashboard-clock` — a clock that goes backwards mid-install. Every VM's clock
  is stable, so no install check can produce a negative duration.

## Working here

- **Do not run `Hyprland --verify-config` on the full Omarchy desktop config.**
  On 2026-11-26 a review agent did, against Omarchy 4.5.0's config, and Hyprland
  segfaulted on exit and left a core dump: a timer from `startup-cursor.lua`'s
  `config.reloaded` hook is cleaned up with no event loop (hyprwm/Hyprland#16591).
  For a changed Lua file run `luac -p` for syntax; for a running session read
  `hyprctl configerrors`. `--verify-config` belongs to the isolated template
  check in `tests/microvm-ai-mirror.nix`, which runs it on the template's own
  small file.
- **A `systemd-run` launch has no usable `PATH`, and uwsm no longer finds one.**
  `coexist` and `plugin` start the session's `.desktop` `Exec` with
  `systemd-run --uid=1000`, whose `PATH` holds no coreutils. uwsm 0.27.2
  sourced `/etc/profile` under `uwsm start`, and that supplied a `PATH`. 0.27.3
  inverted `__LOAD_PROFILE__` (`main.py`): `uwsm start` saves its own
  environment as `env_login`, so the profile is never sourced and
  `prepare-env.sh` runs with the launcher's `PATH`. It died on `rm`, `tr` and
  `env` ("Shell returned 127!"), and the shell never started (#2294). A real
  login is unaffected for another reason: greetd runs the launcher with
  `source_profile = false` (`modules/greetd.nix`), and greetd's own service
  `PATH` already holds coreutils, which is why `checks.session` passed. Both
  checks now run `bash -lc <Exec>`, only to give the transient unit a `PATH`;
  that is not how greetd starts a session. A check that starts uwsm from
  anything other than the greeter must give it a `PATH` itself.
- **`pgrep -f <pattern>` in a VM check matches the driver's own shell.**
  The driver runs every command as `bash -c '…'`, and that shell's command
  line contains the pattern. So `machine.succeed("pgrep -f X")` passes with no
  X running, and `wait_until_fails` on it never ends. Write the pattern as
  `[X]rest` (`pgrep -f [l]ib/omarchy-screensaver/…`): the regex still matches
  the process, and no longer matches its own literal text. #1485's screensaver
  probe had the plain form until it was measured from a script file.
- **A check keyed on a layer namespace breaks when upstream reuses the
  name.** quattro 9a90b5e gave the suspended background plugin a second
  `omarchy-background` layer, a clear click-catcher on the Bottom level over
  owe's video. "No `omarchy-background` layer" then failed with the shell not
  drawing, and "an `omarchy-background` layer" passed while it was still
  suspended (#1485). Read the level you mean from `hyprctl layers -j`
  (`{monitor: {levels: {"0": [...]}}}`, where `"0"` is Background) rather than
  grepping for the name.
- **`machine: output:` is the whole command's stdout, not the probe's.**
  `session`'s unlock check is `out=$(… lock status); python3 -c … <<<"$out"`,
  and on failure the driver printed an empty `output:`. That reads as "lock
  status answered nothing", and it sent #1257's diagnosis after IPC for an
  hour. The empty line was python's, which prints nothing; the real reply was
  `{"locked":true,"sessionLocked":false,…}`, a stale binding after Quickshell
  0.3.2 stopped emitting `lockStateChanged` on unlock. When a filtered
  assertion fails, print the unfiltered reply before guessing at it.

- **Dynamic VMs need bounded cleanup on failure (#714).** The pinned driver's
  `create_machine` does not register its result. `shutdown()` waits on the
  process without a timeout, `release()` joins the non-daemon serial reader
  without a timeout, and a monitor `quit` can block too. The install tests use
  `vm-cleanup.py` from `finally`: kill every owned process, then bounded waits
  for children and serial readers. On an unreapable reader, print the original
  assertion and force a failing exit rather than hang in Python's exit joins.
  Register before `start()` so partial starts are covered. The driver uses
  `Popen(shell=True)`: prefix our direct qemu commands with `exec` so the
  process handle owns qemu, not a shell. `install-teardown` drives real
  SIGTERM-ignoring subprocesses and a stuck reader; it does not boot qemu.

- **A check in `flake.nix` and in no workflow is not a check.** `build.yml` has
  a step asserting every check is run by some workflow, because
  `checks.installer-ui` shipped that way once and its PR went green without it
  ever executing.
- Assert the outcome, not the mechanism. `stat -c %U` asks the wrong machine
  when the test driver's passwd is not the target's; compare numeric ids
  against the target's own `/etc/passwd`.
- **The harness is a module too, and it outranks you.** `qemu-vm.nix` is merged
  into every nixosTest node and does not only add virtio devices — it CHANGES
  config at priority 10, above any plain assignment.
  `networking.wireless.enable = mkVMOverride false` (`qemu-vm.nix:1504`)
  silently re-created the exact production misconfiguration a test existed to
  prove fixed, with the identical journal line — and that line was read as "the
  fix does not work" for most of a day. It was the test that did not work.
  Before concluding a node reproduces a production failure, evaluate the
  **node's merged config**, not the module you wrote and not the production
  system it copies from. And treat an identical error message as a hypothesis
  about the cause, never as an identification of it.
- A forbid-pattern matches prose too. Forbidding a bare package name failed
  against correctly-gated code because the surrounding comment mentioned it —
  match the call, not the string.
- **A tool that prints its verdict last fails every assertion at once when
  it dies, and says nothing about dying.** `doctor-graphics` asserts on the
  doctor's snippet, which the doctor prints after every other section, and the
  doctor runs under `errexit`. So any host read between the Graphics section
  and the end that fails -- and the fixture pins none of them -- kills the
  doctor, the snippet is never printed, and the check reports five `no
  /intelBusId/ in the output` lines that read exactly like five wrong GPU
  rules. The harness had `|| true` on the doctor, so the one number that
  would have said "it died" was thrown away (#645). Capture the exit status
  as part of the output and assert on it first; and when a case fails, print
  the full transcript plus the host state the fixture does not control, because
  a check that disagrees with itself across two runners and cannot say what
  differed is one people learn to re-run until green.
- **A `VAR=value cmd` prefix does not reach a `$(substitution)` in the same
  line**, and in `session.nix` that silently strips the session environment.
  `as_user` builds exactly that prefix (`XDG_RUNTIME_DIR=… DBUS_…=… <cmd>`),
  so `as_user('test "$(wl-paste)" = "$(journalctl …)"')` runs **wl-paste
  without XDG_RUNTIME_DIR** -- the shell expands the substitutions before
  `test` is executed, and the assignment applies only to `test`. It fails with
  `XDG_RUNTIME_DIR is invalid or not set in the environment`, which reads as a
  broken VM session rather than a broken assertion, and the assertion could
  never have passed whatever the thing under test did. Make the command that
  needs the environment *be* the command: `as_user("wl-paste > /tmp/clip")`,
  then compare the files in a separate step. #896 lost a CI round trip to this.
- **Never name a shell variable `out` in a `runCommand` script.** `$out` is the
  derivation's output path, and assigning to it means every assertion passes
  and the build then fails with *"builder failed to produce output path"* —
  which reads as a broken derivation rather than a shadowed variable. Cost one
  full build in `tests/android.nix` before the cause was obvious. `got` is the
  usual name for "what the thing under test printed".
- **`printf '%s' "$x" | grep -q` is a race under `pipefail`, and a
  `runCommand` script always has `pipefail`** (stdenv's setup sets it).
  `grep -q` exits at its first match; if the writer is still writing, it dies
  of SIGPIPE, the pipeline reports 141, and the `if` takes the *no match*
  branch. `checks.channel` failed on a hosted runner with the line it wanted
  printed in its own failure message. Reproduced with that 6 KB input: 172–200
  of 200 runs report a miss when the pipe is starved, 0 of 200 on an idle
  machine, which is why it passed locally. The inverted form is worse: a
  `wantnot`, or `… | grep -q X && fail`, **passes** with X present. Use
  `grep -q … <<<"$x"` or `[[ $x == *…* ]]` (the section above has the forms;
  relying on grep reading to EOF without `-q` is an implementation detail,
  and ugrep is not GNU grep). The same holds for `pkgs/*.sh`, because
  `writeShellApplication` sets `pipefail` too.
- **`step`-style helpers truncate their capture file before running the
  command.** In `tests/install-iso.nix` a `grep` placed inside `step` reads the
  file `step` is about to write, so it always sees an empty one. Copy the
  output first (`cp /tmp/out /tmp/eval`) and grep the copy.
- **A driver that waits only for the success marker turns every failure into a
  timeout.** The guest prints `TAG-$rc-X` for any exit code; waiting for
  `TAG-0-X` meant a failing step's `-1-X` scrolled past unmatched and the
  driver blocked until timeout on a marker that could never appear —
  reporting `action timed out after 120s` two minutes after the guest had
  printed the reason. Wait for `TAG-\d+-X`, then read the code out of
  `get_console_log()`.
- **A single column-zero line changes the indentation of a whole `''` string,
  and the failure lands somewhere else entirely.** Nix strips the *common*
  leading whitespace off an indented string at parse time. Adding one literal
  line at column zero — an `${lib.optionalString ...}` opener written flush
  left is the easy way to do it — drops that common indent to nothing, so
  every other line in the script keeps the four spaces it used to lose. The
  script still runs; what breaks is an indented heredoc terminator, because
  `<<STUB` (unlike `<<-`) only matches a terminator at column zero. In
  `tests/microvm-template.nix` the result was the stub-`nix` heredoc running to
  end of file and bash reporting `nixarchy: command not found` on a line five
  hundred away from the edit. If a `runCommand` script starts failing in a
  region you did not touch, diff `nix eval --raw .#checks.<system>.<name>.buildCommand`
  before reading the shell — and indent interpolation openers to match their
  surroundings. `nix fmt` does not catch this; it happily formats both.
- **Grep the spelling the script CONTAINS, not the value it resolves to.** A
  check meant to prove every call to a root-only helper goes through `sudo`
  greped for the helper's *store path* — which appears on exactly one line, its
  assignment. The loop iterated once, matched the arm that skips the
  assignment, and passed with the `sudo` deleted from every call. The script
  spells those calls `"$HOST_SOPS"`. Same shape as the forbid-pattern note
  above and worth stating the other way round: after writing a loop over
  `grep` output, **count what it iterated and assert a floor**, because a loop
  that reads zero of the right lines satisfies every case in silence.
- **Break the product, not the assertion, and watch which assertion fires.**
  Two of this repository's newest checks were wrong in ways only that found:
  one matched `$(` immediately followed by `sops`, and the real bug put an
  environment assignment in between; one counted `sops -d --extract` when half
  the calls go through a wrapper whose name merely *ends* in `sops`. Both
  reported green on the broken code, and both were caught because §1's
  break-it-first contract was actually run rather than described.
- **Run a unit's `script`, do not grep it.** `options` asserted the
  auto-update service contained the words `uncommitted changes`, and passed
  for as long as the guard refused every run on every installed machine: the
  installer never commits, so `git diff HEAD` exited 128 and read as dirty. A
  NixOS config hands you the unit's text as
  `config.systemd.services.<name>.script`; `tests/options.nix` now runs it with
  `nix` and `nixos-rebuild` stubbed on `PATH` against real `git` repositories in
  each state the installer and the job itself leave behind.
- **A command substitution that fails ends a `runCommand` with no message at
  all.** `id=$(grep -oE '#@ [a-z0-9_-]+$' "$f" | head -1 | cut -d' ' -f2)` matched
  nothing — service markers carry a trailing comment, app markers do not — and
  under `errexit` plus `pipefail` the script stopped at the assignment. The last
  line in the log was the *previous* section's success message, which reads as
  that section having failed. When a check stops after a green line with no
  error, the cause is the first `$(...)` after it; guard lookups that may miss
  with `|| true` and a `test -n` that says what was missing.
- **A line-order assertion checks where text sits, not the order anything runs
  in, so moving a function breaks it.** `installer-store-space` and
  `installer-from-repo` prove `preflight_build` runs before `format_disk` by
  comparing line numbers in `install.sh`. Moving the install phases into a new
  function defined *above* `main()` reversed the numbers while the runtime order
  was unchanged, and both went red in CI on #693. A locally chosen set of
  "relevant" checks had left both out. When you move code in `install.sh`, run
  every `installer-*` check, not the ones that look related; they are seconds
  each. And a line-order check also needs the call that reaches the moved code,
  or it stays green when nothing calls it.

## A refusal another layer also makes is invisible to the exit status (#1278)

`tests/edge-promote.nix` first asserted only that a diverged candidate was
refused, and stayed green with the script's ancestor test deleted: git's own
plain push rejects a non-fast-forward, so the refusal happened anyway, one
layer down. When a guard duplicates a refusal the tool already makes, assert
the guard's own reason (`not a fast-forward` on stderr), not only that
something failed -- otherwise the red proof for the guard cannot go red.

## A stub that only logs cannot see a loop that runs through it (#1398)

`launch-browser-self-call`'s control (the launcher with its #1342 guard deleted)
must recurse, or the check is blind. On quattro it stopped at one call: quattro
probes the browser's `--help` only for `--private`, so an ordinary launch
recurses through `systemd-run … uwsm-app -- "$browser_exec"` instead, and the
check stubbed both of those as loggers. The guard had meanwhile moved inside
the `--private` branch, and the check could not tell. The stubs now run what
they are handed. Feeding the fixture `--private` would also have recursed, and
would have passed the broken placement too: vary the path real users take.

The same edge run hid two more reds a different way. `shell-restart-race`
and `iso-source` failed at **evaluation**, so no derivation failed and the
failure digest had nothing to name. A check list that only reports failed
builds reads an evaluation error as silence; build each check by drvPath
(`nix eval --raw …drvPath` first) and count an evaluation failure as red.

## A break-proof helper can be the green light (#1524)

`checks.vm-host-free`'s `red()` printed `ok  any-state-is-caught` and `ok  fail-open-is-caught` from #1365 onward, and neither proof had ever run a broken copy. `red()` did `name=$1; shift` and then `verdict "$@"`. But `verdict` reads the case name as `$1`, so after the shift it ran `bash install …` against the wrong arguments, failed for that reason, and `red()` read the failure as "caught". codex found it in review, two breaks after the fact.

A negative-test helper inverts its result, so any way it can fail at all turns into a pass. That is §1's "a check that cannot fail", one level up. When you write or reuse one, **prove the prover**: hand it the *unbroken* subject once, and watch it say "not caught". If it still prints `ok`, it was never running what you gave it.

## A stub that reports a failure inside `call >msg 2>&1` reports it to `msg`

`checks.installer-disk-identity` wraps the real `check_free_partitions` in a
stub that calls `failed` when the settle loop let it run too early. The caller
is `partition_free_space >msg 2>&1`, so the stub's `FAILED` line went into
`msg`. The counter still rose and the build still exited 1, but the log named
no case: three of #1725's break proofs read as red for an unknown reason.

So a stubbed check's `failed` writes to a descriptor the calls under test
cannot redirect: `exec 3>&1` once, then `echo "FAILED $1" >&3`. Any check whose
stubs can fail while a caller's output is captured needs the same, and a break
proof that goes red with no `FAILED` line is the sign it does not have it.

## A missing-file fixture one level deep cannot vary an ancestor walk (#1760)

`readlink -f` resolves a path whose last component is missing, so long as
everything above it exists. `store_owned` walks a missing path up to its
deepest existing ancestor, and its first fixture, a missing `b.json` directly
under a store-linked directory, stayed green with the walk cut to a single
`dirname`: one `dirname` reached the link, and `readlink -f` did the rest. Only
a file two missing levels below the link (`link/a/b/c.json`) separates a walk
from no walk. A fixture for a path-walking guard has to sit deeper than the one
step the tool forgives.

Stub scripts inside a check start with `#!${pkgs.bash}/bin/bash`, not
`#!/bin/bash`: the build sandbox has no `/bin/bash`, and the failure is
`bad interpreter`, from inside the script under test, which reads as the
script being broken.

## Waiting in a VM check: `ready()`, not a sleep (#2300)

A bare `machine.sleep(5)` is a guess about how long something takes on the
machine that wrote it. On a loaded host the guess is short and the check flakes;
on an idle one it is long and every run pays for it. `tests/readiness.py`, which
`session.nix` prepends to its test script, gives the two waits a check needs:

- `ready(machine, what, cmd, timeout=60)` retries `cmd` until it succeeds, and
  on timeout raises `not ready: <what> after Ns (k tries)` with the last exit
  status and the tail of the last output, so the failure says what was being
  waited for and what the guest last said.
- `ready_absent(machine, what, cmd, hold)` asserts something stays absent for
  `hold` seconds, which is the honest form of "sleep, then check nothing
  happened".

A budget is wall-clock time, not a number of tries: converting a loop that
counted tries shortens its real budget by however long each try took, so
re-derive it rather than copying the count.

Some sleeps are not waits: a hold the product needs, a settling delay before a
screenshot, the fake clock in `readiness.py`'s own self-test. Those keep the
sleep and say so with `# why: <reason>` on the line or the line above.
`checks.sleep-reasons` counts every bare `sleep(` in `tests/` against
`data/sleep-allowance.nix` and fails both ways: above a file's allowance it
names the new lines, and below it asks you to lower the number, so the
allowance only ever falls. `session.nix` is held at zero.

Every budget passes through `scaled()`, which multiplies by `readinessScale` in
`tests/lib.nix` (1 by default). Raise it to run the checks on a loaded host; it
changes every derivation that prepends `readiness.py`, so it costs a rebuild of
each of those VM checks.
