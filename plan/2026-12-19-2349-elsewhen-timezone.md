---
status: approved
issue: 2349
tiers:
  1: "light — one substitution in quattro-script-ports.sh covering both upstream forms; the omarchy build under both pins"
  2: "standard — a new node-driven check that runs the built panel command under stubs, proven red without step 1"
reviewers:
  - "codex (diff) — agent-team diff review"
files:
  - plan/2026-12-19-2349-elsewhen-timezone.md
  - pkgs/omarchy/quattro-script-ports.sh
  - tests/elsewhen-timezone.nix
  - tests/elsewhen-timezone.js
  - flake.nix   # registers checks.elsewhen-timezone
dependencies: []
---

# Plan: the elsewhen panel says time.timeZone owns the zone, instead of failing to set it

## Why

Omarchy's elsewhen panel (world clock) can make a picked city "here". When
that city is in another zone, `timezoneCommand` in
`shell/plugins/panels/elsewhen/Model.js` sets the machine's zone:

- the v4.6.1 tag: `sudo -n timedatectl set-timezone "$1"`;
- quattro 2346d40: `sudo -n /usr/bin/omarchy-apply-timezone "$1"`.

On nixarchy `time.timeZone` owns the zone. The quattro path does not exist,
and on the tag the change does not survive the next switch, if `sudo -n` is
allowed at all. The panel then shows only "couldn't set the time zone". The
menu (`omarchy-menu-timezone`) and the network suggestion
(`omarchy-network-suggest-timezone`) already say where the zone is set (#1304).

## Proposed outcome

- **O1.** Picking a city in another zone shows the same guidance the menu
  shows (`set time.timeZone = "<zone>"; then Apply changes`), changes
  nothing, and runs no `sudo`, `timedatectl` or `omarchy-apply-timezone`.
- **O2.** The panel still reports the pick as not applied: the command exits
  non-zero, so the panel does not claim the zone changed.
- **O3.** Both upstream forms are patched, and the build fails on a third.

## Design

In `pkgs/omarchy/quattro-script-ports.sh`, beside the other timezone
patches: when `Model.js` exists, pick whichever of the two `sudo -n …`
strings it holds, and `--replace-fail` it with
`omarchy-notification-send "Timezone is part of your configuration: set time.timeZone = \"$1\"; then Apply changes"; exit 1`.
The text matches the suggest-timezone patch. Exit 1 keeps the panel's own
failure path (`elsewhen.timezoneFailed`), so the panel does not move "here"
to a zone the clock does not have. The ports script is used, not
`default.nix`, because the install phase is near its budget (#2281).

`checks.elsewhen-timezone` loads the built `Model.js` in node, as
`menu-model-merge` loads `MenuModel.js`. It runs `timezoneCommand("Europe/Oslo")`
with stub `sudo`, `timedatectl`, `omarchy-apply-timezone`,
`omarchy-notification-send` and `omarchy-shell` first on `PATH`, and asserts:
exit non-zero, one notification naming `time.timeZone = "Europe/Oslo"`, and
no call to any of the other four.

Rejected:

- Exit 0 with the guidance. The panel would then set "here" and announce
  "time zone changed", which is false.
- Patching `Panel.qml` to hide the zone change. That is a larger patch on a
  file upstream edits often, for the same outcome.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a pick in another zone shows the guidance and runs no zone setter | `checks.elsewhen-timezone` green | pre-merge |
| O2 the panel reports the pick as not applied | the same check asserts a non-zero exit | pre-merge |
| O3 both upstream forms are patched; a third fails the build | the omarchy build under main's tag and under edge's quattro pin; the check red with step 1 removed | pre-merge |

## Steps

1. `pkgs/omarchy/quattro-script-ports.sh`, after the suggest-timezone block:
   the substitution in Design
   → verify by `nix build .#omarchy` under main's tag, and under the edge pin
   in a scratch tree.
   Deps: none
   Traps: quoting: the replacement sits inside a JS single-quoted string that
   is passed to `bash -c`; `--replace-fail` must fail on any other form.
   Skills: none
2. `tests/elsewhen-timezone.nix` and `tests/elsewhen-timezone.js`; register
   `elsewhen-timezone` in `flake.nix` next to `menu-model-merge`
   → verify by `nix build .#checks.x86_64-linux.elsewhen-timezone`, red with
   step 1's block removed.
   Deps: 1
   Traps: §1 break first; stubs record calls to a file and the check reads
   it, so it does not grep the patch (`tests/AGENTS.md`); exit 2 means the
   probe could not run, never a result; `checks.test-registration`.
   Skills: none

## Post-merge

1. The next edge run carries it under quattro (edge merges main).

## Tests

- `nix build .#checks.x86_64-linux.elsewhen-timezone` → green.
- Break: remove step 1's block → red (the stub `sudo` was called, exit 0).
- The omarchy build under both pins.
- `checks.test-registration`, `checks.grep-q-pipefail`.

## Rollback

Revert the commit.

## Deviations

- Step 1's block sits after the screensaver block, not beside the other
  timezone patches: those live only in edge's carry, which also appends to
  the end of the file, so this placement keeps edge's Merge main step free
  of a conflict.

## Evidence

- 1: `nix build .#omarchy` (main's v4.6.1) → built; `timezoneCommand` runs `omarchy-notification-send "…time.timeZone = \\"$1\\"…"; exit 1`
- 2: `nix build .#checks.x86_64-linux.elsewhen-timezone` → 3 PASS
- 2 red: the same check with step 1's block removed → `exit 0; calls: ["sudo -n timedatectl set-timezone Europe/Oslo","omarchy-shell -q omarchy.clock refresh"]`, 3 FAIL
- O1: `nix build .#checks.x86_64-linux.elsewhen-timezone` → one call, `omarchy-notification-send …time.timeZone = "Europe/Oslo"…`; no sudo, timedatectl, omarchy-apply-timezone or omarchy-shell
- O2: the same check → `exit 1`, PASS "exits non-zero"
- O3: the change applied onto `origin/edge` (quattro 2346d40, the `/usr/bin/omarchy-apply-timezone` form) → the check's 3 PASS; `--replace-fail` fails the build on any third form
- 2 red (codex F1): the guidance without `; then Apply changes` → `FAIL one notification carrying the whole guidance as one argument`; with its `\\"` quoting dropped → the argument reads `time.timeZone = Europe/Oslo;` and the same FAIL
- `test-registration`, `grep-q-pipefail`, `patched-files`, `install-phase-budget`, `bin-ledger` → green

## Review triage

- codex-diff r1: 2 findings
- codex-diff r1 F1 the check passes with "then Apply changes" dropped or the quoting broken; stubs log $* => fixed (stubs log argv as JSON; the check asserts the whole guidance as one argument)
- codex-diff r1 F2 a command that cannot start reads as a failure, not exit 2 => fixed (spawn error exits 2)
