---
status: approved
issue: 2351
tiers:
  1: "standard — a new package built from upstream's source with nixpkgs' androidenv; its install check proves the dex"
  2: "standard — a new app row and its module wiring (PATH, OMARCHY_PHONE_SERVER, launchers, the license assertion), with a new eval check"
  3: "light — README, the AI manual row and the menu exception removed; existing checks"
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
  - data/menu-exceptions.nix
  - README.md
  - docs/manual/ai.md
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
  `Lorg/omarchy/phone/Server;`. `OMARCHY_PHONE_SERVER` names it, and `adb`,
  `scrcpy` and Phone's two launchers are installed.
- **O2.** With Phone on and the license not accepted, evaluation stops with
  a nixarchy assertion. It names `nixpkgs.config.android_sdk.accept_license`
  and says the user accepts Google's Android SDK license by setting it.
  nixarchy never sets that value.
- **O3.** Install › Phone is an app row (`install.phone`), not a menu
  exception, and `options-files` passes.
- **O4.** With Phone off (the default), nothing changes.
- **O5.** On a real desktop with a phone attached, `omarchy phone status`
  reports the phone, and `omarchy phone controls` lists its screen.

## Design

**The package.** `pkgs/apps/omarchy-android-control.nix` fetches
`omacom/omarchy-android-control` at 2ba3aac (MIT). It runs upstream's
`bin/build` with two jars from `androidenv.composeAndroidPackages`
(platform 35, build-tools 35.0.0): `android.jar` and `d8.jar`. Their sha256
values equal upstream's `bin/fetch-sdk` pins (`4566663c…` and `305622ad…`,
checked in this nixpkgs), so the build input is the one upstream uses. It
installs `share/omarchy-android-control/omarchy-android-control.dex`, which
is upstream's `/usr/share` layout under `$out`. `bin/build`'s own assertions
(the `dex` magic, the Server class) run in `installCheckPhase`.

**The license.** `androidenv` refuses to evaluate unless
`config.android_sdk.accept_license` is true. Only the user may accept it. The
app is `ours` and `unfree`, so it comes from `nixarchyPkgs.nixarchy-apps`,
built from the machine's own pkgs (#1613), and the machine's setting decides.
The flake's own `packages` never build it. `modules/apps.nix` asserts the
setting when Phone is on, so the failure names the option rather than
printing a license text with no hint of where it came from.

**The app.** A `phone` row in `data/apps.nix` with `menuId = "install.phone"`,
`edge = "only"` and `upstreamFile`, so the tag (which has no Phone) is not
affected. When Phone is on, `modules/apps.nix` adds:

- `scrcpy` and `android-tools` (adb) to `environment.systemPackages`;
- `environment.sessionVariables.OMARCHY_PHONE_SERVER`, pointing at the dex
  (`device.py` reads it before its `/usr/share` default);
- desktop entries named `omarchy-phone.desktop` and
  `omarchy-phone-apps.desktop` (Phone, Phone Apps), which run
  `omarchy-launch-phone` as upstream's installer writes them. They do not
  take scrcpy's own names: `environment.systemPackages` resolves a clash
  silently (root §14).

`install.phone` leaves `data/menu-exceptions.nix`.

Rejected:

- Fetching Google's zips by hash with `fetchurl`. That would bypass nixpkgs'
  license gate, so nixarchy would accept the license on every user's behalf.
- Setting `android_sdk.accept_license` in the module. Same objection.
- Patching `device.py`'s default path to a store path. That would make the
  omarchy package depend on a license-gated build for every user.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the dex builds and the machine is wired to it | `checks.phone-app`: a vm with Phone on and the license accepted; asserts the dex magic and class, `OMARCHY_PHONE_SERVER`, adb and scrcpy in systemPackages, the two launchers | pre-merge |
| O2 a nixarchy assertion when the license is not accepted | `checks.phone-app`: the same vm without the setting fails its assertions with the option's name | pre-merge |
| O3 Install › Phone is an app row | `checks.options-files` (VM, by edge's verify) and the generated checks | pre-merge |
| O4 Phone off changes nothing | the generated checks under both pins | pre-merge |
| O5 a phone answers on a real desktop | `omarchy phone status` and `omarchy phone controls` with a phone attached | post-merge |

## Steps

1. `pkgs/apps/omarchy-android-control.nix`, and its line in `flake.nix`'s
   `nixarchy-apps`
   → verify by building it with the license accepted (`nix build --impure`),
   and by its `installCheckPhase`.
   Deps: none
   Traps: the flake's `packages` must not export it; `--impure` only for this
   one local build (root §1).
   Skills: none
2. `data/apps.nix` `phone` row; `modules/apps.nix` wiring and assertion;
   `tests/phone-app.nix` registered in `flake.nix`; `install.phone` out of
   `data/menu-exceptions.nix`
   → verify by `nix build .#checks.x86_64-linux.phone-app`, red with the
   wiring removed; and the generated checks.
   Deps: 1
   Traps: §1 break first; `checks.test-registration`; `checks.coverage` and
   `tests/coverage.py` read `apps.nix`; root §14 for the desktop entries.
   Skills: none
3. `README.md` and `docs/manual/ai.md` `omarchy-phone` rows: usable when
   Phone is enabled and the license accepted
   → verify by `readme-counts.sh --check`.
   Deps: 2
   Traps: none
   Skills: none

## Post-merge

1. Edge publishes it. Then O5 on a machine with a phone, and close #2351.

## Tests

- `nix build .#checks.x86_64-linux.phone-app` → green; red without step 2's
  wiring.
- The generated checks under both pins; `readme-counts.sh --check`.

## Rollback

Revert the commit on edge-candidate.

## Deviations

None yet.

## Evidence

## Review triage
