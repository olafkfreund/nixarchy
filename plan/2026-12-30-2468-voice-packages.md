---
status: approved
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
  - pkgs/omarchy/dictation/*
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
  - tests/cache-budget.nix
  - tests/coexistence/*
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

- **O1.** With `programs.nixarchy.apps.offline-voice.enable = true`, the assistant's own code speaks an English sentence and hears it back, with no server and no network.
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
- Sizes: speech 348 MB, cleanup 130 MB, voice model 65 MB. Every model, voice and source archive was
  downloaded on 30 December and matches the sha256 in Omarchy's own recipes (omarchy-pkgs, `pkgbuilds/`).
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

**Apps** (`data/apps.nix`, all off by default): `offline-voice` (brings the `omarchy-voice` package and
`omarchy-speech`), `omarchy-dictation`, `hex`. The key `omarchy-voice` is taken: that row is the older Voice app
(`programs.nixarchy.voice`), which stays as it is. `modules/apps.nix` links `/share/omarchy-voice`, `/share/omarchy-speech`,
`/lib/omarchy-voice` and `/lib/omarchy-speech` into the system profile only when one that needs them is on.
Hex's user unit is declared, not enabled by `systemctl --user enable`: that writes a link to a store path
that a later clean-up deletes. It has `ConditionPathExists=%h/.local/share/hex/session.env`, which
`hex start` writes, so it stays off for a user who did not choose Hex.

**Choosing an engine**: `omarchy-install-dictation-{dictate,hex}` and their removers become ours, on the
pattern of the Superwhisper pair: turn the app on, apply, and select the engine only after the rebuild
worked. A failed rebuild leaves the saved engine alone. Hex's installer keeps upstream's steps after the
rebuild: `hex model install`, `hex start`, then the selection; if one fails, the engine is not selected.
`main`'s pin has the two Hex scripts but not the two for Omarchy Dictation, and the `nix-bin` loop stops on a
replacement with no target. So the Dictation pair lives in `pkgs/omarchy/dictation/` and is installed only
when the source has them.

**Cache**: all three rows carry `prebuilt = true`, which already keeps an app out of
`cache-allowlist.sh`, so nothing with a model in its closure is on the list that `cachix-push.sh` uploads.
The price: whoever turns one on compiles two small libraries. As a second guard, `cache-budget.sh`'s
Superwhisper refusal also names these packages and their models. It reads the recursive closure of the
default systems, so it goes red too when a machine that chose nothing would get one.

**Alternatives rejected**

- Models in our cache: 545 MB of a 5 GB cache that drops what is downloaded least, for files the publishers host.
- On by default, as Omarchy does: every install would download half a gigabyte for a feature most do not use.
- `LD_LIBRARY_PATH` for the voice library: it would reach every program the assistant starts.
- The Intel NPU package: it needs hardware we cannot test. The installer script says so on such a machine and uses the processor.

**Coexistence**: `nixarchy-voice`'s module has `programs.omarchy-voice`, and a machine may have it on. Ours
is another option path and installs no `omarchy-voice` program. `tests/coexistence/fixtures.nix` gets a machine
with only the older Voice app on, which must get none of the new packages, and one with both on, which must build.

**Risks**: a publisher can remove a model. Then a new install of that app fails with the file's name; a
machine that has it keeps it. Nothing else depends on these packages.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the voice code speaks a sentence and hears it back | `checks.offline-voice`, in a sandbox with no network | pre-merge |
| O2 dictation types what was said, and choosing it selects it | `checks.offline-voice` through the packaged `omarchy-dictation-dictate`, reading the text its paste command gets; `checks.dictation-choice` for the choice | pre-merge |
| O3 choosing Hex installs it and its program runs | `checks.dictation-choice` with a failure injected at each step; `checks.offline-voice` runs `hex --version`; `checks.options-files` finds the program and the unit | pre-merge |
| O4 nothing new when none is chosen | `cache-budget.sh` on the default systems' recursive closures, `checks.options-files` for the unit and folders, `checks.coexistence` for the older Voice app alone | pre-merge |
| O5 the models stay out of the cache | `checks.cache-budget`: the three are not on the upload list, and a closure with a model is refused | pre-merge |
| O6 voice and dictation on a real desktop | the owner tries both on p620 after the deploy | post-merge |

## Steps

1. `pkgs/apps/{omarchy-voice,omarchy-dictation,hex}.nix`, `flake.nix`: the packages → verify by the package-level part of `checks.offline-voice`: the library opens and picks the build for the processor, upstream's `make test` passes, `hex --version` answers
   Deps: none
   Traps: package builds only when section 6 allows them; one build at a time under the lock; a new file must be staged
   Skills: none
2. `data/apps.nix`, `modules/apps.nix`: the three apps, the linked folders, Hex's unit → verify by `checks.options-files` and the options shard that holds apps
   Deps: 1
   Traps: nothing may change while all three are off (section 7); each path in the profile only when needed
   Skills: none
3. `pkgs/omarchy/nix-bin/`, `pkgs/omarchy/dictation/`, `data/{bin-ledger,omarchy-packages,arch-extras,menu-actions}.nix`: choosing and removing an engine → verify by `checks.dictation-choice` (new, on the pattern of `superwhisper-choice`) and `checks.install-progress`
   Deps: 2
   Traps: a failed rebuild must not change the saved engine; the omarchy package must build under both pins, not only evaluate
   Skills: none
4. `pkgs/omarchy/default.nix`: `speech.py` opens `/run/current-system/sw/lib/omarchy-voice/libomarchy-voice.so` → verify by `checks.offline-voice` running Omarchy's own `speech.py` and `hearing.py` with only the profile path replaced: it speaks a sentence, converts it to 16 kHz and expects the words from `hearing.py`, and from `dictate` through a stand-in `pw-record`. On a pin without `speech.py` the check does its package-level part only and says so
   Deps: 1
   Traps: `--replace-fail`, guarded on the file being there
   Skills: none
5. `docs/manual/ai.md`, `modules/AGENTS.md`, `pkgs/AGENTS.md`, `tests/AGENTS.md`, `.github/scripts/cache-budget.sh`: say how to turn them on, their size and that nothing leaves the machine; refuse models in the cache → verify by `checks.cache-budget`, `checks.docs-lists` and `checks.register-size`
   Deps: 1, 2, 3, 4
   Traps: every register stays under 22,000 bytes
   Skills: none

## Post-merge

1. After edge publishes and p620 is deployed: turn on `offline-voice` and `omarchy-dictation`, talk to the assistant, dictate into a window (O6).

## Tests

- `nix fmt -- --ci`, `statix check .`, `deadnix --fail .`
- `checks.offline-voice`, red with the voice code's library name unported, and red with the speech model left out
- `checks.dictation-choice`, red with the engine selected before the rebuild
- `checks.cache-budget`, red with the new refusal removed and red without `prebuilt`
- `checks.coexistence`, red when the older Voice app brings the new packages
- `install-progress`, `options-files`, `options-shards`, the generated checks under both pins

## Rollback

Turn the app off, or revert the PR. No data is changed; dictation settings stay in the user's files.

## Deviations

- Step 3: the four scripts live in `pkgs/omarchy/nix-bin/`, not in a folder of their own. The Dictation pair
  carries `# nixarchy:only-with-upstream`, and the install loop skips it when Omarchy has no such command.
  `check-bin-ledger.py` classifies replacements by that folder, so a second folder would have hidden them from it.
- Step 2: the unit and the folders are checked in `options-system`, where those cases live, not in `options-files`.
- O4: the default systems are searched as derivations, which also covers build inputs, instead of with `cache-budget.sh`.
- O4: `voice-both-apps` first expected the package under every Omarchy pin, and failed edge run 52878844650 in
  `main-pin`. It now expects it only where the pin has the voice code, as `options-system` already did.

## Evidence

- 1: `nix build .#checks.x86_64-linux.offline-voice` → rc 0: library opened, the build for the processor picked, upstream's `make test` passed, `hex --version` 3.9.1
- 2: `nix build .#checks.x86_64-linux.options-system` and `.options-files` → rc 0
- 2 red: `options-system without /lib/omarchy-voice in pathsToLink` → "these options do not take effect both ways: offlineVoice"
- 2 red: `options-system without wantedBy on Hex's unit` → "these options do not take effect both ways: hexUnit"
- 3: `nix build .#checks.x86_64-linux.dictation-choice` → rc 0
- 3 red: `nix build .#checks.x86_64-linux.dictation-choice` with the engine selected before the rebuild → FAILED: installing hex ran omarchy-dictation-use hex, nixarchy-app-enable hex, nixarchy-apply
- 5: `nix build .#checks.x86_64-linux.cache-budget` → rc 0, the three packages refused and not on the upload list
- 5 red: `nix build .#checks.x86_64-linux.cache-budget` without the Hex name and without one `prebuilt` → FAILED the public cache accepted the speech package behind .#hexes; FAILED on the upload list: offline-voice
- 4: `nix build .#checks.x86_64-linux.offline-voice` → rc 0: man and woman both heard back as "The quick brown fox jumps over the lazy dog."
- 4 red: `offline-voice with the library name unported` → FAIL: speech.py does not look in the system profile
- 4 red: `offline-voice without speech.gguf` → RuntimeError: Omi can't load what it hears with
- 1: `readme-counts.sh --check` → rc 0
- 5 red: `cache-budget with every .safetensors refused` → FAILED the older Voice app or the menu search model was refused as a speech package
- O1: `nix build .#checks.x86_64-linux.offline-voice` → rc 0
- O2: `nix build .#checks.x86_64-linux.offline-voice` and `.dictation-choice` → rc 0, the packaged `omarchy-dictation-dictate` pastes the sentence
- O3: `nix build .#checks.x86_64-linux.dictation-choice` and `.options-system` → rc 0
- O4: `nix-store -qR <toplevel.drv of reference and reference-unencrypted>` searched for the three packages and their models → none
- O4: `nix build .#checks.x86_64-linux.coexistence` → rc 0
- O4 red: `coexistence with the older Voice app enabling offline-voice` → voice-older-app: FAIL the user's own setting did not stand
- O4: `nix build .#checks.x86_64-linux.coexistence` under main's pin (4.6.3) and under quattro 3592a45 → rc 0
- O4 red: `coexistence under main's pin before the fix` → voice-both-apps: FAIL the user's own setting did not stand
- O4 red: `coexistence under quattro 3592a45 with offline-voice left out` → voice-both-apps: FAIL the user's own setting did not stand
- O5: `nix build .#checks.x86_64-linux.cache-budget` → rc 0

## Review triage

- codex-plan r1: 6 findings
- codex-plan r1 F1 [blocker] the catalogue key omarchy-voice already belongs to the older Voice app => fixed (plan/2026-12-30-2468-voice-packages.md)
- codex-plan r1 F2 [blocker] the cache guard runs after an upload can happen => fixed (plan/2026-12-30-2468-voice-packages.md)
- codex-plan r1 F3 [blocker] the Dictation scripts do not exist under main's pin, so the package would not build => fixed (plan/2026-12-30-2468-voice-packages.md)
- codex-plan r1 F4 O2 and O3 could pass with broken Setup actions => fixed (plan/2026-12-30-2468-voice-packages.md)
- codex-plan r1 F5 O4 needs a check that sees an indirect download => fixed (plan/2026-12-30-2468-voice-packages.md)
- codex-plan r1 F6 step 1's check depended on step 4 => fixed (plan/2026-12-30-2468-voice-packages.md)
- codex-diff r1: 11 findings
- codex-diff r1 F1 [blocker] the README counts were not refreshed for three new apps => fixed (README.md)
- codex-diff r1 F2 [blocker] the manual promised that no speech ever leaves the machine => fixed (docs/manual/ai.md)
- codex-diff r1 F3 Hex's unit ignored $XDG_DATA_HOME => fixed (modules/apps.nix)
- codex-diff r1 F4 the apps were offered where Omarchy cannot use them => fixed (data/apps.nix)
- codex-diff r1 F5 the cache rule also refused the older Voice app => fixed (.github/scripts/cache-budget.sh)
- codex-diff r1 F6 the upload list was not read from the publisher => fixed (tests/cache-budget.nix)
- codex-diff r1 F7 one missing or leaked folder went unseen => fixed (tests/options.nix)
- codex-diff r1 F8 Hex's program and unit wiring were not checked => fixed (tests/options.nix)
- codex-diff r1 F9 the voice test skipped itself when packaging lost the file => fixed (tests/offline-voice.nix)
- codex-diff r1 F10 AVX2 was taken for the whole of x86-64-v3 => fixed (tests/offline-voice.nix)
- codex-diff r1 F11 the hearing test went around Omarchy's own method => fixed (tests/offline-voice.nix)
