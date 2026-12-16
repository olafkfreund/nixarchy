---
status: approved
issue: 2299
spec: spec/2026-12-16-2299-ledger-proposer.md
tiers:
  1: "standard — new logic (row assembly, command lookup, a `# like` search) inside an existing check's shell; its regression check is step 2's fixture check"
  2: "standard — a fixture check with an expectFail mode, new logic; proven red by removing step 1's print"
  3: "standard — a new branch in check-bin-ledger.py's seed() and its default-mode failure path, with a stdlib selftest"
  4: "standard — a new script, merge-counts.py, with its own fixture check (step 5)"
  5: "standard — a fixture check in a throwaway git repository; three cases, each proven red"
  6: "heavy — changes the merge step of .github/workflows/omarchy-edge.yml, a CI gate (§11); the owner merges it"
  7: "light — documentation, one paragraph per new check, with existing checks (contribute-skill, readme-counts)"
reviewers:
  - "codex (plan) — agent-team plan review; one heavy step (the omarchy-edge.yml merge step) and five standard"
  - "codex (diff) — agent-team diff review by a fresh run, given only this plan, git diff and the reviewer contract"
files:
  - plan/2026-12-16-2299-ledger-proposer.md
  - tests/user-migrations-ledger.nix          # proposal print; ledgerFile/commandsFile/expectFail arguments
  - tests/fixtures/user-migrations-propose/   # fixture source tree, ledger and commands file (new)
  - .github/scripts/check-bin-ledger.py       # seed() upstreamFile; seed on failure; selftest
  - tests/bin-ledger.nix                      # runs the selftest
  - .github/scripts/merge-counts.py           # new
  - .github/scripts/edge-merge-main.sh        # new: the merge block the workflow and the check both run
  - tests/merge-counts.nix                    # new
  - .github/workflows/omarchy-edge.yml        # merge step, lines 213-229
  - flake.nix                                 # register the two new checks
  - tests/AGENTS.md                           # one paragraph per new check, where check writers look
dependencies: []
---

# Plan: a carry reviews proposed ledger rows, and edge's merge of main stops conflicting on derived numbers

The approved decisions, carried over from the spec:

- **No new proposer script or flake app.** `bin-ledger` already has one:
  `.github/scripts/check-bin-ledger.py --seed` (`seed()` at line 426) prints a
  skeleton row per unclassified command with the derived class and `allow`
  groups filled in and `reason = "FIXME"`, which the check rejects (lines
  347-350). The work is a proposer *inside* the migrations check, two small
  changes to the bin seed, and the merge step. No second copy of either check's
  triage logic.
- **The proposer never decides.** Every proposed row carries
  `decision = "FIXME"` (migrations) or `follow = "FIXME"` (commands), which the
  checks reject, so a pasted proposal fails until a person decides. The only
  draft judgement is a `# like` comment citing an earlier row a person decided.
- **Proposed migration row shape** (printed on stdout, under the header
  `Proposed rows (every decision is FIXME: read the migration, decide, then paste):`;
  the failure lines on stderr stay byte-for-byte as today, so nothing that
  reads them breaks):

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

  - `# touches:` the migration's lines that matched the triage grep, at most
    five, each cut to 100 characters.
  - `# runs:` every `omarchy-*` command the migration calls that has a row in
    `data/user-migration-commands.nix`, with its `follow` value.
  - `# like`: per such command, an already decided id whose migration calls the
    same command, with its decision, run and reason. At most two per row.
  - `# pin`: the check sees one source tree, so it says what to check rather
    than guessing (§8: `is-quattro` cannot tell main's tag from edge's pin).
- **Proposed command row** for a missing command in
  `data/user-migration-commands.nix`: `follow = "FIXME";` (not a boolean, so
  the check rejects it), `reason = "FIXME";`, and the command's own matching
  lines as `# touches:`.
- **Bin seed holds on both pins.** `seed()` adds `upstreamFile = "bin/<name>";`
  when `bin/<name>` exists in `--upstream` (the §8 gate, #2226); a command only
  in `nix-bin` gets no gate. When the default check fails with any "has no row"
  finding, it also prints the `--seed` output for exactly those names under the
  same header, so nobody assembles the four store paths by hand. `--seed` alone
  keeps working.
- **Edge's merge resolves conflicts that are only numbers.** A new
  `.github/scripts/merge-counts.py <file>...` replaces the README-only branch
  in `omarchy-edge.yml` (lines 213-229):
  - **Which files:** every path named by a `readme="$root/…"` line in
    `readme-counts.sh`, read at run time; no second list (§4). The step calls
    the script only when *every* conflicting path is in that set; any other
    path still fails with `merge-conflict` as today.
  - **Which hunks:** per file, `git merge-file -p <ours> <base> <theirs>`,
    the operand order git documents (`git merge-file -h`: file1, orig,
    file2), written from stages **2, 1, 3** in that order — the same order
    the workflow uses today (`omarchy-edge.yml:220`). Its exit status is the
    number of conflicts (positive is expected, negative is an error), so it
    is run without `check=True` and a negative status fails. Non-conflicting
    edits from either side stay as git merged them; only conflict blocks are
    decided. In each conflict block, normalise both sides by replacing
    **plain counts** with `N`: a digit run that touches no `.`, `-`, `:`,
    `/`, `_` or letter on either side, and the number words
    `readme-counts.sh` can spell (its `word_for` table, matched as whole
    words). A version, date or identifier such as `nixos-26.05`, `v4.6.1` or
    `2026-12-16` is not a count, so a block that differs in one is refused.
    Equal after normalising: take edge's side (stage 2) for that block. Any
    block that differs in anything else: refuse, naming the file and the
    first differing line; the step fails with `merge-conflict`, so a prose
    or version change from main is never dropped.
  - **Known limit:** a plain integer that `readme-counts.sh` does not own
    (say "128 threads") and that both sides changed would still resolve to
    edge's side. Restricting to the exact numbers its `quantity` patterns
    match needs the Omarchy tree those patterns are evaluated against, which
    the merge step does not build; that stronger rule is raised with the
    owner rather than built here.
  - Then `git add` and commit; the counts are rewritten for edge's pin later by
    `edge-build.sh` (line 57, `readme-counts.sh --fix`) and in `main-pin` at
    `omarchy-edge.yml` line 585.
  - **README too (owner, 2026-12-16):** README.md follows the same
    numbers-only rule. Today's branch, which takes edge's side of any README
    hunk including prose (#1874), is removed.
- **Rejected:** a separate proposer app (drifting copies); writing a draft
  `decision` (a classification nobody made); proposals for the other four
  ledgers (a later task); restoring manual pages wholesale (#1874 dropped a
  carry's rows); running `readme-counts.sh --fix` inside the merge (it refuses
  on conflict markers).

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the migrations check proposes a row for each unclassified migration and command, never a decision | `checks.user-migrations-ledger-propose` green; red with the proposal print removed; `checks.user-migrations-ledger` green on both pins | pre-merge |
| O2 the bin ledger's seed rows carry the upstreamFile gate and print on failure | the `check-bin-ledger.py selftest` inside `checks.bin-ledger` green; red with the `upstreamFile` line removed; `checks.bin-ledger` green on both pins | pre-merge |
| O3 edge's merge of main resolves conflicts that differ only in derived numbers, README included | `checks.merge-counts` green, red with the normalisation removed; then the next edge run whose merge touches a count passes `prepare` | post-merge |
| O4 each part has a check that can fail | the three checks registered in `flake.nix` and listed by `.github/scripts/generated-checks.sh generated` | pre-merge |

## Steps

1. `tests/user-migrations-ledger.nix:120-124,145-149`: in the "no row" branches
   (commands at 120-124, migrations at 145-149), before `status=1`, print the
   proposed rows described above to stdout under the header. Build the
   `# touches` lines from the triage grep already used at line 21; `# runs`
   from the command table; `# like` by searching decided rows whose migrations
   call the same command (at most two). Add function arguments
   `ledgerFile ? ../data/user-migrations.nix` and
   `commandsFile ? ../data/user-migration-commands.nix` (plain function
   arguments, not a module, so `?` defaults are fine) and use them where the
   two data files are read today. (`expectFail` arrives in step 2, its first
   user, so no step leaves an unused argument for deadnix.)
   → verify by
   `flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.user-migrations-ledger --print-build-logs`
   (green, output unchanged when nothing is missing).
   Deps: none
   Traps: §5 a heredoc inside a `''` string reindents the file under nixfmt —
   print with `printf '%s\n'`; `''${` escapes interpolation and `\$` is a
   literal backslash; the nixpkgs-fmt hook rewrites `.nix` files, so run
   `nix fmt` and read `git diff --stat`; `set -e` does not reach into `$(...)`
   (write `x=$(cmd) || exit`); stderr lines must stay identical.
   Skills: nix-language

2. `tests/fixtures/user-migrations-propose/` (new) and `flake.nix` (beside
   `user-migrations-ledger`, line 2694): add the `expectFail ? false`
   argument to `tests/user-migrations-ledger.nix`, then a fixture source tree
   with three migrations: one decided in a fixture ledger; one new that calls
   the same (known) command; and one decided migration outside the direct
   triage set (line 53 skips direct hits when collecting commands) that calls
   a command with **no** row in the fixture commands file. Register
   `checks.user-migrations-ledger-propose` importing
   `tests/user-migrations-ledger.nix` with the fixture files and
   `expectFail = true`. Under `expectFail` the build succeeds only if the check
   fails and stdout holds (a) a migration proposal naming the new id,
   `decision = "FIXME"`, and the decided id in `# like`; (b) a command
   proposal naming the missing command, `follow = "FIXME"`, and that
   migration's matching source line in `# touches:`. Two more cases: the
   fixture ledger plus the pasted migration proposal must still fail on
   `decision is not ported…`; the fixture commands file plus the pasted
   command proposal must fail on `follow must be boolean and reason
   non-empty` (line 102).
   → verify by
   `flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.user-migrations-ledger-propose --print-build-logs`
   green; red 1: remove step 1's migration print, `git diff` shows it gone,
   rebuild fails saying no migration proposal was printed; red 2: remove the
   command print at lines 120-124, rebuild fails naming the missing command
   proposal; restore each with `git checkout HEAD -- tests/user-migrations-ledger.nix`.
   Deps: 1
   Traps: §5 `git add` the new fixture files before evaluating (a flake sees
   only tracked files); §1 prove the break landed (`git diff`), and read the
   failure's own message, not only the status; `git checkout --` restores the
   index, use `git checkout HEAD --`.
   Skills: nix-language

3. `.github/scripts/check-bin-ledger.py:426-443` and the default-mode failure
   path (line 309), plus `tests/bin-ledger.nix`: `seed()` adds
   `upstreamFile = "bin/<name>";` when `bin/<name>` exists under `--upstream`;
   on a default-mode failure with any "has no row" finding, print the seed rows
   for exactly those names under the header. Add a stdlib `selftest`
   subcommand (the way `ci-stats.py selftest` works): a temporary upstream,
   shipped and nix-bin tree with one patched command lacking a row, plus
   `MIN_ROWS` (20, line 52) valid unrelated rows so the empty-ledger refusal
   at line 285 cannot end the run first → default mode exits non-zero, its
   findings include the missing command's own "has no row" line (asserted
   by text), and it prints a seed row for that name with the gate; a
   nix-bin-only command's seed has no `upstreamFile`. `tests/bin-ledger.nix` runs
   `python3 -I check-bin-ledger.py selftest` before the real check.
   → verify by
   `flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.bin-ledger --print-build-logs`
   green, on quattro and in the main-pin scratch tree; red: delete the
   `upstreamFile` line, confirm with `git diff`, the selftest fails naming it.
   Deps: none
   Traps: §8 rows differ by pin — the gate comes from the source tree, never
   `is-quattro`; run the main-pin tree (copy both pin lines from
   `origin/main`'s `flake.nix`, `nix flake update omarchy`); python runs as
   `python3 -I`.
   Skills: none

4. `.github/scripts/merge-counts.py` (new): `merge-counts.py <file>...`, run
   inside a merge with conflicts. Reads the file set from
   `readme-counts.sh`'s `readme="$root/…"` lines and its number words from its
   `word_for` table; exits 2 if any argument is outside the set; per file
   writes stages `:2:`, `:1:`, `:3:` to temp files and runs
   `git merge-file -p <stage2> <stage1> <stage3>` (that order); a negative
   exit status is an error (exit 3), zero or positive is the conflict count;
   resolves plain-count blocks (the rule above) to stage 2, refuses any other
   block naming the file and first differing line (exit 1), writes the file
   and `git add`s it. Also `.github/scripts/edge-merge-main.sh` (new): the
   whole merge block moved out of the workflow — `git merge`, list unmerged
   paths into an array, call `merge-counts.py` when every path is in the set,
   commit, and print the unresolved paths otherwise — so the check can run
   the code the workflow runs.
   → verify by step 5's check.
   Deps: none
   Traps: §4 a hand list fails open — derive the set and the words, never
   copy them; a format widened later must be re-read by its callers; capture
   command output before splitting (`out=$(cmd) || die` in shell); do not use
   `check=True` on `merge-file`, whose positive status is a count.
   Skills: none

5. `tests/merge-counts.nix` (new) and `flake.nix`: `checks.merge-counts`, a
   `runCommand` that builds a throwaway git repository under `$TMPDIR` with a
   `readme-counts.sh` stub naming `docs/a.md` and `README.md`. Every case runs
   `edge-merge-main.sh` (the workflow's own code) against a real `git merge`
   of a "main" branch into an "edge" branch:
   1. a count-only conflict in `docs/a.md`, **plus a non-conflicting edit
      from main elsewhere in the same file**: the merge commits, and the
      resolved file equals an expected file byte for byte (edge's count in
      the conflict, main's edit kept) — a resolver that overwrites the file
      with stage 2 fails here;
   2. a prose conflict in `docs/a.md`: refused, naming the line, nothing
      committed;
   3. a conflict in a file outside the set: refused with exit 2, the file
      left untouched;
   4. a README prose conflict: refused (the owner's decision);
   5. a README conflict on a channel version (`nixos-26.05` vs
      `nixos-26.11`) beside a count conflict on the same page: refused,
      naming the version line.
   The check also asserts that `omarchy-edge.yml` calls
   `edge-merge-main.sh` and no longer contains `git show :2:README.md`.
   → verify by
   `flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.merge-counts --print-build-logs`
   green; red 1: remove the normalisation in `merge-counts.py`, `git diff`
   confirms, case 1 now refuses and the check says so; red 2: make the
   prose branch take stage 2 instead of refusing, cases 2 and 4 fail; red 3:
   swap the operands to stages 1, 2, 3, case 1's byte comparison fails;
   restore each with `git checkout HEAD --`.
   Deps: 4
   Traps: §4/§5 the check must not write into the caller's state — set
   `HOME`, `GIT_CONFIG_GLOBAL=/dev/null` and a committer identity inside the
   build; §5 no heredoc in the `''` string; `git add` new files before
   evaluating.
   Skills: nix-language

6. `.github/workflows/omarchy-edge.yml:213-229`: replace the README-only
   branch with a call to `.github/scripts/edge-merge-main.sh`, whose output
   (the unresolved paths, empty when the merge committed) sets `files`, so
   the step reports `merge-conflict` exactly as today when anything is left.
   Update the comment above it (one to three lines: numbers-only, README
   included, #2299).
   → verify by `nix run nixpkgs#actionlint -- .github/workflows/omarchy-edge.yml`
   clean, and `checks.merge-counts` green (it runs the script and asserts the
   workflow calls it); red: restore the old README-only block in the
   workflow, `git diff` confirms, `checks.merge-counts` fails on the
   workflow assertion.
   Deps: 4, 5
   Traps: §11 a CI-gate change — the owner merges it; §4 an empty list must
   not read as "all resolved" (check the script's exit status, not its
   output); `"$files"` today ends with a space (`tr '\n' ' '`), so split it
   into an array rather than comparing strings; do not dispatch edge while a
   run is in flight (§8).
   Skills: ci-cd-pipelines

7. `tests/AGENTS.md`: one short paragraph each for
   `user-migrations-ledger-propose` and `merge-counts` (what they prove, how
   they fail), placed in the existing ledger section.
   → verify by `flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.contribute-skill`
   green, and `grep -c 'user-migrations-ledger-propose' tests/AGENTS.md` and
   `grep -c 'merge-counts' tests/AGENTS.md` each print at least 1 (each is 0
   before this step). `tests/AGENTS.md` is not a counted file, so
   `readme-counts.sh` (which needs a built Omarchy tree at `result`) is not
   run here.
   Deps: 2, 5
   Traps: if #2302's register split has merged first, the paragraph goes where
   that split put the ledger checks and stays inside the 22,000-byte cap.
   Skills: none

## Post-merge

1. The next edge run whose merge of `main` conflicts on a count: confirm
   `prepare` passes (`gh run view <id> --json jobs`), and that in the merge
   commit each counted file's conflicting lines are edge's while main's other
   edits to that file are present (`git diff <merge>^2 <merge> -- <file>`
   shows only count lines).
2. The next carry that adds a migration: confirm the failing check printed a
   proposal, and note in that PR whether the `# like` hint was right.

## Tests

- Cheap tier, one at a time under the lock: `user-migrations-ledger`,
  `user-migrations-ledger-propose`, `bin-ledger`, `merge-counts`,
  `contribute-skill`, `options-shards`, plus every target
  `.github/scripts/generated-checks.sh generated` prints that this change
  reaches.
- `nix fmt -- --ci`, `nix run nixpkgs#statix -- check .`,
  `nix run nixpkgs#deadnix -- --fail .`, `checks.grep-q-pipefail`.
- The ledger checks again in the main-pin scratch tree (§8).

## Rollback

Revert the merge commit. Each part is independent: steps 1-2 only add output
and a check; step 3 only adds a gate line and output; steps 4-6 restore the
README-only branch when reverted.

## Deviations

- Step 2: the command proposal's `# touches:` holds the command's own matching lines, as the
  decisions say; the calling migration's line is in a `# called by <id> line <n>:` comment.
  Step 2's text put the migration's line in `# touches:`.
- Step 2: the fixture has four migrations, not three, and its ledger carries `predates = [ ]`.
  The check refuses an empty triage grep and reads `.predates[]`, so it needs one direct hit
  (`1000000000`) and the key. `1000000003` is also reported as an extra row, because its
  command has no row; the assertions name the lines they test, so that noise is harmless.
- Step 2: `expectFail` runs the check body as a subshell function `check`, with the two ledger
  paths in `ledger_json`/`commands_json`, so the fixture run calls it three times; each pasted
  proposal is evaluated with `nix-instantiate --eval --strict --json` in the sandbox, as
  `tests/explain.nix` does.
- Step 3: the bin seed header reads `every reason is FIXME: read the command, decide, then
  paste`, because a bin row has a reason and no decision.
- Steps 1-3 "both pins": this branch is cut from `main`, so the tree already builds under
  main's tag (v4.6.1). The second pin is edge's quattro (`edge-20261216-02e7623`): a scratch
  worktree of `origin/edge`, whose copies of the three ledger files equal `HEAD`'s, with this
  branch's three files copied in.
- Step 4: `git merge-file`'s negative status reaches Python as an exit status above 127, so
  exit 3 is taken on that.

## Evidence

- F1: before the fix, `git ls-tree origin/edge origin/edge-candidate .github/scripts/` → 0 helpers, so line 215's `.github/scripts/edge-merge-main.sh` did not exist after `git switch -C candidate`; fixed, `nix build …merge-counts` (`wxr3vzvc…`) → `merge-counts: 8 cases hold`
- F1 red: the committed workflow restored (`git diff --stat`: 1 insertion, 8 deletions) → `merge-counts: omarchy-edge.yml has no helper bootstrap from GITHUB_SHA`
- F2: before the fix, a `git` stub killing `merge-file` (`kill -9 $$`) → `rc=0 merged=yes bytes=0`: an empty `docs/a.md` committed; fixed → case 7 refused, `8 cases hold`
- F2 red: `merged.returncode < 0 or` removed (1 insertion, 1 deletion) → `merge-counts: signal: expected a refusal, got exit 0`
- F3: before the fix, main `Press N to start.` against edge `Press 3 to start.` → `rc=0 merged=yes file=Press 3 to start.`; fixed → case 6 refused, `8 cases hold`
- F3 red: `count.sub("N", line)` back in place of `count.split(line)` (1 insertion, 1 deletion) → `merge-counts: literal: expected a refusal, got exit 0`
- F lint: actionlint exit 0; `nix fmt -- --ci` → `formatted 397 files (0 changed)`; statix, deadnix `--fail`, shellcheck exit 0; `checks.grep-q-pipefail` → `59 pipes into grep -q, each one allowlisted with its reason`
- 1: `nix build /nix/store/d0p8wpmq…-nixarchy-user-migrations-ledger.drv^out` → `194 user-file migrations, every one decided`; under edge's pin → `201 user-file migrations, every one decided`
- 2: `nix build …user-migrations-ledger-propose` (`s5sgvb2f…`) → `user-migrations-ledger-propose: both proposals printed, and each fails once pasted`
- 2 red: the `propose_migration` loop deleted (`git diff --stat`: 1 deletion) → `no '  "1000000002" = {' in out1: Proposed rows (every decision is FIXME: …`
- 2 red: the `propose_command` loop deleted (1 deletion) → `no '  "omarchy-unknown" = {' in out1: Proposed rows (every decision is FIXME: …`
- 3: `nix build …bin-ledger` (`9gb5ls1b…`) → `bin-ledger selftest: 6 assertions hold`, `713 commands: … 260 rows, all true.`; under edge's pin (`xgp3m1dl…`) → `bin-ledger selftest: 6 assertions hold`, `743 commands: … 267 rows, all true.`
- 3 red: `gate` set to `""` in `seed()` (grep: 0 `upstreamFile = "bin/{name}"`), `python3 -I check-bin-ledger.py selftest` → `bin-ledger selftest failed: a gated seed row for the upstream command`, exit 1
- 4: covered by step 5's check, which runs `edge-merge-main.sh` and `merge-counts.py` on real merges
- 5: `nix build …merge-counts` (`9z188l47…`) → `merge-counts: 5 cases hold`
- 5 red: normalisation removed (`return lambda line: line`) → `count-only: exit 1: … docs/a.md: not only a count: It ships 735 commands and Twenty-one skills.`
- 5 red: the refusal turned off (`if False:`), so prose takes stage 2 → `merge-counts: prose: expected a refusal, got exit 0`
- 5 red: operands swapped to stages 1, 2, 3 → `count-only: resolved file is not edge's count plus main's edit`
- 6: `nix run nixpkgs#actionlint -- .github/workflows/omarchy-edge.yml` → exit 0, no output; `grep -c 'git show :2:README.md'` → 0
- 6 red: the old workflow restored (16 insertions, 6 deletions) → `merge-counts: omarchy-edge.yml does not call edge-merge-main.sh`
- 7: `grep -c` in tests/AGENTS.md: `user-migrations-ledger-propose` 1 (HEAD 0), `merge-counts` 1 (HEAD 0); `nix build …contribute-skill` → `contribute-skill: 10 files, every reference resolves`
- O4: `generated-checks.sh generated` lists `bin-ledger`, `merge-counts`, `user-migrations-ledger`, `user-migrations-ledger-propose`
- Tests: the 51 other generated checks that read a touched path (mostly `../.github/scripts`), each evaluated then built by drvPath under the lock → 51 of 51 rc=0 (`aarch64-eval` … `why-pointers`); the other generated checks were not built locally
- Tests: `nix fmt -- --ci` → `formatted 397 files (0 changed)`; statix, deadnix `--fail`, shellcheck on `edge-merge-main.sh` → exit 0; `checks.grep-q-pipefail` → `59 pipes into grep -q, each one allowlisted with its reason`; `checks.options-shards` → exit 0

## Review triage

- codex-diff r1: 3 findings
- codex-diff r1 F1 [blocker] omarchy-edge.yml:215 ran edge-merge-main.sh from the edge checkout, which predates it => fixed (the Merge main step writes both helpers from `$GITHUB_SHA` with `git show` into `$RUNNER_TEMP/merge-helper` and runs them from there; case 8 runs the workflow's own bootstrap lines on an edge without the helpers)
- codex-diff r1 F2 [blocker] merge-counts.py:79-81 took a signal-killed `git merge-file` (negative returncode) as success and committed an empty file => fixed (a returncode below 0 refuses with exit 3, like above 127; case 7 kills `merge-file` through a `git` stub)
- codex-diff r1 F3 normalising counts to `N` let a literal `N` match a count => fixed (the normaliser splits on counts and compares the literal text between them; case 6 refuses `Press N` against `Press 3`)
- codex-plan r1: 6 findings
- codex-plan r1 F1 [blocker] normalising every digit run would take edge's side of a real change such as README's `nixos-26.05` channel => fixed (decisions: only plain counts and number words normalise, a version, date or identifier refuses; step 5 case 5 refuses a channel-version conflict; the residual — an unowned plain integer — and the stricter owned-pattern rule are flagged to the owner)
- codex-plan r1 F2 [blocker] stage order must be 2, 1, 3 for `git merge-file`, a positive status is a count, and the fixture could not catch a resolver that overwrites with stage 2 => fixed (decisions and step 4: operand order, status handling; step 5 case 1 keeps a non-conflicting main edit and compares byte for byte; red 3 swaps the operands; Post-merge compares content, not --stat)
- codex-plan r1 F3 [blocker] the missing-command proposal had no regression check => fixed (step 2: a decided migration outside the direct triage set calls a command with no row; asserts the name, `follow = "FIXME"` and the source line; the pasted row must fail at line 102; red 2 removes the command print)
- codex-plan r1 F4 no red proof for the prose refusal, and step 6 tested a copied command line => fixed (step 4 moves the merge block into edge-merge-main.sh, which the workflow and the check both run; step 5 red 2 makes prose resolve; step 6 red restores the old block and the workflow assertion fails)
- codex-plan r1 F5 the bin selftest would stop at the empty-ledger refusal (MIN_ROWS = 20, line 285) => fixed (step 3: 20 valid unrelated rows and an assertion on the missing command's own finding)
- codex-plan r1 F6 `expectFail` unused at step 1, step 7's checks cannot see the paragraphs, and readme-counts needs a built Omarchy tree => fixed (step 1/2: the argument moves to step 2; step 7: grep for both names, each 0 before; readme-counts dropped, tests/AGENTS.md is not a counted file)
