---
status: approved
issue: 2085
spec: spec/2026-12-03-2085-preserve-model-icons.md
coders:
  1: codex # Both launcher shapes share the same icon ownership rule.
  2: codex # Integrate only the model-icon hunks with the RC3 promotion owner.
  3: codex # Exercise the shipped helpers and guarded migration on disposable files.
  4: codex # Exercise the older callers and the login marker through the packaged runner.
tiers:
  1: "heavy — overwrite, unlink and lock operations on mutable user paths"
  2: "heavy — login can replace artwork and rewrite a user's desktop entry"
  3: "heavy — negative controls deliberately disable protections on writable trees"
  4: "heavy — existing-user migration, completion markers and repeat execution"
reviewers:
  - agy (plan) # Check pin coverage, patch ownership and whether each guard can fail its fixture.
  - claude (plan) # Fallback review after agy timed out.
  - claude (diff) # Independently trace the actual write sites and review the red/green evidence.
files:
  - pkgs/omarchy/default.nix
  - pkgs/omarchy/2085-model-icons-direct.patch
  - pkgs/omarchy/2085-model-icons-fallback.patch
  - pkgs/omarchy/model-icon-guards.sh
  - pkgs/omarchy/user-migrations/legacy-model-icons.sha256
  - data/bin-ledger.nix
  - data/user-migrations.nix
  - pkgs/omarchy/user-migrations.nix
  - pkgs/omarchy/user-migrations/1796124612.sh
  - tests/home-links-quattro.nix
  - tests/fixtures/quattro-model-icons/check.sh
  - tests/fixtures/quattro-model-icons/legacy-model-local.svg
  - tests/user-migrations/run
  - plan/2026-12-03-2085-preserve-model-icons.md
dependencies: []
---

# Plan — Preserve model launcher icons

Model setup and removal in `bin/omarchy-models`, the local-models panel and migrations `1794839007` and `1795277141` all call `omarchy-models-launchers`. Patch that helper once per shipped shape. RC3 also runs a separate icon migration at login. Both paths must preserve artwork of uncertain origin and leave the chosen icon set in control.

## Pin and digest references

These are SHA-256 hashes of upstream `bin/omarchy-models-launchers` before packaging or shebang rewriting.

| Omarchy source | Helper SHA-256 | Write sites |
| --- | --- | --- |
| RC2 `c3bc97e5a35245fc57e81048227e214a1ca64ee5` | `b58d1a35b2a9c6a57c27424805d15941b30e5123ff56669f276cb8ae9e654691` | Draw and prune regular hicolor tiles |
| Retained Quattro `885482ad0c17a54e8fdc4f4fe7998a21a911f14a` | `b58d1a35b2a9c6a57c27424805d15941b30e5123ff56669f276cb8ae9e654691` | Same direct helper |
| RC3 `68a637db93ab5bdfcb839bff3005814445533ab4` | `187a96e9df3825636412ae9e5b1de2e44758ab801ea17b95d7145ff075d0e99e` | Draw fallback, link hicolor, prune both |

The exact 48 historical `<sha256>  <vendor>.svg` records are in `63278b6a:pkgs/omarchy/user-migrations/legacy-model-icons.sha256` (Git blob `13a3be66b7886c483dc56277548073483c70929e`, file SHA-256 `80479f94d85e489e79114945b8e4c5cb767f8811d506e8809c084846a0ef937d`). Hashing the complete SVG emitted by each pin's `draw_icon` for its 48 logo assets under `LC_ALL=C` gave the same 48 pairs on RC2 and Quattro. On RC3, 46 pairs still match. Preserve the old pairs and add precisely the two RC3 pairs below. Match the entire digest **and** exact validated vendor basename. A digest-only search in the historical migration would admit another vendor's bytes.

| Inventory key | RC2 and Quattro | RC3 |
| --- | --- | --- |
| `thinkingmachines.svg` | `3d9faf5b197a1ce19aa7d4f6a235008aea53cc9a0153865bb154eea57bdbb960` | `a3d01f1719bc35e505bbb583fde0b8488a43833a6d48b21d85d2493d33be35c7` |
| `thinkingmachines-light.svg` | `3ae1bd64d55529b639421080990be8fffbe4681c0fc7f71fa2c48f34c802a1aa` | `baa4f2c5e2bdc4ff612c60e9989d40f8c9bb91bd43c4542fc739c4443108fdab` |
| `local.svg` (migration fixture) | `e78a6037a7341ddcd04061e51df1d7f9069565972cf4a77c8bbd263764792570` | Same |
| `qwen.svg` (wrong-vendor control) | `ef0573f4829884744d3327524590983dad135b09c6f6027464ddd3865c9176c6` | Same |

## Steps

1. **Guard the shipped helper.** In `pkgs/omarchy/default.nix:551`, beside the installation of `lib/nixarchy-store-owned.sh`, install `pkgs/omarchy/model-icon-guards.sh` and the digest inventory at immutable package paths. Select `2085-model-icons-direct.patch` or `2085-model-icons-fallback.patch` from the helper’s actual direct-write or state-fallback anchors, and apply it with exact context and zero fuzz. Fail packaging on a missing or ambiguous guarded shape wherever the command ships. Use the table hashes to verify the three test sources. Add the `class = "patch"` row for `omarchy-models-launchers` next to `omarchy-models` in `data/bin-ledger.nix:492` with the same applicable pin scope. Keep the draw algorithm, vendor validation, upstream local-logo default and recipe filtering. Use the historical inventory plus the two verified additions above.

   For basename `omarchy-models-<vendor>.svg`, hicolor is `${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/scalable/apps`, fallback is `${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/agent-local/icons`, and selected render is `$HOME/.local/state/omarchy/current/icons`. Before creating a directory, opening a lock, staging, publishing or unlinking, apply `store_owned` and check every existing ancestor, including above missing descendants. Reject a symlink into writable dotfiles as well as one into the store. For replacement candidates require a user-owned writable regular file with one link, a safe parent and the correct vendor's generated bytes. Unknown existing bytes stay. Retain the default artwork for a missing logo. For a validated vendor with no logo asset on this exact pin, accept only the complete bytes from that pin’s normal vendor draw in a safe scratch file, which resolves to the pinned default logo. Never use default bytes to match a vendor that has its own asset. Apply this comparison to both refresh and prune, including validation of the RC3 fallback referent.

   Replace the predictable icon `.tmp` with a unique sibling. Anchor operations in the checked directory, retain its device/inode and the leaf identity (device, inode, size, mtime and ctime) across inspection. Immediately before each replace/unlink, recheck paths, identity and eligibility, including both ends of an RC3 fallback link. Publish absent entries with a no-clobber operation which also refuses dangling links. Clean up only the temporary entry this invocation created. Validate lock parents and leaves **before opening**, avoid truncating a linked or late-arriving file, and verify the opened inode. Hold `launchers.lock` (fd 9) from the status read through cleanup. On RC3 also take `.icons.lock` (fd 7) after status and before icon work. A failed command or invalid status must leave the icon and launcher inventory intact.

   - **Direct helper.** Create an absent active tile, refresh an eligible regular tile and prune only verified stale regular tiles. Preserve every public symlink.
   - **Fallback helper.** Apply that regular-file rule to fallback draw and prune. Link a genuinely absent public name only to the verified same-name fallback. Preserve public regular files and all other links, including selected-render links, even when stale. A helper-owned public link has the exact literal absolute fallback target **and** an eligible referent. On last-model removal verify and unlink that public link first, then recheck and prune its eligible fallback.
   - **Launchers.** Keep the per-recipe desktop filename, `Exec=omarchy-agent --local-model <recipe> --app-id=org.omarchy.local.<recipe>`, matching `StartupWMClass`, `Icon=` and RC3's existing titlebar key. Count a protected usable vendor icon as in use even if drawing was skipped. Retain genuine draw-failure handling and one icon for multiple text models. Leave normal desktop generation and stale desktop cleanup semantics in place.

   **Verify** with the package and `bin-ledger` checks under Tests on all three pins. In each pin's sandbox use the packaged helper to generate known tiles and compare their digest/filename pairs. In a disposable source copy change an anchor in each original helper in turn and require an unknown-shape or failed-patch diagnostic. Step 3 supplies the separate destructive-write proofs.

2. **Port the RC3 login route.** Compare the promotion base with `git show 63278b6a -- pkgs/omarchy/user-migrations.nix pkgs/omarchy/user-migrations/1796124612.sh pkgs/omarchy/user-migrations/legacy-model-icons.sha256`. In `pkgs/omarchy/user-migrations.nix:19` and the `edited` dispatch starting at line 70, reuse its pre-redraw `iconGuard` and the `1796124612` arm. Use its script as the base for `pkgs/omarchy/user-migrations/1796124612.sh`. In `data/user-migrations.nix` reuse the promotion's `1796124612` row (`edge = "only"`, `decision = "ported"`, `run = "edited"`), tied to the source migration's presence. **If Claude lands the port, row, inventory or fixtures first, take those hunks as the common base.** Split ownership at those hunks, apply just the missing guards/tests and verify the combined tree. Keep other #2074 migrations, ledgers and dependency changes with their owner. If integration is deferred, exclude this ID from the RC3 run list until its guarded version and runner test land together.

   Before invoking the real `omarchy-theme-set-icons`, guard the destinations it can touch (applications, hicolor, current render directory and entries, revision and lock, public links and their fallback targets). The redraw itself can replace a dangling link or a literal fallback link whose referent is custom. Skip an unsafe redraw before it can write. Preserve the selected set, built-in/user source precedence and the writer's rule excluding links from git-cloned sets. Release the redraw's lock before reacquiring the same validated lock for conversion. Under that lock, re-read the selection, require its usable same-name source and safe rendered file, then verify the **legacy** tile's vendor/bytes, safe parent and unchanged identity. Require the same-name Original fallback to be an owned, single-link, nonempty regular file with verified generated bytes and safe ancestors. Revalidate the selection, source, render, tile and fallback before replacing the tile with the exact render link. A failed prerequisite preserves the regular tile.

   Reuse the port's byte comparison against the old generated desktop template, unique sibling, mode copy and final directory/file identity checks. Exclude foreign-owned, linked, special and multiply linked entries. Add exactly one `X-Omarchy-Titlebar-Icon=<icon>-logo` after `Icon=`. Keep custom entries and all other bytes. Never call the bulk launcher helper from this migration. **Verify** the packaged runner list and guarded script using steps 3–4, including selected set → Original, a missing fallback, and a tile swapped after hashing. Verify the older two pins have neither a list row nor an installed script for this ID.

3. **Prove each write boundary in the package fixture.** Extend the isolated harness in `tests/home-links-quattro.nix:21–100` to source `tests/fixtures/quattro-model-icons/check.sh` on each target pin. Import the model cases and exact legacy SVG from `63a99484:tests/fixtures/quattro-model-icons/{check.sh,legacy-model-local.svg}`. Reuse the existing reset/snapshot functions, the real theme writer and `flock`, plus the fixture's packaged Bash stubs and fakeroot ownership checks. Retain only #2085 cases when importing into a tree missing those files. On a tree already carrying them, extend the existing cases. Fail on a missing expected helper, migration or fixture. Require case output on every target pin so the harness's edge-skip branch cannot count as coverage.

   Run only inside a sandboxed Nix check. Allocate a fresh physical directory under the builder's temporary root per case. Set HOME, all XDG home/dirs variables including runtime, migration state, command stub directories and temp paths before any reset or invocation. Refuse an empty, linked or out-of-fixture mutable root **before** removing or populating it. All writable symlink destinations, absent targets, fake dotfiles, swap sources, lock sentinels and marker files live there. Use only immutable fixture derivations for store-link cases. Restrict PATH to fixture stubs and declared store commands, with the status stub ahead of the real client, and clear inherited session bus/display sockets. Invoke the packaged helper by absolute path. Run once with nondefault data/state roots and once with XDG defaults inside the fake HOME. Read-only source trees and test outputs are the only paths needed beyond these disposable homes.

   Start with two installed text recipes sharing a vendor plus non-text, installing, removing and invalid-recipe cases. In a separate case use an installed vendor with no packaged logo, verify the helper draws the default bytes under its exact name, refresh those bytes, then remove the last model and require cleanup. Verify RC3 removes the public link before its fallback. Compare both complete generated desktops with pin-specific expected bytes. Remove one recipe, then the last, then rerun. Check shared-icon retention and eligible cleanup, regular public files on RC3, active and stale selected links, exact fallback targets and target bytes. Return a nonzero status, malformed JSON and a wrong-shaped `.models` in turn. Compare before/after bytes, file type, mode, link count, literal targets and external-to-HOME fixture sentinels. Put an eligible sibling beside each protected candidate whenever operations can proceed independently.

   **Verify** with `home-links-quattro` on all pins and the negative controls below. Record the failing assertion for each individual mutation in its own scratch copy, then the passing assertion after restoration. A store permission error, an injection that never fired, a hung FIFO read or a different failure is insufficient.

4. **Exercise the login runner.** In `tests/user-migrations/run:793` beside `case_1847`, add an existing-user fixture with the three legacy bar markers already present and only the IDs under test pending. Use `setup` and `run_ids` (lines 29–55), the same isolation as step 3, a present fixture `omarchy-local-ai` and a deterministic `omarchy-models status --json`. Run `1794839007` and `1795277141` independently on **each** pin with both a protected icon and a known positive launcher change. Verify the actual helper ran, the files and sentinels match expectations and each completion marker appears. On older pins assert `1796124612` is absent. On guarded RC3 require exactly one list row, run it with an existing legacy desktop, eligible tile, selected source and genuine fallback. Assert the exact render link, one titlebar key, unchanged mode, fallback resolution under Original and completion marker. A second login preserves subsequent user edits. Exercise a protected skip alongside the eligible conversion. In a separate case a managed render path makes the whole safety guard skip. Require zero protected writes, no titlebar edit, and the success marker the runner already records for such a skip. **Verify** with `user-migrations` and `user-migrations-ledger` under Tests. Restore the upstream RC3 migration in the scratch runner and require a content/target failure even if the marker exists.

## Tests

Create independent disposable integration worktrees under `/mnt/data/vmtest/`. Use the tested packaging snapshot `0e959455` as the fallback base for RC2 and the guarded RC3 test. For the fallback RC3 tree start from that same snapshot, set only the Omarchy input URL, version and lock node to the values in `b11ad743`, and require the retained guarded `1796124612` row before running tests. Prefer the current #2084 promotion tree if it already combines the exact RC3 pin and guarded port. Use public Edge `c8f6730e` as the retained Quattro base. Apply the same #2085 hunks on each. The manager runs all builds and scratch mutations. Implementation handoffs edit only their assigned files and can run local static checks. Verify `jq -r '.nodes.omarchy.locked.rev' flake.lock` against the table, and that `nix eval --raw .#packages.x86_64-linux.omarchy.version` yields the corresponding release/edge label. A source-only override can produce a `dev-` version and skip pin-specific checks. Keep scratch pin and integration changes out of the deliverable. In each matched tree run under Bash with pipefail:

```bash
nix build --no-link -L .#packages.x86_64-linux.omarchy .#checks.x86_64-linux.bin-ledger
nix build --no-link -L .#checks.x86_64-linux.home-links-quattro
nix build --no-link -L .#checks.x86_64-linux.user-migrations .#checks.x86_64-linux.user-migrations-ledger
```

Use one mutation per disposable copy with the same fixture before and after. Inspect the actual packaged diff or hash to confirm the break landed. Each row below describes independent mutations, including each write site where the same check is used.

| Weaken one guard at a time | Fixture that must detect the change |
| --- | --- |
| Restore direct hicolor draw, then separately direct stale prune | Active and stale user SVGs with the generated rectangle and extra bytes survive. Eligible siblings create/refresh or disappear. Use `local` bytes under `qwen` to catch digest-only matching. |
| Restore RC3 fallback draw, forced public link, fallback prune, or public prune (four separate runs) | Active custom fallback survives refresh. Active public custom file survives linking. Stale custom fallback survives prune. Stale custom public file and selected-render link survive public prune. Check the genuine same-name fallback link is removed before its target. |
| Accept a canonicalized/foreign target, or drop target provenance | Exact, relative, different-vendor, dangling, selected, store and dotfile links resolve as seeded. Only the literal same-name helper link to generated bytes is eligible. A literal link to custom bytes survives. |
| Bypass store/ancestor checks before mkdir, draw, linking, cleanup or redraw | Store-linked parent with two missing components underneath remains untouched. In a separate case point a parent into a **writable** redirected fixture tree, then check its sentinel and directory inventory. Exercise public, fallback and current parents independently. |
| Skip lock validation (each lock), owned/regular/single-link checks, or safe staging | Link each lock to a populated writable sentinel, then use a dangling link. Hard-link a generated candidate, simulate a foreign owner on valid vendor bytes, seed a FIFO and place a linked predictable `.tmp` beside a target. Check types, owner, bytes and second hard-link name; bound FIFO cases with a timeout. |
| Drop absence/identity rechecks on publish, replacement or unlink | Inject a late arrival at an absent name, exchange the leaf after hashing with another regular inode, or swap a parent during staging. Require an injection marker, preserved replacement/redirected sentinels and no leftover staging. Repeat against both ends of the RC3 link. |
| Lose shared-use bookkeeping, bypass the status guard, or reverse RC3 prune order | Two recipes keep the vendor icon until the last removal, including a protected usable icon. Failed/invalid status preserves the prior snapshot. Restoring fallback-first prune leaves a dangling public name or attempts unlink after its proof vanished. |
| Weaken migration legacy digest/vendor, selection/source availability, rendered-file check, or fallback eligibility | Change just the rectangle, substitute another vendor's valid tile, remove the source or render between redraw and conversion, then test absent, empty, linked, custom and wrong-vendor fallbacks separately. Tile stays regular. With all prerequisites met it converts; selecting Original returns the exact fallback link and bytes. |
| Remove migration tile, directory or fallback identity recheck | Adapt the fixture's post-hash swap and lock stubs. Each injection records that it ran; assert the new tile/fallback or redirected tree survives. |
| Weaken desktop-template equality, mode preservation, or last identity check | A custom Exec, linked entry and post-inspection swap survive. A `0640` generated desktop gains exactly one key and remains `0640` across retries. |

## Rollback

Revert the #2085 helper patches and their packaging/ledger hunks together on the affected integration branch. Keep the guarded RC3 login port or defer its ID before reverting any guard it relies on. Preserve Claude's independent promotion changes. Reverting package code cannot recover overwritten artwork. Leave live icon directories, launchers, selection and migration markers alone.

## Deviations

The exact RC3 prepush reported an install phase of 124,313 bytes, above the 123,000-byte budget. Source the same icon packaging block from a generated script and move the bundled tree's existing explanation into `pkgs/AGENTS.md`. Keep the budget, installed files and patch selection.

Directory descriptors pin the inspected parent and the fixtures cover changes before the final identity check. A writer that ignores the locks can still swap a leaf between that check and the final filesystem operation.

## Evidence

Draft inspection verified the three upstream helper hashes and the vendor digest inventory above. Implementation builds, mutation failures and runner results belong here after plan approval.

- 1: `python3 -I /mnt/data/vmtest/codex-next-wave-checks.MjaKbP/2085-smoke.py` → selected and applied each exact-context patch to disposable copies of all three pins. Preserved a custom public Qwen tile across create, refresh and prune. Generated and later cleaned a logo-less vendor, including its exact RC3 fallback link. The sandboxed package and full fixture still need to run.
- 1 red: `python3 -I /mnt/data/vmtest/codex-next-wave-checks.MjaKbP/2085-smoke-break.py` → bypassing only generated-content authorization caused the isolated Qwen sentinel assertion to fail. The restored helper passed all three pins.
- 2: `python3 -I /mnt/data/vmtest/codex-next-wave-checks.MjaKbP/2085-migration-smoke.py` → the isolated RC3 script and theme writer converted an eligible tile, resolved its fallback under Original, and preserved a custom fallback and a managed render path. The fixture separates the positive round trip from deliberately wrong-vendor fallbacks.
- 2 red: `python3 -I /mnt/data/vmtest/codex-next-wave-checks.MjaKbP/2085-migration-break.py` → bypassing the verified fallback caused the legacy tile preservation assertion to fail. The restored script passed.
- 3: `python3 -I /mnt/data/vmtest/codex-next-wave-checks.MjaKbP/2085-inventory-smoke.py` → the guarded helper generated 50 vendor tiles on each of the three pins and every vendor/digest pair matched the inventory. Shipped assets the upstream drawer cannot render kept the default icon.
- 3 red: `python3 -I /mnt/data/vmtest/codex-next-wave-checks.MjaKbP/2085-inventory-break.py` → removing the expected local digest failed the generated tile's inventory assertion on RC2.
- 3: `nix eval --no-write-lock-file --raw .#checks.x86_64-linux.home-links-quattro.buildCommand` → RC2 `89386f6b` and Quattro `f7301b2f` select the direct helper fixture. RC3 `4573a2e7` selects the fallback helper and includes the migration fixture.
- 3: `nix build --no-link -L .#checks.x86_64-linux.home-links-quattro` → passed in both XDG layouts on RC2 `d4016cb1`, RC3 `1d4694b2`, and Quattro `595e3863`. The arrival and parent race hooks inject during inspection of the staging inode, after the Python helper creates it.
- 3 red: `nix build --no-link -L .#checks.x86_64-linux.home-links-quattro` → the old fixture hook failed with `injection missed arrival` on all three pins. The rerun used the corrected hook and required every swap marker.

## Review triage

- agy-plan r1: not obtained (timed_out)
- claude-plan r1: 5 findings
- claude-plan r1 F1 [blocker] The generator’s fallback output for a vendor with no logo would never refresh or prune => fixed (vendor-scoped exact fallback draw and positive cleanup fixture in steps 1 and 3)
- claude-plan r1 F2 [blocker] The RC3 base must contain the guarded port and official pin => fixed (Tests names immutable bases and exact pin replacement)
- claude-plan r1 F3 Make the manager responsible for builds and mutations => fixed (Tests)
- claude-plan r1 F4 Assert the runner marker on a conservative whole-migration skip => fixed (step 4 and runner inspection)
- claude-plan r1 F5 The old model port checked the digest independently of the vendor => fixed (retain vendor-plus-digest comparison and wrong-vendor red probe)
- claude-diff r1: 6 findings
- claude-diff r1 F1 [blocker] Later pins with the same helper shape would skip the fixture => fixed (select the fixture by the upstream write sites and use pinned hashes for identity)
- claude-diff r1 F2 [blocker] An older Edge pin without the helper would fail packaging => fixed (select a patch only when the helper ships)
- claude-diff r1 F3 [blocker] The digest fixture could miss upstream vendor asset changes => fixed (run the helper for every shipped logo and verify each generated vendor tile)
- claude-diff r1 F4 Earlier callers can record completion on a protective skip => rejected: model setup returns the provider command's status independently of launcher generation. The old migrations run a best-effort launcher refresh. A protected path is an intentional skip and retrying it at every login would not resolve that ownership boundary.
- claude-diff r1 F5 An uncooperative writer can still race the final leaf check and syscall => fixed (record the residual race under Deviations)
- claude-diff r1 F6 The migration row cites the integration issue => fixed (cite #2085)
