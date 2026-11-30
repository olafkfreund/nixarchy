---
status: approved
issue: 2014
author: x
---

# Intent: Preserve Nixpkgs overlay semantics in Nixarchy modules

## Problem

Nixarchy's modules use a shallow package-set merge introduced to avoid repeatedly evaluating the overlay. Packages already in Nixpkgs can keep dependencies from the original package set when an overlay overrides those dependencies. Consumer customizations to package construction can also be lost. The current pins evaluate successfully, so those checks can miss a change in the packages users actually get.

## Proposed outcome

Enabled configurations resolve packages with the same overlay behavior as `pkgs.extend` while sharing the work within each configuration. A regression check reproduces a consumer overlay collision, fails on the current behavior and passes when the resolved dependency matches the Nixpkgs result.

## Affected users and systems

Nixarchy NixOS and Home Manager consumers, especially configurations using their own Nixpkgs overlays. This includes the shared desktop configuration used by p620 and razer.

## Constraints

Preserve the behavior of configurations that leave Nixarchy disabled. Verify the supported pins and exercise the resolved dependency in the regression check. Keep the reduction in duplicate overlay evaluation.

## Open questions

None.
