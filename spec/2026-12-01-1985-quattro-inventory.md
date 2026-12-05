---
status: approved
issue: 1985
intent: intent/2026-12-01-1985-quattro-inventory.md
---

# Spec: Clear the Quattro package and migration checks

## Design

Classify `aurora-bless` in `data/omarchy-packages.nix` as an Edge-only
Apple Silicon package that Nixarchy skips. Mark `asahi-bless` retired using
the existing ledger flag. The stable inventory still requires its row, and
the last-good Edge inventory can still contain it. Keep the existing
x86_64 platform and boot behavior.

Classify migrations `1796121281` and `1796123140` in
`data/user-migrations.nix` as edited Edge ports. Use the packaged
migration build in `pkgs/omarchy/user-migrations.nix` to apply the same
guard to both upstream scripts. Use the shipped Foot and Activity Monitor
desktop files as the source of their titlebar keys, including Foot's
copy inside the vendored tree.

Add the titlebar key after the first `Icon=` only for an eligible,
user-owned regular launcher without an existing titlebar key. Leave
managed links, including dangling links, and launchers with a custom key
alone. Preserve the other desktop fields and file permissions. Use a
unique sibling temporary file for a complete replacement, and clean it
up on failure. Install the replacement without opening the existing
launcher for writing. Skip a launcher that disappears or becomes
ineligible before replacement. Keep the existing best-effort icon refresh.

Publish through ordinary Edge verification. Treat the promotion artifact
as evidence only when it names the intended candidate and the live Edge
pin matches. A successful run that publishes the fallback leaves the
current Quattro hold open.

## Alternatives rejected

- Removing the old package row would break the stable inventory check.
- Installing the Apple boot helper would change the supported hardware scope.
- Running the upstream scripts verbatim can write through launcher links and
  their fixed temporary paths. A pre-write link check by itself still opens
  the destination for writing.
- Skipping the migrations would leave existing eligible launchers without the
  titlebar updates.

## Risks

Launcher names can contain spaces. Keep the path as one argument throughout.
The launcher that owns a titlebar key already has an explicit choice.
The migration must preserve that choice across repeated runs. If Quattro
advances during verification, confirm the candidate still has these two
migrations and inventory expectations before promoting it.

## Verification

- Confirm `omarchy-package-ledger` passes for stable, last-good Edge
  `885482ad`, and the exact candidate. Confirm
  `user-migrations-ledger` accepts the candidate and fallback.
- Extend the packaged migration test to cover both IDs and both launcher
  names, including an eligible copy, a custom key, a symlink to a writable
  fixture, a dangling symlink, and a second run. Check link targets,
  surrounding fields, and file mode. Demonstrate a failing check with the
  protection removed and a passing check with it restored.
- Require the normal Edge build and verification jobs, their matching
  promotion artifact, and readback of the live Edge pin before a fleet
  rollout.
