---
status: draft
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
  - **Which hunks:** per file, `git merge-file -p` on stages 1, 2 and 3. In
    each conflict block, normalise both sides by replacing digit runs and the
    number words `readme-counts.sh` can spell (its `word_for` table) with `N`.
    Equal after that: take edge's side (stage 2). Any block that differs in
    anything else: refuse, naming the file and the first differing line; the
    step fails with `merge-conflict`, so a prose change from main is never
    dropped.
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
   `ledgerFile ? ../data/user-migrations.nix`,
   `commandsFile ? ../data/user-migration-commands.nix` and
   `expectFail ? false` (plain function arguments, not a module, so `?`
   defaults are fine) and use them where the two data files are read today.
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
   `user-migrations-ledger`, line 2694): a fixture source tree with two
   migrations, one decided in a fixture ledger and one new that calls the same
   command, and register `checks.user-migrations-ledger-propose` importing
   `tests/user-migrations-ledger.nix` with the fixture files and
   `expectFail = true`. Under `expectFail` the build succeeds only if the check
   fails and stdout holds a proposal naming the new id, `decision = "FIXME"`,
   and the decided id in `# like`. A second case: the fixture ledger plus the
   pasted proposal must still fail on `decision is not ported…`.
   → verify by
   `flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.user-migrations-ledger-propose --print-build-logs`
   green; red: remove step 1's print, `git diff` shows it gone, rebuild fails
   saying no proposal was printed; restore with `git checkout HEAD -- tests/user-migrations-ledger.nix`.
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
   shipped and nix-bin tree with one patched command lacking a row → default
   mode exits non-zero and prints a seed row with the gate; a nix-bin-only
   command's seed has no `upstreamFile`. `tests/bin-ledger.nix` runs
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
   `word_for` table; exits 2 if any argument is outside the set; per file runs
   `git merge-file -p` on stages `:1:`, `:2:`, `:3:` (written to temp files),
   resolves count-only blocks to stage 2, refuses a prose block naming the file
   and first differing line (exit 1), writes the file and `git add`s it.
   → verify by step 5's check.
   Deps: none
   Traps: §4 a hand list fails open — derive the set and the words, never
   copy them; a format widened later must be re-read by its callers; capture
   command output before splitting (`out=$(cmd) || die` in shell, `check=True`
   in Python).
   Skills: none

5. `tests/merge-counts.nix` (new) and `flake.nix`: `checks.merge-counts`, a
   `runCommand` that builds a throwaway git repository under `$TMPDIR` with a
   `readme-counts.sh` stub naming `docs/a.md` and `README.md`, and three cases:
   a count-only conflict resolves to edge's side; a prose conflict refuses
   naming the line; a conflict in a file outside the set is refused with exit 2
   and left untouched. A fourth case: a README prose conflict refuses (the
   owner's decision).
   → verify by
   `flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.merge-counts --print-build-logs`
   green; red: remove the normalisation in `merge-counts.py`, `git diff`
   confirms, the count-only case now refuses and the check says so.
   Deps: 4
   Traps: §4/§5 the check must not write into the caller's state — set
   `HOME`, `GIT_CONFIG_GLOBAL=/dev/null` and a committer identity inside the
   build; §5 no heredoc in the `''` string; `git add` new files before
   evaluating.
   Skills: nix-language

6. `.github/workflows/omarchy-edge.yml:213-229`: replace the README-only
   branch with: when `git merge` fails, list unmerged paths; if every one is
   in `readme-counts.sh`'s set, run
   `python3 -I .github/scripts/merge-counts.py $files` and on success
   `git commit -q --no-edit` and clear `files`; otherwise keep `files` so the
   step reports `merge-conflict` exactly as today. Update the comment above it
   (one to three lines: numbers-only, README included, #2299).
   → verify by `nix run nixpkgs#actionlint -- .github/workflows/omarchy-edge.yml`
   clean, and by re-running step 5's cases against the exact command line the
   step uses (copied, not retyped).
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
   and `.github/scripts/readme-counts.sh --check` green.
   Deps: 2, 5
   Traps: if #2302's register split has merged first, the paragraph goes where
   that split put the ledger checks and stays inside the 22,000-byte cap.
   Skills: none

## Post-merge

1. The next edge run whose merge of `main` conflicts on a count: confirm
   `prepare` passes and the merge commit's diff on the counted files is edge's
   side only (`gh run view <id> --json jobs`, then `git show --stat`).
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

None yet.

## Evidence

## Review triage
