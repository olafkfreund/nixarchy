---
status: approved
issue: 2398
author: olafkfreund
---

# Intent: a laptop with Superwhisper lets its sound chip sleep

## Problem

Superwhisper can keep the microphone open so that dictation starts at once. On a laptop that keeps
the sound chip awake and costs battery. Omarchy v4.6.2 turns it off for users who never chose
(migration `1797249403`), and it removes the sound-server links that kept the microphone ready.

- `edge` runs that migration today, and nothing tests what it does to a user's files.
- `main` will decline it when v4.6.2 lands (#2393), so its laptops keep the microphone open.

It does act on NixOS: nixarchy ships Superwhisper as an app, and our package test answers for it
by its command.

## Proposed outcome

- **O1.** On a laptop with Superwhisper and no choice made, `keepMicrophoneReady` becomes false and
  every other preference is unchanged.
- **O2.** A user who set `keepMicrophoneReady` to true keeps it.
- **O3.** Only links that point into a Superwhisper tree are removed. Any other link or file stays.
- **O4.** A desktop without a battery, or a machine without Superwhisper, is unchanged.
- **O5.** A preferences file managed by Home Manager is left alone, and the other migrations still run.
- **O6.** `main` and `edge` behave the same, and a test covers O1 to O5 on both.

## Affected users and systems

Laptops with the Superwhisper app enabled, on `main` and `edge`. The migration runs once per user.

## Constraints

- It changes files in the user's home, so an explicit choice must never be overwritten.
- Upstream's script is used unchanged if it meets the outcomes. Anything it gets wrong on Arch too
  is reported to the owner, not filed upstream unprompted.
- It comes after v4.6.2 is on `main`.

## Open questions

1. For O5: from reading the script, a preferences file that links into the Nix store makes it try to
   write there and fail. I recommend skipping such a file with a message, because the setting then
   belongs in the user's own configuration.
