---
status: approved
issue: 1985
spec: spec/2026-12-03-1985-quattro-arch-hardware-delta.md
coders:
  2: "codex — independent command guards and their packaged recording fixture"
  3: "codex — independent ledgers and migration exclusion fixture"
tiers:
  1: "light — one verified Omarchy input and lock node"
  2: "heavy — reject direct Arch update entry points before hardware or package operations"
  3: "heavy — keep Arch boot and package changes out of the migration runner"
  5: "standard — port command discovery defaults and check packaged dispatch"
  4: "heavy — verify both channel pins and publish a fleet rollout"
reviewers:
  - "claude — check source inventory and the plan's refusal and publication scope"
files:
  - flake.nix
  - flake.lock
  - data/bin-ledger.nix
  - data/user-migrations.nix
  - data/omarchy-packages.nix
  - pkgs/omarchy/default.nix
  - pkgs/omarchy/quattro-script-ports.sh
  - tests/quattro-boot-refusals.nix
  - tests/user-migrations/run
  - plan/2026-12-03-1985-quattro-arch-hardware-delta.md
dependencies:
  - flake.nix
  - flake.lock
---

# Plan: Carry the Quattro Apple and Surface delta

## Steps

1. Set the Omarchy input to `c82aef5ea06b0bb53757085c5d377517be7c702b`
   with `sha256-2PJYA2WuJYnyIT40aLDZoCs3KWb50w2c7udZiMDTohQ=`.
   Confirm the dated literal and lock agree. Inspect every non-translation
   change from `e52b69d3`.
   Deps: none.
   Traps: preserve the published Edge merge parent and previous compatibility carries.

2. Use the existing presence-guarded `delegate` path for
   `omarchy-update-apple-graphics` and `omarchy-update-legacy-mac-check`.
   Keep upstream hidden and summary metadata, drop the graphics helper's
   sudo marker, and
   refuse both direct entry points with NixOS guidance before reading or
   modifying Arch state. Add edge-only patch rows to the command ledger.
   Extend `quattro-boot-refusals` with recording stubs for hardware detection
   and package operations. Require the graphics helper for Edge pins at or
   after timestamp `1796338377` and the advisory at or after `1796338741`.
   The replaced NixOS updater never calls the Arch advisory. Require both
   refusal paths and the exact existing `nh os switch --update` call. For each
   refusal restore the raw body in a disposable fixture and show it fails.
   Deps: known exact upstream sources.
   Traps: existing Edge and stable pins may lack these files. Use no real package or hardware commands.

3. Record upstream migrations `1796291500` and `1796291601` as edge-only
   `not-needed`, with no runnable body. Add the edge-only package skip for
   `microsoft-surface-pro-12th-edition-support`. Extend the migration
   fixture to prove neither source is listed, installed or run. Break one
   disposition to prove the fixture detects a runnable migration. Verify
   `rg -n 'install/hardware/all\.sh|surface-pro-12th-edition\.sh' installer/install.sh installer/hardware-modules.sh`
   has no matching dispatch to the vendored setup.
   Deps: known exact upstream sources.
   Traps: the ordinary `iptsd` disposition and NixOS hardware discovery remain valid.

4. Build the exact package, command, package and migration ledgers,
   update refusal, hardware, coexistence and generated checks. Compare
   the targeted checks on `e52b69d3`, the published Edge fallback and
   main's RC3 pin. Run whole-tree pinned lint and format before dispatch.
   Start the established Edge workflow so it verifies and publishes the
   exact candidate. Read back the published revision and deploy through
   the verified fleet path. Confirm greetd and active revisions on razer
   and p620.
   Deps: 1–3, 5.
   Traps: no change to the default greetd selection. P620 switch waits for self-hosted jobs.

5. Where the upstream router has a system-discovery directory, substitute
   its NixOS system profile and packaged-bin defaults in
   `pkgs/omarchy/default.nix`. Preserve argument and environment override
   behavior. Classify the two defaults as an edge-only patch in
   `data/bin-ledger.nix`. In `tests/quattro-boot-refusals.nix`, exercise the
   packaged router against a synthetic system directory. It must run a
   distinct helper and filter a symlink to the packaged boot helper.
   Demonstrate the failure with the old packaged-bin default.
   Deps: 1.
   Traps: RC3 has no secondary router. Keep the session gate intact.

## Rollback

Retain the verified public Edge ref if any gate fails. On a deployment
failure, use the previous verified host generation and correct the candidate
through the existing publication workflow.

## Deviations

`pkgs/AGENTS.md` records the package-level session path scan after the Edge
VM exposed both router defaults. The command ledger now conditions this row
on the upstream router declaration. The published fallback already shipped
the command before it gained that declaration. Checking the upstream script
keeps the patch mandatory wherever its defaults exist, including a future
tag with the router.

## Evidence

- 5 red: `omarchy commands --all --json` → the unpatched Quattro package exposed both the independent fixture helper and the retired packaged boot helper.
- 5: `nix build .#omarchy .#checks.x86_64-linux.quattro-boot-refusals .#checks.x86_64-linux.bin-ledger` → the Quattro package, command fixture and ledger passed. The session path scan found 59 existing allowed paths and no unexpected command.

- 5: The source-guarded ledger passed for the published Quattro fallback
  (700 commands), RC3 (706), and the current Quattro integration (718).
  Applying the old unconditional Edge row to the published fallback failed.
  On current Quattro, restoring only the unpatched router still failed.

## Review triage

- Claude's review route returned `denied_actions` and supplied actionable read-only findings.
- Its missing-command finding is covered by the two exact introduction cutoffs.
- The Surface exclusion has a check against both NixOS installer entry files.
- Only the mutating graphics script carried the sudo metadata. The upstream advisory is read-only.

- Claude router review confirmed profile and override semantics. The fixture
  requires the router at the known e52 pin date, exercises multiple independent
  helpers and checks that an empty override disables discovery.
