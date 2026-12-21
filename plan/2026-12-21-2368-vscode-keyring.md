---
status: draft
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
  symlink, is left byte-for-byte unchanged.
- **O4.** Cursor gets the same in `~/.cursor/argv.json`.

## Design

A helper `argvKeyring { what, file }` in `modules/home.nix`, beside
`mergeJson`, producing a `lib.hm.dag.entryAfter [ "writeBoundary" ]`
step. Two activations use it, next to `nixarchyNixdVscode` (~line 2088):

- `nixarchyKeyringVscode`, `~/.vscode/argv.json`, when
  `appEnabled "vscode"` or Home Manager's `programs.vscode` is enabled
  with the `vscode` package (the reporter's setup), and gnome-keyring is
  on (`osConfig.services.gnome.gnome-keyring.enable or false`).
- `nixarchyKeyringCursor`, `~/.cursor/argv.json`, when
  `appEnabled "cursor"` and gnome-keyring is on.

The step, in order:

1. a symlink: say so and leave it (as `mergeJson` does);
2. a file that names `"password-store"`: leave it, the user chose;
3. `DRY_RUN`: say what would be written, write nothing;
4. a file with at least one key outside comments: insert
   `"password-store": "gnome-libsecret",` on a new line after the first
   line that starts with `{` (sed), into a temp beside the file with its
   mode, then `run mv`;
5. otherwise (missing, empty, `{}`, comments only): write the comment
   lines it had plus `{ "password-store": "gnome-libsecret" }`, mode 0644
   for a new file, then `run mv`.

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

Risks: a hand-written `argv.json` whose object does not open on its own
line starting with `{` gets no insertion; the step then says it could not
add the key and leaves the file. Mode A: only runs for a selected editor
or an enabled `programs.vscode`, and never replaces a value.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a missing argv.json is written with the key | checks.home-activation-writes: no file → jq reads password-store gnome-libsecret | pre-merge |
| O2 an existing file gains the key and keeps comments and keys | checks.home-activation-writes: VS Code's commented default plus a key → both keys and the comment lines present | pre-merge |
| O3 a set value or a symlink is unchanged | checks.home-activation-writes: cmp before and after for password-store basic, and the link target unchanged | pre-merge |
| O4 Cursor gets the same | checks.home-activation-writes: nixarchyKeyringCursor on a missing file | pre-merge |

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
   MCP case does: missing file (O1), VS Code's commented default with
   `"enable-crash-reporter": true` (O2), `"password-store": "basic"` and a
   symlink (O3), Cursor missing (O4), and a dry run that writes nothing.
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
flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.options
flock /mnt/data/vmtest/codex-build.lock nix build .#checks.x86_64-linux.grep-q-pipefail
```

## Rollback

Revert the commit. Files already written keep the key, which VS Code
reads as intended; a user removes it by hand.

## Deviations

None yet.

## Evidence

## Review triage
