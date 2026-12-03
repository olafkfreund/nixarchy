---
status: approved
issue: 2083
spec: spec/2026-12-03-2083-declarative-gaming-removal.md
coders:
  1: codex # Package the safe entry points and classify the behavior together.
  2: codex # Add independent packaged-script fixtures with no real process or file operations.
tiers:
  1: "heavy — upstream commands can delete saves and signal running games"
  2: "heavy — the fixture must refuse an upstream body before executing it"
reviewers:
  - agy (plan) # Check command mapping, fixture safety and exact-pin coverage.
  - claude (plan) # Fallback plan review after agy timed out.
  - claude (diff) # Check the actual packaged entry points and red/green evidence.
files:
  - pkgs/omarchy/quattro-script-ports.sh
  - data/bin-ledger.nix
  - data/menu-actions.nix
  - tests/menu-guidance.nix
  - plan/2026-12-03-2083-declarative-gaming-removal.md
dependencies: []
---

# Plan — Make hand-run gaming removal safe on NixOS

Replace the complete command bodies for the eight known upstream gaming removers. Preserve the declarative menu and the install policy. Keep game data and running sessions intact. The only permitted state change by these entry points is the existing selection writer for a curated app. Its queued choice is applied by the user through Apply changes.

## Steps

1. **Port and classify the entry points.** In `pkgs/omarchy/quattro-script-ports.sh`, use the existing `delegate` function defined in `pkgs/omarchy/default.nix:785` before the ports are sourced at line 1674. For each `omarchy-remove-gaming-<name>`, replace the whole executable body, preserve its header and remove `requires-sudo` through `delegate`.

   | Name | Body or refusal |
   | --- | --- |
   | `heroic`, `lutris`, `minecraft`, `moonlight`, `retroarch`, `steam` | `exec nixarchy-app-disable <name>` with the exact literal curated ID. |
   | `battlenet` | Print `Manage Battle.net in your NixOS configuration.` to stderr and exit 1. |
   | `epic` | If the pinned source ships the command, print `Manage game software declaratively in your NixOS configuration.` to stderr and exit 1. |

   Require the seven common originals when the corresponding Omarchy layout ships them. RC2 and retained Quattro have no Epic command. If #2084 already landed the same Epic refusal, keep one delegate and one ledger row. Preserve its Epic package mapping and every other existing Remove action and visibility predicate. Use the existing pin-specific ledger vocabulary for `patch` rows in `data/bin-ledger.nix`. At `data/menu-actions.nix` around line 151 update the Battle.net exception reason if it still describes the deleting body. Include no package removal, process discovery, signals, file deletion, rebuild or fallback to any upstream body. Run the package build and `bin-ledger` after implementation.

2. **Exercise the exact shipped entry points.** Extend `tests/menu-guidance.nix` using its disposable `HOME`, XDG setup and existing recorders. With the packaged tree and raw pin available, inventory `omarchy-remove-gaming-*` and require every expected command, Epic absence on RC2 and retained Quattro, and the complete expected executable body and dispatch metadata before running anything. Record the four other known names, `geforce-now`, `tools`, `xbox-cloud` and `xbox-controllers`, in the expected inventory. They use separate Flatpak, package-only, web app or hardware routes. Verify their presence without running them. Fail closed on any new command, changed protected body, or remaining privilege metadata on a protected command.

   Populate separate default and XDG paths with saves, libraries, prefixes, launcher settings, Epic autostart entries, Moonlight pairings, RetroArch saves and a link plus its target. Simulate running launchers and a successful package drop using inert stubs for process, privilege, package, hook and deletion commands. Verify resolution and use a clean call log per invocation. Invoke only after the body preflight passes. Each mapped command must call the selection writer once with its exact ID, including under an injected nonzero writer exit that must propagate. Each refusal prints its exact stderr line, exits 1 and logs zero calls. Require zero process probes and signals, unchanged fixture file bytes and link targets, and untouched paths outside the fixture. A guarded copy with an upstream body must fail at preflight before the call log or sentinels change. An inert wrong-ID wrapper must fail with the command named. Restore each mutation and repeat the same assertions.

3. **Check all three pins and the menu contract.** Use independent detached worktrees under `/mnt/data/vmtest/` and the exact source revisions in the Tests table. Apply the same changes to each pin-compatible base. Verify the resolved Omarchy revision, package source, and output version before accepting each result. Record the packaged inventory and build `menu-guidance`, `menu-actions`, `bin-ledger` and the package. Compare the effective Remove actions on each pin against its pre-change baseline, including the existing Epic route on #2084 and an unfree-disabled configuration. Run the §6 generated and affected claimed checks before pushing. Record exact failures and passing results. A green preflight that skips the package invocation does not satisfy step 2.

## Tests

| Pin | Exact upstream revision | Expected scope |
| --- | --- | --- |
| RC2 | `c3bc97e5a35245fc57e81048227e214a1ca64ee5` | Eleven gaming removers, seven in scope. No Epic. |
| RC3 | `68a637db93ab5bdfcb839bff3005814445533ab4` | Twelve gaming removers, eight in scope. Test the declarative Epic menu on the #2084-compatible tree. |
| Retained Quattro | `885482ad0c17a54e8fdc4f4fe7998a21a911f14a` | Eleven gaming removers, seven in scope. Check Quattro menu behavior and unclassified additions. |

The manager runs every build and scratch mutation. Handoffs edit only their assigned files and can run local static checks. Run `nix build --no-link -L .#packages.x86_64-linux.omarchy` and `nix build --no-link -L .#checks.x86_64-linux.menu-guidance .#checks.x86_64-linux.menu-actions .#checks.x86_64-linux.bin-ledger` on each tree. Keep database and config mutations inside fixture roots. Before PR, run `git diff --check`, `nix fmt -- --ci`, and the applicable shell lint and coverage checks. Link the intent, spec, plan, pin results, and actual red/green output.

## Rollback

Revert the affected ports, fixtures and ledger changes together. Preserve any independently merged Epic guard from #2084. Do not change user app selections or game data during rollback.

## Deviations

Step 1 removes the obsolete Battle.net hazard row. The action no longer reaches the deletion or process operations that row described. Its menu action and visibility are unchanged. The exact menu checker still needs to confirm this on the packaged trees.

## Evidence

Draft source inventory confirms eleven gaming removers on RC2 and retained Quattro and twelve on RC3. Seven of the eight scoped commands ship on all three pins. Epic is RC3-only. Local inspection shows mapped menu removal already uses the independent selection writer. Builds and negative controls remain pending.

- 1: `bash -n pkgs/omarchy/quattro-script-ports.sh` and a disposable static replay of the package's `delegate` definition → matched all seven RC2 and Quattro bodies and all eight RC3 bodies, with the four unrelated commands byte-identical. No remover was executed.
- 1 red: the same body preflight before staging the transformed commands → rejected every scoped original body on all three pins.
- 2: `python3 -I /mnt/data/vmtest/codex-next-wave-checks.MjaKbP/2083-fixture-replay.py` → the shipped-wrapper fixture fragment passed against all three replays with isolated recorder paths and intact sentinels. The sandboxed package run remains pending.
- 2 red: the same replay → rejected the restored Steam upstream body and the wrong-ID delegate by name before the execution path on all three pins.
- 1: `nix build --no-link --keep-going -L .#packages.x86_64-linux.omarchy .#checks.x86_64-linux.bin-ledger` → passed on RC2 `e129b057`, RC3 `c060d735`, and retained Quattro `ac980b06`.
- 2: `nix build --no-link --keep-going -L .#checks.x86_64-linux.menu-guidance .#checks.x86_64-linux.menu-actions` → passed on the same three snapshots. The packaged RC3 Epic command also passed the session check's `/usr/` scan when inspected directly. The full RC3 session check is separate.

## Review triage

- agy-plan r1: not obtained (timed_out)
- claude-plan r1: not obtained (timed_out)
- claude-diff r1: 4 findings
- claude-diff r1 F1 [blocker] An edge-only Epic row would disappear from the RC3 tag check => rejected: `tests/bin-ledger.nix` selects `--edge` through `is-quattro.nix`, which accepts both `edge-` versions and versions at least `4.6.0`. Nix compares RC3 above `4.6.0`. A packaged RC3 check remains required.
- claude-diff r1 F2 The sandboxed package and checks are pending => fixed (three-pin matrix started, exact results still required to publish)
- claude-diff r1 F3 Prefer probing the package for Epic presence => rejected: probing the pinned source keeps a missing packaged copy an explicit packaging error through `delegate`. The fixture compares both inventories.
- claude-diff r1 F4 Snapshot file modes as well as bytes and link targets => rejected: the fixtures verify the approved state observations and exact bodies, which contain no chmod or upstream execution path.
