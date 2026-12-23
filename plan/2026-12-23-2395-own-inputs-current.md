---
status: draft
issue: 2395
tiers:
  1: "standard — one pin, its hold entry, its test line and three docs; more than two files"
  2: "standard — new branch in the review's input loop and a changed threshold, with fixtures"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "codex (diff) — agent-team diff review"
files:
  - plan/2026-12-23-2395-own-inputs-current.md
  - flake.nix
  - flake.lock
  - data/own-inputs.nix
  - tests/pin-fix.nix
  - pkgs/review.sh
  - tests/review-pins.nix
  - README.md
  - docs/index.md
  - docs/llms.txt
  - docs/manual/ai.md
  - modules/nixos.nix     # only if its option text states a skill count
dependencies:
  - flake.nix
  - flake.lock
---

# Plan: our own inputs are always current, and the review says when one is not

## Why

The daily `own-inputs` job (#2301) moves our own flake inputs to their newest commit.
`nix-skills` is held out of it, so it sits 146 commits behind and lacks two skills. And the
nightly review never reports an own input as behind: a commit pin says "N behind main" but
is always `ok`, and `ai-mirror`, `nixi` and `nixi-companion`, which follow a branch, show
only an age.

## Proposed outcome

- **O1.** `nix-skills` is at its newest commit, and the daily job moves it from now on.
- **O2.** The review shows "at main" or "N behind main" for every own input that follows a branch.
- **O3.** An own input that has lacked an upstream commit for more than two days is a finding.

## Design

- `nix-skills` is pinned to the full commit f5c8e8b3b3255e323e5b84192d0b6ed2e79ef4f4 and
  leaves `held`. The hold existed so the pin stays at or after the MIT licence (nix-skills#33);
  moving forward keeps that, and `modules/home.nix` copies `LICENSE`, so a tree without
  it fails the build.
- `mcp-nixarchy` stays held on its release tag: v3.2.1 is both its newest release and its
  newest commit. A newer tag is already a finding.
- `pkgs/flake-pins.py` keeps its output, which `flake-update.yml` also reads. In
  `pkgs/review.sh`, an input of ours with no ref reads its locked commit from `flake.lock`
  and goes through `rev_verdict`, like a commit pin.
- `rev_row` counts how long the oldest missing commit has existed. The limit is 7 days for other
  people's repositories and becomes 2 for ours: the job runs daily, so two days means it is
  not landing. The comment above `rev_row` changes with it.

Rejected: following branches instead of commits in `flake.nix` (the lock pins them either
way), and updating more than once a day (every bump costs a full CI run).

Risks: skill text from `nix-skills` reaches every machine's agents without a review of its
own, as our other inputs do. A new skill there changes the documented count, so
that day's own-inputs PR fails until the docs are updated; after two days O3 reports it.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 nix-skills is current | `checks.pin-fix`: `--own` lists `nix-skills commit`; the lock holds f5c8e8b | pre-merge |
| O2 branch-following inputs show their state | `pkgs/review.sh` run against GitHub shows it for ai-mirror, nixi and nixi-companion | pre-merge |
| O3 more than two days behind is a finding | `checks.review-pins` fixtures either side of the limit | pre-merge |

## Steps

1. `flake.nix` (the `nix-skills` url), `flake.lock`, `data/own-inputs.nix`, `tests/pin-fix.nix`
   (the real-tree lines), and the skill count and table in `README.md`, `docs/index.md`,
   `docs/llms.txt`, `docs/manual/ai.md` → verify by `checks.pin-fix`, `checks.skills-relink`,
   `.github/scripts/readme-counts.sh --check`
   Deps: none
   Traps: `nix flake update nix-skills` only; the count script reads the pinned tree
   Skills: none
2. `pkgs/review.sh` (`rev_row`, the `ref)` branch) and `tests/review-pins.nix` → verify by
   `checks.review-pins`, red with the limit back at 7 days and red with the owner test removed
   Deps: none
   Traps: build `checks.grep-q-pipefail` after a shell edit; owner names compare without case
   Skills: none

## Post-merge

1. `main` goes to edge through `edge-candidate`; when edge is green, bump nixarchy in
   nixos_config and deploy p620 and razer. p510 needs the owner's word.
2. The next nightly review shows the new rows.

## Tests

- The checks above, the generated checks, `nix fmt -- --ci`, statix, deadnix.

## Rollback

Revert the commit.

## Deviations

None yet.

## Evidence

## Review triage
