---
status: draft
issue: 2219
author: 3x0dio
---

# Intent: nixarchy-apply accepts an account whose name starts with a digit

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

Impact: every apply on such a machine stops before staging or building, and
`--home-plan` reports the account as invalid.

## Proposed outcome

A normal account whose name starts with a digit can run `nixarchy-apply` and
`nixarchy-apply --home-plan`. The plan reports the account as the caller and
the apply stages `home.nix` and rebuilds, exactly as it does for `alice`.

## Affected users and systems

Any nixarchy machine whose primary user's login begins with a digit; on this
machine that is the human account. The change is in the apply path and its home
selection, so it affects all modes, but a machine whose user names already pass
the current check is unchanged.

## Constraints

- **The check must still reject names that would corrupt the generated Nix or
  cannot be an account.** `Alice`, spaces, quotes and the empty string stay
  invalid; accepting a leading digit must not widen the gate to anything else.
- **No regression for the names the suite already accepts** (`alice`,
  `bob_2`) or for the owner parsed out of an existing `home.nix`.
- **The fix has to be seen by a check.** The accepted-name fixtures only cover
  a leading letter, so the new case needs a fixture that fails on the current
  tree (AGENTS.md §1, §3).

## Open questions

1. Should the gate accept any name the account database resolves (`getent
   passwd`), or stay a character check that also permits a leading digit?
   The first follows NixOS more closely; the second is simpler and keeps the
   rendering guarantee local. The spec should decide.
