---
status: draft
issue: 2398
spec: spec/2026-12-23-2398-superwhisper-mic.md
tiers:
  1: "standard — a test case with stubs in the existing harness"
  2: "heavy — a migration that edits a file in the user's home"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "codex (diff) — agent-team diff review"
files:
  - intent/2026-12-23-2398-superwhisper-mic.md
  - spec/2026-12-23-2398-superwhisper-mic.md
  - plan/2026-12-23-2398-superwhisper-mic.md
  - pkgs/omarchy/user-migrations.nix
  - data/user-migrations.nix
  - tests/user-migrations/run
dependencies: []
---

# Plan: a laptop with Superwhisper lets its sound chip sleep

Omarchy's migration `1797249403` sets Superwhisper's `keepMicrophoneReady` to false on laptops, for
users who never chose. `main` declines it. Edge runs it untested, and there a preferences file that
Home Manager manages makes it exit 1, which blocks every later migration for that user.

Decisions from the spec:

- Upstream's script runs with one guard. When our `store_owned` helper says the preferences file is
  Home Manager's, it prints which setting to write and exits 0.
- The guard comes before the service check, so a running Superwhisper is not told to change a file it
  cannot write.
- One `ported` row serves both branches. The runner does not change: exit 75 still holds the queue
  until the next run, as upstream's does.
- A store-managed file is marked done.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 no choice made becomes false, the rest is unchanged | `checks.user-migrations`: service stopped, and service running (one `superwhisper audio set` call, no file edit) | pre-merge |
| O2 an explicit true stays | the same check, byte for byte | pre-merge |
| O3 only links into a Superwhisper tree go | the same check: an unrelated link and a plain file stay | pre-merge |
| O4 no battery or no Superwhisper changes nothing | the same check | pre-merge |
| O5 a store-managed file is left alone and later migrations run | the same check, red with the guard removed | pre-merge |
| O6 both branches behave the same | `checks.user-migrations-ledger` and `checks.user-migrations` on main's pin and on quattro 30b046f | pre-merge |

## Steps

1. `tests/user-migrations/run`: `case_1797249403`, called with the other cases. It writes its own
   `systemctl`, `omarchy-battery-present` and `omarchy-pkg-present` stubs into `$HOME/bin`, as
   `case_1677` does, and runs only this id through `run_ids`. For O5 the list has a second, harmless
   entry after it, which must run → verify by `checks.user-migrations`, first with the row set to
   `ported` and `run = "upstream"`: the O5 case must be red
   Deps: none
   Traps: the store file for O5 must be a real store path (`pkgs.writeText`-style, or a file already
   in the harness's inputs), because `store_owned` looks for `/nix/store/`; no `grep -q` on a pipe
   Skills: nixarchy-contribute
2. `pkgs/omarchy/user-migrations.nix`: an `edited` case for `1797249403` that puts the guard after
   upstream's `[[ -f $superwhisper_prefs ]] || exit 0` line with `--replace-fail`, so a rewritten
   script stops the build. `data/user-migrations.nix`: the row becomes `ported`, `run = "edited"` →
   verify by `checks.user-migrations` and `checks.user-migrations-ledger`
   Deps: 1
   Traps: the helper is sourced from the tree, as `iconGuard` does; the script runs under `set -euo
   pipefail`
   Skills: nixarchy-contribute

## Post-merge

1. Carry to edge, where this row replaces the `edge = "only"` one, and drop that marker.
2. p620 and razer get it with the next nixarchy bump. p510 is not touched.

## Tests

`user-migrations`, `user-migrations-ledger`, `grep-q-pipefail`, `register-size`, then the generated
checks; `nix fmt -- --ci`, statix, deadnix. The same two migration checks in a scratch tree on
quattro 30b046f, for O6.

## Rollback

Revert the PR: `main` declines the migration again. A preference already set to false stays false; the
user turns it on again with `superwhisper audio set keepMicrophoneReady true`. No other preference is
changed by the migration.

## Deviations

None yet.

## Evidence

## Review triage
