---
status: approved
issue: 2088
author: Olaf K. Freund
---

# Intent: Measure MicroVM startup to readiness and allow opt-in prebuilt runners

## Problem

Each `nixarchy vm run` evaluates the runner flake before launching the guest, even when the runner is already built. On p620, the reported 8 seconds online and 4 seconds offline cover only the warmed runner lookup. The time from invoking the command until the guest can accept work remains unknown.

## Proposed outcome

Users can compare end-to-end startup times for representative ordinary templates under cold and warm conditions. Each result identifies the template, what was cold or warm, and the observable guest action that established readiness.

Users can opt in to prebuilt runners for selected templates. When a usable registered runner is available for the requested template and variant, `nixarchy vm run` can launch it without per-run flake evaluation.

## Affected users and systems

People launching disposable Nixarchy MicroVMs, the launcher in `pkgs/microvm.nix`, and hosts whose operators opt in for selected templates.

## Constraints

When no usable registered runner exists, the launcher must preserve its current runner selection, build, fallback and launch behavior. Changes to agent forwarding, guest credential access and host defaults are out of scope.

## Open questions

None. The spec will identify representative templates and their readiness signals.