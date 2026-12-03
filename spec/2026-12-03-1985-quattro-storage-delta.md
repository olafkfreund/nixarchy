---
status: approved
issue: 1985
intent: intent/2026-12-03-1985-quattro-storage-delta.md
---

# Spec: Carry the new Quattro storage and Tiny source

## Design

Pin `e52b69d3b3b6991ccdd434e1ef6e6f02ed62bb1a` and classify all eight
commits after `cb2febca`. Existing NixOS system mounts remain declarative.
The new direct drive mount and unmount commands explain the existing
removable-drive tooling and refuse before selecting a device or lock target.
The existing udiskie password callback retains its user settings, curated
autostart and asynchronous unlock behavior. Shell completion may read the
installed command catalogue.

Recognize both Tiny command shapes. Refuse their direct invocation before
any service, session or boot operation, omit the submenu action and remove
the startup hook. Leave the Tiny launcher package and migration inert.
Keep greetd as the Edge default and explicit SDDM available. Verify the
updated notification and tile hint on a normal desktop. If an existing
patch rejects the new source, adjust only its context.
The upstream splash unlock hook stays out of the NixOS boot path.
Record the supported System Commands text for each reviewed input.

## Alternatives rejected

Passing upstream's explicit mountpoint through would include declaratively
managed directories under `/mnt`. Rebuilding the storage UI would duplicate
the existing NixOS storage and desktop tooling.

## Risks

An unclassified new entry point can bypass the menu. A renamed Tiny
startup block or shifted notification patch can change the regular session.
The retained inputs need their own build and manifest proof.

## Verification

Check the package, three pin ledgers, skill parity, menu dispatch and
command completion. Exercise packaged drive and Tiny refusals against
recording stubs. Prove that the fixture detects the unguarded behavior.
Use the existing Edge main-pin and live session checks before promotion.
