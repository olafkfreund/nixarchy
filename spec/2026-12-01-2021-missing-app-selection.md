---
status: approved
issue: 2021
intent: intent/2026-12-01-2021-missing-app-selection.md
---

# Spec: Recover a missing app selection file

## Design

The shipped `nixarchy-app-enable` command in `modules/apps.nix` uses
`$XDG_CONFIG_HOME/nixarchy/apps.nix`, with `$HOME/.config` as its fallback.
Keep this resolution, the existing writer lock, and the desktop notification.
The command continues to select an app for a later apply.

When the selection genuinely does not exist, validate the app ID and its exact
catalogue marker in the readable system template. Use the same row edits the
command applies to an existing selection. Write the completed template with
the selected row enabled to a private temporary file in the target directory,
then publish it atomically with an operation that refuses to overwrite an
existing path. Keep the template itself read-only. If another writer creates
the destination during preparation, preserve it and tell the user to retry.
A dangling symlink or other unexpected destination also receives an explicit
refusal. An unavailable template gets guidance to apply or rebuild a
configuration that ships the Nixarchy app template. A missing catalogue row
gets the existing catalogue error.

Keep the existing update path for a readable regular selection, including
adding a catalogue row to older selections, updating the selected row,
preserving its inode and mode, and following a valid writable symlink with the
current writer behavior. Normal Home Manager activation still seeds the file
for a new user.

## Alternatives rejected

Changing the notification alone leaves a user with a shipped template unable
to queue a valid app from the launcher. Seeding on each login would introduce
a second login-time writer and would still leave the current session stuck.
Creating the template as one write and enabling the app as a second write
could leave an unselected file if the command stops between them.

## Risks

The template has different defaults for some apps. Use the same enable edit
for both paths so selection explicitly enables the requested app. A new file
must be private from its first visible moment. A competing creator outside the
writer lock can appear during preparation, so publication must check for an
existing directory entry atomically. Other app-management commands have their
own missing-file guards. The recovery applies to the reported curated
selection action.

## Verification

Extend `tests/app-selection.nix` through its existing shipped-command
fixture. With a fresh custom XDG directory, select a valid app and verify a
parseable mode-0600 selection with only the requested row changed from the
template. Run two valid selections against a fresh path to check that both
choices survive the writer lock. Use missing-template, unknown app ID, and
dangling-link cases to prove the command reports the reason and leaves the
destination alone. Keep the existing assertions for already-enabled apps,
older catalogue rows, and file preservation.

Build `checks.x86_64-linux.app-selection`. Reintroduce the original
missing-file failure in an isolated scratch tree, verify the new test fails,
then restore the fix and verify it passes. Record both results in the PR.
