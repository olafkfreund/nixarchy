# tests: The desktop session and hardware

Moved verbatim from `tests/AGENTS.md` (#2302), which indexes these sections.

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

## The rtkit switch: no VM boots through the change that adds it (#1498)

The `50-omarchy-rtkit` client/jack drop-in (`rtportal.enabled = false`) matters
only for a session that was already running when a switch added rtkit: its
portal read a zero budget at start and hands clients a hard `RLIMIT_RTTIME` of
0, which the kernel enforces with SIGKILL once rtkit makes a thread realtime.
Every VM here boots with rtkit from the start, so `checks.session`'s probe (the
shell's hard `Max realtime timeout` is not 0) proves rtkit is on, not the
drop-in; `tests/options.nix` asserts the drop-in is declared (`etcNativeRtkit`,
`etcNativeRtportal`). The switch itself is tested by a human.

## The keyring one: an app that creates a keyring before the first unlock (#1537)

`docs/manual/security.md` says that with autologin, an app that asks to
*create* a keyring before the first lock-screen unlock leaves a separate
keyring that stays locked at every boot. That claim comes from reading
gnome-keyring 50.0 (`daemon/login/gkd-login.c` unlocks only the collection
whose ID is `login`; `daemon/dbus/gkd-secret-create.c` makes a new one), not from a run.
No check here starts Chromium before the first unlock. Checked by hand: boot
with autologin, open Chromium before locking the screen, reboot, and count the
prompts. One prompt at every boot means the claim holds.

## Superwhisper (#1613)

The real app, audio and the panel's `~/.local/bin` to `PATH` fallback are covered only by the disposable-VM run in the plan's step 10, never on a runner, because no check may build the unfree app.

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

## agent-remote (#2467)

`checks.agent-remote` boots a VM with stand-ins for `claude` and `codex` that write down
how they were started. It covers what nixarchy decides: when the service starts, when it
is skipped and what it says then, as whom it runs, which variables it does not see, and
what is left when it is turned off. The stand-ins answer the sign-in question from a file, so
nothing here says that a real sign-in is readable before login, or that a phone reaches the
agent. That is done by hand, once per agent, on a computer that was just restarted.

`checks.agent-remote-flags` runs the real start script with `--help` against the packaged
Codex, because Codex calls these options experimental. Claude Code is unfree and has no such check.
