---
status: approved
issue: 2182
spec: spec/2026-12-08-2182-superwhisper-off.md
tiers:
  1: standard — new shell logic with a process-identity rule; checked by step 3
  2: light — two activations and the removal of one, one file
  3: standard — new runCommand check with fake processes
  4: light — two options cases in an existing pattern
reviewers:
  - codex: plan review (agent-team mode, steps above light)
  - codex: diff review (a provider other than the implementer, Claude)
---

# Plan: turning Superwhisper off cannot leave Hyprland starting its bridge

Decisions carried from the spec:
- Script `modules/superwhisper-off.sh`, verbs `retire` and `select`. Exits 0 when
  `superwhisper` is on PATH.
- Gate: `osConfig.programs.nixarchy.enable or false && !appEnabled "superwhisper"`.
  Mode A and standalone Home Manager (`osConfig` null) get nothing.
- `retire` before `writeBoundary`: move a regular-file `shortcuts.lua` to
  `shortcuts.lua.nixarchy-off` (`mv --backup=numbered`), never a symlink; end
  bridges by #2180's rule (argv0 `*/share/superwhisper/app/bin/superwhisper`,
  argv1 `shortcut-bridge`, parent exe `*[Hh]yprland*`).
- `select` after `nixarchySeed`: exactly `superwhisper` -> `voxtype` if
  `programs.nixarchy.dictation.enable`, else an empty file. Anything else kept.
- Replaces `nixarchyDictationSelection`. No upstream patch, nothing deleted.

## Steps

1. `modules/superwhisper-off.sh` (new): `set -u`; args `<verb> <config-home>
   [voxtype 0|1]`; PATH guard; the two verbs as above; writes through a temp
   file + `mv` for the selection.
   Traps: the shell edit guard (`checks.grep-q-pipefail`, memory) — no
   `grep -q` in a pipe; §5 `set -e` does not reach into `$(...)`; never name a
   variable `out`.
2. `modules/home.nix` ~1717-1760: delete `nixarchyDictationSelection`; add
   `nixarchySuperwhisperRetire` (`entryBefore [ "writeBoundary" ]`) and
   `nixarchySuperwhisperSelect` (`entryAfter [ "writeBoundary" "nixarchySeed" ]`),
   each `run env PATH=<coreutils procps gawk>:$PATH bash ${./superwhisper-off.sh} …`,
   under the gate. Leave #2180's enabled-branch activation as it is.
   → verify: `nix eval` both activation names on a homeOn fixture; `nix fmt -- --ci`
   (the hook reformats .nix with nixpkgs-fmt, §5).
3. `tests/superwhisper-off.nix` (new runCommand) + `checks.superwhisper-off` in
   `flake.nix` beside `superwhisper-choice`: the cases in the spec's
   Verification. The fake Hyprland is a copy of bash named `Hyprland` that
   starts the fake bridge (a copy of bash at
   `x/share/superwhisper/app/bin/superwhisper` running a file named
   `shortcut-bridge`) and an unrelated child, then `wait`s on the bridge;
   the check asserts the wait returns within 10 s.
   → verify: build it; then break proofs (each confirmed landed with `git diff`):
   (a) `retire` kills nothing, (b) `retire` moves nothing, (c) `select` writes
   nothing, (d) PATH guard removed. Each must fail, restored passes.
4. `tests/options.nix`: case `superwhisperOff` — `on` = `defaultHomeOn` has
   both activations; `off` = homeOn with `apps.superwhisper.enable = true` has
   neither; and a standalone `homeWith { }` has neither. Run `options-shards`
   and the shard that holds it.
   → break: gate back to `!appEnabled` only (standalone case must fail).
5. `pkgs/omarchy/nix-bin/omarchy-remove-dictation-superwhisper`: unchanged — its
   deleted selection is now emptied by `select` on the next switch. Note in PR.

## Tests

`superwhisper-off`, `superwhisper-choice`, `superwhisper-bridge`, the options
shard holding the case, `options-shards`, every target
`generated-checks.sh generated` prints, `nix fmt -- --ci`, statix, deadnix,
`checks.grep-q-pipefail`.

## Rollback

Revert the PR; a moved `shortcuts.lua.nixarchy-off` can be renamed back by hand.
