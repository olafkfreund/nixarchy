---
status: approved
issue: 2299
intent: intent/2026-12-16-2299-ledger-proposer.md
---

# Spec: a carry reviews proposed ledger rows, and edge's merge of main stops conflicting on derived numbers

## Design

The premise check changed the shape of this task. **`bin-ledger` already has a
proposer.** `.github/scripts/check-bin-ledger.py --seed` (lines 426-443) prints
a skeleton row for every unclassified command, with the derived class and the
`allow` groups filled in and `reason = "FIXME"`, which the check rejects (lines
347-350). So a seeded ledger cannot pass unreviewed. Its failure message already
names it (line 309). What it lacks is a way to run it without assembling four
store paths by hand, and the pin gate §8 now requires. `user-migrations-ledger`
has no proposer at all. So the work is: one new proposer inside the
migrations check, two small changes to the bin seed, and the merge-step
change. No new flake app, and no second copy of either check's triage logic.

### 1. User migrations: the check prints the rows it wants (O1)

`tests/user-migrations-ledger.nix` already computes the missing ids. It prints
them at lines 145-149: "migrations that touch user files with no row in
data/user-migrations.nix". In that branch, before `status=1`, it also prints
one paste-ready row per missing id:

```nix
  "1797260000" = {
    decision = "FIXME"; # ported | partial | not-needed | declined
    reason = "FIXME";
    # touches: line 4: cp ~/.config/hypr/... ; line 9: omarchy-restart-waybar
    # runs: omarchy-theme-refresh (data/user-migration-commands.nix: follow = true)
    # like 1795000000 (also runs omarchy-theme-refresh): ported/upstream -- refresh active themes (#1674)
    # pin: on an edge carry, add edge = "only" if main's tag has no migrations/1797260000.sh
  };
```

- `decision = "FIXME"` is not one of the four the check accepts (lines
  161-168), so a pasted proposal fails until a person decides. **The proposer
  never writes a decision.** The draft judgement (O1's "draft decision") lives
  only in the `# like` comment, which cites an earlier row a person decided.
- `# touches:` is the migration's lines that matched the triage grep (line 21's
  pattern), at most five, each cut to 100 characters.
- `# runs:` is every `omarchy-*` command the migration calls that has a row in
  `data/user-migration-commands.nix`, with its `follow` value.
- `# like`: for each such command, an already decided id whose migration calls
  the same command, with its decision, run and reason. This is the comparison a
  person makes by hand today. At most two per row.
- `# pin`: the check sees one source tree, so it cannot tell whether main's tag
  has the migration. It says what to check instead of guessing (§8: is-quattro
  cannot tell the tag from edge's pin).

The same goes for `data/user-migration-commands.nix` (lines 120-124): a missing
command gets a row with `follow = "FIXME";` (not a boolean, so the check at
lines 100-106 rejects it), `reason = "FIXME";`, and the command's own matching
lines as `# touches:`.

The rows go to stdout under a header, "Proposed rows (every decision is
FIXME: read the migration, decide, then paste):". The failure itself stays on
stderr and is unchanged, so nothing that reads the failure lines breaks.

### 2. Bin ledger: seed rows that hold on both pins, and reachable from the failure (O2)

- `seed()` (line 426) adds `upstreamFile = "bin/<name>";` to a row when
  `bin/<name>` exists in `--upstream`. That is the gate `data/bin-ledger.nix`
  rows use so a row applies only where upstream ships the command (§8, #2226),
  so a seeded row is right on both pins by construction. A command that exists
  only in `nix-bin` gets no gate.
- When the default check fails with any "has no row" finding, it also prints
  the `--seed` output for exactly those names, under the same header as above.
  Nobody has to work out the four paths `tests/bin-ledger.nix` passes (lines
  38-43). `--seed` alone keeps working as it does.
- The behaviour scan's hazards are already in the seed (`allow`, line 435), so
  O2's "the hazards the check reports" needs no change.

### 3. Edge's merge resolves conflicts that are only numbers (O3)

Today the merge step (`.github/workflows/omarchy-edge.yml` lines 213-229)
recovers only when the sole conflicting file is `README.md`. Then it takes
edge's side of every conflicting hunk (`git merge-file --ours`), and
`readme-counts.sh --fix` rewrites the counts later (line 585). The manual pages
that `readme-counts.sh` also writes (`docs/index.md`, `docs/llms.txt`,
`docs/manual/ai.md`, `getting-started.md`, `the-iso.md`, `other-packages.md`:
the `readme=` lines 349-473) fall through to `merge-conflict`.

A new `.github/scripts/merge-counts.py <file>...` replaces the README special
case:

- **Which files.** Every path named by a `readme="$root/…"` line in
  `readme-counts.sh`, read from that file at run time. There is no second list
  to drift (§4: a hand list fails open). The step calls the script only when
  every conflicting path is in that set; any other path still fails as today.
- **Which hunks.** For each file, run `git merge-file -p` on stages 1, 2 and 3.
  In every conflict block, normalise both sides by replacing plain counts (a digit run
  standing alone as a word, not part of a version, date or identifier such as
  `nixos-26.05`) and the number words `readme-counts.sh` can spell with `N`;
  a block whose difference touches a version, date or identifier refuses.
  (Narrowed after the plan review: normalising every digit run would have
  resolved a channel version to edge's side.) A plain count that
  `readme-counts.sh` does not own still resolves to edge's side: accepted,
  since the stricter match needs a built Omarchy tree in the merge step. If the two sides match
  after that, the conflict is only a count, so take edge's side. If any block
  differs in anything else, refuse and name the file and the first differing
  line. The step then fails with `merge-conflict` as today, so a prose change
  from main is never silently dropped.
- Then `git add` and commit, and the existing `readme-counts.sh --fix` at line
  585 writes the right numbers for edge's pin.

That is stricter than today's README branch, which takes edge's side even of a
prose conflict (#1874 accepted that). See the owner question below.

### 4. Checks (O4)

- **`checks.user-migrations-ledger-propose`**: the same file imported with a
  fixture. `tests/user-migrations-ledger.nix` gains `ledgerFile ?
  ../data/user-migrations.nix` and `commandsFile ?
  ../data/user-migration-commands.nix` (plain function arguments, not a module,
  so the default is fine). It also gains `expectFail ? false`: under
  `expectFail`, the build succeeds only if the check fails and its stdout holds
  the proposal. The fixture source has two migrations: one decided in the
  fixture ledger, and one new that calls the same command. It asserts the
  proposal names the new id, says `decision = "FIXME"`, and cites the decided id
  in `# like`. Then the fixture ledger plus the pasted proposal must still fail
  on `decision is not ported…`, which proves a proposal cannot pass unread.
- **`check-bin-ledger.py` selftest** (stdlib, the way `ci-stats.py selftest`
  works): a temporary upstream, shipped and nix-bin tree with one patched
  command that has no row. Default mode exits non-zero and prints a seed row
  with `upstreamFile = "bin/<name>"`. A `nix-bin`-only command's seed row has
  no `upstreamFile`.
- **`checks.merge-counts`**: a throwaway git repository under `$TMPDIR` with a
  `readme-counts.sh` stub naming `docs/a.md`. Three cases: a count-only
  conflict resolves to edge's side; a prose conflict refuses with the line; a
  conflict in a file outside the set is not touched.

## Alternatives rejected

- **A separate `propose-ledger-rows` script or flake app.** It would need the
  triage grep and command scan copied from the check, and the copies drift.
  The check already knows exactly what is missing.
- **Writing a draft `decision` (for example `not-needed` for anything calling
  `omarchy-mise-install`).** It would be a classification nobody made, and it
  passes the check once pasted. The intent forbids it.
- **Proposals for the other four ledgers** (`etc-overlay`, `menu-actions`,
  `skill-parity`, `user-migration-commands` beyond item 1). The intent leaves
  them to a later task.
- **Restoring the manual pages wholesale from edge before merging.** #1874
  showed that drops a carry's own rows.
- **Running `readme-counts.sh --fix` inside the merge to settle conflicts.** It
  rewrites numbers in a file that still has conflict markers, and `--check`
  refuses on markers. Taking edge's count and letting line 585 fix it is the
  order that already works for README.

## Risks

- **The `# like` hint can mislead**: the same command can be used two ways.
  It cites a row; it never fills the decision, and FIXME keeps the check red
  until a person writes one.
- **A count change inside a sentence that also changed** (main rewords the
  sentence and moves the number) is a prose conflict and still stops the
  merge. That is deliberate, and it is rare by the month's record (10 of 24
  failures were counts).
- **`merge-counts.py` runs inside `omarchy-edge.yml`**, a CI gate: the owner
  merges that part (§11).
- **Fixture checks must be able to fail** (§1). Each one has a red: remove the
  proposal print, the `upstreamFile` line, and the prose refusal in turn, and
  the matching check fails with its own message.

## Verification

- O1: `checks.user-migrations-ledger-propose` builds green. Red with the
  proposal print removed: it fails, saying no proposal was printed for the
  fixture id. The real `checks.user-migrations-ledger` stays green on both
  pins.
- O2: the `check-bin-ledger.py` selftest (inside `checks.bin-ledger`'s build or
  its own cheap check) is green. Red with the `upstreamFile` line removed from
  `seed()`. `checks.bin-ledger` stays green on both pins.
- O3: `checks.merge-counts` is green; red with the normalisation removed (the
  count case then refuses). Post-merge: the next edge run whose merge of main
  touches a manual count passes `prepare`.
- O4: the three checks above are registered under `checks`, and
  `generated-checks.sh` lists them, so CI runs them (§4).

## Owner questions

- **README too?** Apply the stricter rule, only number-only hunks, to
  README.md as well, replacing today's take-edge's-side-of-anything branch.
  Recommended: yes. Today a prose change from main in a conflicting README hunk
  is dropped on edge without a word.

## Owner decisions (2026-12-16)

- README conflicts in edge's merge are also resolved only when the hunk differs in numbers alone; a hunk with prose stops the merge.
