---
status: approved
issue: 2049
intent: intent/2026-12-02-2049-distrobox-podman-62.md
---

# Spec: Distrobox compatibility with Podman 6.2.1

## Design

Use `main` at `7b575cd9` as the reference and failed bot candidate `b09e7cf9` as the reproduction target. The candidate pins nixpkgs at `c5553051` and pairs Podman `6.2.1` with Distrobox `1.8.2.5`.

Prefer the upstream correction if it reaches a tested candidate first. While nixpkgs PR #595737 remains unmerged, the urgent fallback is to append the exact upstream patch from `892f93ba` to the Nixarchy-managed Boxes Distrobox derivation in `modules/services/boxes.nix`. Gate the patch on Distrobox version `1.8.2.5`. Preserve the derivation’s low priority, user-selected packages, existing patches, CLI names and both pins.

The greetd test already filters manager sessions. On current main and the Zen PR, it can fail earlier because logind queues the recovery getty after the VT switch returns. Bring over the bounded getty readiness check from `36180c4b` and require the recovery VT and its login prompt before typing. After the recovery console closes, the test must wait for that specific TTY session ID to disappear before taking its baseline. It must then identify the graphical session by the expected user, seat, session class and graphical session type. Limit this change to the test. Preserve PAM rejection of wrong and empty credentials and the intentional recovery-console behavior.

## Alternatives rejected

A global Distrobox override would extend the fallback beyond Nixarchy-managed Boxes. Changing either pin would discard the package combination needed to verify the fallback. A mocked host-flag check alone cannot establish that a box boots.

An additional manager-session filter would leave the recovery TTY race unresolved. A fixed delay or session count would establish neither that the specific TTY has gone nor that the expected user owns the graphical session.

## Risks

A corrected nixpkgs candidate could carry the upstream patch while still reporting Distrobox `1.8.2.5`. Check the candidate’s patch set before selecting the fallback to avoid applying the patch twice.

The recovery TTY can outlive the console interaction. Taking the baseline during that interval can make the greetd result depend on timing. Waiting for every TTY to disappear could also make the test depend on unrelated sessions.

## Verification

1. Use the hosted `box-boot` failure on `b09e7cf9` as the baseline. Capture its operation and diagnostic. For the fallback, rerun the same check with only the scoped patch applied and both pins intact. For the upstream route, record the exact candidate revision containing the correction and run `box-boot` there. Require a successful box boot.
2. Verify greetd independently on the exact candidate proposed for merge. Capture the recovery TTY session ID, confirm it disappears before the baseline, and record the user, seat, class and type of the graphical session that satisfies the assertion. Reproduce the two timing failures from the hosted logs and verify the recovery prompt, wrong-credential, empty-credential and intentional recovery cases with production authentication unchanged.
3. Before merging the nixpkgs update PR, attach the original failure evidence and final passing job results for both `box-boot` and greetd. Record the tested revision for each result so both final passes can be traced to the merge candidate.

Implementation and test execution await plan approval.
