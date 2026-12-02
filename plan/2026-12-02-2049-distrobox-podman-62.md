---
status: draft
issue: 2049
spec: spec/2026-12-02-2049-distrobox-podman-62.md
coders:
  1: "codex — trace both logind races through the existing greetd VM test and its callers"
  2: "codex — verify the candidate’s Distrobox source and apply the selected package correction"
tiers:
  1: "heavy — asynchronous getty activation and session teardown affect a security-sensitive login assertion"
  2: "standard — the fallback changes one package selection and the existing box-boot VM exercises the failing operation"
reviewers:
  - "Claude (plan) — check dependency ordering, both timing reproductions and the evidence required for a successful box boot"
  - "Claude (diff, fresh session) — independently review the Codex implementation against the approved plan, including authentication assertions and package scope"
files:
  - plan/2026-12-02-2049-distrobox-podman-62.md
  - tests/greetd.nix
  - modules/services/boxes.nix # Fallback only
  - flake.lock # Candidate's nixpkgs update, retaining the bot's other changes
dependencies:
  - flake.lock
  - modules/services/boxes.nix # Fallback introduces a fixed-output upstream patch
---

# Plan for Distrobox compatibility with Podman 6.2.1

Use `7b575cd9` as the maintained `main` reference and `b09e7cf9` as the failed bot candidate. The latter pins nixpkgs `c5553051`, Podman `6.2.1` and Distrobox `1.8.2.5`. Begin implementation after plan approval. Steps 1 and 2 can proceed independently. The maintained greetd test fix can land first after its own passing check. Integrate both results into the nixpkgs update and run both required checks on the same final revision before merging #2049.

## Steps

1. **Make the greetd VM observe the recovery console and the graphical login separately.** In `tests/greetd.nix` around lines 315–335, bring over the test hunk from `36180c4b`. After `chvt 2`, poll for up to 30 seconds until `getty@tty2.service` is active, `tty2` is the foreground VT and `/dev/vcs2` shows `login:`. Keep the password-prompt check before sending the recovery password. Capture and log the authenticated `omarchy` session ID on `tty2`. Terminate it and wait with a timeout until a **successful** logind enumeration omits that exact ID. Return to the greeter and record the session baseline before testing credentials.

   Around lines 155–165, 182–210 and 359–393, use the baseline to detect unexpected user sessions after rejected attempts. Preserve the existing manager-session exclusions and fail on a logind query error. For a successful graphical login, select the session by `Name=omarchy`, `Seat=seat0`, `Class=user` and `Type=wayland`. Use that same ID for the existing active-state and desktop-readiness checks. Record its ID and properties. Preserve the empty-field PAM probe, UI error indication, wrong-password journal check, locked-account rejection and intentional recovery login. Keep all changes in the test.

   **Acceptance proof.** Reproduce and capture both failures with the old assertions. For the getty case, record the interval after `chvt` while activation is still queued, as seen on `main` or the Zen PR. For the stale-session case, use hosted job `143291405599` on `b09e7cf9` as the reference. Record the rejected attempt and the previous `tty2` ID still visible to the old predicate. Exercise each ordering independently so the earlier getty failure cannot mask the later race. Run the corrected greetd check through completion on the maintained revision and retain the ordered recovery, rejection and valid-login evidence.

   **Traps.** `chvt` returns before logind queues the getty. `terminate-session` can return before the session disappears. A persistent user manager is legitimate. A fixed sleep, a session count or the first seated row for `omarchy` can hide a regression. Keep the negative check broad enough to detect an unexpected login even before its graphical properties settle.

2. **Select and verify the Distrobox correction.** Start from the hosted `box-boot` job `143291405589` on `b09e7cf9`. Capture the `distrobox create` invocation and Podman’s diagnostic for the malformed mount option `:ro:rslave`. The matching operation and real-container inspection are in `tests/box-boot.nix` around lines 93–139. Before changing `modules/services/boxes.nix`, inspect nixpkgs PR `NixOS/nixpkgs#595737` and the actual Distrobox source and patch set selected by the proposed `flake.lock` nixpkgs node around line 1139.

   - **Upstream route.** If `#595737` has landed and a candidate includes the correction, prefer that candidate. Record the full Nixarchy and nixpkgs revisions and the resolved package versions. Verify inclusion in the selected package, including any backport retaining version `1.8.2.5`. Keep the Boxes module as shipped. Preserve the candidate’s other lockfile and source changes.
   - **Fallback route.** On `b09e7cf9`, retain both package pins and change only the Nixarchy-managed Distrobox supplied in `modules/services/boxes.nix` around lines 81–115. Resolve Distrobox upstream commit `892f93ba` to its full revision, verify its patch and pin it with `fetchpatch` and the verified hash. For exactly `pkgs.distrobox.version == "1.8.2.5"`, append it to `(old.patches or [])` with `overrideAttrs`. Preserve the original derivation for other versions and retain `lib.lowPrio` around the selected package. Check the maintained and candidate package sources for an existing backport before applying it. Recheck upstream when assembling the final candidate.

   **Acceptance proof.** For the fallback, run the original `box-boot` check on `b09e7cf9` with only the Boxes hunk applied. Record the pins, diff and passing VM log alongside the hosted red log. Also run the fallback on the maintained pin. For the upstream route, run the same check on the exact candidate containing the upstream fix. Require the successful rootless create, the `demo-arch` container inspection and the existing entrypoint-mount assertions. Obtain the successful first-boot evidence described below.

   **Traps.** A version match alone cannot detect a backport. Keep the override inside the enabled Boxes package list, preserve existing patches and user-package precedence, and invoke the existing CLI names through the system profile. A global overlay or a literal store-path invocation changes behavior outside the requested fix.

## Tests

- **Maintained greetd proof.** Run `nix build -L --no-link .#checks.x86_64-linux.greetd` with the step 1 change on the maintained base. Retain the failing and passing logs for both timing cases. The passing log must show the recovery prompt and successful console login, disappearance of the captured ID before the baseline, wrong and empty credentials rejected, and the valid `omarchy` Wayland session on `seat0`.
- **Boxes proof.** Run `nix build -L --no-link .#checks.x86_64-linux.box-boot` on the revisions specified in step 2. The offline fixture at `tests/box-boot.nix` around lines 141–203 deliberately expects first `enter` to fail during initialization. Preserve that assertion. Separately, in a disposable guest on the final candidate with working package-mirror access, create the catalogue box as a normal user with the profile’s `distrobox` and rootless Podman. Require `distrobox enter <box-name> -- true` to exit zero and record the running container, exact revision and resolved package versions.
- **Merge gate.** After integrating the maintained greetd fix and the selected package route, obtain actual passing results for **both** `checks.x86_64-linux.box-boot` and `checks.x86_64-linux.greetd` on the exact #2049 merge candidate. The hosted suites are registered in `.github/workflows/build.yml` around lines 2125–2136. Attach the original failure logs, timing reproductions, successful first boot and final job links with the tested revision to #2049. If the candidate changes, verify both checks on its new revision before merging.

## Rollback

Before merge, keep the last passing nixpkgs pin if either required job or the first-boot proof fails. If the fallback has landed, remove its scoped package hunk when a tested nixpkgs candidate supplies the correction. If the merged update needs reverting, revert its identified update commit and verify both checks on the restored revision. The separately tested greetd change can stay on `main`. If that test change itself regresses, revert its isolated `tests/greetd.nix` change.

## Deviations

None. This draft used the approved spec and local source. Upstream PR status, the full patch revision and hash, timing reproductions and passing VM results remain to be verified during implementation.
