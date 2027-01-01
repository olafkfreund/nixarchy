---
status: approved
issue: 2274
tiers:
  1: "standard: a small change to a root service, checked by a VM test that gains two assertions"
  2: "light: one paragraph of documentation"
reviewers:
  - codex (plan)   # the default plan reviewer: step 1 is not light
  - codex (diff)   # the default diff reviewer: another provider than the one that wrote it
files:
  - plan/2027-01-01-2274-resume-session.md
  - modules/gvfs-sleep.nix
  - tests/gvfs-sleep.nix
  - docs/internals/tests/vm-boot.md
dependencies: []
---

# Plan: waking from sleep no longer opens a login session

## Why

Edge run 53098251325 failed in `greetd`: 60 seconds after logging out, `loginctl` still listed the user. The code
was the same as in the green run before it, except for the date in a version string, so the failure depends on timing.

The cause is ours, from #2459. After a resume, `nixarchy-gvfs-sleep` runs
`systemctl --user --machine=<uid>@ try-restart gvfs-daemon.service` for every `/run/user/*/bus`. For a user,
`--machine` starts `systemd-stdio-bridge` in a full PAM `login` session. The logs of both runs show what follows:

- The session gets its own gnome-keyring-daemon, and that keeps the session open (green run: the greeter's session 5
  lived from 36 s to 65 s, until its keyring was killed).
- A user who has just logged out can still have the socket file: systemd cannot remove `/run/user/1000` while the
  user's slice is frozen. The PAM session then starts a new user manager for them. In the red run that was session 5
  of `omarchy`, and it kept the user listed after the real login had ended.

So on a real machine each wake from sleep can leave an extra login session with a second keyring daemon.

## Proposed outcome

- **O1.** Waking from sleep opens no login session.
- **O2.** Waking from sleep does not start the user manager of someone who is logged out.
- **O3.** gvfs still comes back after the wake for a user who is logged in.

## Design

Run `systemctl --user` as the user with `setpriv`, which changes the user and group and involves no PAM:

`setpriv --reuid=$uid --regid=<group of the runtime dir> --clear-groups env XDG_RUNTIME_DIR=/run/user/$uid systemctl --user --no-block try-restart gvfs-daemon.service`

It talks to the manager's private socket. Where no manager runs, the connection is refused and nothing starts.

Rejected:

- `systemctl is-active user@<uid>.service` before the old command: fixes O2, not O1.
- `runuser`: it opens a PAM session too.
- Loosening the greetd test, or only rerunning edge: the test found a real bug.

Risk: on resume gvfs might not return if the call fails; O3's existing assertion covers that.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 no login session after a wake | `checks.gvfs-sleep`: logind records no new session from before the freeze to after the hook has ended | pre-merge |
| O2 no user manager for a logged-out user | `checks.gvfs-sleep`: systemd records no start of `user@1001` in that time, although its socket file exists | pre-merge |
| O3 gvfs comes back | `checks.gvfs-sleep`: the mount returns | pre-merge |

`checks.greetd` in the next edge run confirms it where it was found.

## Steps

1. `tests/gvfs-sleep.nix`: add a user `bob` (uid 1001, no linger) with a dead `/run/user/1001/bus` socket; after the
   thaw and the mount's return, read logind's session-start records and systemd's records for `user@1001.service` since a cursor taken before the
   freeze, and assert that both are empty. Read both before judging either, so the run against the old module shows
   each failure. Run it against the old module and see it fail. Then change `modules/gvfs-sleep.nix` as designed → verify by
   `nix build .#checks.x86_64-linux.gvfs-sleep`.
   Deps: none
   Traps: AGENTS.md §1 and §6 (a VM check: no busy runner, at most two); `''${` escapes in Nix strings.
   Skills: none
2. `docs/internals/tests/vm-boot.md`, `gvfs-sleep`: one bullet on why `--machine` must not come back → verify by reading it
   and `nix fmt -- --ci`.
   Deps: 1
   Traps: none
   Skills: none

## Tests

`nix build .#checks.x86_64-linux.gvfs-sleep`, `nix fmt -- --ci`, `statix check .`, `deadnix --fail .`.

## Rollback

Revert the commit.

## Deviations

None yet.

## Evidence

- 1: efa7dde1
- 1: `nix build .#checks.x86_64-linux.gvfs-sleep` → rc 0, "sessions opened by the wake: ''; bob's user manager: ''"
- 1 red: `gvfs-sleep with the old module` → "the wake opened a login session: New session '5' of user 'bob' with class 'manager'", and systemd recorded "Starting User Manager for UID 1001"
- 2: docs/internals/tests/vm-boot.md
- O1: `nix build .#checks.x86_64-linux.gvfs-sleep` → rc 0, no session record
- O2: `nix build .#checks.x86_64-linux.gvfs-sleep` → rc 0, no record for user@1001
- O3: `nix build .#checks.x86_64-linux.gvfs-sleep` → rc 0, gvfs is mounted again after the wake

## Review triage

- codex-plan r1: 2 findings
- codex-plan r1 F1 [blocker] O2 samples is-active and can miss a manager that started and ended => fixed (tests/gvfs-sleep.nix)
- codex-plan r1 F2 [blocker] O1 counts lines naming one program instead of session starts => fixed (tests/gvfs-sleep.nix)
- codex-diff r1: 1 finding
- codex-diff r1 F1 [blocker] a bare sleep fails the sleep-reasons check => fixed (tests/gvfs-sleep.nix)
