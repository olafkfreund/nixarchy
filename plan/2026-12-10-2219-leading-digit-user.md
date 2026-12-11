---
status: draft
issue: 2219
spec: spec/2026-12-10-2219-leading-digit-user.md
coders:
  1: "codex — the owner names Codex and agy as the coders (Opus supervises); one function with an exact spec, no build needed"
  2: "codex — same reason; test lists, one fixture and a render loop in one file, written out below"
tiers:
  1: "light — a three-line function in modules/apps.nix, checked by checks.home-selection"
  2: "standard — new test logic (a render-and-parse loop) in tests/home-selection.nix, its own regression check"
  3: "standard — red proofs and the full local tier, run by the manager"
reviewers:
  - "codex (plan): plan reviewer under agent-team mode; step 2 is standard"
  - "agy (diff): diff reviewer from a provider other than the implementer (Codex); diff pasted inline, its sandbox cannot see /mnt/data"
files:
  - modules/apps.nix              # valid_user only
  - tests/home-selection.nix      # case 11, the read_owner fixture, the render-and-parse check
  - plan/2026-12-10-2219-leading-digit-user.md
dependencies: []
---

# Plan: nixarchy-apply accepts every user name NixOS accepts

Approved decisions (spec):

- `valid_user()` in `modules/apps.nix` takes NixOS's own user-name rule
  (`nixos/modules/config/users-groups.nix`, `nameRegex`), anchored and in the C locale:

  ```bash
  valid_user() {
    local LC_ALL=C
    [[ $1 =~ ^[a-zA-Z0-9_.][a-zA-Z0-9_.-]*$ ]]
  }
  ```

  `^…$` because bash's `=~` is unanchored while `builtins.match` is whole-string; `LC_ALL=C`
  because a UTF-8 bracket range can match `é` (as `installer/install.sh`'s `validate_username`
  already does); shadow's trailing `[$]?` goes, because NixOS refuses `$` anywhere and `${`
  would interpolate in the rendered Nix string.
- Its three callers stay unchanged: `read_owner` (line 4895), `home_decision` (4922) and the
  render guard (5185). The render is `sed -e "s|@USER@|$render_user|g"` into
  `home-manager.users."@USER@"`; letters, digits, `_`, `.` and `-` are special in neither a
  `sed` replacement (`\`, `&`, `|`, newline) nor a Nix string (`"`, `\`, `${`).
- Rejected: widening only the first character, asking `getent`, escaping the name, and
  widening the installer's `validate_username` (out of scope).

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 `3x0dio`, `9lives`, `Alice` and `first.last` are accepted by `--home-plan` and the apply | `checks.home-selection` case 11 and the `"3x0dio"` owner fixture; red `rejected 3x0dio` before step 1 | pre-merge |
| O2 the rendered `home.nix` evaluates with `home-manager.users."<name>"` | step 2's render loop: `nix-instantiate --parse` plus a grep for the name | pre-merge |
| O3 empty, space, `"`, `$`, `\`, `|`, `&` are still refused | case 11's refused list; red with `LC_ALL=C` removed, or the plan says why it cannot be shown | pre-merge |
| O4 the #2219 thread links the fix | a comment on #2219 naming the merged PR | post-merge |

## Steps

1. `modules/apps.nix:4876-4878`: replace the body of `valid_user()` with the two lines above
   (`local LC_ALL=C`, then the anchored `[[ =~ ]]`), keeping the file's indentation.
   → verify by step 3's `checks.home-selection` build.
   Deps: none.
   Traps: the function sits inside a Nix `''` string, so nothing in it may be `${`; `$1` and
   `[[ ]]` are literal there (§5). Run `nix fmt` and read `git diff --stat` after the edit
   (§5, an editor hook may rewrite the file with `nixpkgs-fmt`).

2. `tests/home-selection.nix:231-256`:
   - line 231, accepted: `for name in alice bob_2 3x0dio 9lives Alice first.last _x; do`
     (unchanged body);
   - line 232, refused: `for name in 'a b' 'x"y' "" 'a|b' 'a&b' 'a\b' 'a$' 'a''${b}' -a é; do`
     (unchanged body; `Alice` leaves this list). `''${` is the Nix `''`-string escape for a
     literal `${`;
   - after the `bob_2` fixture (line 240), add the same two-line shape for
     `home-manager.users."3x0dio".imports = [`, failing `bad own-7a 'digit-led owner not parsed'`
     unless `owner` is `3x0dio`;
   - after case 11's lists, add the O2 loop, for each accepted name:
     `sed -e "s|@USER@|$name|g" -e 's|@IMPORTS@| ./nixarchy/apps.nix|g' ${homeAppsTemplate} >render.nix`
     (the apply's own substitution, as line 241 already does), then
     `nix-instantiate --parse render.nix >/dev/null || bad 11 "render for $name does not parse"`
     and `grep -qF "home-manager.users.\"$name\"" render.nix || bad 11 "render for $name lost the name"`.
     The variants `invalid` (`-bad`) and `empty` keep failing `read_owner`.
   → verify by step 3.
   Deps: 1 (the new accepted names fail against the old function).
   Traps: no heredoc in the `''` string (§5, `printf` only); `é` must survive into the
   builder script as UTF-8 bytes; `nix-instantiate --parse` needs no store writes, as in
   `tests/app-selection.nix`.

3. Red proofs and the local tier (manager).
   - O1 red: step 2's test against the step-0 `valid_user` (`git checkout HEAD -- modules/apps.nix`
     on a committed baseline, §5) fails `FAILED 11: rejected 3x0dio`; prove the break landed
     with `grep`.
   - O2 red: render with `home-manager.users.@USER@` unquoted in a scratch copy of the
     template and a name `first.last`, or put `x"y` through the loop, and show the parse fails.
   - O3 red: remove `local LC_ALL=C` and run the function under bash in a UTF-8 locale
     (`LOCALE_ARCHIVE` from `glibcLocales`, `LANG=en_US.UTF-8`) outside the sandbox: `é` is
     accepted. If the sandbox build stays green with the line removed (its locale is C), say
     so in Evidence; the line stays for a user's UTF-8 shell.
   - Tier: under `flock /mnt/data/vmtest/codex-build.lock`, build `checks.home-selection`,
     `checks.grep-q-pipefail`, every target `.github/scripts/generated-checks.sh` prints that
     the change can reach, plus `nix fmt -- --ci`, `statix check .`, `deadnix --fail .`.
     Evaluate once and build the drvPath (§5). Nothing here needs a VM.
   Deps: 1, 2.
   Traps: §1 pipelines (`set -o pipefail`), scripts under bash, not zsh.

## Post-merge

1. Comment on #2219 linking the merged PR and thank @3x0dio (O4); close the issue.

## Tests

- `nix build .#checks.x86_64-linux.home-selection` → passes; with step 1 reverted it fails
  `FAILED 11: rejected 3x0dio`.
- `nix build .#checks.x86_64-linux.grep-q-pipefail` → passes.

## Rollback

Revert the squash commit; `valid_user` returns to shadow's pattern, and digit-led, capital or
dotted names are refused again as before.

## Deviations

None yet.

## Evidence

## Review triage
