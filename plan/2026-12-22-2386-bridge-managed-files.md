---
status: approved
issue: 2386
tiers:
  1: "standard — two functions of a vendored script changed in quattro-script-ports.sh; checked by step 2"
  2: "standard — the built script runs add and remove with stubs, proven red without step 1"
  3: "light — one ledger reason and one manual paragraph"
reviewers:
  - "codex (plan) — agent-team plan review (standard steps)"
  - "codex (diff) — agent-team diff review"
files:
  - plan/2026-12-22-2386-bridge-managed-files.md
  - pkgs/omarchy/quattro-script-ports.sh
  - tests/session-units.nix
  - data/bin-ledger.nix
  - docs/manual/configuration.md
dependencies: []
---

# Plan: a Tailscale bridge can be added where Home Manager owns the files

## Why

`omarchy-tailscale-bridge` writes into two kinds of file the user may manage with Home
Manager. For each it follows the symlink and writes `<target>.omarchy-tmp` beside the
target, which is then in the read-only store:

- `write_ssh_config` (upstream lines 97-121) adds an `Include` to `~/.ssh/config`.
  Reproduced on edge 88171d0 with stub `tailscale` and `systemctl`: `line 116:
  /nix/store/….omarchy-tmp: Read-only file system`, exit 1.
- `write_browser_config` (178-192) rewrites `chromium-flags.conf` and three others the
  same way. Read, not reproduced.

`set -e` ends `add` there, before any unit starts, and the bridge's state directory
stays, so the bridge counts as existing. `add_failed` is not reached.

## Proposed outcome

- **O1.** Where `~/.ssh/config` cannot be written, `add` still brings the bridge up. It
  says that ssh does not know the bridge yet and names the line to add:
  `programs.ssh.includes = [ "~/.config/omarchy/ssh/tailscale-bridges.conf" ];`.
- **O2.** With that line in place, ssh reaches the bridge's machines and `add` gives no
  warning about the ssh configuration, also when Home Manager joins the file with other
  includes on one line.
- **O3.** Where a browser flags file cannot be written, `add` still brings the bridge up,
  and says which file it left alone and that browsers do not reach the bridge's websites.
- **O4.** `remove` works in the same cases, and a failed start still rolls back. With
  files the command can write, or none yet, both commands do what upstream does.

## Design

Both edits go in the bridge block of `quattro-script-ports.sh`, with `--replace-fail`.

- ssh: upstream's test and its writable path stay as they are. Only where upstream is
  about to write, a new guard asks whether the file exists and its directory is not
  writable. A home without `~/.ssh` still gets one. If the guard holds, the function
  writes nothing and returns 0, and it warns unless Home Manager's form is there: an
  `Include` line before the first `Host` or `Match`, with the file as one whole entry.
  Home Manager writes all includes on one such line (`modules/programs/ssh.nix`).
  Another spelling, such as an absolute path or a glob, gets the warning although it
  works, so the text says "if it is not included already".
- browsers: when the file exists and the directory of the resolved flags file is not writable, print the
  hint if there are rules to write, then `continue`.

The hints go to stderr and through the script's own `notify`, because the panel runs
`add` with no terminal. Upstream does the same for a git configuration it cannot write.
They are plain English: the translated strings are upstream's files.

`add` writes its configuration again once it knows the bridge's MagicDNS name, so a hint
can appear twice, as upstream's git hint does.

Not changed: `~/.config/omarchy/{ssh,git}/tailscale-bridges.conf`. Those files are this
command's own output and say so in their first line.

Rejected:

- Making the write failure call `add_failed`: honest, but nobody with a managed
  `~/.ssh/config` could then have a bridge.
- Replacing the symlink with a file: the next Home Manager activation fails on it.
- Setting `programs.ssh.includes` from nixarchy: it would change a user's ssh
  configuration on every machine for a feature few use.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 add works with a managed ssh config and names the line | `checks.session-units` runs the built `add` with `~/.ssh/config` a link into a read-only directory | pre-merge |
| O2 the Home Manager line is recognised | the same check, with one `Include` line naming two files, and `ssh -G` answering with the bridge's `ProxyCommand` | pre-merge |
| O3 add works with a managed flags file | the same check, with `chromium-flags.conf` a link into a read-only directory | pre-merge |
| O4 remove, rollback and writable files | the same check: `remove` disables both units and leaves no state; a failed start rolls back; the files written for an ordinary home and for one without `~/.ssh` equal those upstream's script writes | pre-merge |

## Steps

1. `pkgs/omarchy/quattro-script-ports.sh`, the bridge block (#2350): the two edits above
   → verify by `nix build .#checks.x86_64-linux.session-units`
   Deps: none
   Traps: `set -e` in the script; `[[ … ]] && …` as a function's last command; a
   replacement that matches nothing must fail the build; `checks.install-phase-budget`.
   Skills: nixarchy-contribute
2. `tests/session-units.nix`, the `shipsBridge` block: run the whole built script, `add
   example.com` then `remove example.com`, with a temporary `HOME` and stubs for
   `tailscale` (with a MagicDNS suffix, so the second write runs), `systemctl` and the
   `omarchy-*` helpers. Cases: ordinary files; no `~/.ssh` yet; managed ssh config;
   managed with Home Manager's include; managed with the include under an unrelated
   `Host`, which must warn; managed flags file; a start that fails.
   After `add`: exit status, units started, the warning or its absence on stderr and in
   the notification, the managed link and its target unchanged, no `.omarchy-tmp` left.
   After `remove`: both units disabled, no state directory, the generated files empty of
   bridges. The first two cases also run upstream's own script and compare the files.
   For the include cases `ssh -G -F` on the fixture, with an absolute include, shows
   whether the `ProxyCommand` applies.
   → verify red with: the ssh guard removed; the browser guard removed; the guard without
   its "file exists" half; the `Host` boundary ignored; the warning removed
   Deps: 1
   Traps: a build sandbox may let the builder write in `/nix/store` itself, so the
   managed target sits in a `chmod 555` directory, and the check first proves that
   writing there fails; upstream's `wait_for_socket` waits up to 5 seconds per case.
   Skills: nixarchy-contribute
3. `data/bin-ledger.nix` (the bridge row: three edits, not one) and
   `docs/manual/configuration.md` (beside the Tailscale service: the include line for a
   managed `~/.ssh/config`, and that a managed flags file is left alone) → verify by
   `nix build .#checks.x86_64-linux.bin-ledger` and the manual's checks
   Deps: 1
   Traps: `docs/AGENTS.md` for the house style
   Skills: none

## Post-merge

1. Close #2386 when the edge run has published it.

## Tests

- `session-units`, `bin-ledger`, `install-phase-budget`, `patched-files`,
  `grep-q-pipefail`, then the generated checks under edge's pin and main's.
- `nix fmt -- --ci`, statix, deadnix, shellcheck.

## Rollback

Revert the commit on `edge-candidate`.

## Deviations

- Step 1 (codex-diff F2, F3): the ssh guard comes before upstream's own `grep`, not after
  it, because that `grep` also accepts an unindented `Include` under a `Host`. It warns
  only while a bridge exists, so `remove` does not ask for an include.

## Evidence

- 1: `nix build .#checks.x86_64-linux.session-units` → rc 0
- 1 red: the same check on the built package without the ssh guard → `FAIL: bridge, managed: add fails`
- 1 red: without the browser guard → `FAIL: bridge, flags: add fails`
- 2: eight more edits to the built script, each red on its own case: no "file exists" half, no `Host` boundary, the guard after upstream's grep, the exact line only, no warning, no remedy in it, a warning on `remove`, a `remove` that keeps the state; an unedited copy is green
- 3: all 255 generated checks, `bin-ledger` and the manual's among them, under edge's pin and main's v4.6.1 → rc 0
- O1: session-units, cases managed, scoped and unindented → pass
- O2: session-units, case included, with `ssh -G` → pass
- O3: session-units, case flags → pass
- O4: session-units, cases plain, nossh and failing → pass
- O1 O2 O3 O4: four NixOS VMs with a private headscale answering as Tailscale's control server, an unmodified client and real Home Manager files (a one-off, not in the tree) → pass: the script before this change stops with `Read-only file system`; with it, ssh, web and a sent file go through the bridge, the printed line works after a Home Manager switch, both bridges return after a reboot, and `remove` leaves nothing. Chromium's request reached the site with ordinary flags and not with managed ones, as the warning says

## Review triage

- codex-plan r1: 5 findings
- codex-plan r1 F1 [blocker] a home without `~/.ssh` reads as not writable => fixed (the guard needs an existing file; a case for it)
- codex-plan r1 F2 [blocker] the two generated files under ~/.config/omarchy may be managed too => rejected: they are this command's own output, marked as overwritten; the plan now says so
- codex-plan r1 F3 [blocker] an Include line that names the file does not prove ssh uses it => fixed (only before the first Host or Match, as a whole entry; `ssh -G` in the check)
- codex-plan r1 F4 the wider test would change writable files => fixed (used only where the file cannot be written)
- codex-plan r1 F5 the checks pass with a broken remove or an untested second write => fixed (step 2's assertions)
- codex-diff r1: 4 findings
- codex-diff r1 F1 [blocker] `ssh -G` piped into `grep -q` fails checks.grep-q-pipefail and hides an ssh error => fixed (d095276a)
- codex-diff r1 F2 an unindented Include under a Host skips the warning => fixed (d095276a)
- codex-diff r1 F3 `remove` asks for the include after the last bridge is gone => fixed (d095276a)
- codex-diff r1 F4 the check does not read the remedy, the file name or stderr => fixed (d095276a)
