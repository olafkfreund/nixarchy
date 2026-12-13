---
status: approved
issue: 2254
intent: intent/2026-12-13-2254-shell-session-transient.md
---

# Spec: Send nixarchy-shell-session update reminders as transient notifications

## Design

`pkgs/omarchy/nix-bin/nixarchy-shell-session`, the `deliver` branch (line 14), adds `--transient` to the one `omarchy-notification-send` call, beside `-u normal -r "$3" -p`. Nothing else changes: the id file, the replace logic and `--exec "$4/bin/omarchy-restart-shell"` stay as they are.

Both pins accept the flag the same way: `omarchy-notification-send` on main's v4.6.1 and on edge's quattro `02e7623` parses `--transient` as a bare word and sends the freedesktop hint `transient b true` (lines 55/216 and 56/225), which keeps the card out of the shell's persistent history. `-r` and `-p` are handled separately, so replacing and printing the id are unaffected.

`tests/shell-session.sh` gains one assertion on the first recorded notice: its argument list contains `--transient`. Its stub already records each call's arguments as JSON (`$TEST_NOTICES`), so this follows the `-r`/`--exec` checks beside it.

## Alternatives rejected

- **Clearing the history entry after a restart.** That would mean a second command, run at the restart, to find and remove a card in the shell's store. The hint exists for this, and both pins already honour it.
- **`--sticky`.** It keeps a card on screen until it is dismissed. That is a different behaviour from the one the intent asks for.

## Risks

- A future upstream rename of the flag would make the sender reject an unknown option and the reminder stop. `checks.shell-session` runs against a stub, so it would not see that; the session VM's own notification subtests run the real sender and would.

## Verification

- `nix build .#checks.x86_64-linux.shell-session` passes, and fails with the flag removed (§1 break proof, with its output in the PR).
- The generated cheap tier passes on main's pin and on edge's.
