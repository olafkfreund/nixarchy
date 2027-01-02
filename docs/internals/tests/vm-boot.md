# tests: VM boot, hang detection and the test driver

Moved verbatim from `tests/AGENTS.md` (#2302), which indexes these sections.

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
byte, in the rules directory udev reads, and every active line matches the
driver, vendor and device together, so a rule widened to every NIC fails even
when upstream is what widened it. Whether the rule powers the NIC down, and whether the
hooks would work on NixOS at all, is untested anywhere: a machine with the
hardware is the only check.

Two traps found writing it. `services.udev.packages` is filtered by name,
because testing each package's contents with `pathExists` builds every one at
evaluation. And a patch hunk that applies at `--fuzz=0` can still be wrong:
quattro bcbb90cb8 moved notification delivery into `deliver(key, row)`, 903's
added line kept testing `notification.urgency`, the build applied it, and only
`checks.session` saw the `ReferenceError`.

<a id="gvfs-sleep"></a>

## gvfs-sleep freezes for real (#2459)

`checks.gvfs-sleep` writes `freezer` to `/sys/power/pm_test`, so `systemd-suspend.service` runs the
whole sleep path and the kernel freezes and thaws every process without powering off. A unit ordered
between `sleep.target` and that service records the mounts at the last moment before the freeze.

- **Starting `nixarchy-gvfs-sleep` by hand proves nothing.** It has `StopWhenUnneeded`, as NixOS's
  own `sleep-actions` does, so systemd stops it at once and the mount is back before a test can look.
- **Read `/proc/1/mountinfo`, never the mount point**: touching the path can start gvfs.
- **The wake must not use `systemctl --machine=<user>@`** (#2274). For a user that is a full PAM login: it starts a
  second keyring daemon, which keeps the session open, and it starts the manager of somebody who has just logged out.
  Their socket file is still there, because systemd cannot remove a frozen user's runtime directory. Edge's `greetd`
  check saw it only now and then; this check puts a dead socket in place, so it sees it every time.
- **What it cannot see:** the failed suspend upstream describes. It has not been reproduced here, so
  the check covers the mount, not the hang. Nor can it see an app that starts gvfs between
  `sleep.target` and the freeze, a moment later: that suspend behaves as it did before #2459.

<a id="apply-undo"></a>

## apply-undo crashes a machine at a step it names (#2513)

`checks.apply-undo` runs `nixarchy-apply --confirm-within` from one machine on another, over ssh, with systemd-boot on a disk that
survives a crash. The systems it changes to are specialisations; `nh os build` is a stand-in, as the sandbox has no flake to build.

- **A crash "during the confirmation" must be at a known step.** A file in `/run/nixarchy-confirm/test/`, which only root can make, holds the
  program there. Without it, either outcome of a race looks right.
- **The state file is not the proof.** What boots is read from `loader.conf` and by a restart, what runs from `/run/current-system`, and
  reach by a new ssh login that fails first and works afterwards.
- **The client is killed before the activation is let go**, so the new system cannot have come with its help.
- **What it cannot see:** GRUB and limine, and a machine that hangs in the kernel.

<a id="session-memory"></a>

## session-memory lets the kernel kill the shell (#2462)

`checks.session-memory` starts the desktop on three machines, gives the shell the highest `oom_score_adj` and writes
`f` to `/proc/sysrq-trigger`, so the kernel's own OOM killer takes it. Hyprland and an open program must go on, and a
new shell must draw.

- **Killing the shell by hand proves nothing.** systemd counts the kernel's kills in the service's cgroup, and only
  those trigger `OOMPolicy`.
- **The test framework sets `vm.panic_on_oom=2`.** Without setting it to 0, the machine stops.
- **The third machine has `OOMPolicy=stop`** and its session must end. That shows that the user's value wins, and that
  the first two would fail without the fix.
- **On edge the service is `omarchy-hyprland`.** The test takes the name from the configuration.
- **What it cannot see:** how long the desktop stands still under real load. That was measured once, by hand.
