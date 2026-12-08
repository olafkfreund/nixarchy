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
- Script `modules/retire-dictation-bridge.sh`, verbs `retire` and `select`. Exits 0 when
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

1. `modules/retire-dictation-bridge.sh` (new): `set -u`; args `<verb> <config-home>
   [voxtype 0|1]`; PATH guard; the two verbs as above; writes through a temp
   file + `mv` for the selection.
   Traps: the shell edit guard (`checks.grep-q-pipefail`, memory) — no
   `grep -q` in a pipe; §5 `set -e` does not reach into `$(...)`; never name a
   variable `out`.
2. `modules/home.nix` ~1717-1760: delete `nixarchyDictationSelection`; add
   `nixarchySuperwhisperRetire` (`entryBefore [ "writeBoundary" ]`) and
   `nixarchySuperwhisperSelect` (`entryAfter [ "writeBoundary" "nixarchySeed" ]`),
   each `run env PATH=<coreutils procps gawk>:$PATH bash ${./retire-dictation-bridge.sh} …`,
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

## Deviations (Codex plan review, gpt-6.2-sol)

- PATH guard also looks in `/run/current-system/sw/bin`, the per-user profile and
  `~/.nix-profile/bin`: activation's PATH is narrower than a session's.
- `retire` also empties a `superwhisper` selection, so a reload that resumes after the
  bridge ends cannot load a symlinked `shortcuts.lua`. It moves `shortcuts.lua` only when
  the selection is `superwhisper` or missing.
- `voxtype` is chosen from Home Manager's effective `services.voxtype.enable` (when that
  option exists), not from the NixOS `dictation.enable` flag.
- The check adds: a symlinked selection kept, `shortcuts.lua` kept under `hex`, a bridge
  under a non-Hyprland parent surviving, and `retire` emptying the selection. A fifth
  break proof turns the parent rule into a match-anything. The options case asserts both
  DAG edges.
- Section `superwhisper-off` in `modules/AGENTS.md` (the script's `Why:` pointer).
- Codex diff review (gpt-6.2-sol): the anchor goes above its heading (why-pointers);
  selection compared on its first line, as the loader reads it; `home.sessionPath` passed
  to the PATH guard; a failed write leaves the old selection. `retire` and `select` write
  the same thing (empty, or `voxtype` when its service is on): `retire` runs first, so a
  `select`-only `voxtype` would never see `superwhisper`. Test fixtures tightened: a live
  symlink target, an unrelated `shortcut-bridge` process, the emptied file must exist, and
  `fixtureNixarchyOff` in the options case. Both symlinked: accepted, documented.
- **After CI on PR #2183, the selection rewrite was dropped.** `checks.coexistence` (#1613)
  asserts that a default machine keeps the `superwhisper` selection while the app is not
  installed: it is the "ready to choose" state the first-run notice and Setup menu use.
  Upstream's loader skips a missing `shortcuts.lua`, so moving the file and ending the
  bridge fix #2182 without the selection. `select`, the voxtype choice and the second
  activation are gone. `nixarchyDictationSelection` is restored unchanged. The script is
  now `retire-dictation-bridge.sh <config-home> [session-path]`, run by one activation,
  `nixarchySuperwhisperRetire`. A break that empties the selection is now one of the
  check's proofs.
- **The script was renamed `modules/retire-dictation-bridge.sh`.** `cache-budget.sh` refuses
  any allowlisted closure with a store path matching `-superwhisper(-|$)`, so the public
  cache never carries the proprietary app. The script's own path,
  `…-superwhisper-off.sh`, matched it and failed `system-build` on 47b21360. The guard was
  right to be strict, and the name was what needed to change.
- Not taken: narrowing to installer-managed homes. An installed nixarchy with the app off
  and no `superwhisper` of its own is exactly the affected machine.

## Rollback

Revert the PR. A moved `shortcuts.lua.nixarchy-off` can be renamed back by hand. The
selection is never changed.
