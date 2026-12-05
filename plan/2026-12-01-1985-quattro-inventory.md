---
status: approved
issue: 1985
spec: spec/2026-12-01-1985-quattro-inventory.md
coders:
  1: codex # The migration ledger uses existing declarative row types.
  2: codex # The launcher replacement must preserve user data on partial failure.
  3: codex # The packaged regression fixture must distinguish links from files.
tiers:
  1: "light — declarative ledger rows checked by the existing migration ledger"
  2: "heavy — file ownership, atomic replacement and concurrent edits in a user home"
  3: "standard — packaged regression coverage for files, links and rechecks"
  4: "heavy — manager-owned pin integration and ref movement checks"
  5: "heavy — manager-owned release and deployed-host verification"
reviewers:
  - "Claude (plan) — review ownership and migration verification on all three pins"
  - "Claude (diff) — independently verify the shipped migration and its failing controls"
files:
  - data/user-migrations.nix
  - pkgs/omarchy/user-migrations.nix
  - tests/home-links-quattro.nix
  - flake.nix
  - flake.lock
  - plan/2026-12-01-1985-quattro-inventory.md
dependencies:
  - flake.nix
  - flake.lock
---

# Plan: Clear the Quattro package and migration checks

Quattro `8d1feb9b57303c0de171f20b5880fe45fe627fd1` built on the
published carry. Its migration check reported missing rows for
`1796121281` and `1796123140`. Use this exact revision for the isolated
launcher proof. Newer upstream `2e7816829b015f6fdde1d4a683b14552a560673d`
keeps both scripts and adds three migrations covered by the separate
Quattro migration follow-up. Integrate both approved changes before
publishing current Quattro. PR #2040 merged the Apple ledger decisions.
At drafting, stable uses
`745271ccd293fc2e7a233b269004a9926a5c6cb4` and published Edge
`df0d62cbdff6ef686d0ae41b8480f2696b04a801` uses
`885482ad0c17a54e8fdc4f4fe7998a21a911f14a`. Both retained sources list
the old package. Release and fallback pins must continue to work.

## Steps

1. **Classify the migrations.** Confirm the candidate includes merged
   PR #2040, which marks `asahi-bless` retired and `aurora-bless`
   Edge-only with the Apple Silicon skip reason. In
   `data/user-migrations.nix` after the existing Quattro entries, add both
   new IDs as Edge-only `ported` migrations with `run = "edited"`. Verify
   the package and migration ledgers with the exact candidate, retained Edge,
   and stable. The ledger treats Edge-only and retired package rows as
   optional on older Edge pins. Preserve x86_64 hardware behavior.
2. **Port launcher writes.** In `pkgs/omarchy/user-migrations.nix` beside
   the `1795961905|1795963011` clause, share one fail-closed edit for the
   two IDs. Keep the paths and titlebar keys from the packaged upstream
   sources, including `$OMARCHY_PATH/applications/foot.desktop`. Use
   `-f`, `-O`, and `! -L` before reading the installed launcher.
   Reuse `nixarchy-store-owned.sh` to reject store-backed paths and
   reject a symlinked applications directory, including a writable
   dotfiles destination. Require a writable parent.
   Skip files that already have the key and files without an `Icon=` line.
   Build the full output in a unique sibling temp file, preserve mode,
   and recheck destination eligibility and identity before replacing it
   by rename. If temp creation fails, skip the update successfully.
   Remove the temp file if rendering or replacement fails and keep
   these ineligible-home cases from blocking later migrations.
   Leave other launcher content intact and retain the best-effort icon
   refresh. Paths with spaces must remain quoted. The packaged runner
   uses Bash with `-euo pipefail`. Verify using the fixture in step 3.
3. **Test the shipped migrations.** Extend `tests/home-links-quattro.nix`
   next to its existing launcher cases. Iterate over the two IDs and
   names, and run the packaged scripts under Bash. Use the exact home
   path from the scripts. For each, prove an eligible file gains the
   expected key after `Icon=`, with custom surrounding fields and mode
   preserved. Run it twice and compare. Verify an explicit titlebar key,
   a writable link target, and a dangling link all survive unchanged.
   Repeat with applications-directory links to a store fixture and a
   writable dotfiles fixture, asserting that both targets stay intact.
   Put a `chmod` wrapper ahead of the PATH-resolved mode-setting call
   to replace the launcher with a link after the temp's mode is set
   and before rechecking. Require a marker from the wrapper after the
   swap so a test that never injects the race fails. Verify the link
   and target survive and the temp file is removed. Make the candidate
   test fail with the safety edit removed, restore it and rerun, and
   record both results. Require packaged scripts for both IDs when the
   vendored tree has its upstream `1796121281.sh` and `1796123140.sh`;
   also confirm that both upstream files are present on the named proof
   target. The older fallback can lack both.
4. **Pin and integrate the carry.** The manager integrates on a dedicated
   worktree under `/mnt/data/vmtest/`, using current public Edge and
   current main. Confirm the resulting candidate fast-forwards live Edge
   and includes main; check any movement before pushing. In `flake.nix`
   update the Omarchy input URL and Edge version label together and run
   `nix flake update omarchy`. Verify those values and the lock agree
   with the intended SHA. A temporary input override alone gives a dev
   version label and selects the wrong patches. For the two older pins,
   verify in separate test worktrees with the matching URL, label, and
   lock entry. Stable uses the Omarchy URL, version label and locked SHA
   from current `origin/main` at integration time. The current observation
   is `v4.6.0-rc2`, locked to
   `c3bc97e5a35245fc57e81048227e214a1ca64ee5`. Check the exact current upstream
   when taking the slot.
   Revalidate the scripts and ledgers on the combined candidate with
   the migration follow-up before publishing.
5. **Verify and promote.** Build the checks below and get the independent
   diff review. Use the existing Edge candidate path and the normal
   `omarchy-edge.yml` prepare, main-pin, and verify jobs. Push to a
   dedicated candidate branch and dispatch through `candidate_ref`
   after checking live Edge runs, main ancestry, and the companion
   migration implementation. Verify the workflow
   selected the intended upstream and did not fall back. Match the
   `edge-promotion` artifact's candidate SHA and run attempt to the
   verified run, then read the live Edge head and Omarchy pin. Verify
   #1985 closure through the workflow when the current upstream is
   promoted. If the run publishes fallback, leave #1985 open and retain
   the failure evidence. Only the verified Edge revision can enter a
   separately reviewed razer and p620 fleet rollout.

## Tests

- Build `.#checks.x86_64-linux.omarchy-package-ledger` on stable, retained
  Edge, and candidate. Build `.#checks.x86_64-linux.user-migrations-ledger`
  and `.#checks.x86_64-linux.home-links-quattro` on all three pins. Candidate
  regression output must show both migrations ran. Report which legacy pins
  lack the scripts and confirm their checks still ran.
- Run `nix fmt -- --ci`, `git diff --check`, the generated checks affected
  by the carry, and the claimed checks reached by the changed files.
  Run cheap builds under `flock /mnt/data/vmtest/codex-build.lock`. For
  package-tier builds confirm no p620 system build, load below 48 and
  both `vm-host-free.sh install` and `vm-host-free.sh edge` report free.
  For local VM or options-shard builds also confirm no self-hosted runner
  is busy and respect the two-slot limit. Check the bus before any
  shared-host disruption.

## Rollback

Leave published Edge on the last-good pin if the candidate fails. If a
published change regresses, revert the carry through a reviewed
fast-forward candidate and run the Edge gates again. Use the fleet's
previous verified generations for a runtime rollback. Avoid reversing
user launcher edits made after a migration ran.

## Deviations

None yet.
