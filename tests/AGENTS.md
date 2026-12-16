# tests/

Every `checks.<name>` in `flake.nix` is a file here.
`nix eval .#checks.x86_64-linux --apply builtins.attrNames` lists them — this
line used to carry the count, and the count was wrong by half, which is the
§4 shape: a hand-written number nothing compares.

## Intent

A check exists to fail. The recurring failure in this repository is not a
missing check but a check that runs, passes, and measures nothing — a coverage
guard that extracted zero names, a merge gate that read absence-of-failure as
green, a `cachix` step that printed "Nothing to push" at a 404.

So the bar for adding one is: **run it against the unfixed code first and watch
it fail.** A check that has never failed is a check nobody knows works.

Checks receive a placeholder `self` through `checkInputs`, so proof for a check
survives a commit that changes nothing it builds. A check that must carry the
real commit belongs in `data/commit-bound-checks.nix` with its provenance
reason. `.github/scripts/commit-independent.sh` compares check outputs across
a probe commit nightly. The measured `self.outPath` carriers are
`vm/configuration.nix:173`, `installer/host.nix:289`, and
`tests/options.nix:648`; inspect these when a check moves despite stable
revision values.

## A sourced function does not check its package (#1112, #1124)

Extracting or sourcing a function in a `runCommand` exercises its behavior but
skips `writeShellApplication`'s build-time ShellCheck. A function check passed
while the packaged `nixarchy-verify` failed SC1007 on `local a= b=`. Build the
package itself as well as the function check after changing its shell source.

## The expensive ones, and what only they can prove

| check | proves | where |
|---|---|---|
| `install` | the installer's output boots — a real disk, real bootloader | self-hosted |
| `install-encrypted` | the LUKS path, unlocked over the serial console | self-hosted |
| `install-iso-net` | the published image installs through a substituter | self-hosted |
| `install-stock-iso` | the upstream minimal ISO installs through local TLS caches | weekly, self-hosted |
| `free-space` | installing beside an existing OS without eating it | self-hosted |
| `session` | a booted desktop; **does not run locally**, CI only | self-hosted |
| `microvm-boot` | a guest actually boots, not just builds | `-tcg` runner |
| `microvm-dev-twin-boot` | Home Manager activates in both launch modes, with excluded inputs and ungranted host data absent | nightly, `-tcg` runner |

VM tests run from `/mnt/data/vmtest`, never `/tmp` — `/tmp` is a 32G tmpfs and
a VM test that runs out of room does not fail cleanly, it wedges.

No check installs a personal network image end to end. `install-iso-net` boots
the stock image; `reinstall-iso` exercises its preflights and `reinstall-image`
checks its launcher and carried repository with stubs. `install-matrix.py` also
uses the published stock image. A personal image must be built and installed
manually to cover that path.

`checks.coexistence` (`tests/coexistence/`, AGENTS.md §14) proves nixarchy's
own fixtures still build and don't get silently shadowed — it cannot see
fonts (no known failing case) or a real host config, only what a fixture
names. A fixture that only evaluates cannot see two packages shipping one
unit name either, so `hyprland-own-uwsm` builds its
`environment.etc."systemd/user".source` (#2272).

`checks.menu-guidance` uses recording stubs to verify that the packaged
Bluetooth start and stop commands refuse service changes and that status is
read-only. Bluetooth LE pairing and reconnection with BlueZ device privacy
require a real adapter and controller. The fixture has neither (#1985).

## The manual username case

`tests/install-matrix.py` is not a check. It boots a **published** `.iso` in
real qemu and installs it every way a person can — scripted, driven by hand
through the greeter, and then re-booted from its own disk to prove the result
starts.

It exists because the automated checks install as username **`omarchy`**.
On 2026-09-07 the full
matrix ran 6/6 green against the published `v4.0.2-8` image; the same
file, driven by hand with the username `olaf`, died in the source bootstrap:

```
hm_hmfontconfigfonts.xml -> libxml2+py -> doxygen -> cmake
  -> libarchive -> attr -> download.savannah.gnu.org
```

home-manager's per-user fontconfig file was in no baked closure, and that
image had `substituters = lib.mkForce [ ]`, so it could not fetch that path and
had to build it — and building anything with no compiler on the medium is the
stdenv bootstrap. Two users hit the same bootstrap by a different route, an
Intel NPU. #384 gave the images published then substituters; the same cells
against an image built from that fix installed and booted clean.

So, when changing what the ISO carries or how the installer writes a machine:

```
MATRIX_NET_ISO=result/iso/nixarchy-*.iso python3 tests/install-matrix.py net-free manual
```

and **type a username that is not `omarchy`**.

What is still uncovered, and worth typing by hand: a name with a **hyphen or a
digit**, which also stresses systemd unit naming (`home-manager-<user>.service`)
and home-manager's own paths.

## The other one nothing here can prove: a disk that is not virtio

Every check installs to `/dev/vda`. Real machines are NVMe, where partitions are
`nvme0n1p1` rather than `vda1` — a different naming rule in every path that
builds a partition name.

This is not an omission that can be fixed by writing a check, and the reason is
worth knowing before you try: **qemu-vm.nix cannot make one.** `driveCmdline`
hardcodes `-device virtio-blk-pci` or `scsi-hd`, and `virtualisation.qemu.diskInterface`
is an enum of exactly `virtio | scsi | ide`. `emptyDiskImages` entries take a
`driveConfig`, but it reaches `driveExtraOpts`/`deviceExtraOpts` on those
devices — not a different device. Attaching an NVMe controller means bypassing
the framework with raw `qemu.options` and creating the image yourself, inside a
90-minute test.

So it lives in the harness instead, which drives real qemu directly:

```
MATRIX_NVME=1 MATRIX_NET_ISO=result/iso/nixarchy-*.iso \
  python3 tests/install-matrix.py net-whole-plain
```

Run it when changing anything that builds a partition name, mounts by path, or
touches `installer/disk-config.nix`. Both an online and a former offline whole-disk
install through it passed on 2026-09-08, which is what "no check covers this"
is allowed to mean here: measured by a person, written down, and repeatable.

Real USB and SD-reader ordering is unmeasured; `checks.installer-disk-list` stubs `lsblk`.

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

## menu-verbs reads a literal line, and the spelling it cannot parse is green

`tests/menu-verbs.nix` extracts a CLI's verbs by sed-ing for

    case "${1:-}" in

and nothing else. A command with a default verb naturally wants

    case "${1:-serve}" in

which is a better spelling of the dispatch and yields an **empty verb list**.
That is not a failure: `scan` reports a row whose verb is missing from the
list, so with no list every row naming that CLI passes. The check would go on
being green while covering nothing -- for that CLI and only that CLI, which
is the part that makes it hard to notice.

The floor is the only thing between that and a silent pass:

    test "$(wc -l < remote-verbs)" -ge 3

and the file already says why (*"An empty verb list makes every row below
pass, turning 'the dispatch stopped parsing' into a green check"*). It works,
but it only fires for a CLI somebody remembered to give a floor, and nothing
makes you.

So when you wire a new command in:

1. spell the dispatch `case "${1:-}" in` and handle `""` as the default verb,
   with a comment at the line saying why, or the next person will tidy it back
2. add the floor in the same edit as the `scan`
3. read the printed `<cli> accepts: ...` line and check your verbs are on it.
   A pass proves nothing until that line is non-empty and right

Found writing `nixarchy-remote` (#1015, removed in #1462), which was spelled
`"${1:-serve}"` first. `nixarchy-secret` is the live example.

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

## The two-machine one: no check here connects a gliff client to a server

`checks.session` boots one desktop. Remote desktop needs two machines -- one
with a logged-in Hyprland session and one connecting to it -- and nothing in
this repository boots a pair. (hypr-rdp, the RDP half, was removed in #1462;
gliff is the remote desktop.)

What IS covered:

- `checks.secret-enroll` proves the policy append against real age keys and
  real sops: the enrolled host reads back its own secret, the first host
  **cannot** read it, and the first host's rule, anchor and comment survive.
  It carries its own self-test -- before the rule exists, sops must refuse to
  encrypt, or the check cannot show that enrolling did anything.
- gliff is covered up to capture: `checks.session` proves its server reaches
  Hyprland, creates its headless output and negotiates a stream with a client
  over loopback TCP (#1226). It cannot go further there. The VM has no
  `/dev/dri/renderD128`, and gliff allocates capture buffers with GBM on it
  even on the CPU tier, so capture ends in ENOENT. Frames and the GPU tier are
  `pkgs/verify.sh`'s `gliff-probe` rows, on real hardware; the ssh hop is
  ssh's.

**A configured value that equals the platform's default cannot vary with the
thing that sets it** (found probing hypr-rdp's headless output, which
Hyprland sizes at the daemon's own default): assert on a log line that only
the fixed code path emits, and break the fix to prove it.

Worth knowing before you try to close it: `nixarchy secret enroll` itself
cannot be driven in a sandbox either. It reads the hostname from
`/proc/sys/kernel/hostname` and its recipient from
`/etc/ssh/ssh_host_ed25519_key.pub`, and a nix build sandbox has no `/etc/ssh`
and reports `localhost` -- measured, not assumed. That is why the decision and
the write live in `pkgs/sops-policy-add.nix`, so the check runs the code the
CLI runs rather than a copy of it.

## The account-copy holes: one machine, default nixarchy only

`checks.session` runs a real `omarchy agent account copy` over loopback sshd, and
`checks.account-copy` pins the failures in a sandbox (#1616). Neither reaches: a
real second machine; an Arch end in either direction; a real envfs-off machine
over SSH (`account-copy`'s leg A is the same failure without sshd); Codex and Grok,
which share the transport and differ only in which files they carry; or login shells
other than the session user's.

`OMARCHY_PATH` may arrive by two routes: PAM, and bash's `SSH_SOURCE_BASHRC` via
`/etc/bashrc`. <Supervisor: replace this sentence with what the `UsePAM no` run in
step 5 measured.>

## The stub-only one: `pkg-new` never runs a real nix-init here

`tests/pkg-new.nix` drives the real `pkgs/pkg-new.sh` against **stub**
`nix-init` and `nix`, because the real ones fetch and a sandboxed derivation
has no network. The stubs are enough for the script's own promises — the
draft kept on a failed build, the placeholder cargoHash filled in from the
failed build's `got:` line, the apps.nix edit staying inside the
`#@pkgs-end` block — but they imitate nix-init's output rather than produce
it. Whether `nix-init --headless` still drafts something buildable from a
real repository, with the real GitHub API and the real hash-mismatch text,
no check here can say.

That real run lives in `.github/workflows/nightly.yml` (`pkg-new` job): it
drafts hexyl at a pinned tag with real nix-init and builds the draft.
Non-gating, per-night, filed as its own issue by the report job — a job
rather than a check for the same reason devenv-presets is (see build.yml's
comment on that job).

## The one-dialog one: no VM here runs a whole switch through polkit

`checks.session` proves the rebuild's elevation reaches the Omarchy polkit
dialog: it starts `pkexec env touch` inside the greeter-logged-in Hyprland
session, reads the dialog by OCR, types the password and finds a root-owned
file (#765). It runs pkexec **once**. The promise the design rests on -- one
password per switch, because the `AUTH_ADMIN_KEEP` rule lets polkit keep the
authorisation across the three elevations nh makes -- is a claim about
retention across separate pkexec processes, and nothing here drives a real
switch from inside a session. It is checked by hand on real hardware: one
Install > Apply, count the dialogs. More than one means retention did not
hold; the answer is not a wider rule.

Two things the probe cost, both general. **polkit needs a logind session**:
it resolves the subject (`local`, `active`) and the agent's registration
through it, so a VM that starts the desktop with `systemd-run --uid=1000`
(`tests/plugin.nix`) cannot exercise anything polkit decides -- a probe there
is red on a correct build. Log in through the greeter, as `session.nix` does.
And **OCR cannot read the Omarchy theme's dialogs** any better than its
greeter: wait on a system fact the dialog causes (here, a
`polkit-agent-helper@*` unit) rather than on its text.

## The uncheckable one: no layer asserts that writing `shell.json` is safe

Because it is not, and encoding a known-broken behaviour is a check that
inverts the day it is fixed.

Writing `~/.config/omarchy/shell.json` while the shell runs — **even byte for
byte identical** — leaves the bar's IPC targets answering `Target not found`
until `omarchy-restart-shell` (#847). The cause is upstream:
`IpcHandlerRegistry::registerHandler` does not replace an incumbent handler for
a target, so after a reload a handler from a generation being torn down can
keep the target and every replacement is registered-but-unused. The full
evidence, and the report for upstream, is `docs/internals/shell-json-reload.md`.

**What `checks.session` asserts is the recovery, not the defect**: write the
file back under the running shell, `omarchy-restart-shell`, and the targets
answer again with the file unchanged. That invariant is true now and stays true
after an upstream fix, so it cannot go red for the wrong reason. A failure
there means the documented escape hatch broke — read the comment in the check
before treating it as anything else.

The defect itself is checked **by hand**, and this paragraph is what makes that
a documented hole rather than an undocumented one (§3 of the root `AGENTS.md`:
a documented hole gets tested by a human, an undocumented one gets tested by a
user). The repro is four commands:

```sh
cp -a ~/.config/omarchy/shell.json /tmp/bak
cat /tmp/bak > ~/.config/omarchy/shell.json    # same bytes
sleep 4
omarchy-shell omarchy.clock status             # "Target not found." = still broken
```

`omarchy-restart-shell` puts it back. If that last command ever answers
normally, upstream has fixed it and both this section and the check's comment
need rewriting — that is news, not a regression.

## The dictation one: a unit that is `active` is not a feature that works

`checks.options` asserts that enabling dictation creates the `voxtype` user
unit, that its `ExecStart` is a stable package path rather than the
`.voxtype-wrapped` an imperative `voxtype setup systemd` writes, and that the
config was *not* taken over as a read-only store symlink (#942).

**All three are properties of the evaluated configuration, and none of them is
dictation working.** What no check here reaches:

- a real microphone, or PipeWire offering a usable source;
- the user being in `input` — `pkgs/doctor.sh` checks it on a real machine and
  names dictation as the reason, and nothing in a sandbox can;
- Wayland text injection actually reaching the focused window, which is what
  `wtype` is pulled in for;
- whether the ~150 MB model download succeeds on a given network;
- whether the unit survives an upgrade and a garbage collection — the failure
  that produced the issue in the first place.

So a VM seeing `systemctl --user is-active voxtype` print `active` proves the
wiring and nothing else. The original bug was a feature that looked installed
and did nothing; the shape it can take *after* this fix is a daemon that runs
and still does nothing, and no check here can tell them apart.

Checked by hand on real hardware, and this is the whole list:

```sh
systemctl --user is-active voxtype     # active
systemctl --user status voxtype-model-loader   # the model actually arrived
# hold F9 and speak into a text field
voxtype configure                      # still writes ~/.config/voxtype/config.toml
```

That last line is not incidental. The config is seeded rather than managed
precisely so `voxtype configure` — which the bar's Dictation indicator runs on
click — keeps working. A change that sets `services.voxtype.settings` would fix
dictation and break the indicator in the same commit, which is why
`dictationStartsADaemon` asserts the *absence* of an `xdg.configFile` entry
rather than only the presence of a unit.

**And the stable branch is a third hole.** `services.voxtype` arrived in Home
Manager after release-26.05, so on stable `modules/home.nix` skips the bridge
behind `options.services ? voxtype` and emits a warning instead. `checks.options`
evaluates against unstable and cannot see that path; `checks.stable-eval` takes
it, but with dictation off, so the warning it guards is never rendered. What is
proven on stable is only that the name guard keeps the expression valid. Whether
the warning reads well is checked by a human — enabling
`programs.nixarchy.dictation` on a stable machine should print it and install
nothing.

## The owe one: hardware decode and the battery pause are hardware-only

`tests/session.nix`'s #1153 probe sets a real video background and locks
with one set, and proves the wiring end to end: `owed` starts, `owe status`
reports a video source with a live renderer, the desktop video visibly moves,
the lock screen holds still, and the background plugin comes back once the
still returns. The lock assertion can miss playback more than 1.6 times too
slow, or a screenshot stall that aliases with the video loop for one run; a
handoff one shot later still fails and prints the readings. **None of that
reaches the two questions a VM genuinely cannot answer**, for the same reason
the Graphics section of `pkgs/verify.sh` exists at all:

- **hardware decode.** Every VM here renders on llvmpipe, so `owe
  render-status`'s `hwdec` field is always `"no"` on this renderer whether
  the fix works or not — there is no GPU to decode on, so a check that
  asserted `hwdec != "no"` would be red on every correct build;
- **the battery pause.** No VM here has a battery, so `on_battery` in `owe
  status` can never become `true`, and `battery_mode = "pause"` in
  `~/.config/owe/config.toml` has nothing to react to.

`pkgs/verify.sh`'s "Owe (video backgrounds)" section is the only place
either is checked: it reads `owe render-status`'s `hwdec` while a video is
set, and prints `owe status`'s `on_battery`/`paused` fields beside whatever
`~/.config/owe/config.toml` currently asks for, on a real machine with a
real GPU and a real battery to pull. The hwdec half is a human's own job to
set up (set a video, run `nixarchy verify`, read the value); the battery
half additionally needs the config file written and AC physically pulled,
which nothing here can do for you.

`tests/coexist.nix`'s #1537 assertion (the journal never says `owe-render has
no socket after`) can fail only on a guest whose renderer needs more than
upstream's stock 7 s to start. CI's coexist guest does, at about 11.5 s, so
it fails there with the carried 30 s wait removed. A fast KVM guest would
pass it with the bug present: a local green run of `checks.coexist` says
nothing about this line.

## The plugin shadow check: a state no VM can reach, and a limit it admits

`checks.doctor-plugins` fakes six homes because the state it is about cannot be
produced by any machine here: it needs a user who cloned a plugin by hand
*before* nixarchy shipped one at that id. No installer makes that, and no VM has
ever done it. Faking `$XDG_CONFIG_HOME` is the only layer that reaches it.

The fixture that matters is **`newer`**. A clone ahead of what we ship is
somebody working, not a fault -- one sat 28 commits ahead on a maintainer's own
machine -- and a rule that moved it aside would have destroyed it. The check
asserts doctor does **not** offer a fix there, and that assertion has been seen
failing: breaking the branch produces

    FAIL: newer: offered to move aside a clone that is AHEAD of ours

**What it compares, and cannot:** versions from `manifest.json`, not commits.
There is no commit to compare -- the module holds a store path and the revision
lives in the flake lock. So two diverged branches at the same version read as
"same version", and doctor says that rather than "identical". Version equality
is not content equality and the wording never claims it is.

**What no check here reaches:** nothing runs doctor automatically. A shadowed
plugin is found when somebody asks, not when it happens. That is an improvement
on a journal line nobody reads and it is not the same as being told.

## apply-confirm: what it proves, and the one assertion still unproven

`checks.apply-confirm` drives the real `nixarchy-apply` against fixture files
(#967). Three things about it are worth knowing before trusting or editing it.

**A stubbed `nh` on PATH does not work.** `writeShellApplication` prepends
`runtimeInputs` to the caller's PATH, so the declared `nh` wins over the stub.
That precedence defeats the usual trick; undeclared commands can still come
from the caller's PATH.
"Did it reach the rebuild?" is therefore read from apply's own log -- it prints
"The rebuild failed" only after invoking `nh` -- which is a proxy, not a
process observation.

**`$out` is in scope.** Capturing apply's output into a variable called `out`
made every assertion pass and then broke `mkdir -p $out`: the derivation failed
to produce its own output with nothing in the log saying why. The variable is
`log`.

**The strongest assertion is NOT yet proven to fail.** Case 4 asserts a changed
file is *not built* without confirmation. Breaking the comparison two different
ways turned the check red both times -- on "first run did not say the file was
unconfirmed" and on "the refusal did not say the file changed" -- so the check
is not blind. But neither break made case 4's own `built &&` line fire, so that
line has never been observed failing. It may be unfalsifiable in this harness
for the same reason the stub is: apply's path to `nh` is reached or not for
reasons the fixture does not fully control. Treat it as unproven until somebody
makes it go red, and do not add assertions in its shape without doing so.

## home-selection: the owner holes (#1817)

`checks.home-selection` stubs the account lookup (`getent`), so the real
account database, and the real difference between "no such user" and a failing
lookup, are untested. Concurrent applies by different users are untested too:
there is no cross-user lock.

`--home-plan` (#1825) is driven end to end by the real caller: apply's own
coreutils beat a PATH stub, so `id -un` cannot be faked, and the "owner is
somebody else" rows use `alice`. A failing `id` is therefore untested. Two
traps from writing those cases: `a || guard || b` still runs `guard` (put
both skips before it: `[ x ] || [ y ] || guard`), and awk's `index()` returns
0 for "absent", so `u < b && b < i` passes with a notice missing; require
`u > 0`. `tests/pkg-index.nix` runs `nixarchy-pkg-add` against the index's own
fixture nixpkgs for the same reason: two readings of "insecure" are compared,
not trusted to agree.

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

## shell-ipc-resolve: three sandbox traps, two of them already written down

`checks.shell-ipc-resolve` drives the patched `omarchy-shell` against a stub
`qs` (#963). Getting the fixture to run at all cost three attempts, and two of
the three were already recorded somewhere in this repo:

- **A heredoc inside an indented Nix string.** nixfmt strips the block's common
  indent, so the stub's shebang came out mangled, `qs` was never found, and
  every case reported "not running". CLAUDE.md section 5 says to use
  `printf '%s\n'`; `pkgs/omarchy/default.nix` does so three times for exactly
  this reason.
- **No `/usr/bin/env` in the build sandbox.** `env` gives "bad interpreter", the
  stub never runs, and the symptom is identical to the one above from a
  different cause. Already recorded in AGENTS.md section 4 against
  `tests/proof-push.nix`. The shebang is `${pkgs.bash}/bin/bash`.
- **`$out` is in scope.** Capturing the script's output into `out` made all five
  assertions pass and then failed the derivation with nothing in the log.
  `tests/apply-confirm.nix` hit this first and it is noted there; this file hit
  it again four hours later, so the note was not enough on its own.

**A PATH stub works here and does not in `apply-confirm`.** `nixarchy-apply` is
a `writeShellApplication` that prepends its `runtimeInputs`, so its declared
binary wins; `omarchy-shell` is upstream's and unwrapped, so PATH is
the whole mechanism. Same trick, opposite result, and the difference is which
side of the port the script is on.

**What no check reaches:** a real redeploy under a live session, which is the
whole bug. `checks.session` boots a desktop but does not rebuild under one.
Checked by hand on p620.

`checks.sleep-lock-generation` additionally runs the packaged sleep monitor,
sleep-lock helper and `omarchy-shell` against a real Quickshell with a headless
lock-state fixture. It varies the caller's tree independently of the running
shell, including keeping a monitor alive across a shell replacement. The
fixture acknowledges lock requests; it does not secure a compositor or suspend
a machine. Real session-lock behaviour remains `checks.session`'s territory.

This caught a hole in the stub above: it accepted `qs ipc -n -i <id>`, but
Quickshell rejects `--newest` (a config-selection option) together with an
instance ID. Thus the instance fallback passed the stubbed check while every
real call through it failed. Keep the real CLI boundary in this check; adding
the same restriction to a stub alone would only cover the restriction we
already know about. The monitor itself exits zero even when locking fails, so
the check asserts both the fixture's secure state and no failure notification.

## A PATH stub loses to runtimeInputs, and it has now cost three attempts

`writeShellApplication` **prepends `runtimeInputs` to the caller's PATH**, so a
stub of a declared dependency is never reached. The declared binary wins, but
an undeclared command may still come from the caller's PATH. This precedence
defeats the obvious way to stub declared tools.

It has been hit three times in one day, each time with a different symptom:

- `tests/apply-confirm.nix` stubbed `nh`, which `nixarchy-apply` declares. The
  stub's trace never appeared, so "did it rebuild" had to be read from apply's
  own log instead.
- `tests/apply-detach-interface.nix` stubbed `systemctl`, which
  `nixarchy-apply` also declares (`pkgs.systemd`, for `--detach`). Worse: the
  never-ran case **passed for the wrong reason** -- the real `systemctl`
  reports nothing in the sandbox, which happens to be the expected answer. A
  false green, not a failure.
- `tests/shell-ipc-resolve.nix` stubbed `qs` and it **worked**, because
  `omarchy-shell` is upstream's and unwrapped. PATH is the whole mechanism
  there.

**So the rule is about which side of the port the script is on**, not about
stubbing. Ours are wrapped; upstream's are not. Before writing a stub, check
whether the command is in the target's `runtimeInputs`, and if it is, find
another observable -- the script's own output, or a file it writes.

**What `apply-detach-interface` therefore does not cover:** `--status`'s
mapping, including the `none`-not-`succeeded` case that the whole feature
exists for (a unit that never ran reads `Result=success ExecMainStatus=0`).
`--expect-sha256` is asserted because it touches the file system rather than
systemd, and `rebuild_state`'s field split is asserted by evaluating the
shipped function and its reader line with a shell-function `systemctl`.

## wait_for_console_text rescans its whole buffer, once per arriving line

`checks.install-encrypted` never finished -- not once, in any nightly. It was
filed as eviction, then as starvation, and #937 split the nightly's install
chains to fix the starvation. None of that was it.

`wait_for_console_text`
(`nixos/lib/test-driver/src/test_driver/machine/__init__.py`):

```python
while True:
    console.write(self.last_lines.get(block=block))   # append ONE line
    console.seek(0)
    matches = re.search(regex, console.read())        # rescan the WHOLE buffer
```

With that check's pattern -- `assphrase for` with a kernel-line group between
**every character**, thirteen nested quantifiers, from #834 -- each rescan
backtracks over everything received since the wait began. **Then it feeds
back**: driver CPU grows with the buffer, starves the qemu on the same host,
the guest advances more slowly, the wait continues, the buffer grows. The
2026-09-25 nightly's target advanced **7 ms of guest time in 56 minutes**, with
the wall cost per guest millisecond doubling every line.

**The numbers are smaller than they sound**, which is the part worth
remembering: 452 lines, about 45 KB. A plain quadratic over 45 KB is nothing.
It is the *backtracking* over a growing input that costs, so "the buffer is
small" is not a reason to rule this out.

**Do not fix it by cheapening the pattern.**
`spec/2026-09-21-834-luks-prompt-race.md` measured that: joining the letters
with a loose quantifier matches a decoy containing no prompt, and a false
positive sends the passphrase to whatever is listening. The `DECOY` assertion
in the check exists to catch that edit, and it would have been the only thing
to catch it.

The fix bounds the **input**: poll a 64 KiB tail of `get_console_log()` instead.
91m52s (a timeout, so really unbounded) became **13m49s**.

**The control is what made this findable.** `checks.install` ran on the same
runner in the same minute and finished in 2m34s. Two checks, one variable --
`install-encrypted` sets `console=ttyS0` and waits on the console; `install`
does neither -- and byte-identical qemu invocations. When a VM check is
mysteriously slow, look for the sibling that is not.

**What could not be proven cheaply**, stated rather than implied: there is no
fast synthetic break. The bounded assertion sits inside the test script, which
runs about ten minutes in, so "remove the slice and watch it fail" costs a full
run. The before-state is an observed failure across three nightlies, which is
better evidence than a synthetic break anyway.

## Boot hang detect

`checks.boot-hang-detect` (#1594, #1604). `wait_for_multi_user` in
`vm-cleanup.py` used to be one 900 s wait, so an install target that froze in
boot cost 15 minutes and left no evidence. It now waits in windows of at most
15 s and fails on either of two reasons:

- `console silent for N s` -- no new console line for `silence` s (default
  120). Healthy boots take 13-17 s with a longest console gap of 6.4 s over 65
  waits, so 120 s is about 19x the worst healthy gap.
- `multi-user not reached within N s` -- the console kept talking but the
  budget ran out. A slow boot or a service loop, not a freeze.

Both print two samples from the qemu monitor, 5 s apart -- `info cpus`, `info
registers -a`, `cpu <n>` + `info lapic` per vCPU, `info pic`, `info irq`, `info
virtio`, and every queue's `info virtio-queue-status` for each virtio device
-- then, on `BootHang` only, three pokes (`nmi`, `sendkey alt-sysrq-w`, each
watched for `poke_watch` s, default 15, then `sendkey alt-sysrq-t`, which waits
until no new console line has arrived for `quiet` s, default 3, or `task_max`
s, default 90; it is skipped when `w` printed a `state:D` stack), then the
#1365 systemd probe, and attach the monitor text to the exception as
`.monitor_dump`. Reading the samples:

- both samples halted: the guest is blocked in an idle wait (lost interrupt,
  device never answered);
- same RIP (EIP while still in 32-bit firmware), not halted: a spin on one
  instruction;
- RIP moving: a livelock. The guest runs but makes no progress;
- an IRR or ISR bit set in both samples: a stuck vector;
- an IOAPIC entry with remote-IRR set: a level line waiting on an EOI;
- a virtio queue with `inuse > 0` whose `used_idx` does not move between
  samples: a request the device never completed.

Limits: a TSC-deadline timer does not show in the LAPIC count, and MSI-X
bypasses the IOAPIC.

**Never send `info virtio-status`.** On the pinned QEMU 11.1.2 it segfaults
QEMU right after printing `Backend features:`, for every device type tried
(virtio-rng, virtio-net; `-S -nodefaults -monitor stdio -device
virtio-rng-pci` reproduces it in a second). The first passing-tree run of this
check lost its frozen guest that way, and every later command read
`BrokenPipeError` -- a diagnostic that kills the hung guest destroys the very
evidence it was sent for. So the queue count is not read from `num_vqs`: the
helper walks `info virtio-queue-status <path> <q>` up from 0 until the reply
says `Invalid virtqueue number`, and `checks.boot-diagnostics` fails if
`info virtio-status` is ever sent. Any new monitor command gets one run against
a real QEMU before it goes into a hang path.

Reading the pokes:

- only `Uhhuh. NMI received for unknown reason` after the NMI: vCPUs can be
  woken and went back to idle;
- other boot output after the NMI: the guest resumed, and the key's result is
  moot;
- `Show Blocked State` after the key: the legacy i8042 -> IOAPIC -> LAPIC path
  delivered;
- reading `w`: a `state:D` stack names what that task waits on;
- reading `t`: look for the task whose wait never ends. Up to 3000 console
  lines are kept per poke, then `(N more console lines not shown)`;
- silence: weak evidence -- a quietly handled NMI or a key that never reached
  sysrq look the same.

A guest that prints after a poke still fails the check.

To symbolise a RIP, use `System.map`, which sits beside the target's `bzImage`
in its kernel output; the address is only meaningful for that exact kernel.
KASLR moves the kernel in 2 MiB steps and the offset is not in the log, so take
the RIP's offset within its 2 MiB window and list the symbol it falls in for
each window. Worked example, the two target hangs of 2026-11-05 and 2026-11-06
on `/nix/store/ajcdl0nncrga4f8wr0crix7pbjdf0gdd-linux-7.3.1` (`_text` at
`ffffffff81000000`): the window offset was `0x7d5cf` in both, and of the 27
candidates in the text range only one is an idle routine,
`pv_native_safe_halt+0xf` (symbol at `ffffffff8227d5c0`) -- the instruction
after `sti; hlt`, which matches `HLT=1`. That implies KASLR offsets of
`0x0b200000` and `0x3b400000`, both 2 MiB-aligned, so every vCPU was in the
idle loop's halt.

**End a driver node with `terminate()`, never `kill()`.** Since nixpkgs added
virtiofs shares, `machine.process` can be `run-virtiofsd-qemu`, which starts
qemu as a child and forwards SIGTERM to it. A SIGKILL orphans qemu with the
serial pty open, and the driver's cleanup blocks in `serial_thread.join()`
until the job's timeout: #1737's `box` job hung 28 minutes after this check's
script had passed in 99 s. With `terminate()`, cleanup takes 0.2 s on both pins.

SysRq is enabled in the test instrumentation only: `sysrq_always_enabled` on
the kernel command line (an inline module in `etcInstrumentation`, so the
shipped `kernel.sysrq=16` is untouched) makes `w` and `t` dump stacks.

**What no check proves:** case A's stopped guest cannot print, so nothing shows
a poke waking a halted-and-hung guest; case C runs the test VM's default
kernel, not the target's 7.3.1. The first real answer is the next CI hang. Raw
logs, not job logs, hold hangs before #1643: `bzcat <log> | tr '\r' '\n'`.

The check stops one guest with the monitor's `stop` and expects the first
reason in under 60 s (case A), boots a second guest that must pass (case B),
and pokes that healthy guest with `_poke`, expecting the NMI line, `Show Blocked State`
and, unless `w` showed a `state:D` stack, a `t` entry holding `task:` (case C). Case A also asserts on the replies (`dumping
local APIC state for CPU`, `ioapic0: ver=`, `used_idx:`, all three poke lines, and
none of `unknown command:`, `monitor command failed` or `monitor replied:`).
Breaks (the first from #1594, the rest run in the VM for #1604): drop the
silence deadline from the window and case A fails on elapsed time (`AssertionError: took 130 s to notice`); misspell
`info lapic` and case A fails on `'dumping local APIC state for CPU' not in
dump`; delete the poke block and case A fails on `'poke nmi:' not in dump`;
strip no escapes from a poke's reply, or send anything but `nmi`, and case A
fails on `'monitor replied:' in dump`; send `sendkey shift` instead of `nmi` to
the healthy guest only and case C fails on `NMI poke unanswered`.
`checks.boot-diagnostics`' stub cases cover command order, every queue of every
device, the abandoned-join guard, a rejected poke being shown, `t` skipped after a
`state:D` line, the 3000-line cut and `abandoned` ending `t`'s wait.

<a id="lapic-notscdeadline"></a>
### The installed target boots with `lapic=notscdeadline` (#1889)

About 0.7% of install-class builds on p620 (4 of 573, 2026-11-04 to 11-20)
hung the installed target 4.5-6.8 s into its second boot. The two hangs with
full dumps agree: every vCPU halted with nothing pending, the LAPIC timer in
TSC-deadline mode, a 100 ms sleep still asleep 145 s later, and cross-CPU
calls timing out, while an NMI and a keyboard sysrq still arrived. So the
lost wakeups are the ones that go through the local APIC, which on p620
(`kvm_amd`, AVIC off) KVM emulates. The installer guests (6.18 kernel) never
hung; the targets run 7.x.

`etcInstrumentation` in `tests/lib/installed-target.nix` therefore adds
`lapic=notscdeadline`, so the target's timer uses one-shot mode instead of the
TSC-deadline MSR. It is test-only: the param is in the instrumentation file
the test copies in, not in anything the installer writes.
`checks.install-seed-shape` asserts both halves, on the host the real template
renders: present when instrumented, absent otherwise (`LAPIC <case>` lines).

This is a mitigation that cannot be proven green: a 0.7% hang cannot be
forced, so a passing run says nothing. The nightly install chain is the
sampler. A `BootHang` with this signature on a target whose `/proc/cmdline`
carries the param reopens #1889, and the next variables to try are the
target's kernel (6.18, as the installer) and the host's AVIC.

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

## shell-restart-tree asserts on the script, not on a run

The patched `omarchy-restart-shell` reads `/run/current-system/etc/set-environment`
by absolute path, which a `runCommand` cannot fake. So the four cases grep the
shipped script.

**What that cannot reach:** whether the relaunched shell actually comes up on
the new tree. That needs a session that has rebuilt since login, which no check
here has. p620 is one most days, so it is a hand check.

## shell-restart-race runs the script, with a quickshell that dies slowly

`checks.shell-restart-race` (#953) runs the real `omarchy-restart-shell`
(upstream's own since the patch retired in v4.0.5), against PATH stubs. That works because the script is
upstream's and unwrapped. The stubs model one config:

- the old instance dies at a scripted time, and `quickshell kill` blocks until
  then;
- `quickshell list` prints a block copied verbatim from a real run;
- a `hyprctl dispatch` launch "exits already running" while the old one lives.

**What it pins:** a 7 s teardown ends with one shell, and a fast teardown stays
fast. It guards upstream's own wait, so it goes red if upstream stops waiting.

**What it cannot reach:** how long a real quickshell takes to tear down, and
whether real `quickshell list` still prints `Process ID:`. The first is a hand
check on p620: swap a plugin folder and restart at once. The second fails
toward today's behaviour, not a hang.

Link opening through `omarchy-browser.desktop` is covered only by the
build-time name check in `pkgs/omarchy/default.nix`; no VM opens a link.

## Menu aliases: the words are a judgement, and only where they lead is checked

`checks.options` asserts that the Nixi row carries its `when` guard and that no
second nixi row exists, and `checks.menu-verbs` asserts the actions are
commands the CLI accepts. Neither says anything about the **nine Ask rows'
aliases** added in #961, and no check here can.

Since #1302, `tests/menu-tree.py` (run by `checks.menu-verbs`) checks that every
alias two rows share, or that an exact id shadows, summons the winner pinned in
its `EXPECTED` table. It still says nothing about whether the words are the
right words, which is the judgement the rest of this section describes.

Two reasons, both worth knowing before someone writes a check that looks like
coverage:

- **The matching is not ours.** The palette that searches these rows is
  nixarchy-menu, in another repository. Nothing in this tree exercises it, so
  "typing `system slow` finds *Make it faster*" is unverifiable from here.
- **The aliases are a guess about wording.** Whether a user types "lag" rather
  than "slow" is a judgement about people, not a property of the file. A check
  that asserts the alias list equals a literal would pass forever and prove
  only that somebody wrote it down twice.

So the aliases are checked by a human typing into the palette. What IS worth
guarding mechanically, and is: that adding them did not disturb the assertion
in `pkgs/omarchy/default.nix`, which requires at least ten `trigger.ask*` rows
and a floating-terminal action on each. The aliases key goes in before
`action`, so that value is untouched.

## The stub-only detach: `run --detach` never runs a real unit on a PR

`checks.microvm-template` proves `nixarchy vm run --detach` against **stub**
`systemd-run` and `dtach` (exported bash functions, because
`writeShellApplication` puts its runtimeInputs first on PATH, and a stub file
is never reached). The stubs run the launch for real, so the lock hand-off
and the timeout are real. But a real `systemd --user` unit, a real dtach
socket and a real guest behind them are not: a sandboxed derivation has no
user manager.

`microvm-boot` boots a declared machine as root. The standalone
`tests/microvm-agent-forwarding-live.sh` exercises the operator CLI's own
attached and detached launches. Run it on an **idle** x86_64 Linux host with
a working user systemd manager and session bus, unprivileged user namespaces,
space for two concurrent shell guests under `/mnt/data/vmtest`, and the
candidate outputs already built and GC-rooted. The host needs dtach, jq,
store-backed Python 3, util-linux, GnuPG and OpenSSH on PATH. Both variants
require permission to open `/dev/vhost-vsock` and to bind an AF_VSOCK listener.
KVM also requires usable `/dev/kvm`. TCG still needs host vsock.

```bash
bash tests/microvm-agent-forwarding-live.sh kvm "$cli_output" "$microvm_shell_output"
bash tests/microvm-agent-forwarding-live.sh tcg "$cli_output" "$microvm_shell_tcg_output"
```

Pass the output directories of `nixarchy-vm`, `microvm-shell` and
`microvm-shell-tcg` from the same candidate. The harness intercepts the
build/out-link request to select the supplied real runner. On a KVM host the
TCG invocation deliberately substitutes TCG for the normal KVM selection.
Serial autologin as dev and a fresh workspace response witness guest startup.
The harness generates both signing keys and uses separate counted responders
for the simultaneous guests. A test-only shutdown wrapper holds the real
guest up while the test checks stream closure and both listings.

Record the host, kernel, candidate revision, runner variant and exit status
for each invocation separately. Exit 77 leaves that variant outstanding.
For the red/green evidence, repeat the concurrent-guest case on an isolated
test candidate with the host peer-CID check removed, capture its failing
assertion, then restore the guard and rerun. The shell runners do not contain
the AI Mirror desktop listener or the agent template's egress policy.
Their port-7000 and controlled SSH-destination probes require those respective
templates. A passing shell run cannot supply that evidence.

For #2029, use the same host and prebuilt outputs, with Git on PATH.

```bash
bash tests/microvm-commands-live.sh kvm "$cli_output" "$microvm_shell_output"
bash tests/microvm-commands-live.sh tcg "$cli_output" "$microvm_shell_tcg_output"
```

The two detached shell guests have separate temporary worktrees and secrets.
The harness checks literal argv, binary streams, exit records, concurrent
commands with synthetic SSH forwarding, one vsock device per guest, and
host-copy preservation under a read-only overlay. It presents the other
guest's key, the forwarding credential and the pre-restart key to a command
endpoint. Each must return a pre-dispatch transport result. The replacement
must remain ready after its serial login ends with forwarding disabled.
Record each variant separately, including exit 77 for missing hardware.

Use the packaged lifecycle fixture in `checks.microvm-template` for the
stalled one-second deadline (0.9–2 seconds including CLI startup), replacement
during a pinned wait and disconnect after dispatch with an unknown result.
The exporter swap has its own barrier in `checks.microvm-work-slots`.

`microvm-dev-twin-boot` covers the declared guest and three disposable
launches with the actual packaged CLI. Its included control proves the
excluded module would have been activated. It checks the guest system
closure separately from the read-only shared store and exercises a
project share without its host credential grant.
Agent-template egress, forced CID reuse and GPG forwarding are outside this
shell command harness.

## A detached rebuild is proven failing, never succeeding

`checks.session` runs `nixarchy-apply --detach --yes` against **real**
systemd, but aims it at a missing flake. The session VM is offline and can't
evaluate its own flake, so a rebuild that *succeeds* inside a detached unit
can't be staged there. What the check does prove:
- the unit exists;
- it keeps `Result=exit-code`;
- its output reaches the journal;
- a second detach is refused while one runs.

What only a person can prove: `nixarchy apply --detach --yes` on real
hardware, then `journalctl --user -fu nixarchy-rebuild` shows the build, the
dialog asks once, and the unit ends `Result=success`.

## The panel one: its buttons are pressed over IPC, and its pixels are not

The rebuild panel (#765 PR 5, `pkgs/rebuild-panel/`) is covered in three
places. #896 closed most of the gap that used to be here.

- `checks.qml` proves its three QML files parse -- and only that;
- `checks.apply-staging` proves the state mapping, because it is a command
  (`nixarchy-rebuild-state`) and not logic inside QML. That split exists for
  this reason;
- `checks.session` opens it with `nixarchy-plugin nixarchy.rebuild`, then
  drives its three actions over the shell's IPC and asserts what each one did:
  the unit started, the journal reached the clipboard, a terminal launched. It
  also asserts reattach after close/open, and -- the one that matters most --
  that **opening the panel starts nothing**, because every other assertion
  still passes if a regression made it rebuild on open.

Three things about how those assertions are written, each of which would
otherwise be a green light:

- **`Open full log in terminal` is NOT asserted either, and this one was
  *proven* worthless rather than suspected.** The assertion matched
  `pgrep -af omarchy-launch-floating-terminal-with-presentation`; the break ran
  in CI with `openInTerminal()` gutted and **came back green**. The pattern is
  searched across every process in the session, and something else already has
  one, so it never measured the button. The plan had warned about the adjacent
  trap -- `RebuildState` follows the unit's journal itself, so a
  `journalctl.*nixarchy-rebuild` match is satisfied by the panel's own
  follower -- and the matcher written to dodge *that* fell into a wider one.
  Retargeting it wants a before/after count of matching processes, or a marker
  only the button can produce; neither was worth two more CI round trips at the
  time, and a row that cannot fail is worse than no row.
**`Copy log` is the one action with no assertion, and that is a decision, not
an oversight.** Two CI runs put the unit's journal on the clipboard and then
compared `wl-paste` against it; both timed out while the assertions on either
side passed. The row was dropped rather than retried (§10, and the spec said so
in advance). What is *not* established is which of these is true:

- the assertion is wrong -- a trailing newline, a stale selection, or the
  journal growing between the snapshot and the copy; or
- **the button is broken.** `wl-copy` forks a daemon to serve the selection,
  and `RebuildState.copyLog()` runs it as `sh -c "journalctl … | wl-copy"`
  inside a Quickshell `Process`. If Quickshell reaps that process group when
  the `Process` finishes, the forked `wl-copy` dies with it and the clipboard
  is never served.

The second is worth ruling out **by hand on real hardware** before writing any
more of the first: press Copy log after a failed rebuild and paste somewhere.
If it does not paste, the check was right and the panel needs fixing.

Note also what the first attempt got wrong, because the shape recurs: the
assertion asserted the journal was non-empty *before* comparing, precisely so
that an emptied `copyLog()` could not pass by leaving an empty clipboard to
match an empty journal.
- **An unknown verb is asserted to fail.** `omarchy-shell` wraps `qs ipc call`,
  which exits 0 on IPC-level errors and writes them to stdout; the wrapper
  repairs that by matching `Function not found.` **per function name**. That is
  why the panel has a verb per button rather than one `invoke(action)` whose
  bad argument would return quietly -- and why the check proves the mechanism
  once rather than assuming it.

What still reaches nothing: the **rendering** -- the confirm text, the elapsed
time, the log tail. OCR is not an option (#765 PR 1 found this theme unreadable
to it, which is why the session probe waits on a `polkit-agent-helper@*` unit
rather than on text), and nothing here drives a click in the shell's QML. And
"one polkit dialog per Apply" stays where it was: a real networked switch, by
hand, on real hardware.

## The cold-cache one: nobody here can watch a network image fail to fetch

The network reinstall image (#483) is only honest for a closure the caches
hold, and every store CI touches is warm and every closure it installs is
cached. So the failure the feature is about — a target that formats, then
cannot fetch an unfree or locally built path — cannot be produced by any
layer here. What IS covered: the prediction's classification against real
`nix path-info` shapes (`substitutable`), the build-machine verdict wiring
(`reinstall-iso`), and the target-side plan report with plans nix really
prints (`installer-store-space`). What is not: a personal network image,
booted against real caches, missing a real unfree package. That run
needs a human with vscode in their closure and a machine to lose; until one
reports back, the prediction is tested and the event it predicts is not.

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

## etc-sysctl compares values; every other native row is still a name

`checks.etc-sysctl` reads the three `sysctl.d` files upstream ships, compares each key with
the rendered `60-nixos.conf`, and sweeps a sentinel `mkDefault` over every `native` key. A
key that differs needs a `differs` entry on its row in `data/etc-overlay.nix`, and that entry
goes red when upstream moves again or the configuration stops differing.

The holes, by name:

- the other `native` rows, including the `key=value` drop-ins for systemd, logind, oomd,
  NetworkManager, sudo and Docker logs, map to differently shaped options and are classified
  by name only, so an edit to one of those files stays silent;
- a key upstream deletes is not noticed, because the rendered file also holds nixpkgs' keys
  and the user's, so only upstream's keys are walked. A dropped file is still `etc-overlay`'s;
- `session` reads `/proc/sys` for nixarchy's own kernel only, so a user's kernel without
  `tcp_bbr` runs `cubic` with one journal line and nothing here sees it.

## A verb check is not an arity check

`checks.menu-verbs` proves that every verb a menu row runs is one its CLI
accepts. It never proved that the call could succeed. The Sandbox group
shipped five rows (`nixarchy-vm create`, `run`, `stop`, `rm`, `list`), and the
first four needed a VM name that no row passed. They printed usage and exited 1
for everyone, with the check green throughout (#781). They were only noticed
while planning the panel that replaced them (#766 PR E). A row that needs an
argument the menu cannot supply is not a menu row at all. Before adding one,
run its exact action string once by hand. The MicroVMs contract scan has the
same limit: it checks the verbs `Model.js` runs, not the arguments it passes.

## Default plugins are tested with stand-ins, never the real four

nixarchy's default plugins (#766) are exercised through the internal
`programs.nixarchy.defaultPluginSet`:

- `options` fills it with two fixture manifests built in the check itself;
- `plugin` fills its `defaults` node with the omteleprompt pin it already
  fetches.

Neither uses nixarchy-pkg, -podman, -distrobox or -microvm. Those arrive as
flake inputs that move with every pin bump, so a test built on them would
change for reasons unrelated to what it tests, and the mechanism would be
untestable until the first of them landed. What the stand-ins cannot show is
that a real plugin's panel opens. That belongs to the PR that adds each
plugin, and the build asserts each default's manifest id.

**Adding an UNGATED default means teaching two all-defaults-off fixtures**, and
they are in different files:

- `noDefaultsHome` (`tests/options.nix`), so `defaultPluginsNoHookWhenEmpty` can
  assert "nothing resolved, no hook";
- the `machine` node's `defaultPlugins` block (`tests/plugin.nix`), so the
  machine really has an **empty plugin directory** — several assertions there
  depend on it, including that the Remove Plugin row hides itself.

Miss the first and `checks.options` fails on that assertion's *off* half. Miss
the second and `checks.plugin` fails with `the Remove Plugin row still shows
itself with no plugins installed`. Neither message names your plugin or your own
new assertion, so both read as unrelated regressions — #765 PR 5 hit them in
that order, the second only in CI because `checks.plugin` is a booted VM. They
are §4's hand-maintained list failing closed rather than open, which is the
right direction, but only for somebody who knows where to look.

A **gated** default (podman, distrobox, devenv) does not hit either, because it
resolves to nothing on those nodes anyway. That is why the lists are shorter
than the default set, and why the trap only springs on an ungated one.

And when proving such an assertion can fail, **delete the entry rather than
renaming it.** A plugin is installed under its manifest's `id`, not its
attribute name, so a rename leaves it installed and turns a *different* check
red. Read the assertion's own value in the log (`rebuildIsADefault: on= off=`),
never the exit status alone.

One exception, about a plugin's *tools* rather than the plugin: the
`defaults` node turns the real herdr default back on (#771). What it proves is
that the `herdr` binary the entry brings is on the session's PATH and the
widget's backend reaches it, and a stand-in herdr would prove only that a
stand-in is there. It asserts the backend's answer (`"ok":true`), never the
widget's rendering, so a pin bump that changes the widget does not move it.

The `defaults` node boots only after `machine` shuts down. Two VMs up at once
is a load the runners were never measured for (AGENTS.md §6).

## The box checks moved onto a plugin, and three things went with them

#801 retired `nixarchy box`. The two box checks were retargeted rather than
deleted, but what they now exercise is not what they exercised before, and the
difference is worth stating rather than discovering.

**They MIRROR a pinned rev; they do not run it.** `box-boot` builds the argv
`Model.js`'s `createArgv()` builds -- `env DBX_CONTAINER_MANAGER=podman
distrobox create --yes --name <name> --image <image>`, with the image read out
of the generated INI the way the panel reads it. The panel is a flake input
pinned by rev, and a bump that changes `createArgv` will not move this check.
The mirror can rot silently; that is the trade.

The first attempt at this retarget ran `distrobox-assemble` against the same
INI and called it "the panel's create path". It is not one, and the error is
worth keeping because it survived a spec, a plan, five commits and a review of
my own: the panel parses that INI **in JavaScript and never hands it to
assemble**, because assemble writes each `key=value` into a file it sources as
shell. Reading the dependency's source is what caught it; nothing in this
repository could have. The panel opening at all is the plugin PR's
business (see the stand-ins section above), and `menu-verbs` asserts only that
the Boxes row names an installed plugin id.

**The cheap static half is gone.** `box-template` used to grep the built
`nixarchy-box` for a literal store path to distrobox, which is the rule
`modules/services/boxes.nix`'s header states (nixpkgs#478154): reached any way
other than by bare name, distrobox bakes a generation-specific entrypoint into
every container it creates, and garbage collection can delete that path from
under a running box. A QML panel has no generated script to grep, so that
assertion has no equivalent -- it was not moved, it was lost. What remains is
`box-boot` observing the recorded mount on a real container, which is the
stronger measurement and the one that needs `/dev/kvm`. A regression a grep
would have caught on every pull request now waits for a VM.

**Nothing asserts the retired verb still answers.** `modules/apps.nix` keeps a
`box)` case that prints a pointer at the panel. Delete that row and `nixarchy
box` falls through to `exec omarchy "$@"`, which answers a command this
project shipped with *"Unknown Omarchy command: omarchy box"* -- the #538
failure, in reverse. No check covers it. It is one `case` row, so the cheapest
honest guard would be a grep over the built dispatcher, and this paragraph is
here rather than that check because nobody has written it.

One more, adjacent and worse, found while retargeting: **`tests/demo/`'s
scenes are `packages`, not `checks`, and no workflow builds any of them.** The
`boxes` scene drove `nixarchy box` and would have gone on producing a
published GIF of a command that errors, silently, with `main` green. Anything
in there that names a command is unguarded by construction.

**`send_key` drops a key name QEMU does not know, silently** (#1223). The
driver maps a *character* (`"?"` becomes `shift-0x35`) but passes a *name* to
`sendkey` as is, and QEMU ignores names it has no code for: no error, nothing
typed. `send_key("question")` never opened the key sheet, in the `pkg`
scene or in the `services` scene copied from it, and `services` still passed
its gate twice, on transitions earned by a toast fading and the panel closing.
Send the character, and look at the verify frames of any gate that passes at
its floor. A diversity count proves the screen changed, not what changed it.

## Nothing here can watch a compositor die, or a window open on your desktop

The `hyprland` microvm template (#821) has two properties no check in this
repository can reach, and both are named here rather than closed on paper,
which is what §3 asks for.

**A dead compositor.** Hyprland runs as a *user* service in that guest, so it
never appears on the system console a VM check reads. Its unit has
`Restart=no`, `enable_stdout_logs = true` and a note telling the reader to run
`journalctl --user -u hyprland` -- all asserted by evaluation, so the
mechanism that makes a failure discoverable is guarded. Not the unit state:
since #1510 it runs under start-hyprland, which exits 0 when Hyprland fails,
so the unit reads `inactive (dead)`, never `failed`. **Whether a killed
compositor is actually noticed by a person is not.** Two `runNixOSTest`
attempts to kill it and look wedged: the driver reported the test running with
no qemu process at all and a log untouched for 26 minutes -- CLAUDE.md §6's
"a wedged `nix build` looks exactly like a working one", exactly. The harness
was what failed, not the template.

**A window on the host.** The template opens nothing on the desktop of whoever
runs it because it never enables `microvm.graphics`: microvm.nix's default
`graphics.enable = false` makes the runner pass `-nographic`, and the GPU is a
plain `-device virtio-gpu-pci` added through `qemu.extraArgs`, with no host
display or GL behind it. No check here has a desktop to look at; what is
checked is the runner's command line (`-nographic`, no `-display`).

It used to be `graphics.backend = "headless"` (`-display egl-headless -device
virtio-gpu-gl`). That runs with no display too, but on p620 (radeonsi, Mesa
26.2.4) qemu segfaulted in `eglTerminate` on every exit and each crash raised a
desktop notification (#1506). Do not move back to it to get host GL without
measuring an exit first: `coredumpctl list | grep qemu` after a `vm stop`.

## hyprland-ai-mirror: the scripts are checked, the round trip is not (#1508)

`checks.microvm-ai-mirror` runs the template's own CID script, chosen once
and then stable. It refuses a symlinked, non-numeric or wrapping `vsock-cid`:
2^64+3 wraps to 3 under `$((…))`, which is why there is a length guard. It
runs the autoconfirm unit's own `script` against a fixture `state.json` and a
stub that logs only `confirm`. And it reads the wiring as values, including
that `microvm.vsock.cid` is null, so a fixed CID cannot come back unnoticed.

**What nothing here runs:** an MCP call over vsock into a booted guest, or two
guests at once. The guest is the `hyprland` one, which wedges `runNixOSTest`
(the section above). Both were measured by hand on p620 for #1508, and the
transcript is in its PR.

**`microvm.extraArgsScript` is how a per-VM value reaches qemu.** The runner
is one closure per template, so anything compiled into it (a vsock CID, a
forwarded port) is shared by every VM of that template. `microvm-run` runs the
script from the VM's own directory, `$dir` for `nixarchy vm` and
`/var/lib/microvms/<name>` for a declared machine, and appends its stdout to
qemu's arguments under `set -eou pipefail`, so a refusal stops qemu. A file
there, beside `share/` and not in it, is per-VM and out of the guest's reach.
The device suffix is microvm.nix's `devType`, and it is `pci` for every guest
here: `requirePci` is true when the VM has shares, and `guest.nix` always 9p-shares
the store and `share/`. It is not `graphics.enable` that forces it: #1506 turned
that off and `vhost-vsock-pci` was re-measured working. Only a guest with no
shares and no graphics on the `microvm` machine needs `vhost-vsock-device`.

## The screencast harness is scripts, and only its coverage is a check

`tests/demo/screencast/` (#930) sits beside `tests/demo/`, and inherits that
directory's oldest problem: **no workflow builds any of it.** AGENTS.md section
4 records the same hole for the demo scenes, where a GIF of a deleted command
would have gone on publishing with `main` green. One piece has since become a
check; the rest has not.

So what is guarded here, and by what, stated plainly:

| | guarded by | runs in CI |
|---|---|---|
| prep refuses on open windows, a stale snapshot, an unreachable shell | by hand, on a real session | no |
| restore returns `shell.json` byte-identical | by hand, hash compared independently | no |
| `verify-beats` fails a beat that did not happen | three tests against a synthetic recording | no |
| every shipped plugin is in the shot list, as an `id = "…"` field | `checks.shot-coverage` (#1062) | **yes**, on every PR |

That last row was the one worth fixing, and #1062 fixed it.
`shot-coverage.sh` is a seconds-long text comparison with no VM and no
desktop, and `checks.shot-coverage` runs it over copies of exactly
`modules/home.nix` and `shots.nix`. It went unwired for months on the
belief that a new `checks.*` entry needed a workflow edit. It does not:
`build.yml`'s generated step builds any check no job claims (AGENTS.md
section 4). While nothing ran it, three default plugins shipped without a
shot. The check proves a beat is *written*, not that it records. That is
still `verify-beats`, on a real desktop, at the next take.

What no layer can reach, and which no amount of scripting changes: whether the
recording is **good**. The gate proves each beat happened and that the cut
carries the caption it claims. Whether a viewer understands it is a person
watching, and that is the last step of the plan rather than an afterthought.

## The notification one: a file stands in for the toast, and pixels never confirmed it

`checks.session` sends a critical notification, closes it over D-Bus the way
an application does, and asserts its popup file moves from
`~/.local/state/omarchy/notifications/` into `history/` (#1032). With the
patch removed the file never moves. With the fix changed to delete rather
than archive, nothing reaches `history/`. So the check pins both the fix and
the decision that a sender's close archives, like dismiss and expire.

It is **two waits, and it had to be.** The first version tested
`test ! -e <popup> && test -e history/<popup>` in one wait, and that failed
identically whether the toast stayed or left without reaching history. It
was red for both breaks, and it could not say which break it had seen. Split,
the patch-out run fails at "left the screen" and the delete variant fails at
"reached history". **A compound assertion that goes red has proven only that
one of its halves is false.**

**The file is a stand-in for "the toast is on screen", and the stand-in was
never confirmed by pixels.** The plan asked the red run to OCR the screen
after the close and read the toast still there. Twice it could not. The
first time, earlier blocks' toasts were on screen. The second time, after
`dismissAll`, the rebuild panel from an earlier block covered most of it. The
link rests on the code: `persistPopupFile` writes the file when the toast is
inserted, and every path that takes a toast off the screen archives or
deletes it. That is a good reason, but it is not a measurement. Anybody
tempted to extend this should close the rebuild panel first, or run the
probe before that block.

Do Not Disturb is asserted off before anything is sent. Silenced
notifications never get a popup, so without that assertion the block would
pass by never showing anything.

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

<a id="a-pipe-into-grep-q-can-fail-because-grep-matched"></a>

## A pipe into `grep -q` can fail because grep matched

`checks.manifest-has-kind` once reported "manifestHasKind not found" for a file
that contained it. `main` passed on the same source path seconds earlier, and a
re-run passed (#1058). The line was:

```sh
printf '%s\n' "$fn" | grep -q 'function manifestHasKind' || fail "not found"
```

Three facts combine:

- **`runCommand` and `writeShellApplication` run under `pipefail`**, so a
  pipeline fails if *any* stage does.
- **bash's `printf` writes line by line.** strace shows one `write()` per line,
  four for a four-line string, even at 149 bytes.
- **`grep -q` exits at the first match.** If the match is early, grep can be
  gone before the producer's next `write()`, which then takes SIGPIPE.

The result is `PIPESTATUS=141 0`. grep answered yes, and the pipeline reports
no. It is deterministic once a delay separates the writes, and it did not
reproduce in 8,000 runs on an idle workstation, even pinned to one busy CPU. It
needs the writer preempted between lines, which a 2-vCPU hosted runner in the
middle of a parallel `nix build` does. So a local loop that stays green proves
nothing here.

The safe spellings keep grep from being the one that decides when the input
ends:

- a string already in a variable: `[[ $x == *pat* ]]`, or `case` in `/bin/sh`;
- `grep -q pat <<<"$x"` or `grep -q pat file`: the shell or the filesystem
  supplies the whole input, and no producer process is left to kill;
- `grep -c`, or grep without `-q`: reads to EOF.

It only bites where **both** hold: `pipefail` is on, and the producer can
write after the matching line. #1060 read every one of the hundred sites
rather than assuming. Where `pipefail` holds:

- **on:** stdenv builders (`runCommand`, every phase: `setup.sh` sets it and
  never restores it); `writeShellApplication`; the NixOS test driver, whose
  `succeed`, `fail`, `execute` and `wait_until_succeeds` all run
  `bash -c 'set -euo pipefail; …'`; a workflow step that says
  `set -o pipefail`, or has `shell: bash` spelled out.
- **off:** a pipe inside `su user -c '…'` or `sh -c '…'` (a fresh shell);
  a GitHub Actions `run:` with no `shell:`, which is `bash -e {0}`.

And when the producer can write after the match:

- bash's `printf` and `echo` write once per line;
- an external tool buffers, and writes in 4 KiB blocks, so output under
  4 KiB is a single write at exit and cannot be cut off by an early exit;
- `gh` writes line by line, and `journalctl` is unbounded: always capture.

**The masking form is the worse one.** Under `! … | grep -q x`,
`… | grep -q x && fail`, or `machine.fail("… | grep -q x")`, a match
followed by SIGPIPE turns into a **pass**, with `x` present:

```sh
$ bash -c 'set -o pipefail; ! { printf "x\n"; sleep 0.2; printf "y\n"; } | grep -q x; echo rc=$?'
rc=0
```

In a VM driver string, capture and use a here-string:
`"out=$(journalctl -u foo); grep -q 'PAT' <<<\"$out\""`. The driver
`shlex.quote`s the whole command, so nothing else needs escaping.

**`checks.grep-q-pipefail` enforces this.** Every pipe into `grep -q`
under `tests/`, `modules/`, `pkgs/`, `installer/`, `.github/` and
`flake.nix` is either rewritten or listed in `tests/grep-q-allowlist.txt`
as `path<TAB>the line, trimmed<TAB>why it cannot fail`. It scans every
`*.nix`, `*.sh` and `*.yml` file, plus any extensionless file under those
same roots whose first line is a bash or `sh` shebang — `--include` alone
misses an extensionless script, and `pkgs/omarchy/nix-bin/` holds 37 of
our own. The key is the
line's text, not its number, so unrelated edits do not touch it. The
check fails on a new line (rewrite it, or list it with a measured reason)
and on an entry whose line is gone (delete it). It does not read
reasons: an entry with a wrong reason is a review failure, not a check
failure (see "An inventory check cannot check its own reasons" above).

**`| head -N` is the same race, and nothing guards it.** `checks.channel` once
died with `builder failed with exit code 141`, on CI only. The cause was
`r=$(bash nixarchy-version | head -1)`: when `head` exits before the writer is
done, the writer gets SIGPIPE, `pipefail` makes the assignment 141, and
`set -e` ends the check. It passed five local reruns out of five (#1278).
Take the first line with `sed -n 1p`, which reads all its input.
`checks.grep-q-pipefail` scans only for `grep -q`; covering `head` would need
the same allowlist for every `| head` in the tree.

## A list check must look where the item lives, not anywhere on the page

`checks.docs-lists` (#1246) first did `grep -qF "$line" configuration.md`
for each default plugin and service. Its §1 proof was red twice and correct
both times. It was still blind to two of the eleven service rows: the
OpenSSH and Tailscale lines also appear in the prose and the code block above
the table, so deleting their rows left the check green. The proof had removed
`hyprforge` and `graphics32`, both of which appear once on the page, so it
could not have seen the problem. An independent review found it by removing
the duplicated rows.

So a check that a document lists X has to match X **in the place a reader
looks for it**: a table cell (`| \`X\` |`), a whole line (`grep -xF`), a
heading. And the break that proves it should pick the item most likely to be
satisfied by something else: the one that also appears elsewhere, not the
first one that comes to hand.

## A trust key is checked by a signature, not by comparing it with itself

A substituter key that is wrong stays silent when another cache serves the
same paths: the Hyprland key was wrong from the first commit (#1248) and no
build failed, because nixarchy.cachix.org held the same store paths under its
own signature. Six copies of the key agreeing with each other proved nothing,
so `cache-keys` also verifies a committed narinfo's `Sig` with the key found in
the tree. A narinfo does not expire, which a live fetch would. Changing a key
means refreshing the fixture in `tests/fixtures/cache-keys/` from the new
cache.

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

## menu-close runs the real omarchy-menu against a stub omarchy-shell

`checks.menu-close` (#1070) runs upstream's unwrapped `omarchy-menu` unchanged;
a PATH stub stands in for `omarchy-shell`. It pins two things: the
call-before-hide order (`shell call omarchy.menu dismiss` is always tried
first) and the reply match (a reply of exactly `ok` short-circuits before
`shell hide` runs at all; anything else, or no answer, falls back to hide).
It does not pin an `ok` reply that arrives with a non-zero exit, since
`omarchy-shell` never produces one. What it does NOT
pin is `qs`'s real reply format -- only `checks.session`'s #1069 probe, against
a live shell, sees that.

## menu-keys runs the real Menu.qml headless, and never the shipped menu

`checks.menu-keys` (#1305) loads the built `Menu.qml` into a headless
Quickshell, sends keys with QtTest's `TestCase.keyClick` (real key events, so
the real handler runs) and reads state over IPC.

- Offscreen Quickshell has "No PanelWindow backend loaded", so the harness
  swaps the layer window for a `FloatingWindow` in its own copy of `Menu.qml`.
  `replace_once` dies unless the anchor is found exactly once: a silent
  no-match would test the shipped window, not this one.
- A stub `omarchy-shell` forwards `shell summon omarchy.menu` to the probe, so
  the built `omarchy-menu-select` and `-input` run as the callers.
- 1f (Enter runs a row) is the positive control. Without it an all-quiet 1a
  proves nothing: no key might have arrived.
- **The trap:** on 2026-10-17 one Right keypress against the SHIPPED menu ran
  `omarchy-launch-screensaver force` on p620. It reached nothing only because
  the environment had no compositor variables. A harness that sends keys loads
  a fixture menu whose actions touch markers, never the shipped one, and runs
  with `HOME` and `OMARCHY_PATH` pointing into its own directory.
- `bash -lc` actions take `PATH` from the login profile outside the sandbox,
  so a stub on `PATH` can be skipped there.

`checks.menu-model-merge` is the cheap sibling: node over the built
`MenuModel.js`, for the partial-override merge.
`checks.menu-provider-translations` runs nixarchy-menu's own `translation_check.py`
against the built provider and this flake's Omarchy: the language file
switched live between English and German, and English search words (#2270).
`checks.nixi-search-translations` runs nixi's own `menu_translation_check.py`
the same way against the nixi package and the VM's `programs.nixarchy.tree`
(#2282); it searches each required row by its label, because a user row
holding only a label would erase that row's action.

## The input-method one: physical keys and real toolkit apps are hardware-only (#1614)

`fcitx5` runs in a build sandbox, so `checks.input-methods` carries the daemon
assertions (`AvailableInputMethods`, `omarchy-setup-input`, `typing_setup.py`'s
first save after a rebuild and `seed-language`, `indicator.py`,
`keyboard_catalog()`, and `omarchy-fcitx5`'s `ExecStartPre` profile alignment)
without a VM. A session bus can activate `org.fcitx.Fcitx5` by itself through
`XDG_DATA_DIRS`, which would start the real daemon behind a row testing the
addon-less one, so that check starts `dbus-run-session` with an empty
`XDG_DATA_DIRS` and every row runs only the daemon it started.

`checks.session` drives compositor keys into a focused terminal for all five
engines (`mozc`, `hangul`, `pinyin`, `chewing`, `cangjie5`), cycles the
indicator with `omarchy-input-method cycle`, applies `de` through the keyboard
picker, and checks the `ExecStartPre` alignment and stale-unit replacement. On
`de` with `mozc` selected, tapping Shift flips `fcitx5-remote` back to Latin
input and types `y` as `z`: the flip itself has a break (removing
`Hotkey/AltTriggerKeys`), while the German output after the flip has no break
in our code and is a report of what Fcitx does rather than a check.

What stays hardware-only: physical 한/영 (`Hangul`) and 全角/半角
(`Zenkaku_Hankaku`) keys, and composition inside real GTK, Qt and Electron
toolkit apps. `pkgs/verify.sh` checks that the running `fcitx5` daemon lists
all five engines in `AvailableInputMethods`. By hand on real hardware:

```sh
nixarchy verify                  # fcitx5 engines: mozc, hangul, pinyin, chewing, cangjie5
omarchy setup input mozc         # or pick under Setup > Typing > Input Methods
# press Super+I (or physical 全角/半角 / 한/영) and compose in a browser, a GTK app and a Qt app
# tap Shift alone to flip to Latin input and back
```

## Working here

- **Do not run `Hyprland --verify-config` on the full Omarchy desktop config.**
  On 2026-11-26 a review agent did, against Omarchy 4.5.0's config, and Hyprland
  segfaulted on exit and left a core dump: a timer from `startup-cursor.lua`'s
  `config.reloaded` hook is cleaned up with no event loop (hyprwm/Hyprland#16591).
  For a changed Lua file run `luac -p` for syntax; for a running session read
  `hyprctl configerrors`. `--verify-config` belongs to the isolated template
  check in `tests/microvm-ai-mirror.nix`, which runs it on the template's own
  small file.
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

## The install checks' seed is the installer template's shape, depth for depth

`checks.install`, `free-space` and `install-encrypted` install offline. They
pass only if the system the VM installs is byte for byte the one the test
seeded, `system-path` included. `system-path` hashes the ORDER of
`environment.systemPackages`, and `lib.modules` merges list definitions in
import-depth order. So the seed must import every module at the depth the
generated host does:
- nixarchy, home-manager and disko at 0;
- `host.nix`, `disk-config.nix` and the configuration values at 1;
- the hardware config, the initrd pin and `test-instrumentation.nix` at 2,
  where `configuration.nix` imports them.

All three tests build it through `tests/lib/installed-target.nix`. The seed
imports the same instrumentation text the VM gets, via `builtins.toFile`.

Each test used to carry its own copy with the last three at depth 0. That held
only while nothing else changed depth: #1176's `_file` imports wrap put
nixarchy's own module one level deeper, `xwininfo` moved from entry 21 to 0,
and the offline install tried to build `texinfo` from source.

**Measured on the helper (#1179):**
- instrumentation at depth 0 alone: still equal;
- #1176's wrap alone: still equal;
- both together: three instrumented cases differ.

So the split needs two depths to move, and a check that varies only one
cannot see it (§3).

`checks.install-seed-shape` renders the real template with `install.sh`'s own
`substitute_host_files`, and compares `system-path` against the seed for all
six cases. It is evaluation only, so the next mismatch is red on the pull
request rather than forty minutes into the install job.
`nixarchy-hardware.nix` (nixos-hardware CPU modules) is left out of the seed:
measured for both vendors, it does not change `system-path`.

The VM side renders `installer/template/host/` with `install.sh`'s own
`subst`/`substitute_host_files`, extracted with sed rather than sourced --
sourcing install.sh starts the wizard (the same pattern
`tests/installer-offline-rescue.nix:37` uses) -- then imports it inside a
`nixosSystem` the way `installer/template/flake.nix` would: real derivation
outputs, not `builtins.toFile`, so evaluating the check builds six small
IFD renders (seconds each, no VM).

`hardware-configuration.nix` is the one file `nixos-generate-config` writes
that nothing here can reproduce by substitution -- it runs on a real
machine to detect. So the VM side's stub takes the seed's own
`hardwareConfig` and `initrdPin` MODULES through `specialArgs`, not a
second text encoding of them: this compares WHERE they are imported, at
the real depth, not what `install.sh` writes INTO the file. The seed's
`initrdPin` is a bare `mkForce`; `install.sh`'s real pin additionally wraps
it in `lib.mkIf (config.boot.kernelPackages.kernel.version == "...")`, so a
kernel-version mismatch this check cannot see is still `install.sh`'s to
catch, not this one's.

<a id="byte-identical-instrumentation"></a>
### Byte-identical instrumentation

The seed imports `test-instrumentation.nix` the same way the real install
does: `builtins.toFile` writes the text once, and both sides import that
exact store path. Importing it rather than the `instrumentation` module
every test used to carry separately is what makes the seed and the
generated flake import BYTE-IDENTICAL content -- not merely equivalent
Nix, the same file. `builtins.toFile` hashes the string itself, so this is
not IFD.

<a id="why-systempath-not-toplevel"></a>
### Why `system.path`, not `toplevel`

`targetSystemFor` keeps the old shape every caller (tests/install.nix,
free-space.nix, install-encrypted.nix) already uses -- `.toplevel`,
`.diskoScript`, `.initialRamdisk`, `.etc` -- and adds `.path` beside them:
`system.path` is `config.system`'s own sibling of `config.system.build`,
not inside it. `checks.install-seed-shape` needs `.path` because #1176 is
about the ORDER `environment.systemPackages` is built in, which
`system.path`'s `buildEnv` hashes directly into its own derivation.
`toplevel` sits on top of a great deal else -- the initrd, the activation
script, hostname-bearing bits -- that can legitimately differ for reasons
this check is not about.

<a id="one-source-for-hardwareconfig-and-initrdpin"></a>
### One source for `hardwareConfig` and `initrdPin`

`tests/lib/installed-target.nix` exposes `hardwareConfig` and `initrdPin`
so `tests/install-seed-shape.nix` can reproduce the real
`hardware-configuration.nix`'s CONTRIBUTION exactly -- `mkForce` and all --
on the rendered-template side it compares against. Passed through
`nixosSystem`'s `specialArgs` there rather than serialised to text: the
same Nix values both sides import, not a second encoding of them to keep
in step.


## A refusal another layer also makes is invisible to the exit status (#1278)

`tests/edge-promote.nix` first asserted only that a diverged candidate was
refused, and stayed green with the script's ancestor test deleted: git's own
plain push rejects a non-fast-forward, so the refusal happened anyway, one
layer down. When a guard duplicates a refusal the tool already makes, assert
the guard's own reason (`not a fast-forward` on stderr), not only that
something failed -- otherwise the red proof for the guard cannot go red.

## The hardware-only pair: fprintd after a real suspend, and a splash for a late display (#1285)

Two fixes ported from Omarchy `quattro` have parts no layer here can show:

- **fprintd after resume.** `checks.options` holds that nixarchy, on a
  machine with `services.fprintd.enable`, adds the post-resume restart and a
  3 s `TimeoutStopSec`, and adds neither without fprintd or in Mode A. It
  cannot show that the restart actually un-wedges a reader: that needs a real
  reader, a real suspend, and fprintd#173 happening. `pkgs/verify.sh` has no
  fingerprint section to extend. By hand: enrol a finger, suspend, resume,
  unlock with the finger.
- **The splash re-centring.** `checks.plymouth-layout` holds the structure:
  every positioning call lives in `layout()` or `position_bullet()`, and
  `refresh_callback` re-runs `layout()` when the window size changes. No VM
  grows plymouth's window mid-boot, so whether it *looks* right is a human's
  call. By hand: boot with a Thunderbolt dock whose display comes up late
  and watch the logo and the passphrase field land in the middle of it.

## Removing a fingerprint: what each layer sees, and the hole (#1620)

`checks.remove-fingerprint` runs the shipped script with two paths rewritten, and every writer
stubbed. A green run proves the deletion was **asked for**, in the right order, of the right
account, and that the row said the right thing. It proves nothing was erased only on a rewritten
copy. `checks.options` holds the PAM stacks by evaluation.

`checks.remove-fingerprint-vm` (`tests/remove-fingerprint-vm.nix`) runs the shipped script in a VM
against real `fprintd`, libfprint's `virtual_device_storage` driver, and `pamtester`. It enrols
`alice` (`alice-id`) and `bob` (`bob-id`), runs the shipped script as `alice`, and proves: exit 0
with `Deleted alice's saved fingerprints`, `/var/lib/fprint/alice` gone while `/var/lib/fprint/bob`
stays, `fprintd-list alice` reporting `has no fingers enrolled`, a second `fprintd-delete alice`
printing `No fingerprints to delete on`, `REMOVE alice-id` warning `not found in storage` while
the `REMOVE bob-id` control succeeds without that warning, and `pamtester` on `sudo` and
`omarchy-lock-password` accepting `alice`'s password and rejecting a wrong one. Getting the
virtual reader to run took: clearing the upstream unit's `ExecStart` with `""` before passing
`--no-timeout` (and keeping `RuntimeDirectory = "fprintd-virt"` for the socket under
`ProtectSystem=strict`), `security.polkit.enable = true`, `SET_KEEP_ALIVE 1` so the socket
outlives a device close, repeated `SCAN`s during enrolment because `fprintd` identifies first to
catch duplicates, and opening the reader once more (`fprintd-verify`) because queued socket
commands are only processed on the reader's next use.

Nothing here can show a physical chip obeying. By hand, on a match-on-chip reader: enrol, press
Remove, `sudo ls /var/lib/fprint`, confirm the finger no longer verifies at `sudo`, then that the
password does. Nobody working on this has one.

Boot snapshots keeping templates indefinitely is read from `systemd-helper.cc:125`, not observed.
The row claims no retention period, so nothing depends on it.

## menu-tree: reachable by browsing, and what it cannot see (#1302)

`tests/menu-tree.py` applies `MenuModel.js`'s rules to the generated menu
defaults. It walks the screens a user can open from `root` and fails every row
that is not listed on one, naming the cause: an `orphan` (the parent is not a
row), a row `under an action`, or `unreachable` (a cycle, a link). It also pins
every alias that two rows declare, or that an exact id shadows, to the row
`omarchy menu summon` must open. It runs inside `checks.menu-verbs`, so it
shares that check's evaluation of the reference configuration and runs on edge
(`omarchy-edge.yml:239`) with no workflow of its own.

It tests itself first. Before the real run, `menu-verbs.nix` feeds it three
mutated copies of the real menu (the Flatpak parent deleted, a restore row's
`parent` deleted, `backup` added back to an Ask row) and requires each to fail
with its message. A rule that stops firing then fails every build, instead of
reading as a menu that is fine.

The parent rule must honour an explicit `parent`. #1302's own resolver ignored
it and reported the two correct restore rows as unreachable, which was a false
positive in the issue and would have been one in the check.

Three holes, none of them closable here:

A single-owner alias pointing at the wrong row is not mechanically decidable.
`rollback` on `trigger.ask.update` was that shape: one owner, wrong
destination. `backup` is both a deliberate alias of `system.recovery` and the
last segment of `system.recovery.backup`, so no segment rule can tell intended
from accidental. Choosing a new alias means reading `resolveRoute` order by
hand.

`resolveRoute` ignores `when`, so a hidden row can still win a summon. That is
upstream code (#1305).

The user's `~/.config/omarchy/extensions/omarchy-menu.jsonc` and any
`extraEntries` are never checked. The reference configuration has none.

<a id="menu-conditions-and-hibernate-resume"></a>
## menu-conditions and hibernate-resume (#1303)

Five menu rows asked Arch instead of the NixOS machine (Hibernate, Helix, Zen,
the snapshot rows, and the font list's `cursor.pcf`).

- **`menu-conditions`** varies each row's input with PATH stubs and reads the
  generated menu, as `menu-verbs` does. The stubs are sound only because
  upstream's scripts are unwrapped (see "A PATH stub loses to runtimeInputs"):
  check none gained a wrapper before trusting a green.
- **`hibernate-resume`** is a one-node VM. It proves logind's `CanHibernate`
  says `yes` with `boot.resumeDevice` set and disk swap on, and `na` with zram
  alone. Measured before any code was written (scratch `runNixOSTest`, two
  nodes, `zramSwap.enable` on both, a 2 GiB `/dev/vdb` as swap):

  ```
  resume    resume= 253:16  with disk swap: s "yes"  zram only: s "na"
  noresume  resume= 0:0     with disk swap: s "na"   zram only: s "na"
  ```

  So without `boot.resumeDevice` logind answers `na` even with disk swap. It
  needs KVM, so it is claimed in `generated-checks.sh` and runs in the `box`
  job, not the `omarchy` job.

Holes, named rather than closed:

- The swap-file `resume_offset` recipe in the manual is checked as text only
  (`swap-guard`); no VM resumes from a file.
- systemd's EFI `HibernateLocation` path is not booted by any VM.
- Zen is supported for the shipped beta package only: another variant of the
  package hides the row by design.
- Nothing rebuilds a machine to install a missing default browser or editor and
  read `xdg-settings` back; the chain is proved in parts (#1623).
- The default browser's tick reads the desktop id first by table, then by the
  program its first `Exec=` line runs (#2263). A `flatpak run` or `env …`
  launcher names no browser program, so it is not matched and ticks nothing.
  The reverse-DNS ids are checked against the text of nixpkgs' package files,
  not against a built package: no CI layer builds the unfree browsers.

## menu-actions proves classification, not safety (#1304)

`checks.menu-actions` takes every visible row of the generated menu, scans its
action, and follows each `omarchy-*` command it names through the shipped bin
directory, transitively. A hit is a `check-bin-ledger.py` pattern, pacman or
yay, `omarchy-pkg-drop`, or an `rm` into the home directory. Each row that
reaches one needs a reason in `data/menu-actions.nix`; an entry whose row
reaches nothing is stale. That proves every hazardous row was *classified*.

It cannot see `nixarchy-*` commands (modules generate them; they are not in
the tree) or an `rm "$VAR"`. A script patched in place to explain and exit
still reaches its old writers, so it stays flagged and carries a `guidance:`
reason. The walker follows every `omarchy-*` name in a script, whichever
`case` branch it sits in and even inside `echo` text, so a dispatch script
flags every row that calls it, and the reason names the branch. It does not
follow `"$OMARCHY_PATH/bin/omarchy-x"`. Whether a deleting row deletes the
right things is the job of a `runCommand` with a fixture `$HOME`, as `checks.remove-preinstalls` does for
Remove and Restore preinstalls.

Edge entries live only on `edge-candidate`, because the stale rule fires for a
row the channel does not have (#1325).

A row with `disabled = "true"` must have `action = "true"`, and the check
asserts it (#1320). Neither `when = "false"` nor `disabled` stops
`omarchy menu summon <id>`: `openRoute` runs an action row reached by id
or alias before any guard (omacom/omarchy#15742). So a row that must
never run cannot keep a live action.

Three holes no check here closes: that the stock menu actually hides a row with
`when = "false"` (that is MenuModel, and #1301's `checks.menu-guards`), that no
route around the menu, such as `omarchy menu summon <id>`, runs a hidden row's
action (only rows with `disabled = "true"` are asserted to run nothing), and
that `nixarchy-service-disable geforce-now` stops activation reinstalling
the Flatpak.

<a id="menu-guards-runs-the-menu-s-model-not-the-strings"></a>
## menu-guards runs the menu's model, not the strings (#1301)

Running a menu condition with `bash -c` cannot see a function the menu's own
guard batch defines first: the old check ran `omarchy-pkg-present x` against
the PATH command while the menu ran a pacman-backed function, so it passed
with the menu wrong. `checks.menu-guards` loads the tree's `MenuModel.js`,
builds the real guard script with it, runs it in two worlds that differ only
in what is on PATH (nothing installed, every asked-about name stubbed), and
judges rows with the model's `isVisible` and `isDisabled`.

The hole, stated: `Menu.qml` is not exercised. Dimming and blocked clicks are
QML, so only a human on a session sees them.

**bash spawned by node with a socket on stdin sources `/etc/bashrc`, and on
NixOS that resets PATH; `bash -l` sources `/etc/profile`, which does the
same.** A check that varies PATH must spawn bash with stdin ignored,
`--noprofile --norc` and an absolute path. Measured on p620: the "absent"
world found `/run/current-system/sw/bin/sdl-freerdp`.

## The session probe fails on any Quickshell crash (#1313)

`checks.session` calls `quickshell_crashed()` right after the #1283 probe
enables nixarchy-menu and again at the end of the script: a restarted shell
that answers `omarchy-plugin-list` still fails. It reads the boot journal, not
`coredumpctl`, which printed "No coredumps found" while systemd-coredump was
still writing 798 MB (`Cannot store coredump … No space left on device`). The
journal line names the process `(.quickshell-wra)`, with a leading dot, so an
exact match such as coredumpctl's `COMM=quickshell-wra` misses it.

<a id="provision-launchers-runs-two-calls-not-provisioning"></a>
## provision-launchers runs one call, not provisioning (#1319)

`checks.provision-launchers` runs `omarchy-refresh-applications`
(`omarchy-provision-user:118`) twice on a dirty home and once on a clean one,
and asserts `install/user/all.sh` no longer names `user/mise.sh` (#1625) and
that every `OMARCHY_INSTALL/...` path it names exists in the shipped tree.

- **Hole 1.** It does not run the whole of `omarchy-provision-user`, so another
  writer added upstream to `all.sh` or to provision-user is not seen.
- **Hole 2.** No check runs a real Home Manager activation followed by a real
  first login, in that order. Only a VM with Home Manager could.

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

## The restart notice: decided in a runCommand, delivered by nothing here

`checks.shell-session` varies the variable #1306 is about: the live
shell's tree against the tree a switch activated. Every other check logs in
after the switch, so the two are always equal there. It proves the
decision, the replace-not-stack id, that an id from a restarted shell is
never reused, that a dev-linked tree is left alone and that a failed
notifier fails nothing. `checks.options` (`syncSessionOffersActivatedTree`)
proves activation passes the generated tree, and only on NixOS.

**Nothing proves delivery.** Home Manager's activation does receive the
session bus: `hm-setup-env` imports `DBUS_SESSION_BUS_ADDRESS`,
`WAYLAND_DISPLAY` and `XDG_RUNTIME_DIR` from the user manager. But no check
shows the shell's server accepting the notice, or a click moving the menu
and new terminals. `checks.session` could, with a switch inside the VM,
which is a VM run for one notice. It is a manual step on a real desktop,
recorded in #1306's PR.

**A switch stalls the shell's notification server for up to about 20 s.**
Measured on p620: a 3 s stall, then a 16 s one, while the theme engine reloads
the plugins. So the notice is delivered by a `systemd-run --user` unit, and
never inside the activation. **systemd expands `$` in that unit's argv**, so a
`bash -c '…${x%/*}…'` string arrives mangled. The helper runs its own
`deliver` action instead. `shell-session`'s fake `systemd-run` refuses a `$`,
so that case can go red.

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

## omarchy-app-template: the Nix in a markdown file is read from the patch (#1406)

`checks.omarchy-app-template` builds the omarchy-app skill's `templates.md` as
a project called `tally`, so a typo in `pkgs/omarchy/1406-omarchy-app-nix.patch`
fails a pull request rather than the first agent that follows the skill.
`tests/omarchy-app-template.py` is its extractor, not a check: it is run by the
`.nix` beside it, which is why `test-registration` (which counts `*.nix`) does
not list it.

`package.nix` cannot be `import`ed from the built skill without
import-from-derivation, so the Nix text that is built comes from the patch's
added lines (`builtins.toFile`), and the shipped copy is `cmp`ed against it at
build time. The two cannot drift. Two breaks proved it: a template with
`wrapQtAppsHook` removed fails inside nixpkgs' own qt hook, and one that
installs the `.desktop` file elsewhere fails the `grep` on
`share/applications/tally.desktop`. It does not run the template's tests, the
`bin/` scripts, or evaluate the template `flake.nix`.

## The rtkit switch: no VM boots through the change that adds it (#1498)

The `50-omarchy-rtkit` client/jack drop-in (`rtportal.enabled = false`) matters
only for a session that was already running when a switch added rtkit: its
portal read a zero budget at start and hands clients a hard `RLIMIT_RTTIME` of
0, which the kernel enforces with SIGKILL once rtkit makes a thread realtime.
Every VM here boots with rtkit from the start, so `checks.session`'s probe (the
shell's hard `Max realtime timeout` is not 0) proves rtkit is on, not the
drop-in; `tests/options.nix` asserts the drop-in is declared (`etcNativeRtkit`,
`etcNativeRtportal`). The switch itself is tested by a human.

## A break-proof helper can be the green light (#1524)

`checks.vm-host-free`'s `red()` printed `ok  any-state-is-caught` and `ok  fail-open-is-caught` from #1365 onward, and neither proof had ever run a broken copy. `red()` did `name=$1; shift` and then `verdict "$@"`. But `verdict` reads the case name as `$1`, so after the shift it ran `bash install …` against the wrong arguments, failed for that reason, and `red()` read the failure as "caught". codex found it in review, two breaks after the fact.

A negative-test helper inverts its result, so any way it can fail at all turns into a pass. That is §1's "a check that cannot fail", one level up. When you write or reuse one, **prove the prover**: hand it the *unbroken* subject once, and watch it say "not caught". If it still prints `ok`, it was never running what you gave it.

## The keyring one: an app that creates a keyring before the first unlock (#1537)

`docs/manual/security.md` says that with autologin, an app that asks to
*create* a keyring before the first lock-screen unlock leaves a separate
keyring that stays locked at every boot. That claim comes from reading
gnome-keyring 50.0 (`daemon/login/gkd-login.c` unlocks only the collection
whose ID is `login`; `daemon/dbus/gkd-secret-create.c` makes a new one), not from a run.
No check here starts Chromium before the first unlock. Checked by hand: boot
with autologin, open Chromium before locking the screen, reboot, and count the
prompts. One prompt at every boot means the claim holds.

<a id="a-test-script-over-128-kib-breaks-the-stable-driver"></a>
## A test script over 128 KiB breaks the stable driver

nixos-26.05's test driver hands the whole `testScript` to its builder as
one environment variable, and Linux caps a single one at 128 KiB
(`MAX_ARG_STRLEN`). `checks.session`'s script passed that around
2026-11-01 (141,630 bytes), and `weekly.yml`'s stable boot died before the
VM started: `executing '.../bash': Argument list too long`. Unstable's
driver no longer passes it that way, so every other job stayed green.
The `session` entry in `flake.nix` overrides the driver with
`__structuredAttrs = true`, so bash reads the script from a file rather
than from the environment, and the type check still sees all of it. An
override of `driver` inside the test module recurses (it has to read its
own option's definitions); `test.extend` takes the driver from a finished
evaluation instead. Any other check that grows past 128 KiB needs the same
four lines.

## Read a large guest file with copy_from_machine, not cat

`machine.succeed("cat <file>")` streams the output back over the test
driver's shell. For `checks.session`'s 111 KB `omarchy-menu.jsonc` that stream came
back mangled under load twice on 2026-11-01/02. `json.loads` failed with
`JSONDecodeError` near character 74,000, with byte-identical files, and a re-run
passed each time. `machine.copy_from_machine(path, dir)` copies through the
shared directory instead, and the test reads `machine.out_dir / dir / name`. It
exists in both the 26.05 and the unstable driver; `copy_from_vm` is deprecated
on 26.05, and the test script is type-checked.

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

## OpenSSH menu and login (#1611)

`sshd-login` checks key login and refusal of password and keyboard-interactive
login in a VM. `sshd-enable` checks the menu script's key gate and row changes;
row 23 reads `reference`'s script because the vm turns sshd on itself. Neither
check reaches a real menu click in a floating terminal or a key sshd will not
use because of `~/.ssh` permissions (§3).

## `installer-keymaps` and `keyboard-boot`: what the comparison and the VM reach (#1619)

`checks.installer-keymaps` runs `tests/installer-keymaps-compare.py` across all
43 rows of `installer/brand/keymaps.txt`: for each row, it compares the kernel's
compiled console table (`loadkeys --unicode --mktable`) against the first group
of `xkbcli compile-keymap` across plain and Shift of the 48 password keys (the
digit row, three letter rows, and key 86, the ISO key beside Left Shift), plus
composed dead-key + letter pairs against libX11's `en_US.UTF-8/Compose`. Every
character where the two emit different output — or where one side is a dead key
and the other is a literal — must appear in column 4, and any row whose dead key
composes to a different character than XKB's on the same letter must either list
those composed characters in column 4 or carry the `dead` token in column 5.

**What `installer-keymaps` cannot see:**

- **AltGr (level 3/4).** The console leaves most AltGr + letter combinations as
  the plain letter while XKB maps symbols to them (1,253 differences across the
  43 rows), so putting AltGr in column 4 would refuse ordinary letters. Outcome
  5 is narrowed to plain and Shift.
- **A composed result under a locale other than `en_US.UTF-8`.** The comparison
  reads `en_US.UTF-8/Compose`; Qt's greeter or a session under another locale's
  compose table is not compared.
- **Dead key plus space or plus a non-letter.** Only dead key + ASCII letter is
  compared against `accent_table`; typing `^` on a dead-only key via dead key +
  space on Estonian or Czech is unmeasured.

**What `checks.keyboard-boot` reaches, and the real-hardware hole (§3):**

`checks.keyboard-boot` (nightly) boots two LUKS-encrypted nodes with Plymouth on
and autologin off (`de` with `de-latin1`/`de` and passphrase `zy`, `ru` with
`ru`/`us,ru`, passphrase `omarchy` and password `abcй`), unlocking the disk,
logging in at the weston greeter (including Left Alt + Right Alt on `ru`), and
unlocking `omarchy-shell lock` on `de`. What no VM here can reach is a
**physical ISO keyboard** (key 86 scancodes from real firmware/USB HID rather
than QEMU's `send_chars` qcodes) and **Plymouth on a real KMS driver** on a
non-US encrypted install.

**`wait_for_unit`'s `timeout` doesn't cover a guest that never boots.** It first connects to the VM's backdoor shell (`connect()` in the nixpkgs test driver), and its own `timeout` has not started yet. That wait is in two halves. Until the guest's backdoor sends anything, it gives up after 10 × 30 s with `Shell did not start in time`, and that error carries no guest evidence. Once the backdoor has sent its first byte, it `recv`s until `Spawning backdoor root shell...` with no limit, so a guest that freezes in between runs to `globalTimeout`. The nightly `keyboard-boot` hang on 2026-11-18 lasted 1h41m, which fits the second half, though that job's log was deleted before anyone could check (#1855). `wait_for_multi_user` (`vm-cleanup.py`) bounds both halves from the console, and its failure carries register dumps. `keyboard-boot` waits for a console line first, because `wait_for_console_text` does keep its limit.

**A prompt that echoes without a newline cannot be waited for (#1876).** The test driver
reads the serial console a line at a time, so the LUKS prompt's `*` echo reaches
`wait_for_console_text` only once a later message ends the line. A retry loop that waited
for the echo saw nothing and reported every attempt as lost keys. What the race needs is the
guest's keyboard: the prompt can appear before `input: AT Translated Set 2 keyboard`, and keys
sent then are dropped. The check polls `get_console_log()` for both strings, which `start()`
resets each boot. A lookahead regex for the pair in `wait_for_console_text` took 206 s, the
rescan cost described above.

**`builtins.appendContext` with a `.drv` key can pass here and fail in CI.** It requires that derivation to be in the store already. This machine has it from earlier evaluations and a fresh hosted runner doesn't, which reads as `path '…weston.ini.drv' is required, but there is no substituter that can build it`. To pull a path out of a string, use `lib.splitString`, which keeps the context.

<a id="factory-reset"></a>
## factory-reset (#1621)

`checks.factory-reset` (`tests/factory-reset.nix`) boots a one-node btrfs guest
(`/` on `subvol=@`, `/home` on `subvol=@home`) with
`installer/factory-reset.nix` and `omarchy-system-factory-reset` installed. It
runs the `exch` spike first (subvolume and directory exchanges across a reboot,
plus unprivileged `btrfs subvolume list -r /` failing with `EPERM`), takes
`@factory` and `@factory-home` snapshots, and then drives thirteen cases:

- **Unit (`nixarchy-factory-reset.service`).** Case 1: full reset, the receipt's
  own mount and `ls` commands reaching the preserved `@home-before-reset-*` and
  `/var/lib.before-reset-*`, `/etc/nixos` untouched, and no `.failed` marker in
  either the live or preserved `/var/lib`. Cases 11 and 11b: collided
  `before-reset` names and a dangling symlink at `$oldvar` refused in
  `phase=guard` with the existing data and symlink preserved. Case 6: a plain
  directory at `@factory-home` refused by `btrfs subvolume show` before `cp`.
  Case 2: `chattr +i /var` fails `cp`, leaves both halves untouched, and does
  not retry on the next boot. Case 3: `chattr +i` on the top-level root fails
  the snapshot after `cp` and cleans up `$oldvar`. Case 4: `chattr +i /var/lib`
  fails the second exchange after `phase=home-swapped` and rolls `@home` back.
  Case 5: both the second exchange and the rollback exchange fail; the user's
  home survives at `@home-before-reset-*`, and running the `.failed` report's
  printed repair commands with `/home` mounted restores it across a reboot and
  clears the marker. Case 12: the first exchange fails and `remove_staged`
  deletes both `$oldvar` and the `$oldhome` subvolume.
- **Command (`omarchy-system-factory-reset`).** Case 7: after the kernel refuses
  an unprivileged baseline query, `--force` as root refuses case 4's failure
  marker; removing it permits a new request and a successful reset on reboot.
  Case 10: as `omarchy`,
  the command elevates via `sudo` before reading the `0600` `.failed` marker,
  prints its contents (or the empty-file crash guidance when truncated), and
  exits 1 without writing a request; `--check` never prints the marker. Case 8:
  unprivileged `--check` exits 3 with no output; an unprivileged run with no
  terminal and a fake `gum` first on the caller's `PATH` elevates, pins `PATH`
  so the fake `gum` never runs, reads `/etc/nixos`'s first commit under `sudo`,
  and refuses a copy of the script outside `/nix/store`. Case 9: as root with a
  failing `btrfs`, reports "Could not ask" rather than "no factory snapshot".

Two thin wrappers (`exchWrapper` and `dateWrapper`) sit first on the unit's
`path` and are no-ops until `/test-control/exch-fail-from` or
`/test-control/date` is written. With case 8's fake `gum`, on the caller's `PATH` to prove it is not reached, and case 9's `NIXARCHY_BTRFS=false`, they are the only stubs, because no real
filesystem state makes `exch "$top/@home" "$oldhome"` succeed in `phase=stage`
and its exact reverse fail milliseconds later in `phase=home-swapped` (case 5),
or makes the first `exch` fail after `btrfs subvolume snapshot` on the same
top-level mount just succeeded (case 12), and the wall clock cannot be relied on
to land in the same second across a reboot (cases 11 and 11b). Every other
failure (`chattr +i`, missing subvolume, kernel `EPERM`, real `sudo`) comes from
the guest's real kernel and tools.

**Holes, named rather than closed:** real btrfs metadata exhaustion mid-reset
(`ENOSPC` during `cp --reflink=auto`, `btrfs subvolume snapshot`, or `exch`) and
a real power cut between the two exchanges. No layer here can produce either on
demand (§3). Whether a machine with no `@home` subvolume (from the pre-#1621
code failing after moving `@home` aside) stops in emergency mode with root
locked is inferred from `/home` having no `nofail` and `tests/install.nix:818-820`,
not booted.

Two traps from writing it. **Real `gum` does not fail with no terminal:** it waits for ever, even with stdin closed, so a case that reaches a prompt has to bound the wait and expect 124. **`ConditionResult` cannot say whether a one-shot ran:** `local-fs.target` re-queues the unit after its request file has gone, so the field reads `no` after a successful run too. Read the journal instead.

## A build that is not reproducible keeps its path

Found on 2026-11-06, when `installer-refusal` failed with `curl` exit 60 on a pull request that had not touched it. Its stub certificate came from `openssl req` in a `runCommand`, so each build made a new key under the same store path. A garbage collection removed that path, the next build made a new certificate there, and the CA bundles already built from the old one stayed in the shared store and went on trusting only the old one. Nothing in the derivation graph can see that, so every run on that host fails until those bundles are collected too.

A test's key or certificate is a committed fixture. So is anything else that another derivation embeds by content and that a rebuild would change. It is test-only and trusted only inside that VM.

## Superwhisper (#1613)

The real app, audio and the panel's `~/.local/bin` to `PATH` fallback are covered only by the disposable-VM run in the plan's step 10, never on a runner, because no check may build the unfree app.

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

## hyprctl can print half a reply and exit 0 (#1785)

`checks.session` failed once on a hosted runner parsing `hyprctl binds -j`:
79,872 bytes of a 120,772-byte reply, with exit status 0. Hyprland 0.57's
`CUnixPeer::flush()` (`src/ipc/s1/Unix.cpp`) re-arms on `EAGAIN`, but any
other `write()` errno (ENOBUFS or ENOMEM under memory pressure) drops the
peer without a log line. hyprctl then drains what was already queued, reads
EOF, prints the prefix and exits 0. Hyprland stayed up and answered the next
calls, and 300 reads in a row on an idle p620 were all whole. Codex and agy,
reading the same source independently, both ranked this path first.

Only a reply larger than the socket buffer waits on `EAGAIN`, and `binds -j`
is the one this repo reads. So a check that parses a large `hyprctl` reply
has to treat a parse failure as a possible short read, not as Hyprland's
answer: the session probe re-reads up to three times and logs every bad read
(`hyprctl binds -j was cut short`). A run that needed a retry is visible in
the log. One that never gets whole JSON still fails.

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

## `system` in a runCommand's environment is the builder's platform (#2168)

`checks.aarch64-eval` first passed the evaluated platform as
`runCommand "…" { inherit system; }`. stdenv sets `system` itself, so `$system`
read the platform the check is built on: `x86_64-linux` in CI, and the check
refused a configuration that evaluated correctly for aarch64. Its §1 proof had
run on an aarch64 machine, where builder and target agree, so the green there
could not have gone red. Name such a value anything else (`evalSystem`), and
check it with `nix derivation show` on the check for a system other than the
one it asserts.

## checks.vm-image

`tests/vm-image.nix` is the published VM image's only proof (#2158), so it
boots the shipped bytes rather than an instrumented copy.

- **Two derivations.** The base half installs with `image=yes` from the
  network image (install-iso-net's stub internet, serving the image host's
  parts), inspects the disk read-only before it has ever booted, and writes
  `nixarchy-vm.qcow2.zst`. The check boots that file, so the boot half can be
  iterated without reinstalling, and what is booted is what the release uploads.
- **The driver's shell is not in the image.** A backdoor written into the
  installed flake (as `tests/install.nix` does) would change the system the
  first-boot switch builds from, which is the thing under test. Instead systemd
  reads the backdoor unit from an SMBIOS credential
  (`systemd.extra-unit.*`, systemd-debug-generator), so `succeed` works on a disk
  nobody has touched.
- **No NIC on the clones.** The first-boot switch runs offline; a missing build
  input fails it rather than being fetched.
- **The paused-wizard assertions wait for `is-system-running --wait` first.**
  Without that, a login screen whose gate was removed could still be starting
  when the assertion looks, and the break would pass by timing.

## A fake parent that exits early reparents the children its guard is about (#2182)

`checks.superwhisper-off` starts a copy of bash named `Hyprland` that waits on a fake
bridge, and keeps an unrelated child beside it. The script it tests ends a process only
if its argv names the bridge and its parent's exe is Hyprland. A break that removed the
argv test stayed green. The script ended the bridge first, the fake `Hyprland` returned
from its `wait` and exited, and the unrelated child moved to a subreaper. When the loop
reached that child, its parent was no longer Hyprland, so the parent test spared it and
covered for the argv test that had been removed.

The fixture's parent has to outlive the action under test (`wait $b; …; wait`), so each
guard is the only thing standing between the action and a negative control. More
generally: a negative control has to stay inside the guard it is meant to test, for the
whole time the code acts. Otherwise a second guard answers for the one you broke.

## theme-backgrounds: a flat directory hides the mode bug from `rm -rf`

`checks.theme-backgrounds` runs the shipped `omarchy-theme-set` headless with
`OMARCHY_PACKAGED_THEMES_PATH` unset, through Tokyo Night then Catppuccin, and
asserts each background is a packaged still (compared with `cmp`), never the
generated `omarchy.png`.

Stills copied from the store land `0444`, and the second switch still passes,
because `rm -rf` removes read-only files from a writable directory. Only a
`0555` subdirectory (intros, loops) wedges it. So "the next switch works" cannot
fail on today's flat package, and the check asserts the property instead: no
staged file is without `u+w`.

**What it cannot see:** the shell drawing the still (WebP decoding is the
session check's #1284 probe), `omarchy-theme-bg-boot-intro` resolving an intro
(none is packaged, #1847), and a pin that has fallen behind the minimum the
`omarchy` PKGBUILD asks for.

## Order processes on a lock by the kernel's table, not by sleeps (#2261)

`checks.sshd-enable` case 25 ordered a lock holder, a worker and an edit with
two `sleep 1` calls, and failed under load with its derivation unchanged. A
worker queued for a lock has passed everything before its `flock`, so the case
now waits for the kernel to say so: `/proc/locks` marks a queued waiter `->`.
Two traps sit in reading that table:

- **The holder must be the process that keeps the lock.** `( exec 8>>f; flock 8;
  exec sleep 30 )` takes the lock in a `flock` child that exits at once. The
  lock lives on, held by the open descriptor, but a pid-namespaced
  `/proc/locks` (the build sandbox) can omit the row. `flock -F f sleep 30 &`
  keeps it in the process `$!` names, as `checks.stall-watch` already did.
- **`stat`'s device is not the one `/proc/locks` prints on Btrfs.** A
  subvolume reports its own device number, while `/proc/locks` prints the
  filesystem's, and nixarchy installs put `/` and `/nix` on subvolumes. A
  lookup built from `stat -c '%Hd %Ld %i'` matched on p620's ext4 and would
  never match on a contributor's machine. Read the id from the holder's own
  record, the `lock:` line of `/proc/$holder/fdinfo/*`, which the kernel prints
  with the same function as `/proc/locks`.

## A tmpfiles rule under a home directory takes `~/.config` from the user

`systemd.tmpfiles.rules = [ "d /home/omarchy/.config/uwsm ..." ]` reads as a
way to seed one file into a test user's home before login. tmpfiles creates
every missing parent as root, so `~/.config` came out root-owned and nothing
the user ran could write there. On #2258 the session check then waited the full
900 s for `~/.config/nixarchy/apps.nix`, on both pins, before any subtest ran;
the timeout names a file the fixture never mentions. Seed a user's files
through Home Manager (`home-manager.users.<name>.xdg.configFile`), which the
nodes here already import and which writes as the user.

<a id="menu-translations"></a>
## menu-translations (#2260)

What it checks:

- every menu row nixarchy adds has an entry in every locale Omarchy ships;
- every upstream row nixarchy retitles has one too, where an upstream catalog
  would otherwise put upstream's words back;
- the tree's merged catalogs carry our entries;
- a user's `extraEntries` retitle is dropped from the merged catalogs.

What it compares against, and why:

- **The raw `inputs.omarchy` menu, not the package's.** The package already
  adds `trigger.ask*`, `setup.local-ai` and `setup.remote*`, so comparing
  against it hid exactly the rows the report was about.
- **"Retitled" means only a field some upstream catalog translates for that
  id.** Comparing every field gave 132 rows, almost all description edits
  that no catalog overwrites.

What it cannot see:

- **One pin at a time.** A key one pin does not emit is allowed only while a
  nixarchy source still quotes the id, so a renamed or deleted row fails
  without needing the other pin's menu.
- **The user's own rows.** They are not ours to translate.
- **Whether a translation is good.** It is machine-written; the check only
  rejects missing or blank strings and the spec's named examples.

The fixture asserts that six rows from conditional blocks exist before
deriving anything. An option that stops applying would otherwise shrink the
required set silently.

## Shell IPC in a VM check goes through a helper with a budget (#2264)

`omarchy-shell` gives an IPC call 2 seconds (`OMARCHY_SHELL_IPC_TIMEOUT`),
which suits a person at a keyboard. In a VM beside another VM, the guest's
shell can answer later than that, and `checks.session` failed twice at a menu
summon that passed when it ran alone. That is §6's guest-side timeout in a new
place: the host's load decides the result.

`tests/session.nix` now sets `OMARCHY_SHELL_IPC_TIMEOUT=10s` in the helpers that
run commands as the desktop user (`on_desktop`, `as_user`, `aim`,
`desktop_user`, `seed220_user`), so every call made through them gets it. A new
check that talks to the shell should do the same, in its helper rather than on
each call: a call added later starts on 2s otherwise. `tests/plugin.nix`
exports 30s for the same reason. Two rules come with it:

- **Raise the budget; do not retry.** `dismiss`, `dismissAll`, `delegate` and
  `activateKey` change state, so sending one twice is not a no-op. A read
  inside a retry loop still gets the budget, because the same command is often
  run once more outside the loop: `unlocked_cmd`'s `lock status` is polled,
  then asserted with a single `machine.succeed`.
- **Keep it finite.** A shell that never answers must still fail the call.

## A user unit's journal is read as the user, and a probe's cap is per read

`checks.plugin`'s black-desktop probe (#2160) read owed's journal from the
test driver as root with `journalctl --user-unit=owed` and got `-- No entries --`,
while the same VM's console showed owed logging the whole time. Run as the
desktop user, `journalctl --user -u owed` returned the lines. `-- No entries --`
is also output, so `| grep . || echo none` cannot see it: filter it out, and
capture the command's status before any pipeline, or a failed query prints
"none" with status 0. And a cap on a section's output applies to everything in
it: two journal reads under one 40-line cap kept only the second, so give each
read its own.

## hardware-gates: what no machine here can run

Quattro ships hooks for hardware no VM and no machine of ours has: a brcmfmac
unload around hibernation (MacBookPro12,1), a MediaTek MT7925 Bluetooth
shutdown, and runtime power management for the Motorcomm YT6801 NIC (#2281).
`checks.hardware-gates` proves only what holds without the hardware: (a) no
unit or drop-in in the reference system's `/etc/systemd/{system,user}` names
the two unported hooks, read with `grep -R`, which follows the links that tree
is made of; (b) the Motorcomm rule nixarchy installs is upstream's, byte for
byte, and one active line still matches the driver, vendor and device
together, so a rule widened to every NIC fails before the byte comparison
could stand in for it; (c) the app launcher does not offer the agent desktop
tool while it refuses (#2295). Whether the rule powers the NIC down, and
whether the hooks would work on NixOS at all, is untested anywhere: a
machine with the hardware is the only check.

Two traps found writing it. `services.udev.packages` is filtered by name,
because testing each package's contents with `pathExists` builds every one at
evaluation. And a patch hunk that applies at `--fuzz=0` can still be wrong:
quattro bcbb90cb8 moved notification delivery into `deliver(key, row)`, 903's
added line kept testing `notification.urgency`, the build applied it, and only
`checks.session` saw the `ReferenceError`.
