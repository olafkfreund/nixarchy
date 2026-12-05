---
status: approved
issue: 1985
spec: spec/2026-12-03-1985-quattro-storage-delta.md
coders:
  2: codex # Independent drive command compatibility.
  3: codex # Independent Tiny and notification compatibility.
reviewers:
  - claude # Review the complete source inventory and normal login behavior.
  - agy # Check storage refusal and preservation at direct entry points.
  - claude (diff) # Review the tested carry independently of the implementers.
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
   body and exercise a safe read-only completion, including the updated
   drive group. Own `quattro-desktop-compat.sh`, the drive and completion
   ledger rows, and a disposable recording check that detects drive actions
   without exercising a real device. Leave the lock and boot paths alone.
   Deps: 1.
   Traps: do not copy upstream's mountpoint heuristics into NixOS.

3. In `quattro-script-ports.sh`, detect the old and renamed Tiny entry
   points. Refuse both exact command shapes and give the renamed command its
   own source-scoped ledger row. Keep the startup block out of regular login
   and remove the menu row and modifier. Fail if a shipped Tiny startup or
   menu reference has no recognized command shape. Leave the Tiny launcher
   package and migration 1796321125 inert. Verify both old and renamed
   versions with recording stubs and prove that restoring the old-name-only
   guard fails on the new source.
   Classify the Tiny terminal, theme and UWSM paths as inactive. Verify that
   normal desktop notifications return the numeric ID used by the first-run
   tile hint. Recheck existing patch anchors, changing them only on a real
   reject. Keep the boot sync and shell restart behavior across comment
   changes. Check that the vendored `default/splash/plymouth` unlock hook
   remains absent from the NixOS initrd and greeter under both backends.
   Pin the new System Commands digest and retain the exact `cb2febca` digest.
   Own the Tiny and splash fixtures and ledger rows in a separate worktree.
   Deps: 1.
   Traps: do not enable the Tiny environment or disturb greetd and SDDM.

4. Reconcile against current public main and verify newest, previous
   candidate, published fallback and stable checks where each source
   differs, including package, bin/package/user-migration ledgers,
   `skill-parity`, `menu-guidance` and `install-phase-budget`. Run
   generated and affected claimed checks and the established
   hosted rehearsal. Publish only a verified candidate and follow the
   existing fleet rollout for razer and p620. Read back public Edge, the
   active systems and greetd before closing the issue.
   Deps: 2 and 3.
   Traps: a prepared scratch ref or a rejected latest source is no proof of promotion.

## Rollback

Leave the public branch on its currently verified history until verification.
If a later rollout fails, use the verified preceding system generation and
publish a new corrective commit through the existing Edge workflow.

## Tests

- Run `nix build .#omarchy .#checks.x86_64-linux.{bin-ledger,omarchy-package-ledger,user-migrations-ledger,menu-guidance,skill-parity,install-phase-budget}` on the new revision and repeat the affected checks for each retained input.
- The drive fixture covers an omitted argument, synthetic device and mountpoint forms, and a declarative `/mnt/data` argument. Restore each raw drive body separately and require the device-query recorder to detect it before any real writes.
- Exercise `on` for the new Tiny command alongside the other modes. Verify the Tiny migration has no packaged runnable body. Reintroduce the old-name-only check with stubbed writers and require the new source fixture to fail.

## Evidence

- 4 red: Hosted rehearsal `47213955920` built the stable pin and passed the option shards, then Statix rejected repeated `boot` keys in the coexistence fixture. The same pinned Statix reproduced it locally.

- 2 red: Run the recording drive fixture with each upstream body restored separately → both commands attempted the synthetic `lsblk -dno TYPE /dev/nixarchy-test` query and failed the no-side-effects assertion.
- 2: Run the recording drive fixture on the guarded copy → both refused before the stub, the saved file and udiskie config matched, and the read-only completion included both new subcommands.
- 3 red: Restore the old-name-only Tiny guard on an exact e52 copy with writers stubbed → the menu refusal fixture detected a marker write and an attempted reboot.
- 3: Both Tiny command shapes refused every tested mode before invoking writers. The normal notification returned a numeric ID, and two tile actions produced one hint.
- 3 red: Insert the vendored unlock-hook path into a disposable initrd copy → the archive fixture detected it.
- 3: `nix build .#checks.x86_64-linux.reference-initrd` → both display-manager variants retained the NixOS Plymouth client in the packaged initrd and excluded the vendored unlock hook.

- 4 red: The claim on razer reached coexistence and failed both dictation probes when the stub lacked the Tiny predicate. The same packaged bindings failed in a standalone copy of the original Lua fixture.
- 4: Supply the normal-login Tiny predicate in the fixture → the exact packaged bindings toggled Voxtype and left the keys unbound when the selected backend was missing.

## Deviations

Group the boot options in the coexistence fixture to satisfy the stable
lint gate. The bootloader, kernel and display-manager settings are identical.

The claimed plugin check now observes the completed login before explicitly
restarting Home Manager in its activation test. The old fixture could
recreate the removed Game Vibes desktop entry while dock repair was
evaluating it. Both guests also wait for the same post-boot marker before
their first settled-shell assertions.

The coexistence fixture models the normal-login Tiny predicate that the real
Hyprland module loads before its dictation bindings.

## Review triage

- claude r1: 5 findings
- claude r1 F1 [blocker] Boot splash and small executable changes lacked dispositions => fixed (Step 3)
- claude r1 F2 [blocker] Old-only guard and test skip the renamed Tiny source => fixed (Step 3 now checks both exact shapes and breaks the former guard)
- claude r1 F3 Existing notification patch was assumed without evidence => fixed (verify the normal route and change anchors only if needed)
- claude r1 F4 The verification section did not name all affected gates => fixed (Step 4)
- claude r1 F5 File ownership and install phase budget were ambiguous => fixed (Steps 2–4)

- agy r1: 4 findings
- agy r1 F1 [blocker] Assumed notification patch for the changed command => fixed (Step 3 verifies normal delivery and existing anchors)
- agy r1 F2 [blocker] Need exact negative cases and migration absence => fixed (Tests and both worker assignments)
- agy r1 F3 [blocker] Be explicit about test registration and ownership => fixed (Tests and manager-owned menu registration)
- agy r1 F4 Retain the old and fallback inputs explicitly => fixed (Step 4)
