---
status: approved
issue: 2302
spec: spec/2026-12-16-2302-register-budget.md
coders:
  4: "claude — independent: touches only modules/AGENTS.md, docs/internals/modules/ and the Why: pointers into modules/AGENTS.md; passes why-pointers and register-size's walk of its own file alone"
  5: "claude — independent: touches only pkgs/AGENTS.md, docs/internals/pkgs/ and the pointers into pkgs/AGENTS.md; same checks"
  6: "claude — independent: touches only tests/AGENTS.md, docs/internals/tests/ and the pointers into tests/AGENTS.md; same checks"
  7: "codex — independent (no dependency on the split, and it no longer edits flake.nix) and small tricky logic (API capture, exit codes); the manager runs the nix check, since codex-implement cannot build"
tiers:
  1: "standard — a new check script with a self-test; its red run is today's tree"
  2: "standard — verbatim moves out of the root into ~15 new files; the critical invariant (no reason lost) is checked mechanically by moved-text.py, with a red proof"
  3: "standard — rewrites the root's rules to fit 22,000 bytes; contribute-skill and register-size are its checks"
  4: "standard — verbatim move of ~110 KB plus a scripted rewrite of 108 Why: pointers; why-pointers is the regression check"
  5: "standard — same shape as step 4, 85 pointers"
  6: "standard — same shape as step 4, 31 pointers"
  7: "standard — new read-only script and a stub-gh check with three cases"
  8: "light — two uniformChecks entries and a full generated-checks run; existing checks"
reviewers:
  - "codex (plan) — agent-team plan review; every step is standard"
  - "codex (diff) — agent-team diff review by a fresh run given only this plan, git diff and the reviewer contract; Claude workers implement steps 4-6, so the diff reviewer is another provider"
files:
  - plan/2026-12-16-2302-register-budget.md
  - AGENTS.md  # the root; CLAUDE.md is a symlink to it and is not edited
  - .github/AGENTS.md  # new
  - .github/CLAUDE.md  # new symlink to AGENTS.md
  - modules/AGENTS.md
  - pkgs/AGENTS.md
  - tests/AGENTS.md
  - docs/internals/lessons/*.md  # new
  - docs/internals/modules/*.md  # new
  - docs/internals/pkgs/*.md  # new
  - docs/internals/tests/*.md  # new
  - docs/internals/ci.md  # new, only if .github/AGENTS.md would exceed the cap
  - docs/internals/workflows.md  # gains §12's board mechanics
  - share/agent-bus/README.md  # gains §9's bus detail, if not already there
  - .agents/skills/nixarchy-contribute/SKILL.md
  - .agents/skills/nixarchy-contribute/carries.md  # new
  - .agents/skills/nixarchy-contribute/ci.md  # new
  - .agents/skills/nixarchy-contribute/testing.md
  - .agents/skills/nixarchy-contribute/environment.md
  - .agents/skills/nixarchy-contribute/lessons.md
  - "any tracked file that references a moved register anchor (`git grep -l` for `modules/AGENTS.md#`, `pkgs/AGENTS.md#` and `tests/AGENTS.md#`, extensionless launchers and `.txt` allowlists included)  # only the path inside each reference (steps 4-6)"
  - tests/register-size.py  # new
  - tests/register-size.nix  # new
  - .github/scripts/status.sh  # new
  - tests/status-command.nix  # new
  - tests/status-command/  # new fixtures
  - flake.nix  # pointer paths (steps 4-6, each its own register's lines) and two uniformChecks entries (step 8)
dependencies: []
---

# Plan: every always-loaded instruction file fits whole in every agent tool, and a status command replaces the status prompt

Decisions carried over from the approved spec (and the owner's decisions):

- **The premise.** Claude Code loads `CLAUDE.md` from the launch directory up
  and a folder's `CLAUDE.md` when it opens a file there (hence the symlinks,
  #836). Codex loads `AGENTS.md` root-to-launch-directory once, capped at 32
  KiB (`project_doc_max_bytes`) for the files **combined**, so a launch in
  `tests/` reads the root and `tests/AGENTS.md` within one 32 KiB budget. agy loads `AGENTS.md`/`GEMINI.md` at start,
  24,000 bytes per file. Neither Codex nor agy loads a folder's file on
  demand. `@path` imports are eager; a plain link is read only if the agent
  chooses to.
- **The cap is 22,000 bytes for every `AGENTS.md`** (owner-accepted), **and
  the root plus any one register together stay under 32,768 bytes**, so a
  Codex session launched in that folder reads both whole. This second rule
  serves O1 and adds to the owner's per-file cap without replacing it; it
  sets the working targets at about 16,000 bytes for the root and 16,000 for
  each directory register. Today:
  root 94,503, `tests/` 158,952, `modules/` 132,653, `pkgs/` 98,108;
  `installer/` 11,798 and `docs/` 9,898 already fit and are not touched.
- **Three destinations.** The rule stays in its register in a line or two
  with its issue number. Histories, worked cases and measurements move
  **verbatim** to `docs/internals/` (excluded from the site by
  `docs/_config.yml`; `checks.why-pointers` already resolves pointers there).
  Task-type lessons become subfiles of the existing `nixarchy-contribute`
  skill (`carries.md`, `ci.md`), not new skills (owner-accepted).
- **The root (at most 16,000 bytes)** gains: the register table with
  `.github/AGENTS.md`; the line **"Before editing under a folder, read every
  `AGENTS.md` from the root down to it."**; a task → file table (carry →
  skill `carries.md`; CI or a workflow → `.github/AGENTS.md` and skill
  `ci.md`; a VM check → `tests/AGENTS.md` and skill `testing.md`; a module →
  `modules/AGENTS.md`; a package or patch → `pkgs/AGENTS.md`; the installer →
  `installer/AGENTS.md`; the state of the work → `bash
  .github/scripts/status.sh`); "History and cases for section N:
  `docs/internals/lessons/NN-*.md`"; and the rewritten "Write back" rule: a new
  lesson replaces, merges with, or becomes a check for an existing one before
  anything is appended; rule in the register, story in `docs/internals/`,
  task-type lesson in the skill; every register under 22,000 bytes
  (`checks.register-size`).
- **All 14 root headings stay word for word with their numbers**
  (`## 1. Prove your check fails` … `## 14. Coexist with the user's own
  config`): `contribute-skill` matches `§N (Title)` against them and 97 files
  cite a section number or anchor (`build.yml`, `install-check.yml`,
  `omarchy.yml`, `generated-checks.sh`, `edge-report.sh`, `tests/bus-mcp.nix`,
  `tests/options.nix`, `modules/*.nix`, `.github/PULL_REQUEST_TEMPLATE.md`,
  the skill). No `Why:` pointer targets the root by anchor.
- **Root disposition, by section:**

  | § | Stays in root | Moves to |
  |---|---|---|
  | Write back | rewritten | — |
  | 1 | the four-step contract; one line per trap | `lessons/01-prove-your-check-fails.md` |
  | 2 | the rule and the three probe layers | `lessons/02-…` (#202, #656, #2205) |
  | 3 | "name the variable, vary it at the cheapest layer" | `lessons/03-…` |
  | 4 | "add `checks.<name>` and stop"; a check nothing runs | CI machinery → `.github/AGENTS.md`; shell traps → `lessons/04-…` |
  | 5 | one line per trap | `lessons/05-…` |
  | 6 | the local-build tier table and the runner-busy command | runner/concurrency mechanics, memory measurement → `.github/AGENTS.md` and skill `ci.md`; history → `lessons/06-…` |
  | 7 | as is, shortened | — |
  | 8 | commit subject, no `wip:`, closing keywords, skip-CI marker, `--merge` for branch merges | edge carry flow → skill `carries.md`; history → `lessons/08-…` |
  | 9 | rebase after a merge; read the bus first; redaction | bus detail → `share/agent-bus/README.md` |
  | 10, 11 | as is | — |
  | 12 | check the premise; search for the behaviour; milestone and area label | board mechanics → `docs/internals/workflows.md` |
  | 13 | a one-line index | `lessons/13-…` |
  | 14 | the rule and the fixture requirement | `lessons/14-…` |

- **Directory registers.** `modules/AGENTS.md` keeps Intent and Working here
  (shortened) and one paragraph per remaining section with a link; its three
  per-file sections move whole to `docs/internals/modules/{nixos,home,apps}.md`,
  incident sections to `docs/internals/modules/lessons.md`. `pkgs/AGENTS.md`
  keeps Intent and the patch rules as a short list; "Patching upstream" moves
  to `docs/internals/pkgs/patching.md`, dated incidents to
  `docs/internals/pkgs/lessons.md`. `tests/AGENTS.md` keeps Intent, a shortened
  Working here, and a table check → what it covers → its notes page; per-check
  sections move to `docs/internals/tests/<topic>.md` grouped by family (VM
  boot and hang detection, install and installer checks, ledgers and pins,
  box/plugin checks, shell traps). **New `.github/AGENTS.md`** with a
  `CLAUDE.md` symlink: CI gates, `generated-checks.sh` claimed/exempt, the
  cache allowlist and budget, `root-flake.sh`, runners and concurrency groups,
  cancelled vs timeout vs eviction, the API budget (#1948); overflow to
  `docs/internals/ci.md`. No other new registers.
- **`Why:` pointers.** About 225 point into the three large registers (108
  `modules/`, 85 `pkgs/`, 31 `tests/`). Moved sections keep their headings,
  so anchors are unchanged and only the path changes, by a one-off script
  (anchor → new file) that is not committed. `checks.why-pointers` is the net.
- **`checks.register-size`** (`tests/register-size.py`, wrapped by
  `tests/register-size.nix`, in `uniformChecks`): walks the source, skipping
  `.git`, `intent`, `spec`, `plan`, `result`, and fails naming the file when
  (1) an `AGENTS.md` exceeds 22,000 bytes, (2) an `AGENTS.md` has no sibling
  `CLAUDE.md` symlink resolving to it, (3) the root lacks the chain line
  (fixed-string match), (4) the root plus any one directory `AGENTS.md` exceed
  32,768 bytes together (naming the pair). Self-test fixtures, like
  `contribute-skill.py`: a 22,001-byte register, a copied `CLAUDE.md`, a
  missing `CLAUDE.md`, a root without the line, a 19,000-byte root with a
  16,000-byte `tests/AGENTS.md` (each under 22,000, together over 32,768),
  and one passing tree. `--only <path>` checks one register and its chain
  with the root, for steps 4-6.
- **The status command** `.github/scripts/status.sh`, read-only, one screen,
  **exactly four API requests**: (1) one GraphQL query for open PRs (number,
  title, draft, head branch, `mergeable`, auto-merge, head
  `statusCheckRollup`) and open issues labelled `omarchy-edge` /
  `omarchy-edge-held`; (2) REST `actions/workflows/omarchy-edge.yml/runs?per_page=1`;
  (3) REST `actions/runs?status=in_progress`; (4) REST `actions/runners`.
  Artifacts cost no request: `git fetch -q origin`, then for each branch
  updated in 30 days and ahead of `origin/main`, `git diff --name-only
  --diff-filter=AM origin/main...origin/<branch> -- intent spec plan`, and each
  file's `status:` via `git show`; drafts read "waiting for approval", an
  approved intent with no spec reads "next: spec". Each request is
  `reply=$(gh …) || unavailable "<section>"` (never `mapfile < <(…)`, §4); a
  failed section prints `UNAVAILABLE: <section> (gh exit N)`, never "none",
  and the script exits 2 at the end. No variable named like an exported one
  (`out`, §5/#1942). It prints no tokens or environment.
- **`checks.status-command`** (`tests/status-command.nix`, in
  `uniformChecks`): the real script against a stub `gh` serving fixture JSON
  (the `tests/edge-report.nix` pattern) and a scratch git repo whose `origin`
  has one branch with a draft intent. The fixtures carry distinctive rows: an
  in-flight run named `zz-inflight-run` and a busy runner `zz-busy-runner`.
  Cases: (a) prints the PR row, edge state, the draft intent, the in-flight
  run and the busy runner (each required by name); (b) the GraphQL call fails
  → its sections print `UNAVAILABLE`, the REST sections still print, exit 2;
  (c) the stub logs each request's identity (`graphql`, the edge-runs path,
  `actions/runs?status=in_progress`, `actions/runners`), and the log must
  hold exactly those four, once each; (d) the runners request fails → only
  that section is `UNAVAILABLE`, the rest print, exit 2.
- **Landing condition.** The split lands only when `edge-candidate` holds no
  waiting carry touching the registers; edge's next merge of `main` takes
  `main`'s side for these files. It is checked at step 2 and again, against
  freshly fetched refs, immediately before the push in step 8.
- **No reason lost, checked.** A one-off `moved-text.py` (kept in the
  scratchpad, its output recorded in Evidence) splits the text removed from
  each register in `git diff origin/main...HEAD` into paragraphs and fails
  naming any paragraph that does not appear verbatim, whitespace-normalised,
  in the text the same diff adds. The only exceptions are duplicates merged
  on purpose, each listed in Evidence with the paragraph that now carries it.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 every always-loaded instruction file fits under 22 KB, checked | `checks.register-size` green; red on today's tree (four files named), on a one-byte pad of `installer/AGENTS.md`, and on a root-plus-register pair over 32,768 bytes | pre-merge |
| O2 root holds rules, the task table and the chain line; histories and task-type lessons moved; no reason lost; references valid | `checks.why-pointers` and `checks.contribute-skill` green, each red on a reverted rewrite or renamed heading; `moved-text.py` over the whole branch, red on one omitted paragraph; a fresh Codex ask at the root follows the chain line | pre-merge |
| O3 a status command prints the work's state in one screen | `checks.status-command` case (a); one live run, output in the PR | pre-merge |
| O4 the status command spends a fixed number of requests and reports API failure honestly | `checks.status-command` cases (b) and (c), each red on its break | pre-merge |

## Steps

1. `tests/register-size.py` (new) and `tests/register-size.nix` (new): the
   three rules above, with `--selftest` running the five fixture trees built
   in a temporary directory by the script itself (no fixture files to keep in
   step). Do **not** add it to `uniformChecks` yet: the tree is red until
   steps 3-6 have all landed, so the whole-tree run waits for step 8. Verify: `python3 -I tests/register-size.py --selftest` passes;
   `python3 -I tests/register-size.py .` fails naming `AGENTS.md`,
   `tests/AGENTS.md`, `modules/AGENTS.md`, `pkgs/AGENTS.md` (the red proof,
   recorded as `1 red:`).
   Deps: none. Traps: §5 — no heredoc inside the `.nix` wrapper's `''`
   string (`printf`), `git add` new files before any `nix build`, run `nix
   fmt` after editing (the nixpkgs-fmt hook), §1 — read why the red run
   failed (its own message, not only the status).
   Skills: none.
2. Verbatim moves out of the root, in their own commit: create
   `docs/internals/lessons/NN-<slug>.md` for §1–§6, §8, §13, §14;
   `.github/AGENTS.md` (+ `.github/CLAUDE.md` symlink: `ln -s AGENTS.md
   .github/CLAUDE.md`) with §4/§6/§13's CI machinery; skill `carries.md`
   (§8's edge carry flow) and `ci.md` (§4/§6/§13 runner and cancellation
   mechanics); §9's bus detail into `share/agent-bus/README.md` and §12's
   board mechanics into `docs/internals/workflows.md` where not already there.
   Link `carries.md` and `ci.md` from `SKILL.md`'s task table (every skill
   file must be reachable from the router, and `SKILL.md` has a line budget,
   `MAX_LINES` in `tests/contribute-skill.py`); `testing.md`,
   `environment.md`, `lessons.md` link the moved pages. The root itself is
   not edited here: the move is copy (this step) then delete (step 3), and
   the pair is checked by `moved-text.py` after step 3. Verify:
   `nix build .#checks.x86_64-linux.contribute-skill` and
   `.#checks.x86_64-linux.why-pointers` green; `python3 -I
   tests/register-size.py --only .github/AGENTS.md` passes.
   Deps: 1 (it runs `register-size.py`). Traps: before starting, `git fetch origin && git log
   --oneline origin/edge..origin/edge-candidate --not origin/main --
   '*AGENTS.md'` prints nothing (the landing condition; if not, stop and
   report); §-references in moved text stay `§N (Title)` with the exact
   titles, or `contribute-skill` fails; a flake sees only git-added files.
   Skills: none.
3. Rewrite the root `AGENTS.md` to the disposition table: delete the moved
   text, shorten each kept rule to a line or two with its issue number, add
   the header lines (register table with `.github/AGENTS.md`, the chain line
   verbatim, the task → file table naming `status.sh`, the history pointer
   line) and the rewritten "Write back" rule. Keep all 14 `## N. Title`
   headings byte for byte. Verify: `wc -c AGENTS.md` under 22,000;
   `contribute-skill` and `why-pointers` green; `grep -c '^## [0-9]*\. '
   AGENTS.md` prints 14; every heading matches `git show
   origin/main:AGENTS.md`'s (`diff <(grep '^## [0-9]' AGENTS.md) <(git show
   origin/main:AGENTS.md | grep '^## [0-9]')` empty); `moved-text.py` over
   the root's removed text passes. Red for O2: rename one heading →
   `contribute-skill` fails naming it; delete one moved paragraph from its
   `docs/internals/lessons/` page → `moved-text.py` fails naming it; restore
   each with `git checkout HEAD -- <file>` after committing the green state
   (§5: `checkout --` restores the index).
   Deps: 2. Traps: the §N references in `build.yml`, `omarchy.yml`,
   `tests/bus-mcp.nix` and the PR template must still name a section that
   says what they cite — grep each and read the target; do not insert or
   renumber sections.
   Skills: none.
4. `modules/AGENTS.md` → `docs/internals/modules/{nixos,home,apps,lessons}.md`
   (verbatim, own commit), then shorten the register to Intent, Working here
   and one paragraph per remaining section with its link, under 22,000
   bytes. Rewrite every reference to a moved anchor with a one-off script
   mapping each anchor to its new file (not committed). The inventory is all
   tracked files, whatever their extension: `git grep -n
   'modules/AGENTS.md#'` before and after, which includes `Why:` pointers in
   extensionless launchers (`pkgs/omarchy/nix-bin/omarchy-update`), `.txt`
   allowlists (`tests/grep-q-allowlist.txt`) and bare anchors without `Why:`
   in comments (`tests/session.nix` line 987 cites a `tests/` one), which
   `why-pointers` does not see. In `flake.nix`, edit only the pointer lines
   for this register (steps 5 and 6 own theirs; the manager merges them).
   Verify: `why-pointers` green; after the rewrite, `git grep -c` for each
   moved `modules/AGENTS.md#<anchor>` is 0 and the new paths resolve to a
   heading; `register-size.py --only modules/AGENTS.md` passes (the file and
   its chain with the root); `moved-text.py` over this register passes. Red:
   revert one pointer → `why-pointers` fails naming it; delete one moved
   paragraph → `moved-text.py` fails naming it.
   Deps: 1. Traps: a pointer rewrite touches `.nix` files — run `nix fmt` and
   read `git diff --stat` (the nixpkgs-fmt hook can rewrite whole files, §5);
   `nix fmt -- --ci` must pass. The register must also fit the chain rule
   with the root (about 16,000 bytes), not only 22,000.
   Skills: none.
5. `pkgs/AGENTS.md` → `docs/internals/pkgs/{patching,lessons}.md`, the same
   shape as step 4 (85 pointers). Verify and red as step 4.
   Deps: 1. Traps: as step 4; the patch rules kept in the register are the
   ones `pkgs/` edits need in front of them.
   Skills: none.
6. `tests/AGENTS.md` → `docs/internals/tests/<topic>.md`, the same shape (31
   pointers), with the check → covers → notes table. Verify and red as step
   4 (`--only tests/AGENTS.md`); the bare anchor at `tests/session.nix` line
   987 is in this step's inventory.
   Deps: 1. Traps: as step 4; `tests/AGENTS.md` anchors are cited from many
   check comments, so the pointer grep before/after must match in count.
   Skills: none.
7. `.github/scripts/status.sh` (new) and `tests/status-command.nix` (new)
   with fixtures under `tests/status-command/`. It does not edit `flake.nix`:
   the check is registered in step 8. Verify, with the check called directly
   (`nix build --impure --expr` on `tests/status-command.nix`, the way
   `uniformChecks` calls it): green. Reds: replace one `unavailable` guard
   with `|| true` → case (b) fails; add a fifth `gh` call → case (c) fails;
   drop the in-flight request → case (c) fails naming the missing identity
   and case (a) fails on `zz-inflight-run`; make the runners failure exit 0
   → case (d) fails; record all four.
   Deps: none. Traps: §4 — `out=$(cmd) || …`, never `mapfile < <(cmd)`; §5 —
   `set -e` does not reach inside `$(…)`, no variable named `out`, a reply
   over 128 KiB in one fixture is not needed (replies stay in variables, not
   the environment, but do not `export` them); §13 — an empty `gh --jq` field
   cannot survive `read` with a whitespace IFS, so split by expansion;
   `#!/usr/bin/env bash`; no heredoc in the `.nix` string.
   Skills: none.
8. `flake.nix`: merge the pointer edits from steps 4-6 and add
   `"register-size"` and `"status-command"` to `uniformChecks`. Run
   `python3 -I tests/register-size.py .` on the whole tree (passes). Then run every target `.github/scripts/generated-checks.sh`
   prints plus `contribute-skill`, `why-pointers`, `register-size`,
   `status-command`, `nix fmt -- --ci`, `statix`, `deadnix` (§6: before every
   push). Red for O1: pad `installer/AGENTS.md` one byte past 22,000 →
   `register-size` fails naming it; restore. Then one fresh Codex `kind: ask`
   launched at the root, asking a question whose rule lives only in
   `tests/AGENTS.md`, and one live `bash .github/scripts/status.sh` (output in
   the PR, no tokens). Immediately before the push, `git fetch origin` and
   run the landing check from step 2 again; if a carry has arrived, stop and
   report.
   Deps: 1–7. Traps: one cheap build at a time under `flock
   /mnt/data/vmtest/codex-build.lock`; commit before a long batch evaluates
   (§5, #2270); an eval error aborts the whole batch (§13).
   Skills: none.

## Post-merge

1. Check the `omarchy` job's generated-checks list in the merge run names
   `register-size` and `status-command` (§4).
2. Watch edge's next merge of `main`: if it conflicts on a register, resolve
   to `main`'s side on a branch off `edge-candidate` and dispatch with
   `from_candidate=true` (§8).

## Tests

Every check builds with
`flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.<name> --print-build-logs`:

- `register-size` — green after step 8; red on the pre-split tree, on a
  one-byte pad and on a root-plus-register pair over 32,768 bytes.
- `moved-text.py` (one-off) — passes over the branch; red on one omitted
  paragraph.
- `contribute-skill` — green; red on a renamed heading.
- `why-pointers` — green; red on one reverted pointer per register.
- `status-command` — green; red per case (b), (c) and (d), and (a) on a
  dropped request.
- every generated-checks target, `nix fmt -- --ci`, statix, deadnix.

## Rollback

Revert the merge commit: the registers, pointers and skill return together,
and the two new checks disappear with their `uniformChecks` entries. No
runtime or user-facing behaviour changes.

## Deviations

- Step 2: every section that loses text is copied whole, verbatim, to its
  `docs/internals/lessons/NN-*.md` page (the preamble and the old Write back
  rule to `00-why-this-file.md`), so each removed paragraph has one verbatim
  home. `.github/AGENTS.md`, the skill's `carries.md` and `ci.md` are condensed
  rules that link those pages, not a second verbatim copy: the skill's
  `contribute-skill` path check would otherwise read historical paths as
  live references. The two §12 board subsections move verbatim to
  `docs/internals/workflows.md` and §9's three bus subsections to
  `share/agent-bus/README.md`, and are not repeated in the lesson pages.
- Step 2: `register-size.py . --only .github/AGENTS.md` cannot pass before
  step 3, since `--only` checks the chain with the root; at step 2 it names
  only the root (94,503 bytes, no chain line), and nothing about
  `.github/AGENTS.md` itself.
- Step 3: §10 and §11 are carried over verbatim; the §6 tier table too. The
  task table names `bash .github/scripts/status.sh`, which step 7 adds.
- Step 3: the red proofs restore from saved copies (`cp` then `cmp`), not
  `git checkout HEAD --`, because they ran before the green commit.

- Step 4: the pointer rewrite covered every tracked file, as the step says,
  older `plan/`, `intent/` and `spec/` files included; step 6's anchor map
  was then applied the same way, so `git grep` for a moved anchor of any of
  the three registers finds only placeholders (`<anchor>`, `…`).
- Step 6: its rewrites inside the old `modules/` and `pkgs/` registers
  conflicted with steps 4 and 5, which had moved that text. The short
  registers were kept and step 6's own anchor map applied to every tracked
  file, the moved pages included.
- Steps 4-8: `moved-text.py` compares anchors, not the path before them: a
  moved pointer must follow its anchor to the new page, so the plan's script
  reported four pkgs paragraphs missing that differ only in that path. Text
  is still compared verbatim.
- Step 8: moving the registers under `docs/` put them in `checks.doc-options`'
  reach for the first time. It refused the bare root `programs.nixarchy`,
  which `walk` never names as a group (fixed in `tests/doc-options.nix` by
  listing both roots), and the placeholder `programs.nixarchy.services.X`,
  written now as `services.<name>`. That one token is the only change to
  moved text, and the one paragraph `moved-text.py` reports.
- Step 8: the fresh Codex ask, the live `status.sh` run and the pre-push
  landing check are the manager's, with the push.

- Step 8, the live `status.sh` run: it exited 2 on a healthy repository, because a remote branch with no merge base (`ci-stats`) made `git diff origin/main...` fail and abort the Artifacts section, and it listed every approved artifact rather than only drafts and approved intents with no spec. `status.sh` now skips a branch with no merge base and prints approved files only as "next: spec"; `check.sh` gained an orphan branch and an approved spec in its fixture, and git's "multiple merge bases" warnings are silenced (a real failure still aborts through `|| return`).
- Diff review F3: `register-size` now sums every chain, the root and each
  `AGENTS.md` above a register, against 32,768 bytes, instead of the root plus
  one register. The pairwise rule let a nested register pass a 35,000-byte
  chain; today's tree has no nested register, so the result here is unchanged.

## Evidence

- 1: tests/register-size.py
- 1: `python3 -I tests/register-size.py --selftest` → rc 0, "PASS register-size: the valid fixture passes" and five "refuses" lines (22,001-byte register, copied CLAUDE.md, missing CLAUDE.md, no chain line, root+register over 32,768)
- 1 red: `python3 -I tests/register-size.py .` on the unsplit tree → rc 1, "AGENTS.md: 94503 bytes, over the 22000-byte cap", modules/ 132653, pkgs/ 98108, tests/ 158952, "the chain line is missing", five pairs over 32768
- 2: .github/AGENTS.md
- 2: docs/internals/lessons/06-running-the-checks.md
- 2: `nix build .#checks.x86_64-linux.contribute-skill .#checks.x86_64-linux.why-pointers` → rc 0, "contribute-skill: 12 files, every reference resolves", "226 pointers into 6 documents, 0 failures"
- 2: `python3 -I tests/register-size.py . --only .github/AGENTS.md` → names only the root (94503 bytes; chain line missing; root + .github/AGENTS.md 100942 bytes); .github/AGENTS.md is 6,439 bytes with its CLAUDE.md symlink
- 3: `wc -c AGENTS.md` → 15995 (under 22,000 and the 16,000 working target)
- 3: `grep -c '^## [0-9]*\. ' AGENTS.md` → 14; `diff <(grep '^## [0-9]' AGENTS.md) <(git show origin/main:AGENTS.md | grep '^## [0-9]')` → empty
- 3: `nix build .#checks.x86_64-linux.contribute-skill .#checks.x86_64-linux.why-pointers` → rc 0, "contribute-skill: 12 files, every reference resolves", "226 pointers into 6 documents, 0 failures"
- 3: `python3 -I tests/register-size.py .` → names only modules/, pkgs/ and tests/ (steps 4-6) and their pairs with the root; neither the root alone nor .github/AGENTS.md
- 3: `moved-text.py origin/main AGENTS.md` (one-off, scratchpad) → "160 paragraphs removed from AGENTS.md; 0 missing", rc 0
- 3 red: `nix build .#checks.x86_64-linux.contribute-skill` with §3's heading renamed to "Vary the variable" → rc 1, "SKILL.md: §3 (Vary the variable that matters) does not match AGENTS.md (Vary the variable)"
- 3 red: `moved-text.py origin/main AGENTS.md` with the `find` paragraph deleted from docs/internals/lessons/05-git-and-flake-mechanics.md → rc 1, "paragraph not found anywhere the branch adds: - **`find` does not follow the `result` symlink.**", "1 missing"
- 3: the §N citations in `.github/workflows/build.yml` (§4, §6, §12, §14) checked against the shortened root → each still names a section covering what it cites
- 4: f574dc5d
- 4: `nix build .#checks.x86_64-linux.why-pointers` → rc 0; `python3 -I tests/register-size.py . --only modules/AGENTS.md` → rc 0; `wc -c modules/AGENTS.md` → 6696
- 4: `moved-text.py origin/main modules/AGENTS.md` → "527 paragraphs removed; 0 missing"
- 5: 75ddabec
- 5: `nix build .#checks.x86_64-linux.why-pointers .#checks.x86_64-linux.install-phase-budget` → rc 0; `register-size.py . --only pkgs/AGENTS.md` → rc 0; `wc -c pkgs/AGENTS.md` → 8354
- 5: `moved-text.py origin/main pkgs/AGENTS.md` → "342 paragraphs removed; 0 missing" (anchors compared, see Deviations)
- 6: 575f8bb9
- 6: `nix build` of `why-pointers`, `contribute-skill`, `install-phase-budget` → rc 0; `register-size.py . --only tests/AGENTS.md` → rc 0; `wc -c tests/AGENTS.md` → 10103
- 6: `moved-text.py origin/main tests/AGENTS.md` → "456 paragraphs removed; 0 missing"
- 7: 61b2b843
- 7: `nix build --impure --expr` on `tests/status-command.nix` → rc 0, "status-command: cases a–d passed"; shellcheck → rc 0
- 7 red: the GraphQL `unavailable` guard replaced with `true` → rc 1, "FAIL b: expected exit 2, got 0"
- 7 red: a fifth `gh api rate_limit` call → rc 1, "FAIL c: expected exactly one request of each identity"
- 7 red: the in-flight request replaced by a canned empty reply → rc 1, "FAIL c: …" and "FAIL a: missing zz-inflight-run"
- 7 red: the Runners failure printed without setting the exit → rc 1, "FAIL d: expected exit 2, got 0"
- 8: tests/doc-options.nix
- 8: `python3 -I tests/register-size.py .` → rc 0, "7 registers, each whole in every agent tool"; root 15995, .github 6439, installer 11798, modules 6696, pkgs 8354, tests 10103, docs 9898 bytes
- 8: `nix build` of `register-size`, `status-command`, `contribute-skill`, `why-pointers`, `install-phase-budget`, `doc-options` → rc 0; `nix fmt -- --ci`, statix, deadnix → rc 0
- 8: every target `generated-checks.sh` prints (236) in one `nix build --keep-going` → rc 0
- 8 red: `installer/AGENTS.md` padded to 22001 bytes → `register-size` rc 1, "installer/AGENTS.md: 22001 bytes, over the 22000-byte cap"
- 8 red: `programs.nixarchy.inventedThing` added to a moved page → `doc-options` rc 1, "is not an option"
- 8: `moved-text.py origin/main` over all four registers → "1485 paragraphs removed; 1 missing", the `services.X` → `services.<name>` placeholder (Deviations)
- 8: `bash .github/scripts/status.sh` live → rc 0; Pull requests, Edge issues, Latest edge run, CI in flight, Runners and Artifacts all answered; Artifacts lists only drafts ("waiting for approval")
- 8 red: `nix build .#checks.x86_64-linux.status-command` with the new fixture against HEAD's `status.sh` → rc 1, "FAIL a: expected exit 0, got 2", "unexpected UNAVAILABLE: Artifacts", "unexpected zz-approved-spec.md"; with the fix → rc 0; shellcheck rc 0
- 8: fresh Codex `kind: ask` (run 6260fbff) launched at the root, asked what a new VM check must wait for after `step` → answered "Wait for the `TAG-\d+-X` completion marker, then read the command's exit code … `step` truncates its capture file", citing tests/AGENTS.md:41, a rule that is in no other register
- 4 red: `python3 -I tests/why-pointers.py` with flake.nix:1809's pointer reverted to `modules/AGENTS.md#built-from-your-nixpkgs-through-this-flakes-overla` → rc 1, "no heading or anchor has that fragment", "226 pointers into 15 documents, 1 failures"; restored (cmp) → rc 0, "0 failures"
- 5 red: the same with flake.nix:1413 reverted to `pkgs/AGENTS.md#cargo-system-libs-1722` → rc 1, "no heading or anchor has that fragment", 1 failure; restored → rc 0
- 6 red: the same with flake.nix:2158 reverted to `tests/AGENTS.md#a-test-script-over-128-kib-breaks-the-stable-driver` → rc 1, "no heading or anchor has that fragment", 1 failure; restored → rc 0
- review F1, F2 red: `nix build .#checks.x86_64-linux.status-command` with the new fixture (a held issue, a branch fetched then deleted on the remote) against HEAD's `status.sh` → rc 1, "FAIL a: missing zz-held-issue (held)", "FAIL a: unexpected [zz-gone]"; with the fix → rc 0, "cases a–d passed"
- review F3 red: `python3 -I tests/register-size.py --selftest` with the chain back to `[top, p]` → rc 1, "a three-level chain over 32,768 together: expected 'tests/vm/AGENTS.md: 3', got []"; restored → rc 0
- review F5 red: the same with the `--only` existence check removed → rc 1, "--only on a missing path: got []"; restored → rc 0; `register-size.py . --only nope/AGENTS.md` → rc 1, "nope/AGENTS.md: no such register"
- review: `register-size`, `status-command`, `why-pointers` builds → rc 0; shellcheck, `nix fmt -- --ci`, statix, deadnix → 0; `register-size.py .` → "7 registers, each whole in every agent tool"

## Review triage

- codex-plan r1: 6 findings
- codex-plan r1 F1 [blocker] Codex's 32 KiB budget is for the root-to-launch-directory files combined, so two
  files each under 22,000 bytes can still be cut => fixed (summary: a chain rule, root plus any register under
  32,768 bytes, with a 19,000 + 16,000 fixture; working targets about 16,000 each; Done when O1 and Tests)
- codex-plan r1 F2 [blocker] the pointer rewrite is limited to `.nix`, `.sh` and `.py` and to `Why:` markers, but
  real references sit in an extensionless launcher, a `.txt` allowlist and a bare anchor => fixed (files: every
  tracked file that references a moved anchor; steps 4-6 inventory with `git grep`, zero stale anchors after)
- codex-plan r1 F3 [blocker] dependencies do not hold: step 2 runs step 1's script, step 6 asserts the whole tree,
  and steps 4-7 share `flake.nix` => fixed (step 2 Deps 1; per-register `--only` checks; the whole-tree run in
  step 8; each of steps 4-6 owns only its own pointer lines and step 7 no longer edits `flake.nix`)
- codex-plan r1 F4 [blocker] the status fixtures pass with two required requests and sections dropped => fixed
  (summary and step 7: four request identities, exactly once each; distinctive in-flight and runner rows required
  in the output; case (d) for a REST failure; red proofs for each)
- codex-plan r1 F5 [blocker] "no reason lost" rests on visual review while the tier says standard => fixed
  (summary "No reason lost, checked": `moved-text.py` over every register's removed text, red on an omitted
  paragraph; tier 2 reason updated)
- codex-plan r1 F6 the landing condition is checked only before step 2 => fixed (summary and step 8: checked again
  on fresh refs immediately before the push)
- codex-diff r1: 5 findings
- codex-diff r1 F1 the status report merges held edge issues with ordinary ones, so it cannot say edge is held => fixed (a held issue prints "(held)"; status-command fixture asserts it)
- codex-diff r1 F2 a branch deleted on GitHub lingers as a stale origin/<branch> ref and stays in the approval queue => fixed (`git fetch -q --prune origin`; fixture branch fetched, then deleted on the remote)
- codex-diff r1 F3 the pairwise root+register rule misses a nested register's full chain => fixed (register-size sums every ancestor register; three-level selftest case)
- codex-diff r1 F4 steps 4–6 record green runs only => fixed (one reverted-pointer red each, `- 4 red:` to `- 6 red:`)
- codex-diff r1 F5 `--only` on a missing register silently checks the root only => fixed (refuses with "no such register"; selftest case)
