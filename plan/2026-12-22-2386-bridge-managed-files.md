---
status: draft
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
- **O2.** With that line in place `add` says nothing about ssh, also when Home Manager
  joins it with other includes on one `Include` line.
- **O3.** Where a browser flags file cannot be written, `add` still brings the bridge up,
  and says which file it left alone and that browsers do not reach the bridge's websites.
- **O4.** `remove` works in the same cases. With ordinary files both commands write what
  upstream writes.

## Design

Both edits go in the bridge block of `quattro-script-ports.sh`, with `--replace-fail`.

- ssh: upstream looks for its exact `Include` line with `grep -qxF`. Home Manager writes
  one `Include` line with every entry on it (`modules/programs/ssh.nix`), so the test
  becomes: some `Include` line names the file. When none does and the directory of the
  resolved file is not writable (`[[ -w ]]`), the function prints the hint and returns 0.
- browsers: when the directory of the resolved flags file is not writable, print the
  hint if there are rules to write, then `continue`.

The hints go to stderr and through the script's own `notify`, because the panel runs
`add` with no terminal. Upstream does the same for a git configuration it cannot write.
They are plain English: the translated strings are upstream's files.

`add` writes its configuration twice, so a hint can appear twice, as upstream's git hint
does.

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
| O2 the Home Manager line is recognised | the same check, with one `Include` line naming two files | pre-merge |
| O3 add works with a managed flags file | the same check, with `chromium-flags.conf` a link into a read-only directory | pre-merge |
| O4 remove works, and ordinary files are written as upstream does | the same check runs upstream's and the built functions on ordinary files and compares the results | pre-merge |

## Steps

1. `pkgs/omarchy/quattro-script-ports.sh`, the bridge block (#2350): the two edits above
   → verify by `nix build .#checks.x86_64-linux.session-units`
   Deps: none
   Traps: `set -e` in the script; `[[ … ]] && …` as a function's last command; a
   replacement that matches nothing must fail the build; `checks.install-phase-budget`.
   Skills: nixarchy-contribute
2. `tests/session-units.nix`, the `shipsBridge` block: run the whole built script, `add
   example.com` then `remove example.com`, with a temporary `HOME` and stubs for
   `tailscale`, `systemctl` and the `omarchy-*` helpers. Cases: ordinary files; managed
   ssh config; managed ssh config with the include already there; managed flags file.
   Each asserts the exit status, that the units were started, that the managed target is
   unchanged and no `.omarchy-tmp` is left, and the hint or its absence → verify red with
   each edit removed, and with the wider `Include` test put back to upstream's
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

None yet.

## Evidence

## Review triage
