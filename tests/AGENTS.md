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
survives a commit that changes nothing it builds. In `flake.nix` that is
`inputs.self`; bare `self` is the real commit, and a check that builds from it
moves with every commit (#2410). A check that must carry the
real commit belongs in `data/commit-bound-checks.nix` with its provenance
reason. `.github/scripts/commit-independent.sh` compares check outputs across
a probe commit nightly. The measured `self.outPath` carriers are
`vm/configuration.nix:173`, `installer/host.nix:289`, and
`tests/options.nix:648`; inspect these when a check moves despite stable
revision values.

## Working here

The full text and its cases: `docs/internals/tests/writing-checks.md`.

- Never run `Hyprland --verify-config` on the full Omarchy config: it segfaults. `luac -p`, or `hyprctl configerrors`.
- `pgrep -f X` in a VM check matches the driver's own shell: write `[X]rest` (#1485).
- Give a `systemd-run`-started session a `PATH` (`bash -lc <Exec>`): uwsm 0.27.3 never sources `/etc/profile` under `uwsm start` (#2294).
- Read a layer's level from `hyprctl layers -j`, not its namespace; print the unfiltered reply when a filtered assertion fails (#1257).
- Dynamic VMs need bounded cleanup from `finally` (`vm-cleanup.py`, #714).
- Assert the outcome, not the mechanism; evaluate the node's merged config, since `qemu-vm.nix` outranks plain assignments.
- A forbid-pattern matches prose too: match the call, as the script spells it, and assert a floor on what a loop read.
- Capture a tool's exit status and assert on it first (#645).
- `VAR=x cmd` does not reach `$(…)` on the same line (#896); never name a variable `out`.
- No pipe into `grep -q` under `pipefail`: use `<<<` or `[[ ]]` (`shell-traps.md`).
- A failing `$(…)` ends a `runCommand` silently: guard it and say what was missing.
- Wait for `TAG-\d+-X` and read the code, not only for success; `step` truncates its capture file first.
- A column-zero line in a `''` string changes every line's indent.
- Break the product, not the assertion; run a unit's `script`, do not grep it.
- Line-order assertions break when a function moves: run every `installer-*` check (#693).
- Wait with `ready()` or `ready_absent()` from `readiness.py`, never a bare sleep; a kept sleep carries `# why:`, counted against `data/sleep-allowance.nix`; budgets scale by `readinessScale` in `lib.nix` (#2300).
- Writing a file under `~/.config/hypr/` in a session test makes Hyprland reload on its own; count per load (log a start and an end mark), never per `hyprctl reload` (#2331).
- Root can't `: >` or `>>` a user's file in `/tmp` (`fs.protected_regular` refuses `O_CREAT`); use `truncate -c` or `su` (#2331).
- Try a desktop app by hand with the session's environment, not `env -i`: without `XDG_DATA_DIRS`, aether crashed in a way no user sees (#2394).

## The expensive ones

| check | proves | where |
|---|---|---|
| `install` | the installer's output boots — a real disk, real bootloader | self-hosted |
| `install-encrypted` | the LUKS path, unlocked over the serial console | self-hosted |
| `install-iso-net` | the published image installs through a substituter | self-hosted |
| `install-stock-iso` | the upstream minimal ISO installs through local TLS caches | weekly, self-hosted |
| `free-space` | installing beside an existing OS without eating it | self-hosted |
| `session` | a booted desktop; **does not run locally**, CI only | self-hosted |
| `microvm-unfree-variants` | `probesUnfree` marks exactly the templates unfree changes (#2387) | the two desktops: only that their guest allows unfree |
| `microvm-boot` | a guest actually boots, not just builds | `-tcg` runner |
| `microvm-dev-twin-boot` | Home Manager activates in both launch modes, with excluded inputs and ungranted host data absent | nightly, `-tcg` runner |

VM tests run from `/mnt/data/vmtest`, never `/tmp` — `/tmp` is a 32G tmpfs and
a VM test that runs out of room does not fail cleanly, it wedges.

## What each check covers

The notes, with the measurements and the holes, are under `docs/internals/tests/`.
Read the page for a check before editing it. A new note goes on a page, plus a row here.

| check | covers, or cannot see | notes |
|---|---|---|
| all | traps when writing a check | `writing-checks.md` |
| `installer-*`, `options`, `explain`, … | prefer a `runCommand` over a VM | `writing-checks.md` |
| function checks | build the package too: ShellCheck (#1112) | `writing-checks.md` |
| `menu-verbs` | a guard must say why it failed | `writing-checks.md` |
| `test-registration` | every `tests/*.nix` is registered | `writing-checks.md` |
| `explain` | produce errors, never quote them | `writing-checks.md` |
| `edge-promote` | assert the guard's own reason (#1278) | `writing-checks.md` |
| `vm-host-free` | prove the prover (#1524) | `writing-checks.md` |
| `installer-disk-identity` | report on fd 3 | `writing-checks.md` |
| path-walk guards | go two levels deep (#1760) | `writing-checks.md` |
| `launch-browser-self-call` | stubs run what they are given (#1398) | `writing-checks.md` |
| `apply-confirm` and wrapped scripts | declared tools beat stubs | `shell-traps.md` |
| `shell-ipc-resolve` | heredoc, shebang, `$out` (#963) | `shell-traps.md` |
| `grep-q-pipefail` | SIGPIPE under `pipefail`; `head` too | `shell-traps.md` |
| `docs-lists` | match where the reader looks (#1246) | `shell-traps.md` |
| `runCommand` env | the builder's platform (#2168) | `shell-traps.md` |
| parent guards | exit reparents children (#2182) | `shell-traps.md` |
| `theme-backgrounds` | flat directory hides the mode bug | `shell-traps.md` |
| lock-order checks | read the kernel's table (#2261) | `shell-traps.md` |
| tmpfiles under a home | parents come out root's (#2258) | `shell-traps.md` |
| `hardware-gates` | what no machine here runs (#2281) | `vm-boot.md` |
| `gvfs-sleep` | a real freeze through `pm_test` (#2459) | `vm-boot.md` |
| `apply-undo` | a real loader and real ssh; crashes at a held step (#2513) | `vm-boot.md` |
| `agent-remote`, `agent-remote-flags` | stand-ins; never a real account (#2467) | `desktop.md` |
| `session-memory` | the kernel kills the shell (#2462) | `vm-boot.md` |
| `sops-evaluates`, evaluation checks | a store path is a build input | `evaluation.md` |
| `options-*`, `sops-evaluates` | closures are not forced | `evaluation.md` |
| `bin-ledger`, `etc-overlay` | keys checked, reasons not | `evaluation.md` |
| `etc-sysctl` | values only for sysctl and oomd | `evaluation.md` |
| `cache-keys` | verify a signature | `evaluation.md` |
| test keys and certs | commit fixtures | `evaluation.md` |
| `why-pointers` | what a pointer must open (#2065) | `evaluation.md` |
| `edge-carry`, `edge-report`, `nightly-digest` | report wiring holes (#1602) | `evaluation.md` |
| `mise-free` | per-line allowlist (#1625) | `evaluation.md` |
| `branch-guard`, `session` | every caller run for real (#1037) | `evaluation.md` |
| menu agent ids | refuses an implausible count (#949) | `evaluation.md` |
| `install*`, `free-space`, `session`, `microvm-*` | what only they prove | `install.md` |
| `install-matrix.py` | type a username that is not `omarchy` | `install.md` |
| NVMe (`MATRIX_NVME=1`) | every check installs to virtio | `install.md` |
| `pkg-new` | real nix-init only nightly | `install.md` |
| `reinstall-iso`, `substitutable` | a cold cache is unseen (#483) | `install.md` |
| `install-seed-shape`, `install*` | import depth decides `system-path` | `install.md` |
| `installer-keymaps`, `keyboard-boot` | AltGr and real keyboards unseen | `install.md` |
| `factory-reset` | cases and holes (#1621) | `install.md` |
| `install-encrypted` | rescans its buffer; poll a tail | `vm-boot.md` |
| `boot-hang-detect`, `boot-diagnostics` | reading a hang dump; `lapic=` (#1889) | `vm-boot.md` |
| `session` (stable driver) | `__structuredAttrs` | `vm-boot.md` |
| VM checks | `copy_from_machine` | `vm-boot.md` |
| `vm-image` | the built VM image | `vm-boot.md` |
| VM checks | helper with a budget (#2264) | `vm-boot.md` |
| VM checks | read as the user; cap per read | `vm-boot.md` |
| `doctor-plugins` | versions, not commits | `boxes-and-plugins.md` |
| `options`, `plugin` | stand-ins; two all-off fixtures | `boxes-and-plugins.md` |
| `box-boot`, `box-template` | mirrors a pinned rev (#801) | `boxes-and-plugins.md` |
| `microvm-*`, live scripts | no real unit on a PR | `boxes-and-plugins.md` |
| `hyprland` microvm template | dead compositor, host window | `boxes-and-plugins.md` |
| `microvm-ai-mirror` | no vsock round trip (#1508) | `boxes-and-plugins.md` |
| `menu-verbs` | verbs, not arguments (#781) | `boxes-and-plugins.md` |
| `omarchy-app-template` | Nix read from the patch (#1406) | `boxes-and-plugins.md` |
| `menu-verbs` | spell `case "${1:-}" in` | `menu.md` |
| `options`, `menu-verbs` | words are a judgement | `menu.md` |
| `menu-close` | call-before-hide (#1070) | `menu.md` |
| `menu-keys`, `menu-model-merge`, translation checks | never the shipped menu | `menu.md` |
| `menu-tree.py` | reachability (#1302) | `menu.md` |
| `menu-conditions`, `hibernate-resume` | vary the machine (#1303) | `menu.md` |
| `menu-actions` | classification, not safety (#1304) | `menu.md` |
| `menu-guards` | runs MenuModel; bash PATH reset | `menu.md` |
| `menu-translations` | (#2260) | `menu.md` |
| `sshd-login`, `sshd-enable` | no real click (#1611) | `menu.md` |
| `session`, `secret-enroll` | no two-machine check | `desktop.md` |
| `session`, `account-copy` | one machine (#1616) | `desktop.md` |
| `session` polkit | one pkexec only (#765) | `desktop.md` |
| `shell.json` writes | asserts recovery only (#847) | `desktop.md` |
| `options` (voxtype) | `active` is not working | `desktop.md` |
| `session`, `coexist` | hwdec, battery: hardware | `desktop.md` |
| `apply-confirm` | one assertion unproven (#967) | `desktop.md` |
| `home-selection` | owner holes (#1817) | `desktop.md` |
| `shell-restart-tree` | text only | `desktop.md` |
| `shell-restart-race` | slow teardown (#953) | `desktop.md` |
| `session` | failure only, never success | `desktop.md` |
| `qml`, `apply-staging`, `session` | pixels unseen (#765) | `desktop.md` |
| `shot-coverage` | only coverage is a check | `desktop.md` |
| `session` | a file stands for the toast | `desktop.md` |
| `input-methods`, `session` | physical keys (#1614) | `desktop.md` |
| `options`, `plymouth-layout` | fprintd, late splash (#1285) | `desktop.md` |
| `remove-fingerprint*` | no physical chip (#1620) | `desktop.md` |
| `session` | any Quickshell crash (#1313) | `desktop.md` |
| `provision-launchers` | one call only (#1319) | `desktop.md` |
| `shell-session` | delivery unproven (#1306) | `desktop.md` |
| `session`, `options` | no switch is booted (#1498) | `desktop.md` |
| none | by hand (#1537) | `desktop.md` |
| none | manual VM run (#1613) | `desktop.md` |
| `session` | parse failure may be a short read | `desktop.md` |
