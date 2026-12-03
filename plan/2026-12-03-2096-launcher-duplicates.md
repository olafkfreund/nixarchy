---
status: approved
issue: 2096
spec: spec/2026-12-03-2096-launcher-duplicates.md
tiers:
  1: "standard — XDG discovery and effective app aliases need compatibility fixtures"
  2: "standard — shipped refresh and launcher scan need a fail-first regression"
coders:
  1: codex # Source paths and alias behavior can be implemented independently of verification.
reviewers:
  - claude # Review the exact XDG precedence and compatibility scope.
  - claude (diff) # Compare the shipped change and the failing regression.
files:
  - pkgs/omarchy/default.nix
  - pkgs/omarchy/nix-bin/omarchy-refresh-applications
  - pkgs/omarchy/2096-launcher-aliases.sh
  - pkgs/omarchy/2096-app-library-aliases.patch
  - tests/provision-launchers.nix
  - plan/2026-12-03-2096-launcher-duplicates.md
dependencies: []
---

# Plan: Use one canonical launcher for each packaged app

Both exact RC3 and held Edge use `shell/services/desktop-entries.sh` to report hidden entries to the shared AppLibrary. The system package uses `omarchy-<original ID>` for unprefixed stock entries, with a few existing native exceptions. Preserve those IDs for dock and MIME callers.

## Steps

1. In `pkgs/omarchy/nix-bin/omarchy-refresh-applications`, use `XDG_DATA_HOME` with its existing home default. For each stock source, skip the original user alias when the same canonical packaged entry is available through the existing desktop data search paths. Keep the current non-clobber behavior, Alacritty compatibility and standalone fallback. In `pkgs/omarchy/default.nix`, patch the packaged `shell/services/desktop-entries.sh` after collecting its existing metadata. Preserve its regular-file-only metadata behavior for other apps. Reference the alias classifier and its tools from the package, independent of ambient PATH and OMARCHY_PATH. Only the classifier checks a canonical desktop path through relative rejection, XDG user then system precedence and the current profile fallback. It emits `stock-alias<TAB><canonical-id><TAB><raw-id>` when a plain user file and the effective canonical desktop both exactly match the bundled original, their IDs differ, and the name belongs to the stock inventory. Leave differently named or modified copies, HM symlinks in the legacy slot and older unmatched copies alone. YouTube, HEY and Herdr have matching originals on RC3 and held Edge. In the small AppLibrary patch let the existing search hide an alias only while its canonical replacement is visible under the existing host and configured hides and NoDisplay policy. Keep canonical or native entries selectable when both IDs already match. The same refresh behavior covers provision-user, region-set, install-preinstalls and migration `1786183928`. Deps: none. Traps: old copies are not proof of ownership, user-selected same-name apps have separate actions, and scanner output is a shared protocol.

2. Extend `tests/provision-launchers.nix` to exercise the packaged refresh and the exact scanner. Test redirected XDG home, relative or absent data dirs, valid same-ID user desktop precedence, an actual packaged canonical YouTube desktop, a pristine legacy alias, an older unmatched copy, an edited alias, a user-managed symlink to the same stock content, and distinct native/terminal IDs. Include Activity Monitor with a space, the Herdr case difference, and inherited canonical Hidden/NoDisplay and configured hides. Require that the stock alias is visible if its canonical row is hidden, absent or same-ID. Prove the packaged scanner and shared launch selection keep the canonical dock row visible and the alias unchanged on disk. Confirm that no duplicate is created on a clean installed profile, standalone fallback still creates the required entry, and repeated refresh is quiet. Break the skip and classifier independently and require both regressions to fail before restoring them. Build `.#omarchy` and `.#checks.x86_64-linux.provision-launchers` on RC3 and in a detached Edge scratch worktree restoring both Omarchy pin literals from published `c8f6730e` followed by `nix flake update omarchy`. Require free install and Edge package slots on p620. Run the packaged scanner and selection regressions on both pins and generated checks on the release branch. Hosted session confirms normal desktop startup on its exact PR head. Deps: 1. Traps: no name-based comparison or deletion, and the install check must not be replaced by a standalone script test.

## Rollback

Revert the classifier and refresh change together. Existing aliases and managed files remain on disk and will be visible again under the previous scan rules.

## Evidence

- 1: The packaged RC3 AppLibrary scanner and retained Edge scanner both expose the same hidden-entry protocol and collection anchor.
- 2 red: An isolated AppSearch probe on the current package found both YouTube desktop IDs. The existing provisioning test also requires the duplicate raw file on a clean home.

- 2 red: Executing the previously shipped stock refresh against the current installed profile produced `RED: stock refresh copied YouTube.desktop although omarchy-YouTube.desktop is installed`. The old packaged scanner separately failed to identify the canonical and legacy IDs. The unpatched AppLibrary failed the exact Node visibility fixture by showing both IDs.
- 2: `nix build --no-link -L .#omarchy .#checks.x86_64-linux.provision-launchers` → the first exact RC3 `cfc5cf46` and retained Edge `84e3b83f` runs passed on razer. Install-phase budget 122019 and 122312 bytes respectively. The follow-up reviewed fixture additions exercise the remaining XDG fallback and exact app IDs.

## Review triage

- claude r1: 8 findings
- claude r1 F1 [blocker] Global symlink scanning would alter metadata for unrelated apps => fixed (alias-only metadata uses a separate record)
- claude r1 F2 [blocker] Same or hidden canonical ID can hide the last visible app => fixed (only hide a differing alias for a visible canonical entry)
- claude r1 F3 Older stock content can differ => fixed (preserve unknown copies explicitly; named report examples verified across current pins)
- claude r1 F4 Held-pin run was unspecified => fixed (name both pin copies, scratch worktree and gates)
- claude r1 F5 Dock check only checked a filename => fixed (prove effective app visibility)
- claude r1 F6 Names with spaces and case distinctions need checks => fixed (add named fixtures)
- claude r1 F7 Classifier dependencies need trusted paths => fixed (bind tools and source to the package)
- claude r1 F8 Refresh has several callers => fixed (list the shared callers and retain fallback)

- claude-diff r1: 5 findings
- claude-diff r1 F1 The independent negative controls were not written down => fixed (the packaged refresh, scanner and real AppLibrary results are in Evidence)
- claude-diff r1 F2 The packaged outputs were not present on the review host => fixed (identify the exact other build host and revisions in Evidence)
- claude-diff r1 F3 Some approved exact IDs and fallback cases were missing from the fixtures => fixed (cover unset and relative XDG, repeated refresh, HEY, case-distinct Herdr and an absent canonical row)
- claude-diff r1 F4 Remove-preinstalls still targets its existing home path => rejected: the approved change concerns de-duplication and preserving user-owned entries; changing the remover's target could delete additional files
- claude-diff r1 F5 Three existing exceptions are repeated in the package and classifier => rejected: the classifier tests exact IDs and bytes and conservatively falls back on absence

## Deviations

Moved the existing desktop-prefix validation to `postInstall` with the scanner patches to stay within the install phase byte budget. It still rejects an unprefixed system desktop file.

Keep the JavaScript visibility fixture in `tests/2096-launcher-visibility.cjs` and invoke it from `checks.provision-launchers`. This keeps the nested JavaScript out of the Nix indented shell string.

The hosted plugin VM hit a shell exit after the default plugin's enablement had
already succeeded. Share the existing end-of-post-boot sentinel across both
guests so the defaults test starts from the shell left by all login hooks,
including the dock repair. Keep the one-shot disable and its IPC assertions.
