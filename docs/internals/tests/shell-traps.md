# tests: Shell and sandbox traps

Moved verbatim from `tests/AGENTS.md` (#2302), which indexes these sections.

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

## `system` in a runCommand's environment is the builder's platform (#2168)

`checks.aarch64-eval` first passed the evaluated platform as
`runCommand "…" { inherit system; }`. stdenv sets `system` itself, so `$system`
read the platform the check is built on: `x86_64-linux` in CI, and the check
refused a configuration that evaluated correctly for aarch64. Its §1 proof had
run on an aarch64 machine, where builder and target agree, so the green there
could not have gone red. Name such a value anything else (`evalSystem`), and
check it with `nix derivation show` on the check for a system other than the
one it asserts.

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
