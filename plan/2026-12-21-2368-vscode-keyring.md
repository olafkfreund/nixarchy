---
status: approved
issue: 2368
tiers:
  1: "standard — new activation logic that edits a user-owned JSONC file, with a new regression check"
  2: "standard — four new cases in checks.home-activation-writes, each proven red"
reviewers:
  - "codex (plan) — agent-team plan review: standard steps"
  - "codex (diff) — agent-team diff review"
files:
  - plan/2026-12-21-2368-vscode-keyring.md
  - modules/home.nix                  # the argv.json activation steps
  - tests/home-activation-writes.nix  # the cases
dependencies: []
---

# Plan: VS Code and Cursor find the keyring under Hyprland

## Why

Electron picks its secret store from the desktop name and does not know
`XDG_CURRENT_DESKTOP=Hyprland`, so VS Code warns that no OS keyring was
found although gnome-keyring runs and PAM unlocked it. Omarchy's
`omarchy-install-editor-vscode` avoids this by writing
`"password-store": "gnome-libsecret"` to `~/.vscode/argv.json`. Nixarchy
does not run that script (the small-gaps spec dropped it because it
overwrites `settings.json`), and nothing else writes `argv.json`. Cursor
has the same gap (`~/.cursor/argv.json`).

## Proposed outcome

- **O1.** With VS Code selected and gnome-keyring on, a home with no
  `~/.vscode/argv.json` gets one with `"password-store": "gnome-libsecret"`.
- **O2.** An existing `argv.json` without `password-store` gains the key,
  and keeps every other key and every `//` comment.
- **O3.** An `argv.json` that already sets `password-store`, or is a
  symlink, is left byte-for-byte unchanged (a symlink stays the same link).
- **O4.** Cursor gets the same in `~/.cursor/argv.json`.
- **O5.** Nothing is written when the editor is not selected in the
  catalogue or gnome-keyring is off, and a file the step cannot edit
  safely is left as it was.

## Design

A helper `argvKeyring { what, file }` in `modules/home.nix`, beside
`mergeJson`, producing a `lib.hm.dag.entryAfter [ "writeBoundary" ]`
step. Two activations use it, next to `nixarchyNixdVscode` (~line 2088):

- `nixarchyKeyringVscode`, `~/.vscode/argv.json`, when
  `appEnabled "vscode"` and gnome-keyring is on
  (`osConfig.services.gnome.gnome-keyring.enable or false`). Only the
  catalogue selection, like the other editor writers (Mode A): a VS Code
  managed by Home Manager's `programs.vscode` is the user's, and
  `programs.vscode.argvSettings."password-store" = "gnome-libsecret"`
  covers it. The reply on the issue says so.
- `nixarchyKeyringCursor`, `~/.cursor/argv.json`, when
  `appEnabled "cursor"` and gnome-keyring is on.

The step, in order:

1. a symlink: say so and leave it (as `mergeJson` does);
2. read the file with its full-line `//` comments removed (what VS Code
   does before `JSON.parse`) and parse that with `jq`. Not an object:
   say so and leave the file. An object with `password-store`: leave
   it, the user chose (a commented-out `"password-store"` is not a choice);
3. `DRY_RUN`: say what would be written, write nothing;
4. an object with at least one key: insert
   `"password-store": "gnome-libsecret",` right after the first `{`
   character outside a comment line (so a compact `{"locale":"de"}`
   becomes `{"password-store": "gnome-libsecret","locale":"de"}`), into
   a temp beside the file with its mode;
5. otherwise (missing, empty, `{}`, comments only): the comment lines it
   had plus `{ "password-store": "gnome-libsecret" }`, mode 0644 for a
   new file;
6. before `run mv`, parse the temp the same way and require
   `."password-store" == "gnome-libsecret"` and every key the file had;
   otherwise drop the temp, say so, leave the file.

`mergeJson` is not reused: VS Code's generated `argv.json` has `//`
comments, which `jq` rejects, so `mergeJson` would leave most existing
files alone with an error. Splitting case 4 from 5 avoids a trailing
comma in `{}`.

Rejected:
- Stripping comments and merging with `jq`: loses the user's comments.
- Wrapping the catalogue package with `--password-store=gnome-libsecret`:
  misses the reporter's Home Manager VS Code and a terminal `code` from
  elsewhere; `argv.json` is what VS Code itself reads.
- Overriding an existing `password-store` value: the user's choice wins.

Risks: an `argv.json` with trailing `//` comments after values fails the
`jq` parse and is left alone with a message (VS Code's own template uses
only full-line comments). Mode A: only runs for an editor selected in the
catalogue, and never replaces a value.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a missing argv.json is written with the key | checks.home-activation-writes: no file → jq reads password-store gnome-libsecret | pre-merge |
| O2 an existing file gains the key and keeps comments and keys | checks.home-activation-writes: VS Code's commented template with a key, and a compact one-line object → comment-stripped jq reads both keys, comment lines unchanged | pre-merge |
| O3 a set value or a symlink is unchanged | checks.home-activation-writes: cmp for password-store basic; test -L and the same readlink after; a commented-out password-store still gains the key | pre-merge |
| O4 Cursor gets the same | checks.home-activation-writes: nixarchyKeyringCursor on a missing file | pre-merge |
| O5 not selected, keyring off, or unparsable: nothing written | checks.home-activation-writes: the activations are absent with vscode off and with gnome-keyring off (separate fixtures); a file with a trailing comment is unchanged | pre-merge |

## Steps

1. `modules/home.nix`: add `argvKeyring` after `mergeJson` (~line 367);
   add `nixarchyKeyringVscode` and `nixarchyKeyringCursor` after
   `nixarchyNixdCursor` (~line 2098), with a one-line comment naming
   #2368.
   → verify by `nix eval` of both activations' `.data` on a vm extended
   with `apps.vscode.enable = true; apps.cursor.enable = true;`.
   Deps: none
   Traps: §5 `''` strings (`''${` escapes, `\$` is literal); run
   `nix fmt`; no pipe into `grep -q` (use `<` redirects); Mode A.
   Skills: none

2. `tests/home-activation-writes.nix`: extend `vm` with
   `programs.nixarchy.apps.vscode.enable` and `apps.cursor.enable`; add
   one section per outcome running the rehomed step under `run`, as the
   MCP case does: missing file (O1); VS Code's commented template with
   `"enable-crash-reporter": true`, and `{"locale":"de"}` on one line
   (O2); `"password-store": "basic"`, a symlink (`test -L`, same
   `readlink`), and a commented-out `"password-store"` (O3); Cursor
   missing (O4); a dry run that writes nothing; a trailing-comment file
   left unchanged, and two more `extendModules` fixtures, vscode off and
   gnome-keyring off, where the activations are absent (O5).
   → verify by breaking each branch in turn (drop the insertion, drop the
   "already set" guard) and watching its case fail (§1).
   Deps: 1
   Traps: assert the outcome, not the mechanism; capture exit status
   first; a failing `$(…)` ends runCommand silently.
   Skills: none

## Post-merge

None.

## Tests

```bash
nix fmt && nix fmt -- --ci && statix check . && deadnix --fail .
flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.home-activation-writes --print-build-logs
flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.home-writers-dry-run
flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.grep-q-pipefail
```

## Rollback

Revert the commit. Files already written keep the key, which VS Code
reads as intended; a user removes it by hand.

## Deviations

- Step 2's proofs: removing only the "already set" guard stays green,
  because step 6's validation also rejects a duplicate key (jq keeps the
  last value). The break that goes red disables both; the other breaks
  (gnome-keyring gate, symlink branch, comment stripping) each go red alone.
- After the codex diff review (b69e0f0a): the temp gets its mode after it
  is written, not before (a 0444 argv.json made the write fail and, under
  activation's `set -e`, stopped activation); the parse requires exactly
  one JSON object (`[] {}` passed `objects`); and the test gains a 0444
  case, a `[] {}` case and one fixture per editor.
- After codex diff review r2 (a46d7cd4, 86d3a041, 09c115e2): the parse
  refuses a file with a NUL byte (command substitution drops NULs, which
  made such a file read as an object); a path that exists but is not a
  regular file (a FIFO blocked activation) is left alone with a message;
  the test runs each step in a fresh `bash -eu -o pipefail` under a
  30-second timeout and reports a non-zero exit instead of letting
  runCommand's `set -e` end the check silently. The NUL case first removes
  the symlink the previous case left, which had made its break stay green.

## Evidence

- 1: 34c63eae
- 2: 34c63eae
- 1: `nix build .#checks.x86_64-linux.home-activation-writes` → every case ok, including the 11 #2368 cases
- 2: `nix build .#checks.x86_64-linux.home-writers-dry-run` → built; `grep-q-pipefail` → built
- 2 red: `nix build .#checks.x86_64-linux.home-activation-writes` with the awk insertion disabled → 3 case(s) failed (commented, one-line, commented-out password-store)
- O1: `nix build .#checks.x86_64-linux.home-activation-writes` → ok a missing argv.json is written with password-store
- O2: `nix build .#checks.x86_64-linux.home-activation-writes` → ok VS Code's commented argv.json gains the key and keeps its keys and comments; ok a one-line argv.json gains the key inside its object
- O3: `nix build .#checks.x86_64-linux.home-activation-writes` → ok a password-store the user set is left alone; ok a symlinked argv.json and its target are left alone
- O4: `nix build .#checks.x86_64-linux.home-activation-writes` → ok Cursor's argv.json gets password-store too
- 1: b69e0f0a
- 2: b69e0f0a
- 2 red: `nix build .#checks.x86_64-linux.home-activation-writes` with the chmod moved back before the write → FAILED a read-only argv.json came out as mode 444
- 2 red: `nix build .#checks.x86_64-linux.home-activation-writes` with `jq -ce objects` back → FAILED an argv.json of two values became: { "password-store": "gnome-libsecret" }
- 2 red: `nix build .#checks.x86_64-linux.home-activation-writes` with the VS Code step gated on cursor → FAILED VS Code alone: vscode step false, cursor step false
- 1: a46d7cd4
- 2: 09c115e2
- 2 red: `nix build .#checks.x86_64-linux.home-activation-writes` without the NUL guard → FAILED an argv.json with a NUL byte became: {"password-store": "gnome-libsecret","locale":"de"}^@
- 2 red: `nix build .#checks.x86_64-linux.home-activation-writes` without the non-regular-file branch → FAILED the keyring step exited 124
- O5: `nix build .#checks.x86_64-linux.home-activation-writes` → ok no keyring step without the editor selected; ok no keyring step with gnome-keyring off; ok an argv.json it cannot parse is left alone

## Review triage

- codex-plan r1: 4 findings
- codex-plan r1 F1 [blocker] inserting after the first line starting with `{` corrupts a compact one-line object, and a commented-out password-store reads as set => fixed (insert after the first `{`, guard on the comment-stripped parse, validate before mv)
- codex-plan r1 F2 [blocker] gating on Home Manager's programs.vscode crosses the Mode A opt-in boundary => fixed (catalogue gate only; HM users use programs.vscode.argvSettings; O5 tests vscode off and keyring off separately)
- codex-plan r1 F3 O3 can pass after a rename over the symlink => fixed (test -L and the same readlink)
- codex-plan r1 F4 checks.options does not exist => fixed (dropped; the gate assertions live in home-activation-writes)
- codex-diff r1: 3 findings
- codex-diff r1 F1 [blocker] a 0444 argv.json makes the temp unwritable and set -e stops activation => fixed (b69e0f0a)
- codex-diff r1 F2 jq objects accepts `[] {}`, so a malformed file is replaced => fixed (b69e0f0a)
- codex-diff r1 F3 the both-editors fixture cannot tell the VS Code gate from the Cursor gate => fixed (b69e0f0a)
- codex-diff r2: 3 findings
- codex-diff r2 F1 a NUL byte is dropped by command substitution, so such a file is replaced => fixed (a46d7cd4)
- codex-diff r2 F2 a FIFO at argv.json blocks activation => fixed (a46d7cd4)
- codex-diff r2 F3 the fixture runs the step with errexit off => fixed (a46d7cd4, 09c115e2)
