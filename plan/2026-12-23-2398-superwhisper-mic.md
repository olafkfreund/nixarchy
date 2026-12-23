---
status: approved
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

Decisions from the spec, with three additions from the plan review (marked **new**):

- Upstream's script runs with a guard. When our `store_owned` helper says the preferences file is
  Home Manager's, it prints which setting to write and exits 0.
- **New:** the guard asks the same about the file's folder. When Home Manager links the whole folder
  to the user's own dotfiles, the file itself looks ordinary.
- **New:** a `wireplumber.conf.d` or `wireplumber/scripts` folder that Home Manager owns is skipped
  when links are removed. Upstream's `rm` fails there and would block later migrations for good
  (reproduced: exit 1). Only the folder is asked about: Superwhisper's own links point into the Nix
  store here, and those must still go.
- **New:** a preferences file that is not a JSON object is left alone with a message. Upstream exits
  5 on it at every login (reproduced).
- The guard comes before the service check, so a running Superwhisper is not told to change a file it
  cannot write.
- One `ported` row serves both branches. The runner does not change: exit 75 still holds the queue
  until the next run, as upstream's does.
- A store-managed file is marked done.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 no choice made in an existing file becomes false, the rest is unchanged | `checks.user-migrations`: service stopped, the file; service running, exactly one `superwhisper audio set keepMicrophoneReady false` and no file edit. What the running app then saves is its own, and not tested | pre-merge |
| O2 an explicit true stays | the same check, byte for byte | pre-merge |
| O3 only links into a Superwhisper tree go | the same check: a link into a store path's `superwhisper/` tree goes; an unrelated link and a plain file stay | pre-merge |
| O4 no battery or no Superwhisper changes nothing | the same check, comparing the preferences and WirePlumber trees (the runner still writes its marker) | pre-merge |
| O5 a managed file is left alone and later migrations run | the same check, five cases: file link, folder link to a writable dotfiles folder, managed WirePlumber folder, a file that is not an object, and "starting" (75), where both markers are absent and then both appear. The first four are red with the guards removed | pre-merge |
| O6 both branches behave the same | `checks.user-migrations-ledger` and `checks.user-migrations` on main's pin and on quattro 30b046f | pre-merge |

## Steps

1. `tests/user-migrations/run`: `case_1797249403`, called with the other cases. It writes its own
   `systemctl`, `omarchy-battery-present` and `omarchy-pkg-present` stubs into `$HOME/bin`, as
   `case_1677` does, and runs through `run_ids`. For O5 a second
   listed migration that both pins have runs after it, and its marker must appear → verify by `checks.user-migrations`, first with the row set to
   `ported` and `run = "upstream"`: the first four O5 cases must be red
   Deps: none
   Traps: the store file for O5 must be a real store path (`FIXTURE_A` is one), because `store_owned` looks for `/nix/store/`; no `grep -q` on a pipe
   Skills: nixarchy-contribute
2. `pkgs/omarchy/user-migrations.nix`: an `edited` case for `1797249403` that puts the guard after
   upstream's `[[ -f $superwhisper_prefs ]] || exit 0` line, and the folder test on its
   `if [[ -L $wp_link ]]; then` line, both with `--replace-fail`, so a rewritten script stops the build. `data/user-migrations.nix`: the row becomes `ported`, `run = "edited"` →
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

- `tests/user-migrations.nix` also changes: a folder linked through the store and a folder inside it
  can only come from a derivation, so the check builds both.
- The guard goes further than step 2 says, after the diff review: it looks at every folder above the
  file, not only the one it is in, and it also leaves a read-only folder outside the store alone.
  Both would otherwise change the user's own files or fail at every login.

## Evidence

- 1: tests/user-migrations/run
- 1 red: `nix build .#checks.x86_64-linux.user-migrations` with `run = "upstream"` and a `fail` that keeps going → red for managed-file, managed-folder, managed-wireplumber and not-an-object, and for no other case
- 2: pkgs/omarchy/user-migrations.nix
- 2 red: `the same run` → `managed-file: failed, so every later migration waits`; `managed-folder: changed the user's files`
- 2 red: `the new cases against the first guard` → `managed-above: removed a link from the user's dotfiles`; `read-only-prefs` and `read-only-wireplumber`: `failed, so every later migration waits`
- O1: `nix build .#checks.x86_64-linux.user-migrations` → `all cases passed` (unset, running)
- O2: `the same run` → `all cases passed` (explicit)
- O3: `the same run` → `all cases passed` (unset, plain-file)
- O4: `the same run` → `all cases passed` (no-battery, no-superwhisper)
- O5: `the same run` → `all cases passed` (managed-file, managed-folder, managed-above, managed-wireplumber, not-an-object, starting)
- O6: `nix build .#checks.x86_64-linux.{user-migrations,user-migrations-ledger}` on quattro 30b046f → `user migrations: all cases passed`

## Review triage

- codex-plan r1: 4 findings
- codex-plan r1 F1 [blocker] a folder linked through the store to writable dotfiles passes the guard => fixed (plan/2026-12-23-2398-superwhisper-mic.md)
- codex-plan r1 F2 a managed WirePlumber folder, or preferences that are not an object, still block later migrations => fixed (plan/2026-12-23-2398-superwhisper-mic.md)
- codex-plan r1 F3 a link target like ../superwhisper/../other.conf matches upstream's pattern => rejected: nothing writes such a link, and narrowing the pattern would fork upstream's script
- codex-plan r1 F4 the running-service case proves the request, not the saved result => fixed (plan/2026-12-23-2398-superwhisper-mic.md)
- codex-diff r1: 5 findings
- codex-diff r1 F1 [blocker] a store link higher up than the file's own folder is not seen => fixed (pkgs/omarchy/user-migrations.nix)
- codex-diff r1 F2 [blocker] a read-only folder outside the store fails at every login => fixed (pkgs/omarchy/user-migrations.nix)
- codex-diff r1 F3 the message test matches upstream's first line => fixed (tests/user-migrations/run)
- codex-diff r1 F4 no plain file at a path the script visits => fixed (tests/user-migrations/run)
- codex-diff r1 F5 the unchanged test drops trailing newlines => fixed (tests/user-migrations/run)
