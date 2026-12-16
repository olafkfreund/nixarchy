# tests: Install and installer checks

Moved verbatim from `tests/AGENTS.md` (#2302), which indexes these sections.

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
