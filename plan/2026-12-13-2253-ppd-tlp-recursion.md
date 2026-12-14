---
status: approved
issue: 2253
spec: spec/2026-12-13-2253-ppd-tlp-recursion.md
tiers:
  1: "standard — a module default that decides a power daemon, with a coexistence regression check added in step 2"
  2: "light — two fixtures and their assertions in the existing coexistence check"
  3: "light — documentation only"
  4: "light — one fixture and one table row in the existing coexistence check"
  5: "light — documentation only, checked by why-pointers and the docs checks"
reviewers:
  - codex (plan): agent-team plan review, since not every step is light
  - codex (diff): agent-team diff review, by a provider other than the implementer
files:
  - modules/nixos.nix
  - modules/AGENTS.md
  - tests/coexistence/fixtures.nix
  - tests/coexistence/default.nix
  - tests/stable-eval.nix
  - docs/manual/configuration.md
  - plan/2026-12-13-2253-ppd-tlp-recursion.md
dependencies: []
---

# Plan: Break the power-profiles-daemon and TLP default cycle with nixos-hardware laptops

Decisions carried over from the approved spec:
- nixarchy's power-profiles-daemon default reads `services.tlp.enable` only when the user set it above default priority (`options.services.tlp.enable.highestPrio < 1000`).
- The priority is read from the definitions alone, so the nixos-hardware laptop expression that reads ppd is never forced, and the recursion cannot form.
- nixarchy prefers ppd over nixos-hardware's default TLP, because Omarchy's power menu drives ppd. An explicit `services.tlp.enable = true` still turns ppd off with no assertion failure.
- A user's own `lib.mkDefault true` for TLP beside the profile is a `conflicting definition values` error between the two `mkDefault`s. That conflict comes from nixarchy's preference for ppd: without nixarchy, ppd is off, the profile computes `true` and the two merge. The manual says to write plain `true`.
- The trade-off, accepted by the owner on 2026-12-14: without a laptop profile, `services.tlp.enable = lib.mkDefault true` gave ppd off and TLP on on `main`, and now gives both on, so NixOS's conflict assertion fails the build. A `mkDefault` is no longer read as the user's choice, because the profile's own `mkDefault` cannot be told apart from it without the recursion. No nixos-hardware profile writes `mkDefault true` itself. The fix is plain `true`. The manual's TLP row says so, a coexistence fixture records it, the merge subject names it for the release notes, and the release's Discussions post carries the migration line (AGENTS.md §14).
- Mode A is unchanged: the line is under `cfg.enable`.

Probed before writing: the reference config plus `common-pc-laptop` gives `infinite recursion encountered` today. With the change it gives `{ppd=true; tlp=false}`, with `tlp.enable = true` added `{ppd=false; tlp=true}`, and with `ppd.enable = false` added `{ppd=false; tlp=true}`.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| nixarchy plus nixos-hardware's `common-pc-laptop` evaluates, with ppd on and TLP off | `checks.coexistence` (fixture `nixos-hardware-laptop`) | pre-merge |
| An explicit `services.tlp.enable = true` turns nixarchy's ppd off with no assertion failure | `checks.coexistence` (fixture `nixos-hardware-laptop-tlp`) | pre-merge |
| An explicit `services.power-profiles-daemon.enable = false` with the profile gives TLP on, no assertion failure | `checks.coexistence` (fixture `nixos-hardware-laptop-noppd`) | pre-merge |
| The same holds on the stable nixpkgs pin | `checks.stable-eval` | pre-merge |
| Mode A unchanged | `checks.options-files` (disabled-versus-unimported closure) | pre-merge |
| Without a laptop profile, `services.tlp.enable = lib.mkDefault true` gives ppd on, TLP on and NixOS's power-daemon conflict assertion failing, recorded rather than hidden | `checks.coexistence` (fixture `tlp-mkdefault`) | pre-merge |
| The manual's TLP row and `modules/AGENTS.md` state the trade-off and the plain-`true` fix, and the table's before cells are the measured ones | `docs/manual/configuration.md`, `modules/AGENTS.md`, `checks.why-pointers` | pre-merge |
| The merge subject names the trade-off, so the release notes carry it | the armed auto-merge subject (`gh pr view 2256 --json autoMergeRequest`) names `lib.mkDefault true` and plain `true` | pre-merge |
| The release's Discussions post carries the migration line | the post, after the next release | post-merge |

## Steps

1. `modules/nixos.nix:1947`: replace the line with `power-profiles-daemon.enable = lib.mkDefault (!(options.services.tlp.enable.highestPrio < 1000 && config.services.tlp.enable));`. Shorten the comment above it to the old reason plus a `# Why: modules/AGENTS.md#<anchor>` pointer. Add the reasoning and the probe table to `modules/AGENTS.md` under a new heading. `options` is already a module argument (line 4). → verify with `nix build .#checks.x86_64-linux.why-pointers .#checks.x86_64-linux.options-system .#checks.x86_64-linux.options-files`, then `nix fmt -- --ci`.
   Deps: none
   Traps: §5, an editor hook may reformat `.nix`, so run `nix fmt` and read `git diff --stat`; §6, `options-system` is the VM tier, so the runners must be idle.
   Skills: none
2. `tests/coexistence/fixtures.nix`: add `nixos-hardware-laptop = { inputs, ... }: { imports = [ inputs.nixos-hardware.nixosModules.common-pc-laptop ]; };`. `inputs` comes from the reference configuration's `specialArgs` (`flake.nix:517`), so `configOf` needs no change. Add `nixos-hardware-laptop-tlp`, which imports that fixture and sets `services.tlp.enable = true`, and `nixos-hardware-laptop-noppd`, which imports it and sets `services.power-profiles-daemon.enable = false`. `tests/coexistence/default.nix`: assert `{ppd=true; tlp=false}` for the first, and `{ppd=false; tlp=true}` with every `config.assertions` true for the other two, failing with the fixture's name in the message. `tests/stable-eval.nix`: `stableVm.extendModules { modules = [ inputs.nixos-hardware.nixosModules.common-pc-laptop ]; }` asserts `{ppd=true; tlp=false}` on the stable pin. → verify with `nix build .#checks.x86_64-linux.coexistence .#checks.x86_64-linux.stable-eval`. `coexistence` is outside the generated set, so build it by name. Break proof: put the old line back, watch both checks fail on infinite recursion, then restore step 1.
   Deps: 1 for the green run; the red run uses the old line
   Traps: §1, read why it failed (recursion, not a syntax error); §5, restore with `git checkout HEAD --`, never `git checkout --`; §14, coexistence fixtures are the standing home for this; §6, `stable-eval` evaluates a second nixpkgs, so run it one at a time under the flock.
   Skills: none
3. `docs/manual/configuration.md:849`, the TLP row under "What defers to you automatically": say that power-profiles-daemon is left off when *you* choose TLP (`services.tlp.enable = true`), that a nixos-hardware laptop profile's TLP default no longer does that, and that `lib.mkDefault true` beside such a profile is a definition conflict, so write `true`. → verify with the docs checks that `generated-checks.sh` prints.
   Deps: 1
   Traps: none
   Skills: none
4. `tests/coexistence/fixtures.nix`: add `tlp-mkdefault = { lib, ... }: { services.tlp.enable = lib.mkDefault true; };`, with no laptop profile. `tests/coexistence/default.nix:186`, the `laptopPower` table: add `tlp-mkdefault = "true/true/false";`, and beside it assert that the failing assertions' messages are exactly one and name both `power-profiles-daemon` and `tlp`, failing with the fixture's name. The table's comment at line 168 gains "and the `mkDefault` trade-off". → verify with `nix build .#checks.x86_64-linux.coexistence`. Break proof: the old module line cannot serve, because the profile-only fixture then recurses during evaluation, before the script prints any fixture's message (every `laptopPower` result is interpolated into one builder script). So the red run keeps step 1 and changes only the new fixture to plain `true` (what `main` gave a `mkDefault`): watch `tlp-mkdefault` fail with `ppd/tlp/assertions is false/true/true, want true/true/false`, then restore with `git checkout HEAD -- tests/coexistence/fixtures.nix`. Separately, with the old module line, `nix eval` of the fixture's own `services.{power-profiles-daemon,tlp}.enable` gives `false`/`true`, so the fixture tells the two module lines apart.
   Deps: 1
   Traps: §1, read why it failed (the fixture's own message, not a recursion: this fixture has no laptop profile); §5, `git add` the fixture before evaluating, restore with `git checkout HEAD --`; §6, cheap tier under the flock.
   Skills: none
5. `modules/AGENTS.md:2661-2663`: the before cells become the measured ones (`ppd off, TLP on` for both explicit overrides, which already evaluated on `main`), and a fourth row adds the trade-off (`no laptop profile, lib.mkDefault true` | `ppd off, TLP on` | `ppd on, TLP on: NixOS's conflict assertion fails`). The paragraph at line 2665 is qualified to say the conflict beside the profile comes from nixarchy's preference for ppd, and gains the trade-off and its plain-`true` fix. `docs/manual/configuration.md:849`, the TLP row: add that `lib.mkDefault true` no longer turns power-profiles-daemon off even without a laptop profile, so NixOS's assertion fails, and the fix is `true`. → verify with `nix build .#checks.x86_64-linux.why-pointers` and the docs checks `generated-checks.sh` prints.
   Deps: 4, so the table quotes the fixture's measured result
   Traps: §7, the reasoning stays in AGENTS.md and the code keeps its one-line pointer; §14, a changed default is announced.
   Skills: none

## Post-merge

1. None to deploy. A laptop with the profile now evaluates; its owner decides when to deploy.
2. At the next release, the Discussions post carries the migration line: "If you set `services.tlp.enable = lib.mkDefault true`, write `services.tlp.enable = true`; nixarchy no longer reads a default as your choice of TLP (#2253)."

## Tests

- `checks.coexistence` (four #2253 fixtures), `checks.stable-eval`, `checks.why-pointers`, `checks.options-system`, `checks.options-files` → exit 0.
- The generated cheap tier on main's pin and on edge's → exit 0.

## Rollback

Revert the merge commit. The fixtures go with it, so nothing is left asserting the new behaviour.

## Deviations

None yet.

## Evidence

- 1: `modules/nixos.nix` (power-profiles-daemon is turned off only by a TLP choice above `mkDefault`)
- 1: `nix build .#checks.x86_64-linux.stable-eval` → exit 0
- 1 red: the old line `lib.mkDefault (!config.services.tlp.enable)` restored, `nix eval .#checks.x86_64-linux.{coexistence,stable-eval}.drvPath` → `infinite recursion encountered`, both
- 2: `nix build .#checks.x86_64-linux.coexistence` → exit 0 (fixtures `nixos-hardware-laptop`, `-tlp`, `-noppd`)
- 3: `docs/manual/configuration.md`; `modules/AGENTS.md`; `nix build .#checks.x86_64-linux.why-pointers` → exit 0
- 4: `tests/coexistence/fixtures.nix` (`tlp-mkdefault`); `nix build .#checks.x86_64-linux.coexistence` → exit 0
- 4 red: fixture changed to plain `true`, `nix build .#checks.x86_64-linux.coexistence` → exit 1, `tlp-mkdefault: FAIL ppd/tlp/assertions is false/true/true, want true/true/false` and `tlp-mkdefault: FAIL want exactly one failing assertion, naming power-profiles-daemon and tlp`
- 4 red: old module line `lib.mkDefault (!config.services.tlp.enable)` restored, `nix eval` of the fixture's ppd/TLP → `false/true` (new line: `true/true`)
- 5: `docs/manual/configuration.md`; `modules/AGENTS.md`; at 06c11a9f, `nix build --keep-going` of every `generated-checks.sh generated` target (why-pointers and docs-lists included) plus `coexistence` and `stable-eval` → exit 0, 232 targets
- 5: edge trial merge b22693aa (06c11a9f into edge e819a4ba), the same set → exit 0, 234 targets

## Review triage

- codex-plan r1: 4 findings
- codex-plan r1 F1 [blocker] The verification matrix dropped the explicit `ppd = false` case and the stable pin, and the generated tier does not build `coexistence` => fixed (third fixture, `stable-eval` case, coexistence built by name)
- codex-plan r1 F2 [blocker] The Mode A row cited `options-system`; the closure comparison runs in `options-files` => fixed (row and step 1 name `options-files`)
- codex-plan r1 F3 The fixture had no stated way to reach `inputs` => fixed (module function taking `inputs` from the reference's `specialArgs`)
- codex-plan r1 F4 There is no power section; the guidance is the TLP row at `configuration.md:849` => fixed (step 3 names the row)
- codex-plan r1 claims: the laptop module reads only ppd (not `tuned`), and a user's `mkDefault true` is a definition conflict => spec corrected, back to draft
- codex-plan r2: 2 findings
- codex-plan r2 F1 [blocker] Step 4's break proof restores the old module line, which makes the profile-only fixture recurse during evaluation before any fixture message prints => fixed (red run mutates only the new fixture to plain `true`; a separate `nix eval` shows the fixture tells the module lines apart)
- codex-plan r2 F2 The merge-subject announcement had no verification => fixed (pre-merge Done-when row checks the armed auto-merge subject)
- codex-diff r1: 4 findings
- codex-diff r1 F1 [blocker] Without the laptop profile, `services.tlp.enable = lib.mkDefault true` gave ppd off on main and gives both daemons on here, so NixOS's conflict assertion fails => fixed (owner kept the design and announced it, 2026-12-14: spec 5b4f67de, plan 3b48fb3a; fixture `tlp-mkdefault` 43dbed28; manual and AGENTS.md 06c11a9f)
- codex-diff r1 F2 `modules/AGENTS.md`'s table claims recursion before the fix for the two explicit overrides, which already evaluated => fixed (06c11a9f)
- codex-diff r1 F3 The claim that a user's `mkDefault true` beside the profile conflicts "with or without nixarchy" is too broad => fixed (06c11a9f)
- codex-diff r1 F4 [blocker] No recorded results for options-files, options-system or the cheap tier on both pins => fixed (options-files and options-system pass at 5337bc67; generated tier plus coexistence and stable-eval at 06c11a9f, exit 0 on main's pin and on edge trial merge b22693aa)
- codex-diff r2: 1 finding
- codex-diff r2 F1 Step 5's docs checks have no recorded result => fixed (step 5 Evidence, after the two-pin run)
