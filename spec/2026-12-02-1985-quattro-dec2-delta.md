---
status: approved
issue: 1985
intent: intent/2026-12-02-1985-quattro-dec2-delta.md
---

# Classify the December 2 Quattro delta for NixOS

## Design

Published Edge `885482ad0c17a54e8fdc4f4fe7998a21a911f14a` is the held fallback. Test candidate `f0dc841c9926b495d07fe6abfa725425179f903f` includes 29 commits since the review of `31e1a0c`. The notification patch failure still blocks promotion.

| Candidate change | NixOS disposition |
| --- | --- |
| `1795986613` | Exclude the MacBookPro16,1 Arch GPU and boot rewrite from the migration runner, including on matching hardware. |
| `1796163594` | Port the Cliamp seed as a missing-only user migration. Preserve every existing destination, including an empty directory, a managed link and a dangling link. For an absent destination, verify the shipped defaults exist before creating anything. A missing source leaves the destination absent and the migration unmarked for retry. |
| `1796165559` | Exclude the Arch NVIDIA 580xx DKMS package replacement and boot rebuild from the runner, including when the legacy driver is present. |
| Epic install and removal | Omit both actions from the NixOS menu and its shortcut and summon routes. Make both packaged dispatch paths return a nonzero status with declarative NixOS guidance before invoking a package helper, escalating privileges or touching user files. Direct invocation must preserve package state, XDG data, Wine prefixes and saves. |

Reconcile the failing hunk in `pkgs/omarchy/903-notification-delegate.patch` with the upstream `Service.qml` activation path. A Nixi-delegated live notification must still activate by key when it has no visible toast. Preserve upstream’s urgency-timer reset on revisions that carry it. Keep zero-fuzz application and all existing notification test protections.

Carry forward the separately reviewed package-ledger, launcher ownership, icon and theme refresh, Antigravity installer refusal and bootloader refusal obligations. Issue #2048 independently owns merge recovery at `885482ad`.

## Alternatives rejected

Hiding the Epic rows alone leaves direct dispatch callable. Relying on `pacman` failure leaves removal free to delete user data. A Cliamp directory-existence check alone misclassifies dangling links. Dropping the failing notification hunk or weakening its tests would leave delegated activation unprotected.

## Risks

A privileged migration could change a bootable system’s drivers, initrd or boot configuration. Epic cleanup could erase the only copy of a save. An empty destination or completion marker created before the Cliamp source is available could prevent a later seed. A clean patch application alone cannot establish that either notification activation path works.

## Verification

- In isolated checkouts, verify the full source revisions above. Run the package, migration and menu ledgers against the exact candidate and held fallback. Retain stable-pin coverage for the shared notification patch.
- Exercise the packaged migration runner with matching hardware and legacy-driver fixtures. Assert that neither excluded migration runs and that privilege, package, driver and boot probes record zero calls.
- Exercise both packaged Epic dispatches directly and check the effective menu, shortcut and summon routes. Use disposable XDG data and Wine prefixes containing save fixtures. Assert that both commands refuse, package probes record zero calls, and all fixture contents survive.
- Exercise Cliamp with an absent destination, existing empty and populated directories, a managed link and a dangling link. Withhold the shipped source, inspect the destination and completion marker, then restore the source and retry. Verify the shipped defaults appear once and a later run preserves user edits.
- Capture the existing zero-fuzz hunk failure on the exact candidate. After reconciliation, verify the patch series applies on the candidate and held fallback. Exercise visible-toast and delegated activation and observe the urgency-timer reset wherever upstream supplies it. Use isolated checks only, with no publication or host activation.
