---
status: draft
issue: 1985
spec: spec/2026-12-03-1985-quattro-storage-delta.md
coders:
  2: codex # Independent drive command compatibility.
  3: codex # Independent Tiny and notification compatibility.
reviewers:
  - claude
  - agy
  - claude (diff)
tiers:
  1: "light — exact input lock with an existing package build"
  2: "heavy — direct storage commands must preserve mounts and existing user data"
  3: "heavy — unsupported boot modes and normal session behavior"
  4: "heavy — multiple pins, public promotion and verified fleet rollout"
files:
  - plan/2026-12-03-1985-quattro-storage-delta.md
  - flake.nix
  - flake.lock
  - pkgs/omarchy/**
  - data/**
  - tests/**
dependencies:
  - flake.nix
  - flake.lock
---

# Plan: Classify the Quattro drive and Tiny changes

## Steps

1. Verify the eight-commit source diff from `cb2febca` and update only the
   Omarchy input and its version at `e52b69d3b3b6991ccdd434e1ef6e6f02ed62bb1a`
   with nar hash `sha256-1MWj30M6EeUC9RYkpvQykFYezAm2/DZErNZxpVnbK1U=`.
   Preserve the currently reviewed Quattro carry as base.
   Deps: none.
   Traps: a live upstream branch can move again. Verify the committed SHA.

2. Add direct refusals for new drive mount and unmount command bodies before
   they enumerate or act on any device. Give existing user-level removable
   storage guidance. Keep the existing unlock callback and its documented
   failure result. Classify the completion command by its actual packaged
   body and exercise a safe read-only completion. Use a separate drive port
   script or the existing desktop compatibility file to avoid Step 3 file
   ownership. Add ledger rows and a disposable recording check that detects
   drive actions without exercising a real device.
   Deps: 1.
   Traps: do not copy upstream's mountpoint heuristics into NixOS.

3. Detect the old and renamed Tiny entry points in the existing Quattro
   compatibility path. Refuse either exact packaged command. Keep the
   consumer startup block out of regular login, remove both menu action
   shapes, and classify the new launcher package and its migration as inert.
   Reconcile the notification patch context exactly and retain the
   user-visible normal desktop route. Independently check the new System
   Commands digest while retaining `cb2febca` as a source-specific fallback.
   Use recording test stubs for both command shapes. Coordinate bin-ledger
   insertions with the drive work through separate worktrees.
   Deps: 1.
   Traps: do not enable the Tiny environment or disturb greetd and SDDM.

4. Reconcile against current public main and verify newest, previous
   candidate, published fallback and stable checks where each source
   differs. Run generated and affected claimed checks and the established
   hosted rehearsal. Publish only a verified candidate and follow the
   existing fleet rollout for razer and p620. Read back public Edge, the
   active systems and greetd before closing the issue.
   Deps: 2 and 3.
   Traps: a prepared scratch ref or a rejected latest source is no proof of promotion.

## Rollback

Leave the public branch on its currently verified history until verification.
If a later rollout fails, use the verified preceding system generation and
publish a new corrective commit through the existing Edge workflow.

## Evidence

## Review triage
