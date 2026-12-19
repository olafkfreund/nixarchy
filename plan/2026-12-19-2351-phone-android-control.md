---
status: approved
issue: 2351
tiers:
  1: "standard — a new package built from upstream's source with nixpkgs' androidenv, plus a one-line bin for the installed-state probe; its install check proves the dex"
  2: "standard — the phone app row gated on the source, its module wiring and assertions, and checks.phone-app (on, off, unaccepted, tag)"
  3: "standard — setup-phone's Wi-Fi discovery through avahi, and Remove › Phone as a declarative removal"
  4: "light — README, the AI manual row, the menu exception and menu-actions rows; existing checks"
reviewers:
  - "codex (plan) — agent-team plan review (standard steps)"
  - "codex (diff) — agent-team diff review"
files:
  - plan/2026-12-19-2351-phone-android-control.md
  - pkgs/apps/omarchy-android-control.nix
  - flake.nix   # nixarchy-apps entry, checks.phone-app
  - data/apps.nix
  - modules/apps.nix
  - tests/phone-app.nix
  - tests/options.nix   # oursBinaries honours a row's upstreamFile
  - tests/coverage.py
  - pkgs/omarchy/quattro-script-ports.sh
  - data/menu-exceptions.nix
  - data/menu-actions.nix
  - README.md
  - docs/manual/ai.md
  - docs/manual/android.md
dependencies:
  - pkgs/apps/omarchy-android-control.nix   # fetches omacom/omarchy-android-control
---

# Plan: Phone works on nixarchy, with the Android SDK license accepted by the user

## Why

Quattro adds Phone: Install › Phone, `omarchy launch phone`, `omarchy setup
phone`, the `omarchy phone` verbs and the `omarchy-phone` agent skill.
Upstream's installer runs `omarchy-pkg-add scrcpy omarchy-android-control`.
Here that prints guidance and exits non-zero, and nothing packages
`omarchy-android-control`, the small server (one Java file, built to a dex)
that `omarchy phone` pushes to the phone and runs there. The #2281 carry marks
the skill "not usable here yet" and `install.phone` as a menu exception.

## Proposed outcome

- **O1.** With `programs.nixarchy.apps.phone.enable = true` and
  `nixpkgs.config.android_sdk.accept_license = true`, the machine builds
  `omarchy-android-control` from upstream's source. It is a dex holding
  `Lorg/omarchy/phone/Server;`.
  - `OMARCHY_PHONE_SERVER` names that dex.
  - `adb` and `scrcpy` are installed.
  - Two launchers are installed: Phone (`Exec=omarchy-launch-phone`) and
    Phone Apps (`Exec=omarchy-launch-phone app`).
- **O2.** With Phone on and the license not accepted, evaluation stops with
  a nixarchy assertion. It names `nixpkgs.config.android_sdk.accept_license`
  and says that setting it accepts Google's Android SDK license. nixarchy
  never sets it.
- **O3.** Phone exists only where the source ships it. On main's v4.6.1 tag,
  enabling it stops with an assertion that names the missing Phone, and
  every check that walks the app rows skips it.
- **O4.** With Phone off (the default), the machine evaluates without the
  license. There is no `OMARCHY_PHONE_SERVER`, no launcher, and no dex.
- **O5.** Install › Phone enables the selection, Remove › Phone is shown
  while it is on and disables it, and `options-files` passes.
- **O6.** Wi-Fi setup (`omarchy setup phone wifi`) finds the pairing and
  connect services through avahi. This nixpkgs' `adb` has no mDNS backend
  (`docs/manual/android.md`).
- **O7.** On a real desktop, with a phone attached over USB and paired over
  Wi-Fi, `omarchy phone status` reports it and `omarchy phone controls` lists
  its screen.

## Design

**The package.** `pkgs/apps/omarchy-android-control.nix` fetches
`omacom/omarchy-android-control` at 2ba3aac (MIT). It runs upstream's
`bin/build` with two jars from `androidenv.composeAndroidPackages`
(platform 35, build-tools 35.0.0): `android.jar` and `d8.jar`. Their sha256
values equal upstream's `bin/fetch-sdk` pins (`4566663c…` and `305622ad…`,
checked in this nixpkgs). It installs
`share/omarchy-android-control/omarchy-android-control.dex`, and
`bin/omarchy-android-control`, a two-line script that prints that path. The
script is the command the coverage probe finds (`binary`), since a dex is
not a command. `bin/build`'s own assertions (the `dex` magic, the Server
class) run in `installCheckPhase`.

**The license.** `androidenv` refuses to evaluate unless
`config.android_sdk.accept_license` is true, and only the user may accept it.
The app is `ours` and `unfree`, so it comes from `nixarchyPkgs.nixarchy-apps`,
built from the machine's own pkgs (#1613). The flake's `packages` never build
it. `modules/apps.nix` asserts the setting when Phone is on.

**The row, gated on the source.** `edge = "only"` cannot separate the pins:
`is-quattro` holds for the 4.6.x tag (carries.md step 3). So the `phone` row
carries `upstreamFile = "bin/omarchy-launch-phone"`, as `data/menu-actions.nix`
rows already do:

- `modules/apps.nix` asserts the file exists in the source when
  `apps.phone.enable` is on (O3).
- `tests/options.nix`'s `oursBinaries` and `activeRow`, and the rows
  `tests/coverage.py` reads, drop a row whose `upstreamFile` the source lacks.

**The wiring**, when Phone is on:

- `scrcpy` and `android-tools` in `environment.systemPackages`;
- `environment.sessionVariables.OMARCHY_PHONE_SERVER`, pointing at the dex
  (`device.py` reads it before its `/usr/share` default);
- desktop entries `omarchy-phone.desktop` and `omarchy-phone-apps.desktop`,
  with upstream's names, icons and `Exec` lines. They don't take scrcpy's own
  file names: `environment.systemPackages` resolves a clash silently
  (root §14).

`python3` and `qrencode` are already among the omarchy package's runtime
dependencies (codex plan r1). USB access comes from systemd's uaccess rules,
not a plugdev group.

**Wi-Fi setup.** `omarchy-setup-phone` reads `adb mdns services` twice. The
ports script swaps both for a function that turns `avahi-browse -trp` output
for `_adb-tls-pairing._tcp` and `_adb-tls-connect._tcp` into the same
`name type ip:port` lines. That is the lookup `nixarchy android` already
uses, and it uses `--replace-fail`.

**Remove › Phone.** Upstream shows it while
`~/.local/share/applications/scrcpy-phone-apps.desktop` exists, and its
action uninstalls packages. `data/menu-actions.nix` reclassifies
`remove.phone` as a declarative removal: it is shown while the selection is
on and runs `nixarchy-app-disable phone`. That is the same route as
`install.phone`, which the row generator maps to `nixarchy-app-enable phone`.
The `install.phone` exception leaves `data/menu-exceptions.nix`.

Rejected:

- Fetching Google's zips by hash with `fetchurl`. That bypasses nixpkgs'
  license gate, so nixarchy would accept the license on every user's behalf.
- Setting `android_sdk.accept_license` in the module. Same objection.
- Patching `device.py`'s default path to a store path. That would tie every
  user's omarchy package to a license-gated build.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the dex builds and the machine is wired to it | `checks.phone-app` on: a vm with Phone on and the license accepted; asserts the dex, `OMARCHY_PHONE_SERVER`, adb and scrcpy, both launchers' `Exec` lines | pre-merge |
| O2 an assertion names the license setting | `checks.phone-app` unaccepted: the failed assertion's message | pre-merge |
| O3 Phone only where the source ships it | `checks.phone-app` tag: a source without `bin/omarchy-launch-phone` fails the assertion; `checks.coverage` and `options-files` under main's pin | pre-merge |
| O4 Phone off changes nothing | `checks.phone-app` off: evaluates with no license, no variable, no launcher | pre-merge |
| O5 Install and Remove › Phone act on the selection | `checks.options-files` and `checks.menu-actions` on edge; the generated checks under both pins | pre-merge |
| O6 Wi-Fi setup finds the phone through avahi | `checks.phone-app` runs the patched `omarchy-setup-phone` lookup against a stub `avahi-browse` and asserts the `name type ip:port` lines | pre-merge |
| O7 a phone answers on a real desktop | `omarchy phone status` and `omarchy phone controls`, over USB and over Wi-Fi | post-merge |

## Steps

1. `pkgs/apps/omarchy-android-control.nix`, and its line in `flake.nix`'s
   `nixarchy-apps`
   → verify by building it with the license accepted (`nix build --impure`),
   and by its `installCheckPhase`.
   Deps: none
   Traps: the flake's `packages` must not export it; `--impure` only for this
   one local build (root §1).
   Skills: none
2. The `data/apps.nix` `phone` row (`ours`, `unfree`, `binary`,
   `upstreamFile`); `modules/apps.nix` wiring and both assertions;
   `upstreamFile` honoured in `tests/options.nix` and `tests/coverage.py`;
   `tests/phone-app.nix` registered in `flake.nix`
   → verify by `nix build .#checks.x86_64-linux.phone-app`, red with the
   wiring removed and with each assertion removed; `checks.coverage` under
   both pins.
   Deps: 1
   Traps: §1 break first; `checks.test-registration`; root §14.
   Skills: none
3. `pkgs/omarchy/quattro-script-ports.sh`: setup-phone's avahi lookup;
   `data/menu-actions.nix` `remove.phone`; `install.phone` out of
   `data/menu-exceptions.nix`
   → verify by `checks.phone-app`'s Wi-Fi case, `checks.menu-actions`, and
   `checks.options-files` (a VM: run only when no runner is busy, else by
   edge's verify).
   Deps: 2
   Traps: `--replace-fail` must fail on a third form; root §6 for the VM.
   Skills: none
4. `README.md`, `docs/manual/ai.md` and `docs/manual/android.md`: Phone is
   usable once enabled and the license accepted
   → verify by `readme-counts.sh --check`.
   Deps: 2
   Traps: none
   Skills: none

## Post-merge

1. Edge publishes it. Then O7 on a machine with a phone, and close #2351.

## Tests

- `nix build .#checks.x86_64-linux.phone-app` → green, with its five cases
  (on, unaccepted, tag, off, Wi-Fi lookup), each proven red.
- The generated checks under both pins; `readme-counts.sh --check`.

## Rollback

Revert the commit on edge-candidate.

## Deviations

None yet.

## Evidence

- 1: `nix build --impure` of `pkgs/apps/omarchy-android-control.nix` with `android_sdk.accept_license = true` → built; installCheck passed; `bin/omarchy-android-control` prints the dex, whose first bytes are `dex\n038`

## Review triage

- codex-plan r1: 6 findings
- codex-plan r1 F1 [blocker] Wi-Fi setup waits on adb mdns, which this adb lacks => fixed (O6, step 3: avahi lookup)
- codex-plan r1 F2 [blocker] coverage requires a command probe for an ours row, on the tag too => fixed (bin/omarchy-android-control as `binary`; rows honour upstreamFile)
- codex-plan r1 F3 a tag user can select Phone => fixed (O3: assertion on upstreamFile)
- codex-plan r1 F4 Remove › Phone stays hidden and cannot undo the selection => fixed (O5, step 3: menu-actions row)
- codex-plan r1 F5 the launchers' Exec lines are untested => fixed (O1 asserts both)
- codex-plan r1 F6 Phone off has no direct check => fixed (O4 case in checks.phone-app)
- codex-plan r2: 6 findings
- codex-plan r2 F1 [blocker] data/menu-actions.nix only classifies; Remove › Phone needs a runtime override in modules/apps.nix's generator => deferred: #2351
- codex-plan r2 F2 [blocker] the generated install.phone override is not gated on the source with Phone off => deferred: #2351
- codex-plan r2 F3 [blocker] oursBinaries reads self.packages' mainProgram, which Phone is deliberately not in, so coverage expects `phone` => deferred: #2351
- codex-plan r2 F4 the Wi-Fi check must drive both setup-phone call sites through adb pair and adb connect => deferred: #2351
- codex-plan r2 F5 checks.coverage does not exist; coverage.py runs inside options-files => deferred: #2351
- codex-plan r2 F6 the off case must assert the dex is absent from the profile => deferred: #2351
