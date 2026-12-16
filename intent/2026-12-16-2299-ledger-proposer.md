---
status: approved
issue: 2299
author: x
---

# Intent: a carry reviews proposed ledger rows, and edge's merge of main stops conflicting on derived numbers

## Problem

Every upstream move (a bump on `main`, a carry on `edge`) has to classify each
new upstream item in hand-kept ledgers: `data/bin-ledger.nix`,
`data/user-migrations.nix`, `data/user-migration-commands.nix`,
`data/etc-overlay.nix`, `data/menu-actions.nix`, `data/skill-parity.nix`.
The checks name what is unclassified, and then someone writes each row by
hand, copying the shape of the rows around it.

That is where edge stalls most. `user-migrations-ledger` held edge in 10 of
the 14 "Omarchy quattro is held back" issues in the month to 2026-12-16.
`data/bin-ledger.nix` changed in 46 commits and `data/user-migrations.nix` in
31. Most rows for a new item follow from facts a script can read: the item's
path, whether the source tree has it on each pin, what a migration touches.

Separately, 10 of 24 edge failures were merge conflicts when edge merged
`main`. They were on derived numbers (the README and manual counts
`readme-counts.sh` writes) and on files each branch adapts (`tests/`, `docs/`,
`data/`, once a `plan/` file). #1877 already regenerates the README counts
during that merge; the manual pages' counts are not.

## Proposed outcome

- **O1.** For user migrations, a command proposes a row for each migration the
  ledger check names as unclassified: its id, the `edge` gate when only one
  pin has it, and a draft `decision` and `reason` from what the migration
  touches. A person reviews and edits the proposal; nothing is committed
  unreviewed.
- **O2.** The same command covers `bin-ledger` for new commands (the
  `upstreamFile` gate and the hazards the check reports), so a carry's two
  largest ledgers start from proposals.
- **O3.** Edge's merge of `main` regenerates every count `readme-counts.sh`
  derives, in the manual pages as well as the README, so a count can no
  longer stop the merge.
- **O4.** Each part has a check that fails when it is broken: the proposer
  against fixture migrations and commands, the merge step against a fixture
  conflict on a manual count.

## Affected users and systems

- `.github/scripts/` (a new proposer, `readme-counts.sh`), `omarchy-edge.yml`'s
  merge step, and the ledger checks' messages, which would point at the
  proposer.
- Whoever does a carry or a bump: the owner and agent sessions.

## Constraints

- A ledger row is a decision. The proposer drafts; it never classifies an
  item as safe on its own, and the checks keep failing both ways (§4).
- `omarchy-edge.yml` is a CI gate: the owner merges that part.
- Rows differ by pin (§8): proposals use `upstreamFile`/`upstreamMissing` from
  the source tree, never `is-quattro` alone.

## Open questions

None for the owner. Whether the other four ledgers get proposals too is left
to a later task, once these two show what a proposal saves.
