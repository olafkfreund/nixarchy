---
status: approved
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

- **O1.** `nix-skills` is at its newest commit, and the daily job may move it from now on.
- **O2.** The review shows "at main" or "N behind main" for every own input that follows a branch.
- **O3.** An own input that has lacked an upstream commit for more than 48 hours is a finding.
  The exception is `mcp-nixarchy`, held on a release tag, where a newer tag is the finding.

## Design

- `nix-skills` is pinned to the full commit f5c8e8b3b3255e323e5b84192d0b6ed2e79ef4f4 and
  leaves `held`. The hold existed so the pin stays at or after the MIT licence (nix-skills#33);
  moving forward keeps that. The chosen commit's `LICENSE` is read before it is pinned.
  Later bumps are not checked for a licence change; the repository is ours.
- `mcp-nixarchy` stays held on its release tag: v3.2.1 is both its newest release and its
  newest commit. A newer tag is already a finding.
- `pkgs/flake-pins.py` keeps its output, which `flake-update.yml` also reads. In
  `pkgs/review.sh`, an input of ours with no ref reads its locked commit from `flake.lock`
  and goes through `rev_verdict`, like a commit pin.
- `rev_row` measures how long the oldest missing commit has existed. The limit stays more than
  7 whole days for other people's repositories. Ours get more than 48 hours, counted in
  seconds because whole days would round it up to 72: the job runs daily, so this means it
  is not landing. The comment above `rev_row` changes with it.
- A commit pin that sits exactly on the newest release tag skips `rev_verdict` today and says
  only "at vX". For our own inputs it goes through `rev_verdict` too, with that text as the note.

Rejected: following branches instead of commits in `flake.nix` (the lock pins them either
way), and updating more than once a day (every bump costs a full CI run).

Risks: skill text from `nix-skills` reaches every machine's agents without a review of its
own, as our other inputs do. A new or removed skill there needs a docs row, which
`readme-counts.sh` checks, so that day's own-inputs PR fails. The job opens nothing new while that PR
is open, so all our inputs wait until someone adds the row to the PR branch and merges it. O3
reports the wait after 48 hours. Accepted because `nix-skills` last changed on 2026-09-24;
splitting the PR per input would cost a full CI run each.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 nix-skills is current | `checks.pin-fix`: `--own` lists `nix-skills commit`; the locked commit equals `git ls-remote` HEAD on the day it merges | pre-merge |
| O2 branch-following inputs show their state | `pkgs/review.sh` run against GitHub shows it for ai-mirror, nixi and nixi-companion | pre-merge |
| O3 more than two days behind is a finding | `checks.review-pins` fixtures at exactly 48 hours and one second more, and a pin on its newest tag with an older missing commit | pre-merge |

## Steps

1. `flake.nix` (the `nix-skills` url), `flake.lock`, `data/own-inputs.nix`, `tests/pin-fix.nix`
   (the real-tree lines), and the skill count and table in `README.md`, `docs/index.md`,
   `docs/llms.txt`, `docs/manual/ai.md` → verify by `checks.pin-fix`, `checks.skills-relink`,
   `.github/scripts/readme-counts.sh --check`
   Deps: none
   Traps: `nix flake update nix-skills` only; the count script reads the pinned tree
   Skills: none
2. `pkgs/review.sh` (`rev_row`, the `ref)` branch, the `identical)` arm) and
   `tests/review-pins.nix` → verify by `checks.review-pins`. New fixtures run the input loop with a stub `gh`:
   one of our inputs with no ref, somebody else's with no ref, and one of ours on its newest tag; they
   assert which commit is compared. Red with the limit back at 7 days, with the `ref)`
   dispatch removed, and with the `identical)` change removed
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

- 1: 89c109d5
- 1: `nix build .#checks.x86_64-linux.{pin-fix,skills-relink}` → rc 0
- 1: `.github/scripts/readme-counts.sh --check` → rc 0
- 2: 79feba48
- 2: `nix build .#checks.x86_64-linux.{review-pins,grep-q-pipefail}` → rc 0
- 2 red: `review-pins with our limit back at a week` → "4 behind main" is ok where a finding is expected
- 2 red: `review-pins without the ref dispatch` → the row says "10d old", ok
- 2 red: `review-pins without the identical change` → the row says "at v1.0.0", ok
- 2 red: `review-pins with an unpaged compare` → our rows read "not comparable", ok
- O1: `git ls-remote nix-skills HEAD` → f5c8e8b3b325, the locked commit, on 2026-12-23
- O2: `bash pkgs/review.sh` → ai-mirror "1 behind master", nixi "at master", nixi-companion "8 behind main"
- O3: `review-pins` → ok at 48 hours, a finding one second later

## Review triage

- codex-plan r1: 6 findings
- codex-plan r1 F1 [blocker] O3 misses a pin exactly on the newest release => fixed (plan/2026-12-23-2395-own-inputs-current.md)
- codex-plan r1 F2 [blocker] a new skill can stall every own input => fixed (plan/2026-12-23-2395-own-inputs-current.md)
- codex-plan r1 F3 a fixed commit does not prove freshness => fixed (plan/2026-12-23-2395-own-inputs-current.md)
- codex-plan r1 F4 whole-day rounding turns 48 hours into 72 => fixed (plan/2026-12-23-2395-own-inputs-current.md)
- codex-plan r1 F5 the red check does not cover the input loop => fixed (plan/2026-12-23-2395-own-inputs-current.md)
- codex-plan r1 F6 the licence claim is too strong => fixed (plan/2026-12-23-2395-own-inputs-current.md)
- codex-diff r1: 1 finding
- codex-diff r1 F1 past 250 missing commits the compare omits the oldest => fixed (pkgs/review.sh)
