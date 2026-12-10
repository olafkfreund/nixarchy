---
status: approved
issue: 2219
author: 3x0dio
---

# Intent: nixarchy-apply accepts every user name NixOS accepts

## Problem

`nixarchy-apply` refuses to run for a normal NixOS account whose login starts
with a digit. On this machine (`id -un` is `3x0dio`), `nixarchy-apply
--home-plan` exits 1 with `nixarchy-apply: invalid user name: 3x0dio`, and the
same check stands between the account and a real apply. The account is not
unusual: it is in `/etc/passwd`, `getent passwd 3x0dio` resolves, and NixOS
accepted it through `users.users`.

The variable that separated this machine from the suite's fixtures is the first
character of the login: every tested name begins with a letter. The check that
rejects it is `valid_user()` in `modules/apps.nix`, which applies shadow's
default name regex and so requires a leading letter or underscore. The name is
only interpolated into a quoted Nix attribute, `home-manager.users."@USER@"`,
where a leading digit is not special.

The gap is wider than the first character. NixOS's own assertion
(`nixos/modules/config/users-groups.nix`) is `[a-zA-Z0-9_.][a-zA-Z0-9_.-]*`, so
capital letters and dots make valid accounts that `valid_user()` refuses too.

Impact: every apply on such a machine stops before staging or building, and
`--home-plan` reports the account as invalid.

## Proposed outcome

- **O1.** `nixarchy-apply --home-plan` and a real apply accept every name NixOS's
  assertion accepts, including `3x0dio`, `9lives`, `Alice` and `first.last`.
- **O2.** A user with such a name gets a `home.nix` that evaluates, with the name in
  `home-manager.users."<name>"`.
- **O3.** Names that could break the rendered file or its `sed` substitution are still
  refused: the empty name, a space, `"`, `$`, `\`, `|` and `&`.
- **O4.** The thread on #2219 links the fix.

## Affected users and systems

Any nixarchy machine whose primary user's login begins with a digit or holds a
capital letter or a dot; on this
machine that is the human account. The change is in the apply path and its home
selection, so it affects all modes, but a machine whose user names already pass
the current check is unchanged.

## Constraints

- **The check must still reject names that would corrupt the generated Nix or
  the substitution.** The name goes through `sed "s|@USER@|…|g"` into
  `home-manager.users."@USER@"`: `|`, `&` and `\` break the substitution, and `"`,
  `$` and `\` break the Nix string. NixOS's pattern contains none of them, so
  matching it widens the gate to valid accounts only.
- **No regression for the names the suite already accepts** (`alice`,
  `bob_2`) or for the owner parsed out of an existing `home.nix`.
- **The fix has to be seen by a check.** The accepted-name fixtures only cover
  a leading letter, so the new case needs a fixture that fails on the current
  tree (AGENTS.md §1, §3).

## Open questions

1. ~~Should the gate accept any name the account database resolves (`getent passwd`),
   or stay a character check?~~ Settled by the owner on 2026-12-10: a character check
   matching NixOS's pattern. `getent` also resolves directory accounts such as
   `DOMAIN\user`, whose characters break the rendered file; it says nothing about the
   owner `read_owner` parses out of an existing `home.nix`; and `home.nix` already
   asserts `users.users."<name>".isNormalUser` at evaluation.
