---
status: approved
issue: 2219
intent: intent/2026-12-10-2219-leading-digit-user.md
---

# Spec: nixarchy-apply accepts every user name NixOS accepts

## Design

`valid_user()` in `modules/apps.nix` (line 4876 on `03361be5`) changes from shadow's
default pattern to NixOS's own (`nixos/modules/config/users-groups.nix`, `nameRegex`),
anchored and in the C locale:

```bash
valid_user() {
  local LC_ALL=C
  [[ $1 =~ ^[a-zA-Z0-9_.][a-zA-Z0-9_.-]*$ ]]
}
```

- **The pattern is NixOS's, anchored.** `builtins.match` matches the whole string, so
  NixOS's assertion is anchored at both ends by construction; bash's `=~` is not, so
  `^…$` is written out.
- **The C locale is set, as `installer/install.sh`'s `validate_username` already does.**
  In a UTF-8 locale a bracket range such as `a-z` can match accented letters, which
  NixOS's `builtins.match` does not. `local` keeps the change inside the function.
- **The trailing `[$]?` goes.** NixOS refuses a `$` anywhere (its own comment says it
  dropped shadow's trailing `$` on purpose), so no NixOS account loses access, and a
  `$` never reaches the Nix string, where `${` would interpolate.

The three callers stay as they are, and the same rule now holds for each:

| line | caller | what it guards |
|---|---|---|
| 4895 | `read_owner` | the owner parsed out of an existing `home.nix` |
| 4922 | `home_decision` | the caller (`id -un`), for `--home-plan` and the apply |
| 5185 | before rendering | `render_user`, the name `sed` writes into `home-manager.users."@USER@"` |

Why the pattern is safe for the render (intent O3): the substitution is
`sed -e "s|@USER@|$render_user|g"`. In a `sed` replacement only `\`, `&`, the delimiter
`|` and a newline are special, and in a Nix double-quoted string only `"`, `\` and `${`.
NixOS's character class holds letters, digits, `_`, `.` and `-`, none of which is special
in either place.

`tests/home-selection.nix` case 11 grows its two lists:

- accepted: `alice`, `bob_2`, `3x0dio`, `9lives`, `Alice`, `first.last`, `_x`;
- refused: `''`, `'a b'`, `'x"y'`, `'a|b'`, `'a&b'`, `'a\b'`, `'a$'`, `'a${b}'`, `-a`,
  and `é` (the locale case).

And `read_owner` gets one more owner fixture, `home-manager.users."3x0dio".imports = [`,
parsed as `3x0dio`; its `-bad` and empty variants stay refused.

For O2, the check renders the home template through the same `sed` command for each
accepted name and runs `nix-instantiate --parse` on the result (as `tests/app-selection.nix`
already does for its files), then greps for `home-manager.users."<name>"` so the name
arrived intact.

## Alternatives rejected

- **Add only a leading digit** (`^[a-z0-9_][a-z0-9_-]*[$]?$`, the issue's first
  suggestion). It fixes `3x0dio` and leaves `Alice` and `first.last`, both valid NixOS
  accounts, hitting the same refusal.
- **Ask the account database** (`getent passwd -- "$1"`). Settled in the intent: it also
  resolves directory accounts such as `DOMAIN\user`, whose characters break the rendered
  file, says nothing about the owner parsed out of `home.nix`, and `home.nix` already
  asserts `users.users."<name>".isNormalUser` at evaluation.
- **Escape the name instead of refusing it.** A name NixOS refuses cannot be a NixOS user,
  so the generated file's own assertion would fail anyway; refusing it early gives the
  clearer message.
- **Widen `installer/install.sh`'s `validate_username` in the same change.** It chooses a
  name for an account the installer is about to create, not one that exists, and a
  conservative rule there refuses nobody's existing machine. It is out of this issue's
  scope; a request for it would be a separate issue.

## Risks

- **A previously refused `home.nix` owner is now read.** An existing `home.nix` naming
  `Alice` used to be reported as "names several home owners (or an unparseable one)"; it
  is now parsed as `Alice`. That is the intended fix, and the file's own assertion still
  refuses a name that is not a normal user.
- **`foo$` was accepted and now is not.** NixOS refuses that name, so no account on a
  NixOS machine can have it.
- No host is affected until a user runs `nixarchy-apply`; nothing changes at evaluation
  or in any closure except the apply script.

## Verification

- O1: `checks.home-selection` case 11 accepts `3x0dio`, `9lives`, `Alice`, `first.last`
  and `_x`, and `read_owner` parses `"3x0dio"`. Red first: on the current tree the case
  fails with `rejected 3x0dio`.
- O2: the same check renders the template for each accepted name with the apply's `sed`
  and `nix-instantiate --parse`s it, finding `home-manager.users."<name>"` intact. Red:
  rendering with an unquoted `@USER@` (or a name with `"`) fails the parse.
- O3: case 11's refused list, including `a|b`, `a&b`, `a\b`, `a$`, `a${b}`, `-a` and `é`,
  is refused. Red: with `local LC_ALL=C` removed, `é` is accepted in a UTF-8 locale (to be
  shown in the plan; if the build sandbox's locale cannot show it, the plan says so and
  keeps the line for the C-locale guarantee).
- O4: after the merge, a comment on #2219 links the PR (post-merge).
