---
status: approved
issue: 2398
intent: intent/2026-12-23-2398-superwhisper-mic.md
---

# Spec: a laptop with Superwhisper lets its sound chip sleep

## What was measured first (2026-12-23)

Upstream's script, from v4.6.2 and from quattro 30b046f, run in throwaway homes with stub commands:

| Case | Result |
|---|---|
| no choice made | `keepMicrophoneReady` false, the other key kept |
| set to true | file unchanged |
| service running | no file edit; it calls `superwhisper audio set keepMicrophoneReady false` |
| service starting | exits 75, to be tried again |
| preferences file links into the Nix store | **exits 1**: it cannot write its temporary file there |

The Superwhisper 1.2.0 we package contains the `keepMicrophoneReady` setting.

The last case is worse than the intent says. `omarchy-migrate-user` stops at the first script that
fails and tries again at the next run. The file stays read-only, so this migration never finishes
and **every later migration is blocked for that user**. `edge` has this today.

## Design

1. **Upstream's script with one guard in front** (`run = "edited"` in `data/user-migrations.nix`,
   its case in `pkgs/omarchy/user-migrations.nix`). The guard sources our
   `nixarchy-store-owned.sh`. When `store_owned` says the preferences file is Home Manager's, it
   prints that `keepMicrophoneReady` belongs in the user's configuration and exits 0. The rest of the
   script stays upstream's, so its updates still arrive.
2. **One row for both branches.** `main`'s `declined` row and `edge`'s `edge = "only"` row become the
   same `ported` row.
3. **A case in `tests/user-migrations/run`**, which `checks.user-migrations` already builds. It uses
   the harness's stubs, with a `systemctl` stub that reports the service state.

The guard runs before the service check, so a running Superwhisper is not told to change a file it
cannot write.

The runner does not change. A 75 holds back later migrations until the next run, which is what
upstream's own runner does.

## Alternatives rejected

- **Upstream's script unchanged:** blocks later migrations for a store-managed file.
- **Our own rewrite:** more code, and it would miss upstream's fixes (quattro changed this script
  this week).
- **The runner carries on after a failure:** changes the order guarantee for every migration.
- **Leave it declined on `main`:** laptops keep the microphone open, and `edge` keeps the bug.

## Risks

- A user on `edge` whose migration already ran is not affected: its marker exists.
- With the guard, a store-managed file is marked done. If the user later stops managing it, the
  setting is not changed for them. The message says what to set.
- Home Manager's own WirePlumber links do not match upstream's `*/superwhisper/*` pattern unless
  they point straight into a Superwhisper tree. The test pins that.

## Coexistence

A user may manage `preferences.json` or `wireplumber.conf.d` with Home Manager. O3 and O5 cover both.

## Verification

All in `checks.user-migrations`, on `main`'s pin and on edge's:

- O1: no choice made, service stopped: the setting is false and the other keys are equal. Service
  running: one `superwhisper audio set` call and no file edit.
- O2: `true` stays, byte for byte.
- O3: a link into a Superwhisper tree is removed; an unrelated link and a plain file stay.
- O4: no battery, and no Superwhisper: the home is unchanged.
- O5: a store-managed file is unchanged, the message is printed, and the next listed migration runs.
  Red with the guard removed.
- O6: `checks.user-migrations-ledger` accepts the one row under both pins.
