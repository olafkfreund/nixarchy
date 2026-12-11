---
status: approved
issue: 2219
spec: spec/2026-12-10-2219-leading-digit-user.md
coders:
  1: "codex — the owner names Codex and agy as the coders (Opus supervises); one function with an exact spec, no build needed"
  2: "codex — same reason; test lists, one fixture and a render loop in one file, written out below"
tiers:
  1: "light — a three-line function in modules/apps.nix, checked by checks.home-selection"
  2: "standard — new test logic (a render-and-evaluate loop) in tests/home-selection.nix, its own regression check"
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
| O2 the rendered `home.nix` evaluates with `home-manager.users."<name>"` | step 2's render loop: `nix-instantiate --eval` of the rendered module's `builtins.attrNames home-manager.users`, exactly `[ "<name>" ]` | pre-merge |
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
     (the apply's own substitution, as line 241 already does), then evaluate it:
     `got=$(nix-instantiate --eval -E 'builtins.attrNames (import ./render.nix { config = { }; options = { }; lib = { }; }).home-manager.users')`
     and `[ "$got" = "[ \"$name\" ]" ] || bad 11 "render for $name gave home-manager.users $got"`.
     The template is a plain function and only `home-manager.users` is forced, so the
     `config`, `lib` and `./nixarchy/*.nix` references stay unevaluated. This is stronger than
     the spec's parse-and-grep (Codex plan review F2): a dotted name rendered unquoted parses
     and greps fine but evaluates to `[ "first" ]`.
     The variants `invalid` (`-bad`) and `empty` keep failing `read_owner`;
   - `tests/home-selection.nix:720-721` (`plan-f-caller`): `Bad.User` is now a valid NixOS
     name, so the fixture becomes `-bad` and the expected diagnostic
     `invalid user name: -bad`; the case still asserts exit 1.
   → verify by step 3.
   Deps: 1 (the new accepted names fail against the old function).
   Traps: no heredoc in the `''` string (§5, `printf` only); `é` must survive into the
   builder script as UTF-8 bytes; `nix-instantiate --parse` needs no store writes, as in
   `tests/app-selection.nix`.

3. Red proofs and the local tier (manager).
   - O1 red: with step 2 committed, restore the pre-step-1 function from the branch base
     (`git show "$(git merge-base origin/main HEAD)":modules/apps.nix > modules/apps.nix`,
     not `HEAD`, which may already hold step 1), build: fails `FAILED 11: rejected 3x0dio`;
     prove the break landed with `grep`, then `git checkout HEAD -- modules/apps.nix` (§5).
   - O2 red: unquote `"@USER@"` in the template's `home-manager.users` line in a scratch
     copy: the check fails `render for first.last gave home-manager.users [ "first" ]`
     (it still parses, which is why the check evaluates). Separately, `x"y` through the same
     render fails `nix-instantiate`.
   - O3 red: remove `local LC_ALL=C` and run the function in
     `env LOCALE_ARCHIVE=<glibcLocales>/lib/locale/locale-archive LC_ALL=en_US.UTF-8 bash`
     outside the sandbox (the outer `LC_ALL` must be set: an inherited `LC_ALL=C.UTF-8` leaves
     `é` refused, Codex plan review F4): `é` is accepted; with the line back it is refused. If the sandbox build stays green with the line removed (its locale is C), say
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

- Codex's PR review (P1, `modules/apps.nix`) found a fourth path the spec missed: `release_allowed` asks `getent passwd "$owner"`, and glibc's `getent` reads an all-digit key as a UID. Under the new rule an owner `12345` passes `read_owner`, and with no UID 12345 another user could release their home. Fix by the manager: `release_allowed` refuses an all-digit owner for anyone else, fail closed, before calling `getent`; the owner's own release is unchanged. `tests/home-selection.nix` own-9a gains the all-digit case. The lesson goes into `modules/AGENTS.md` (a file outside `files:`), as the write-back rule asks.

## Evidence

- 1: be5bd1c8
- 2: d75341a5
- 3: `nix build /nix/store/63gz7k0cxjhad1cv5kb8f3cfkbzkavay-nixarchy-home-selection.drv^*` → exit 0
- 3: `nix build --keep-going` of all 228 targets `generated-checks.sh generated` prints (home-selection and grep-q-pipefail among them) → exit 0; `statix check .` → 0; `deadnix --fail .` → 0; `nix fmt -- --ci` → 0
- 3: no VM was needed; the `install` job is not run locally (CI only)
- 3: deviation fix 3b849ef1; `checks.home-selection` → exit 0; all 228 generated targets `--keep-going` → exit 0; fmt, statix, deadnix → 0
- 3 red: guard block deleted from `release_allowed` → `FAILED own-9a: all-digit owner was released by a getent UID lookup` (a first break that left an always-matching `case` arm was refused by shellcheck in the apply build, so it never reached the test and proved nothing)
- O1: `checks.home-selection` → passes (accepted list, `3x0dio` owner fixture)
- O1 red: old `valid_user` restored from merge base 03361be5 → `FAILED 11: rejected 3x0dio`, `rejected 9lives`, `rejected Alice`, `rejected first.last`, `FAILED own-7a: digit-led owner not parsed`
- O2: `checks.home-selection` render loop → passes for all seven accepted names
- O2 red: `"@USER@"` unquoted in the template → `FAILED 11: render for first.last gave home-manager.users [ "first" ]`; `3x0dio` and `9lives` renders fail to evaluate
- O3: `checks.home-selection` refused list → passes
- O3 red: `local LC_ALL=C` removed, function run under `LC_ALL=en_US.UTF-8` with glibcLocales outside the sandbox → `é` accepted; with the line → `é` refused. Inside the sandbox (C locale) the build stays green with the line removed, as the plan predicted; the line stays for a user's UTF-8 shell

## Review triage

- codex-plan r1: 5 findings
- codex-plan r1 F1 [blocker] `tests/home-selection.nix:720` expects `Bad.User` refused; the new rule accepts it => fixed (step 2 now changes the fixture to `-bad`)
- codex-plan r1 F2 [blocker] O2 says evaluates, the check only parsed and grepped => fixed (step 2 evaluates `attrNames home-manager.users`)
- codex-plan r1 F3 an unquoted `first.last` still parses, so that O2 red predicted the wrong failure => fixed (step 3 red names the evaluated failure)
- codex-plan r1 F4 `LANG` alone does not override an inherited `LC_ALL`, so the O3 red was not reproducible => fixed (step 3 sets `LC_ALL` explicitly)
- codex-plan r1 F5 `git checkout HEAD` may already hold step 1 => fixed (step 3 restores from the merge base)
- agy-diff r1: not obtained (denied_actions: the run tried a command its sandbox refuses)
- agy-diff r2: 0 findings
