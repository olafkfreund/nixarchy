---
status: draft
issue: 2468
tiers:
  1: "standard — three new packages with a check that runs them"
  2: "standard — app entries and one user unit, covered by the options checks"
  3: "standard — four scripts replaced on the pattern of the Superwhisper ones"
  4: "standard — a two-line port of the voice code, proven by the same check"
  5: "light — manual and register text"
reviewers:
  - codex (plan)
  - codex (diff)
files:
  - plan/2026-12-30-2468-voice-packages.md
  - pkgs/apps/omarchy-voice.nix
  - pkgs/apps/omarchy-dictation.nix
  - pkgs/apps/hex.nix
  - pkgs/omarchy/default.nix
  - pkgs/omarchy/nix-bin/omarchy-install-dictation-*
  - pkgs/omarchy/nix-bin/omarchy-remove-dictation-*
  - pkgs/omarchy/nix-bin/omarchy-pkg-add
  - pkgs/omarchy/nix-bin/omarchy-pkg-present
  - pkgs/omarchy/1301-pkg-has.new.js
  - data/apps.nix
  - data/bin-ledger.nix
  - data/omarchy-packages.nix
  - data/arch-extras.nix
  - data/menu-actions.nix
  - modules/apps.nix
  - modules/AGENTS.md
  - pkgs/AGENTS.md
  - tests/offline-voice.nix
  - tests/dictation-choice.nix
  - tests/install-progress.nix
  - tests/options.nix
  - tests/AGENTS.md
  - docs/internals/**
  - docs/manual/*.md
  - .github/scripts/generated-checks.sh
  - .github/scripts/cache-budget.sh
  - README.md     # counts only, by readme-counts.sh
  - flake.nix
dependencies: []
---

# Plan: Omarchy's offline voice and its two dictation engines

## Why

Omarchy quattro 3592a45 can speak and listen without a voice server, and has two
dictation engines of its own. Arch installs them as packages. None is in nixpkgs, so on
edge the assistant needs a voice server, and choosing Omarchy Dictation or Hex says it is
not available.

## Proposed outcome

- **O1.** With `programs.nixarchy.apps.omarchy-voice.enable = true`, the assistant's own code speaks an English sentence and hears it back, with no server and no network.
- **O2.** With `programs.nixarchy.apps.omarchy-dictation.enable = true`, `dictate` types what was said, and choosing Omarchy Dictation in Setup turns it on and selects it.
- **O3.** Choosing Hex in Setup installs it, and its program runs on NixOS.
- **O4.** A machine that chooses none of them gets nothing new: no package, no unit, no download.
- **O5.** The models are not pushed to our binary cache.
- **O6.** On a real desktop, the assistant answers by voice, and Omarchy Dictation types what was said into a window.

## Design

**Facts established before planning**

- Licences: the voice model and voices are Apache-2.0, `speech.gguf` and `cleanup.bin` Apache-2.0
  (made from Apache-2.0 and MIT models), Silero VAD MIT, all programs MIT or Apache-2.0. None needs
  a sign-in. We may redistribute all of them.
- Sizes: speech 348 MB, cleanup 130 MB, voice model 65 MB. All pins below were downloaded and match
  the checksums in Omarchy's own package recipes.
- The issue says that adding the packages is enough for voice. It is not: `speech.py` loads
  `libptts.so` by name, which finds nothing on NixOS.

**Packages** (`pkgs/apps/`, in `nixarchy-apps`)

- `omarchy-voice` 0.10.2: `ptts-ffi` from `gradium-ai/xn-ptts`, built twice (x86-64 and x86-64-v3; the
  second starts to speak about seven times sooner), the model, its config and tokenizer, and the two
  voices, under `share/omarchy-voice`. Upstream's `.cargo/config.toml`, which builds for the build
  machine's processor, is removed. An empty library `lib/omarchy-voice/libomarchy-voice.so`, linked to
  `libptts.so` with that directory as its RUNPATH, is what the voice code opens: the loader then picks
  `glibc-hwcaps/x86-64-v3` itself.
- `omarchy-dictation` 1.5.0: transcribe.cpp 0.6.0 with upstream's `transcribe.patch`, one CPU module
  per processor generation, then `dictate`, `dictation-clean` and `libomarchy-speech.so`
  (`-march=x86-64-v2` or lower, never `native`). `dictate` is wrapped with `pw-record` on its PATH.
  Two outputs of one file: `omarchy-speech` (library, speech model, VAD), which the voice app also
  needs, and `omarchy-dictation`.
- `hex` 3.9.1: the vendor's prebuilt program (MIT, `sourceProvenance` binaryNativeCode),
  autopatchelf, with `wl-clipboard` and `wtype` on its PATH.

A package brings its full set or does not build: the voice code checks for one file and then loads others.

**Apps** (`data/apps.nix`, all off by default): `omarchy-voice` (brings `omarchy-speech` too),
`omarchy-dictation`, `hex`. `modules/apps.nix` links `/share/omarchy-voice`, `/share/omarchy-speech`,
`/lib/omarchy-voice` and `/lib/omarchy-speech` into the system profile only when one that needs them is on.
Hex's user unit is declared, not enabled by `systemctl --user enable`: that writes a link to a store path
that a later clean-up deletes. It has `ConditionPathExists=%h/.local/share/hex/session.env`, which
`hex start` writes, so it stays off for a user who did not choose Hex.

**Choosing an engine**: `omarchy-install-dictation-{dictate,hex}` and their removers become ours, on the
pattern of the Superwhisper pair: turn the app on, apply, and select the engine only after the rebuild
worked. A failed rebuild leaves the saved engine alone.

**Cache**: the programs may be cached; the models are plain downloads from their publishers and stay out.
`cache-budget.sh` refuses a push that contains one, as it does for Superwhisper.

**Alternatives rejected**

- Models in our cache: 545 MB of a 5 GB cache that drops what is downloaded least, for files the publishers host.
- On by default, as Omarchy does: every install would download half a gigabyte for a feature most do not use.
- `LD_LIBRARY_PATH` for the voice library: it would reach every program the assistant starts.
- The Intel NPU package: it needs hardware we cannot test. The installer script says so on such a machine and uses the processor.

**Name clash**: `nixarchy-voice`'s module already has `programs.omarchy-voice`. Ours is
`programs.nixarchy.apps.omarchy-voice`, another option path, and it installs no `omarchy-voice` program.

**Coexistence**: a user who has one of the packages from elsewhere keeps it; ours is off until chosen.

**Risks**: a publisher can remove a model. Then a new install of that app fails with the file's name; a
machine that has it keeps it. Nothing else depends on these packages.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the voice code speaks a sentence and hears it back | `checks.offline-voice`, in a sandbox with no network | pre-merge |
| O2 dictation types what was said, and choosing it selects it | `checks.offline-voice` for the program, `checks.dictation-choice` for the choice | pre-merge |
| O3 choosing Hex installs it and its program runs | `checks.dictation-choice`, and `hex --version` in `checks.offline-voice` | pre-merge |
| O4 nothing new when none is chosen | `checks.options-files` compares both states | pre-merge |
| O5 the models stay out of the cache | `checks.cache-budget` with a model in the closure is refused | pre-merge |
| O6 voice and dictation on a real desktop | the owner tries both on p620 after the deploy | post-merge |

## Steps

1. `pkgs/apps/{omarchy-voice,omarchy-dictation,hex}.nix`, `flake.nix`: the packages → verify by `checks.offline-voice`, which speaks with `omarchy-voice`, converts to 16 kHz and expects the sentence from `libomarchy-speech.so` and, through a stand-in `pw-record`, from `dictate`
   Deps: none
   Traps: package builds only when section 6 allows them; one build at a time under the lock; a new file must be staged
   Skills: none
2. `data/apps.nix`, `modules/apps.nix`: the three apps, the linked folders, Hex's unit → verify by `checks.options-files` and the options shard that holds apps
   Deps: 1
   Traps: nothing may change while all three are off (section 7); each path in the profile only when needed
   Skills: none
3. `pkgs/omarchy/nix-bin/`, `data/{bin-ledger,omarchy-packages,arch-extras,menu-actions}.nix`: choosing and removing an engine → verify by `checks.dictation-choice` (new, on the pattern of `superwhisper-choice`) and `checks.install-progress`
   Deps: 2
   Traps: a failed rebuild must not change the saved engine; both pins must evaluate (main-pin job)
   Skills: none
4. `pkgs/omarchy/default.nix`: `speech.py` opens `/run/current-system/sw/lib/omarchy-voice/libomarchy-voice.so` → verify by `checks.offline-voice` running Omarchy's own `speech.py` and `hearing.py` with only the profile path replaced
   Deps: 1
   Traps: `--replace-fail`, guarded on the file being there
   Skills: none
5. `docs/manual/ai.md`, `modules/AGENTS.md`, `pkgs/AGENTS.md`, `tests/AGENTS.md`, `.github/scripts/cache-budget.sh`: say how to turn them on, their size and that nothing leaves the machine; refuse models in the cache → verify by `checks.cache-budget`, `checks.docs-lists` and `checks.register-size`
   Deps: 1, 2, 3, 4
   Traps: every register stays under 22,000 bytes
   Skills: none

## Post-merge

1. After edge publishes and p620 is deployed: turn on `omarchy-voice` and `omarchy-dictation`, talk to the assistant, dictate into a window (O6).

## Tests

- `nix fmt -- --ci`, `statix check .`, `deadnix --fail .`
- `checks.offline-voice`, red with the voice code's library name unported, and red with the speech model left out
- `checks.dictation-choice`, red with the engine selected before the rebuild
- `checks.cache-budget`, red with the new refusal removed
- `install-progress`, `options-files`, `options-shards`, the generated checks under both pins

## Rollback

Turn the app off, or revert the PR. No data is changed; dictation settings stay in the user's files.

## Deviations

None yet.

## Evidence

## Review triage
