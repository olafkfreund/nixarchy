---
status: approved
issue: 2302
intent: intent/2026-12-16-2302-register-budget.md
---

# Spec: every always-loaded instruction file fits whole in every agent tool, and a status command replaces the status prompt

## Design

### What each tool loads (the premise, from the Codex and agy review)

| Tool | Loads at start | Loads a folder's file when it opens a file there | Cap on one file |
|---|---|---|---|
| Claude Code | `CLAUDE.md` from the launch directory up to the root | yes (hence the five `CLAUDE.md` symlinks, #836) | none known |
| Codex CLI | `AGENTS.md` from repo root down to the launch directory, once | no | `project_doc_max_bytes`, 32 KiB default |
| agy | `AGENTS.md`/`GEMINI.md` walking up from the launch directory | no | 24,000 bytes per rule file (agy reported 70,524 of the root's 94,503 bytes cut in its own run) |

`@path` imports are expanded at start, so they save nothing. A plain link is
read only when the agent chooses to, so a link saves context only if the root
says when to follow it. Skills load their name (and, in most versions, their
description) at start and their body on demand in all three tools.

### Sizes today (bytes)

| File | Bytes | Over 22,000 by |
|---|---:|---:|
| `AGENTS.md` (root; `CLAUDE.md` links to it) | 94,503 | 72,503 |
| `tests/AGENTS.md` | 158,952 | 136,952 |
| `modules/AGENTS.md` | 132,653 | 110,653 |
| `pkgs/AGENTS.md` | 98,108 | 76,108 |
| `installer/AGENTS.md` | 11,798 | — |
| `docs/AGENTS.md` | 9,898 | — |

The cap is **22,000 bytes** for every `AGENTS.md` in the tree. That leaves
2,000 bytes of headroom under agy's 24,000. Codex's 32,768-byte budget is
for the whole chain it loads (root plus the registers down to the launch
directory), so the check also enforces root plus any one register at most
32,768 bytes; in practice the root and each register land near 16,000
(added after the plan review).

### Where moved text goes

Three destinations, by kind of text:

1. **The rule itself stays in its register**, in a line or two: what to do
   and what to never do, with the issue number.
2. **Histories, worked cases and measurements go to `docs/internals/`**,
   which already holds reasoning moved out of code (`docs/internals/flake.md`,
   `workflows.md`). It is excluded from the published site
   (`docs/_config.yml`, `exclude: - internals`), so no sidebar list has to
   name the new pages. `checks.why-pointers` already resolves
   `Why: docs/internals/<file>.md#<anchor>`. New pages:
   - `docs/internals/lessons/<NN>-<slug>.md`, one per root section whose body
     moves (for example `01-prove-your-check-fails.md`);
   - `docs/internals/modules/{nixos,home,apps,lessons}.md`;
   - `docs/internals/pkgs/{patching,lessons}.md`;
   - `docs/internals/tests/<topic>.md`, grouped by the check families already
     used in `tests/AGENTS.md` (VM boot and hang detection, install and
     installer checks, ledgers and pins, the box/plugin checks, shell traps);
   - `docs/internals/ci.md` only if `.github/AGENTS.md` itself would exceed the
     cap.
3. **Task-type lessons go into the `nixarchy-contribute` skill**
   (`.agents/skills/nixarchy-contribute/`, linked to Claude Code by
   `.claude/skills/nixarchy-contribute`), as new subfiles linked from its
   `SKILL.md` task table: `carries.md` (edge carries, both pins,
   `edge-candidate`, dispatch rules, now in root §8) and `ci.md` (runners,
   concurrency groups, cancelled/timeout/eviction, the cache allowlist, now
   in §4, §6 and §13). The existing `testing.md`, `environment.md` and
   `lessons.md` gain links to the moved `docs/internals/` pages. One skill
   with more subfiles, not new skills: one description in every session's
   start-up list instead of three, and the task table already routes here.

### The root `AGENTS.md` (target about 18–20 KB)

- A short header: what the file is, the register table (adding
  `.github/AGENTS.md`), and three new lines:
  - **"Before editing under a folder, read every `AGENTS.md` from the root
    down to it."** Codex and agy see a folder's register only this way.
  - The task → file table: carry → skill `carries.md`; CI or a workflow →
    `.github/AGENTS.md` and skill `ci.md`; a VM check → `tests/AGENTS.md`
    and skill `testing.md`; a module → `modules/AGENTS.md`; a package or
    patch → `pkgs/AGENTS.md`; the installer → `installer/AGENTS.md`.
  - "History and cases for section N: `docs/internals/lessons/NN-*.md`."
- **"Write back what cost you an hour"**, rewritten: a new lesson replaces,
  merges with, or becomes a check for an existing one before anything is
  appended; the rule goes in the register (one or two lines), the story in
  `docs/internals/`, a task-type lesson in the skill; and every register
  stays under 22,000 bytes (`checks.register-size`).
- **All 14 headings stay word for word, with their numbers** (`## 1. Prove
  your check fails` … `## 14. Coexist with the user's own config`).
  `checks.contribute-skill` matches `§N (Title)` against them, and 97 files
  cite a section number or a register anchor (`build.yml`, `install-check.yml`,
  `generated-checks.sh`, `edge-report.sh`, `tests/options.nix`,
  `modules/*.nix`, the PR template, the skill, `docs/internals/`). No
  `Why:` pointer targets the root by anchor, so no root anchor has to
  survive. Each section keeps its rule and links its history page.

Section by section (bytes today → disposition):

| § | Bytes | Stays in root | Moves to |
|---|---:|---|---|
| Write back | 1,744 | rewritten (above) | — |
| 1 | 5,684 | the four-step contract, one line per trap name | `lessons/01-…` (the trap stories) |
| 2 | 2,789 | the rule and the three probe layers | `lessons/02-…` (#202, #656, #2205) |
| 3 | 1,935 | "name the variable, vary it at the cheapest layer" | `lessons/03-…` |
| 4 | 12,870 | "add `checks.<name>` and stop"; a check nothing runs | CI machinery → `.github/AGENTS.md`; shell traps (`mapfile`, format widening, fail-open lists, derived numbers) → `lessons/04-…` |
| 5 | 12,041 | one line per trap (worktree, `git add`, committed tree, `/mnt/data/vmtest`, `checkout HEAD --`, `nix fmt` after edit) | `lessons/05-…` |
| 6 | 19,005 | the local-build tier table and the runner-busy command | runner and concurrency mechanics, memory measurement → `.github/AGENTS.md` and skill `ci.md`; history → `lessons/06-…` |
| 7 | 3,029 | as is, shortened | — |
| 8 | 9,799 | commit subject, no `wip:`, closing keywords, skip-CI marker, `--merge` for branch merges | edge carry flow → skill `carries.md`; history → `lessons/08-…` |
| 9 | 3,608 | rebase after a merge; read the bus first; redaction | bus detail → `share/agent-bus/README.md` (exists) |
| 10 | 1,722 | as is | — |
| 11 | 1,714 | as is | — |
| 12 | 7,026 | check the premise; search for the behaviour; milestone and area label | board mechanics → `docs/internals/workflows.md` (exists) |
| 13 | 6,203 | a one-line index | `lessons/13-…` |
| 14 | 2,616 | the rule and the fixture requirement | `lessons/14-…` |

### The directory registers

- **`installer/`, `docs/`**: already under the cap; unchanged.
- **`modules/AGENTS.md`** (13 sections): keeps Intent, Working here (both
  shortened), and one paragraph per remaining section with a link. The three
  per-file sections (`modules/nixos.nix` 43 KB, `modules/home.nix` 36 KB,
  `modules/apps.nix` 35 KB) move whole to
  `docs/internals/modules/{nixos,home,apps}.md`; the incident sections to
  `docs/internals/modules/lessons.md`.
- **`pkgs/AGENTS.md`** (59 sections): keeps Intent and the patch rules from
  "Patching upstream" as a short list; the section itself (27 KB) moves to
  `docs/internals/pkgs/patching.md` and the dated incident sections to
  `docs/internals/pkgs/lessons.md`.
- **`tests/AGENTS.md`** (88 sections): keeps Intent, a shortened Working
  here, and a table "check → what it covers → its notes page". The per-check
  sections move to `docs/internals/tests/<topic>.md`.
- **New `.github/AGENTS.md`** (with a `CLAUDE.md` symlink, as #836 requires):
  CI gates, `generated-checks.sh` claimed/exempt, the cache allowlist and
  budget, `root-flake.sh`, runners and concurrency groups, how to tell
  cancelled from timeout from eviction, the API budget (#1948). Under the
  cap; overflow goes to `docs/internals/ci.md`.

**Re-pointing `Why:` pointers.** About 225 pointers target the three large
registers: 108 into `modules/AGENTS.md`, 85 into `pkgs/AGENTS.md`, 31 into
`tests/AGENTS.md` (2 into `installer/`, unchanged). A moved section keeps its
heading, so its anchor is unchanged and only the path in the pointer changes.
A one-off script maps each anchor to the file its section moved to and
rewrites the pointers; it is not kept. `checks.why-pointers` then proves
every pointer opens its section. It fails on any pointer left at the old
path, which is the safety net for the move.

### `checks.register-size` (new, cheap)

`tests/register-size.py`, wrapped by `tests/register-size.nix` and added to
`uniformChecks` in `flake.nix`. `generated-checks.sh` builds it on pull
requests with no workflow edit (§4). It walks the source (skipping `.git`,
`intent`, `spec`, `plan`, `result`) and fails, naming the file, when:

1. an `AGENTS.md` is over 22,000 bytes;
2. an `AGENTS.md` has no sibling `CLAUDE.md` symlink resolving to it (#836's
   failure: a register Claude Code never loads);
3. the root `AGENTS.md` lacks the line "read every `AGENTS.md` from the root
   down to it", matched as a fixed string.

Like `contribute-skill.py`, it carries a self-test: fixture trees that must
fail for each rule (a 22,001-byte register; a `CLAUDE.md` that is a copy, not
a link; a register with no `CLAUDE.md`; a root without the line) and one that
must pass. The red proof is the live tree before the split (four files over
the cap) plus a one-byte pad of `installer/AGENTS.md` past the cap after it.

### The status command

`.github/scripts/status.sh`, run as `bash .github/scripts/status.sh` from the
repository; the root's task table names it. Read-only, one screen. It spends
**four GitHub API requests**, whatever the number of PRs:

1. one GraphQL query: open pull requests (number, title, draft, head branch,
   `mergeable`, auto-merge, the head commit's `statusCheckRollup` state)
   plus the open issues labelled `omarchy-edge` or `omarchy-edge-held`;
2. REST `actions/workflows/omarchy-edge.yml/runs?per_page=1`: the newest edge
   run and its conclusion;
3. REST `actions/runs?status=in_progress`: runs in flight;
4. REST `actions/runners`: which self-hosted runners are busy.

It prints sections for pull requests, edge, CI in flight, runners and
artifacts. Artifacts waiting for approval cost no API request. `git fetch -q
origin` refreshes the remote branches, and for each branch updated in the
last 30 days that is ahead of `origin/main`, `git diff --name-only
--diff-filter=AM origin/main...origin/<branch> -- intent spec plan` lists its
artifacts. The `status:` line from `git show` gives each one's state: drafts
are flagged "waiting for approval", and an approved intent with no spec reads
"next: spec".

**When the API does not answer**, each request is captured as
`reply=$(gh …) || { unavailable "<section>"; }` (never `mapfile < <(…)`,
§4). The section prints `UNAVAILABLE: <section> (gh exit N)`, never "none",
and the script exits 2 at the end. Variables avoid names the environment
exports, such as `out` (§5, #1942).

`checks.status-command` (`tests/status-command.nix`, in `uniformChecks`) runs
the real script against a stub `gh` serving fixture JSON, the pattern
`tests/edge-report.nix` uses, and a scratch git repository with an `origin`
holding one branch with a draft intent. Cases:

- (a) the fixtures print the PR row, the edge state and the draft intent;
- (b) the GraphQL call fails, and the script prints `UNAVAILABLE` and exits 2,
  not "no open pull requests";
- (c) the stub logs its calls, and the check asserts at most four.

## Alternatives rejected

- **A word budget** (12,000 / 15,000, as first approved): 12,000 words is
  about 75 KB, which Codex and agy would still cut silently. Bytes are what
  the tools cap.
- **`@path` imports from the root**: they are expanded at start, so they save
  nothing and still overflow the caps.
- **More directory `AGENTS.md` files** (`modules/services/`,
  `pkgs/omarchy/`, …): Codex and agy load none of them from a root launch, and
  Claude Code loads them only when a file there is read. Task-type lessons cut
  across folders, so a skill reaches them from any directory. Only
  `.github/` is added, because CI work starts there and its lessons are
  currently the largest part of the root.
- **New narrow skills** (`nixarchy-ci`, `nixarchy-carries`): each adds a
  description to every session's start-up list. Subfiles of the skill that
  already routes contributors cost nothing until read.
- **Raising Codex's `project_doc_max_bytes`**: it fixes one tool on one
  machine. agy, other contributors and CI agents keep the cut.
- **Renumbering the sections while merging them**: 97 files cite a section number or anchor, and
  `contribute-skill` matches titles; keeping all 14 headings costs a few
  hundred bytes.

## Risks

- **An agent never opens the page that holds the rule it needed.** Mitigation:
  the rule itself stays in the register, and only the history moves; the root
  tells the agent which file to read for which task.
- **Codex and agy launched at the root still miss a folder's register** unless
  they follow the read-the-chain line. That is an instruction, not a
  mechanism; Claude Code alone loads it automatically.
- **Lost reasons while shortening.** Every moved section moves whole (a
  verbatim move, not a rewrite), and only the rule left behind is shortened.
  The review compares the removed text with the moved text.
- **A large diff.** About 400 KB of text moves across roughly 20 new files.
  Moves and pointer rewrites go in separate commits from the rewritten rules,
  so a reviewer can check a move with `git diff --color-moved`.
- **Conflicts with edge.** Edge merges `main` and carries its own register
  edits (§8). Land the split when `edge-candidate` has no waiting carry that
  touches the registers, and let edge's next merge take `main`'s side.
- **Wrong caps.** If a tool's cap changes, one number in `register-size.py`
  moves.
- **The status command** uses the owner's token and is read-only; it prints
  no tokens or environment.

## Verification

- **O1** (every always-loaded file fits): `checks.register-size` passes on the
  split tree. Red: it fails on today's tree naming the four oversized files,
  and on a one-byte pad of `installer/AGENTS.md` past 22,000. Its self-test
  fixtures fail for a copied `CLAUDE.md` and a missing root line.
- **O2** (root holds rules, a table and the chain line; histories and
  task-type lessons moved; no reason lost; references valid):
  - `checks.why-pointers` passes after the pointer rewrite, and fails if one
    rewrite is reverted;
  - `checks.contribute-skill` passes with the 14 headings and the new skill
    subfiles, and fails if a heading is renamed;
  - `git diff --color-moved` shows every removed history paragraph as moved;
  - a fresh Codex `ask` launched at the root answers a question whose rule
    lives in `tests/AGENTS.md` after following the chain line, logged in the
    plan's evidence.
- **O3** (one-screen status): `checks.status-command` case (a); one live run
  by the manager, with its output in the PR, no tokens shown.
- **O4** (fixed API cost; honest failure): `checks.status-command` cases (b)
  and (c). Red: replacing an `unavailable` guard with `|| true` fails (b), and
  a fifth call fails (c).

## Owner decisions (2026-12-16)

- The 22,000-byte cap and one skill with subfiles (carries.md, ci.md) rather than new skills are accepted.
