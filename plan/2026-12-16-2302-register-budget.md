---
status: draft
issue: 2302
spec: spec/2026-12-16-2302-register-budget.md
coders:
  4: "claude — independent: touches only modules/AGENTS.md, docs/internals/modules/ and the Why: pointers into modules/AGENTS.md; passes why-pointers and register-size's walk of its own file alone"
  5: "claude — independent: touches only pkgs/AGENTS.md, docs/internals/pkgs/ and the pointers into pkgs/AGENTS.md; same checks"
  6: "claude — independent: touches only tests/AGENTS.md, docs/internals/tests/ and the pointers into tests/AGENTS.md; same checks"
  7: "codex — independent (no dependency on the split) and small tricky logic (API capture, exit codes); the manager runs the nix check, since codex-implement cannot build"
tiers:
  1: "standard — a new check script with a self-test; its red run is today's tree"
  2: "standard — verbatim moves out of the root into ~15 new files; the critical invariant (no reason lost) is checked by git diff --color-moved and the review, not by a check"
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
  - "**/*.nix, **/*.sh, **/*.py, .github/**  # only the path inside existing `Why:` pointers (steps 4-6)"
  - tests/register-size.py  # new
  - tests/register-size.nix  # new
  - .github/scripts/status.sh  # new
  - tests/status-command.nix  # new
  - tests/status-command/  # new fixtures
  - flake.nix  # two uniformChecks entries
dependencies: []
---

# Plan: every always-loaded instruction file fits whole in every agent tool, and a status command replaces the status prompt

Decisions carried over from the approved spec (and the owner's decisions):

- **The premise.** Claude Code loads `CLAUDE.md` from the launch directory up
  and a folder's `CLAUDE.md` when it opens a file there (hence the symlinks,
  #836). Codex loads `AGENTS.md` root-to-launch-directory once, capped at 32
  KiB (`project_doc_max_bytes`). agy loads `AGENTS.md`/`GEMINI.md` at start,
  24,000 bytes per file. Neither Codex nor agy loads a folder's file on
  demand. `@path` imports are eager; a plain link is read only if the agent
  chooses to.
- **The cap is 22,000 bytes for every `AGENTS.md`** (owner-accepted). Today:
  root 94,503, `tests/` 158,952, `modules/` 132,653, `pkgs/` 98,108;
  `installer/` 11,798 and `docs/` 9,898 already fit and are not touched.
- **Three destinations.** The rule stays in its register in a line or two
  with its issue number. Histories, worked cases and measurements move
  **verbatim** to `docs/internals/` (excluded from the site by
  `docs/_config.yml`; `checks.why-pointers` already resolves pointers there).
  Task-type lessons become subfiles of the existing `nixarchy-contribute`
  skill (`carries.md`, `ci.md`), not new skills (owner-accepted).
- **The root (about 18–20 KB)** gains: the register table with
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
  (fixed-string match). Self-test fixtures, like `contribute-skill.py`: a
  22,001-byte register, a copied `CLAUDE.md`, a missing `CLAUDE.md`, a root
  without the line, and one passing tree.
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
  has one branch with a draft intent. Cases: (a) prints the PR row, edge
  state and draft intent; (b) the GraphQL call fails → `UNAVAILABLE` and exit
  2; (c) the stub logs calls, at most four.
- **Landing condition.** The split lands only when `edge-candidate` holds no
  waiting carry touching the registers; edge's next merge of `main` takes
  `main`'s side for these files.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 every always-loaded instruction file fits under 22 KB, checked | `checks.register-size` green; red on today's tree (four files named) and on a one-byte pad of `installer/AGENTS.md` | pre-merge |
| O2 root holds rules, the task table and the chain line; histories and task-type lessons moved; no reason lost; references valid | `checks.why-pointers` and `checks.contribute-skill` green, each red on a reverted rewrite or renamed heading; `git diff --color-moved` review; a fresh Codex ask at the root follows the chain line | pre-merge |
| O3 a status command prints the work's state in one screen | `checks.status-command` case (a); one live run, output in the PR | pre-merge |
| O4 the status command spends a fixed number of requests and reports API failure honestly | `checks.status-command` cases (b) and (c), each red on its break | pre-merge |

## Steps

1. `tests/register-size.py` (new) and `tests/register-size.nix` (new): the
   three rules above, with `--selftest` running the five fixture trees built
   in a temporary directory by the script itself (no fixture files to keep in
   step). Do **not** add it to `uniformChecks` yet: the tree is red until
   step 6. Verify: `python3 -I tests/register-size.py --selftest` passes;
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
   the pair is reviewed with `git diff --color-moved`. Verify: `nix build .#checks.x86_64-linux.contribute-skill`
   and `.#checks.x86_64-linux.why-pointers` green; `python3 -I
   tests/register-size.py .` names only the three directory registers and
   the root, not `.github/AGENTS.md`.
   Deps: none. Traps: before starting, `git fetch origin && git log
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
   origin/main:AGENTS.md | grep '^## [0-9]')` empty). Red for O2: rename one
   heading → `contribute-skill` fails naming it; restore with `git checkout
   HEAD -- AGENTS.md` after committing the green state (§5: `checkout --`
   restores the index).
   Deps: 2. Traps: the §N references in `build.yml`, `omarchy.yml`,
   `tests/bus-mcp.nix` and the PR template must still name a section that
   says what they cite — grep each and read the target; do not insert or
   renumber sections.
   Skills: none.
4. `modules/AGENTS.md` → `docs/internals/modules/{nixos,home,apps,lessons}.md`
   (verbatim, own commit), then shorten the register to Intent, Working here
   and one paragraph per remaining section with its link, under 22,000
   bytes. Rewrite the 108 `Why: modules/AGENTS.md#<anchor>` pointers with a
   one-off script mapping each anchor to its new file (not committed; run
   `grep -rn 'Why: modules/AGENTS.md#' --include='*.nix' --include='*.sh'
   --include='*.py' .` before and after). Verify: `why-pointers` green;
   `register-size.py .` no longer names `modules/AGENTS.md`. Red: revert one
   pointer → `why-pointers` fails naming it.
   Deps: 1. Traps: a pointer rewrite touches `.nix` files — run `nix fmt` and
   read `git diff --stat` (the nixpkgs-fmt hook can rewrite whole files, §5);
   `nix fmt -- --ci` must pass.
   Skills: none.
5. `pkgs/AGENTS.md` → `docs/internals/pkgs/{patching,lessons}.md`, the same
   shape as step 4 (85 pointers). Verify and red as step 4.
   Deps: 1. Traps: as step 4; the patch rules kept in the register are the
   ones `pkgs/` edits need in front of them.
   Skills: none.
6. `tests/AGENTS.md` → `docs/internals/tests/<topic>.md`, the same shape (31
   pointers), with the check → covers → notes table. Verify and red as step
   4, plus `python3 -I tests/register-size.py .` now passes (all registers
   under the cap).
   Deps: 1. Traps: as step 4; `tests/AGENTS.md` anchors are cited from many
   check comments, so the pointer grep before/after must match in count.
   Skills: none.
7. `.github/scripts/status.sh` (new), `tests/status-command.nix` (new) with
   fixtures under `tests/status-command/`, and its `uniformChecks` entry.
   Verify: `nix build .#checks.x86_64-linux.status-command` green. Reds:
   replace one `unavailable` guard with `|| true` → case (b) fails; add a
   fifth `gh` call → case (c) fails; record both.
   Deps: none. Traps: §4 — `out=$(cmd) || …`, never `mapfile < <(cmd)`; §5 —
   `set -e` does not reach inside `$(…)`, no variable named `out`, a reply
   over 128 KiB in one fixture is not needed (replies stay in variables, not
   the environment, but do not `export` them); §13 — an empty `gh --jq` field
   cannot survive `read` with a whitespace IFS, so split by expansion;
   `#!/usr/bin/env bash`; no heredoc in the `.nix` string.
   Skills: none.
8. `flake.nix`: add `"register-size"` to `uniformChecks` (status-command was
   added in step 7). Then run every target `.github/scripts/generated-checks.sh`
   prints plus `contribute-skill`, `why-pointers`, `register-size`,
   `status-command`, `nix fmt -- --ci`, `statix`, `deadnix` (§6: before every
   push). Red for O1: pad `installer/AGENTS.md` one byte past 22,000 →
   `register-size` fails naming it; restore. Then one fresh Codex `kind: ask`
   launched at the root, asking a question whose rule lives only in
   `tests/AGENTS.md`, and one live `bash .github/scripts/status.sh` (output in
   the PR, no tokens).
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

- `register-size` — green after step 6; red on the pre-split tree and on a
  one-byte pad.
- `contribute-skill` — green; red on a renamed heading.
- `why-pointers` — green; red on one reverted pointer per register.
- `status-command` — green; red per case (b) and (c).
- every generated-checks target, `nix fmt -- --ci`, statix, deadnix.

## Rollback

Revert the merge commit: the registers, pointers and skill return together,
and the two new checks disappear with their `uniformChecks` entries. No
runtime or user-facing behaviour changes.

## Deviations

None yet.

## Evidence

## Review triage
