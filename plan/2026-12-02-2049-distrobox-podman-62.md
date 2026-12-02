---
status: approved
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
  - flake.lock # Candidate's nixpkgs update
dependencies:
  - flake.lock
  - modules/services/boxes.nix # Fallback introduces a fixed-output upstream patch
---

# Plan for Distrobox compatibility with Podman 6.2.1

Use `7b575cd9` as the maintained `main` reference and `b09e7cf9` as the failed bot candidate. The latter pins nixpkgs `c5553051`, Podman `6.2.1` and Distrobox `1.8.2.5`. Begin implementation after plan approval. Steps 1 and 2 can proceed independently. The maintained greetd test fix can land first after its own passing check. Once the isolated greetd fix lands, or with its exact commit stacked if needed, build the final update on current `main` with the bot’s root nixpkgs lock hunk or the verified later upstream pin. Update #2049’s bot branch by a normal push if its owner permits. Otherwise open a replacement PR that references and supersedes #2049, and close #2049 only after the replacement merges. Run both checks on the exact final head and merge base.

## Steps

1. **Make the greetd VM observe the recovery console and the graphical login separately.** In `tests/greetd.nix` around lines 315–335, bring over the test hunk from `36180c4b`. After `chvt 2`, poll for up to 30 seconds until `getty@tty2.service` is active, `tty2` is the foreground VT and `/dev/vcs2` shows `login:`. Keep the password-prompt check before sending the recovery password. Capture and log the authenticated `omarchy` session ID on `tty2`. Terminate it and wait with a timeout until a **successful** logind enumeration omits that exact ID. Return to the greeter and record the session baseline before testing credentials.

   Keep the existing shared helper defaults for the other machine scenarios and the autologin and rollback nodes. In the recovery and credential checks around lines 359–393, use an explicitly passed baseline to detect unexpected user sessions after rejected attempts. Pass the selected ID explicitly to the readiness helper at this call site, preserving default behavior elsewhere. Preserve the existing manager-session exclusions and fail on a logind query error. For a successful graphical login, select the session by `Name=omarchy`, `Seat=seat0`, `Class=user` and `Type=wayland`. Use that same ID for the existing active-state and desktop-readiness checks. Record its ID and properties. Preserve the empty-field PAM probe, UI error indication, wrong-password journal check, locked-account rejection and intentional recovery login. Keep all changes in the test.

   **Acceptance proof.** Reproduce and capture both failures with the old assertions. For the getty case, record the interval after `chvt` while activation is still queued, as seen on `main` or the Zen PR. For the stale-session case, use hosted job `143291405599` on `b09e7cf9` as the reference. Record the rejected attempt and the previous `tty2` ID still visible to the old predicate. Use three separate test-only mutations with controlled inputs. For getty, delay dispatch of tty2 getty until the foreground VT changes and the readiness predicate has sampled the inactive unit, then release dispatch. The old single `wait_for_unit` must fail and the final readiness loop must pass. For teardown, hold a captured tty2 ID in the test-side logind enumeration for the first post-termination sample, then expose the real successful enumeration. Removing the exact-ID wait must fail the logged baseline assertion. For session selection, supply another seated `omarchy` row ahead of the target with a different type or class and prove the old first-row selector chooses the wrong ID while the new selector returns the recorded Wayland ID. Keep each mutation out of the shipping test and retain its output. Run the corrected greetd check through completion on the maintained revision and retain the ordered recovery, rejection and valid-login evidence.

   **Traps.** `chvt` returns before logind queues the getty. `terminate-session` can return before the session disappears. A persistent user manager is legitimate. A fixed sleep, a session count or the first seated row for `omarchy` can hide a regression. Keep the negative check broad enough to detect an unexpected login even before its graphical properties settle.

2. **Select and verify the Distrobox correction.** Start from the hosted `box-boot` job `143291405589` on `b09e7cf9`. Capture the `distrobox create` invocation and Podman’s diagnostic for the malformed mount option `:ro:rslave`. The matching operation and real-container inspection are in `tests/box-boot.nix` around lines 93–139. Before changing `modules/services/boxes.nix`, inspect nixpkgs PR `NixOS/nixpkgs#595737` and the actual Distrobox source and patch set selected by the proposed `flake.lock` node referenced by `nodes.root.inputs.nixpkgs` (`nixpkgs_2` on `b09e7cf9`).

   - **Upstream route.** If `#595737` has landed and a candidate includes the correction, prefer that candidate. Record the full Nixarchy and nixpkgs revisions and the resolved package versions. Verify inclusion in the selected package, including any backport retaining version `1.8.2.5`. Keep the Boxes module as shipped. Confirm the root lock hunk is the only bot change and preserve the current main tree.
   - **Fallback route.** On `b09e7cf9`, retain both package pins and change only the Nixarchy-managed Distrobox supplied in `modules/services/boxes.nix` around lines 81–115. Resolve Distrobox upstream commit `892f93ba` to its full revision, verify its patch and pin it with `fetchpatch` and the verified hash. For exactly `pkgs.distrobox.version == "1.8.2.5"`, append it to `(old.patches or [])` with `overrideAttrs`. Preserve the original derivation for other versions and retain `lib.lowPrio` around the selected package. Check the maintained and candidate package sources for an existing backport before applying it. Recheck upstream when assembling the final candidate.

   **Acceptance proof.** For the fallback, run the original `box-boot` check on `b09e7cf9` with only the Boxes hunk applied. Record the pins, diff and passing VM log alongside the hosted red log. Also run the fallback on the maintained pin. For the upstream route, run the same check on the exact candidate containing the upstream fix. Require the successful rootless create, the `demo-arch` container inspection and the existing entrypoint-mount assertions. Obtain the successful first-boot evidence described below.

   **Traps.** A version match alone cannot detect a backport. Keep the override inside the enabled Boxes package list, preserve existing patches and user-package precedence, and invoke the existing CLI names through the system profile. A global overlay or a literal store-path invocation changes behavior outside the requested fix.

## Tests

The manager runs builds and reads hosted logs. Follow repository §6 for VM scheduling and use the specified `flock` for cheap-tier runs. Keep concurrency at two or fewer and use hosted checks or a free authorized runner.

- **Maintained greetd proof.** Run `nix build -L --no-link .#checks.x86_64-linux.greetd` with the step 1 change on the maintained base. Retain the failing and passing logs for both timing cases. The passing log must show the recovery prompt and successful console login, disappearance of the captured ID before the baseline, wrong and empty credentials rejected, and the valid `omarchy` Wayland session on `seat0`.
- **Boxes proof.** Run `nix build -L --no-link .#checks.x86_64-linux.box-boot` on the revisions specified in step 2. The offline fixture at `tests/box-boot.nix` around lines 141–203 deliberately expects first `enter` to fail during initialization. Preserve that assertion. Separately, the manager runs the networked proof by hand in a disposable `nixarchy microvm` guest built from the final candidate with Boxes enabled and working package-mirror access, create the catalogue box as a normal user with the profile’s `distrobox` and rootless Podman. Require `distrobox enter <box-name> -- true` to exit zero and record the running container, exact revision and resolved package versions.
- **Merge gate.** After integrating the maintained greetd fix and the selected package route, obtain actual passing results for **both** `checks.x86_64-linux.box-boot` and `checks.x86_64-linux.greetd` on the exact #2049 merge candidate. The hosted suites are registered in `.github/workflows/build.yml` around lines 2125–2136. Attach the original failure logs, timing reproductions, successful first boot and final job links with the tested revision to #2049. If the candidate changes, verify both checks on its new revision before merging.

## Rollback

Before merge, keep the last passing nixpkgs pin if either required job or the first-boot proof fails. If the fallback has landed, remove its scoped package hunk when a tested nixpkgs candidate supplies the correction. If the merged update needs reverting, revert its identified update commit and verify both checks on the restored revision. The separately tested greetd change can stay on `main`. If that test change itself regresses, revert its isolated `tests/greetd.nix` change.

## Deviations

The integrated VM on `29fc2c9c` listed tty2 session 4 while logind was
still starting its PAM session scope. `terminate-session 4` succeeded
but the ID remained listed through the original 30-second timeout.
Step 1 now waits for that exact ID and scope to be active before
requesting termination. The exact-ID disappearance wait and the
credential baseline remain unchanged.
