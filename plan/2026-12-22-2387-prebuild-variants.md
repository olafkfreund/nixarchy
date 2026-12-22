---
status: approved
issue: 2387
coders:
  1: codex # the owner asked for Codex and agy to do the work; independent of every other task
tiers:
  1: "standard: decides which VM runners a host evaluates, with an evaluation test for both cases"
  2: "light: one bullet in the manual and one option description, read by the existing docs checks"
reviewers:
  - "agy (plan): the owner asked for agy; Codex did the design investigation"
  - "agy (diff): a provider other than the implementer"
files:
  - plan/2026-12-22-2387-prebuild-variants.md
  - data/microvm-templates.nix    # marks the template that probes for unfree packages
  - modules/apps.nix              # the unfree runners, and the option's description
  - tests/options.nix             # both cases
  - docs/manual/sandboxes.md      # what an unfree run starts
dependencies: []
---

# Plan: evaluate the unfree VM runner only where it can differ

## Why

On a host that allows unfree packages, `programs.nixarchy.vm.prebuild` evaluates each listed template twice: once as
the plain runner, once with unfree allowed. Each is a whole NixOS evaluation.

Measured on p620 on 2026-12-22, prebuilding only `nixarchy-desktop`: 63.7 M thunks with both runners, 48.9 M with
one. That is 23% of the host's evaluation, on every rebuild.

Only `agent-claude` looks for an unfree package (`modules/microvm/templates/agent-claude.nix`, `claude-code`). The
manual already says that a template with nothing unfree uses the same runner.

## Proposed outcome

- **O1.** A listed template that does not probe for unfree packages is evaluated once.
- **O2.** `agent-claude` still gets its second runner, with `claude-code`, on a host that allows unfree.
- **O3.** An unfree run of any listed template still starts from a prebuilt runner.
- **O4.** p620 evaluates at least 20% fewer thunks with this change.

## Design

- `data/microvm-templates.nix`: `agent-claude` gets `probesUnfree = true;`. No other template sets it.
- `modules/apps.nix`: in `prebuiltUnfree`, a template without the flag uses the plain runner from `prebuilt`. A
  template with it calls `mkMicrovm` as today. Both keep the `unfree/<template>` entry, so `pkgs/microvm.nix` and the
  way `run` picks a runner do not change.
- **What changes for users:** `nixarchy-desktop` and `nixarchy-clone` with `NIXPKGS_ALLOW_UNFREE=1` start the plain runner. Today it gets
  a second one with the same installed packages; the traced difference is how two nixarchy commands inside the guest
  report the licence policy.
- **Rejected: choosing the runner in `pkgs/microvm.nix`.** It needs the same flag in a second place, and open PR 2385
  is rewriting that file.
- **Rejected: a new option.** Users would have to know which templates contain unfree packages.
- Risk: a later template probes for unfree packages without setting the flag. An unfree run would then start without
  that package. The comment on the flag says so.
- Open PR 2385 also edits `data/microvm-templates.nix`, `tests/options.nix` and the manual. If it merges first, this
  branch merges main before its checks run.

## Done when

| Outcome | Proven by | When |
| --- | --- | --- |
| O1 one evaluation for a plain template | `checks.x86_64-linux.options-microvm`: both `nixarchy-desktop` entries are the plain runner | pre-merge |
| O2 agent-claude keeps its second runner | `checks.x86_64-linux.options-microvm`: its two entries differ | pre-merge |
| O3 an unfree run stays prebuilt | `checks.x86_64-linux.microvm-template`, unchanged, and the entries checked for O1 and O2 | pre-merge |
| O4 at least 20% fewer thunks on p620 | `NIX_SHOW_STATS=1 nix eval --raw --option eval-cache false --override-input nixarchy path:<tree>` of the p620 toplevel `drvPath`, `nrThunks` before and after | pre-merge |

## Steps

1. data/microvm-templates.nix:117-124, modules/apps.nix:4373-4390, tests/options.nix:2805-2825: add the flag with a
   one-line comment, use the plain runner for templates without it, and extend `vmPrebuildUnfree` with the O1 and O2
   cases, comparing derivation paths without building a runner → verify by
   `nix build .#checks.x86_64-linux.options-microvm .#checks.x86_64-linux.microvm-template`
   Deps: none
   Traps: the O1 case must use `nixarchy-desktop` and fail on the old code. `shell` and `hyprland-ai-mirror` give
   the same runner either way, so they prove nothing. Keep the case that a host without unfree gets no unfree entry.
   Skills: none
2. docs/manual/sandboxes.md:595-600, modules/apps.nix:1736-1745: say that only a template that looks for unfree
   packages gets a second runner → verify by `nix build .#checks.x86_64-linux.option-descriptions`; the manual text is checked in the diff review
   Deps: 1
   Traps: keep the wording user-facing.
   Skills: none

## Post-merge

1. Nothing to do here. The host picks the change up with its next nixarchy update.

## Tests

The two checks above pass, and the new O1 case fails on the code before the change.

## Rollback

Revert the commit.

## Deviations

- O4 was measured with the change applied to the edge revision p620 uses, because p620 sets an option main lacks.
- Codex drafted step 1; the manager corrected `prebuilt`'s scope and a test that could not pass.

## Evidence

- 1: b6a1bbff05
- 1 red: `nix build .#checks.x86_64-linux.options-microvm` with the old module → `vmPrebuildUnfree: on= off=`
- 2: 6aa910cb29
- O1: `nix build .#checks.x86_64-linux.options-microvm` → rc 0
- O2: `nix build .#checks.x86_64-linux.options-microvm` → rc 0, two runners for `agent-claude`
- O3: `nix build .#checks.x86_64-linux.microvm-template .#checks.x86_64-linux.option-descriptions` → rc 0
- O4: `nix eval` of p620 with `NIX_SHOW_STATS=1` → 48.9 M thunks, was 63.6 M (23% fewer)

## Review triage

- agy-plan r1: 5 findings
- agy-plan r1 F1 [blocker] `checks.x86_64-linux.options` does not exist; the case runs in `options-microvm` => fixed (plan/2026-12-22-2387-prebuild-variants.md)
- agy-plan r1 F2 [blocker] a `shell` test case passes on the old code; use `nixarchy-desktop` => fixed (plan/2026-12-22-2387-prebuild-variants.md)
- agy-plan r1 F3 step 2's check does not read the edited text => fixed (plan/2026-12-22-2387-prebuild-variants.md)
- agy-plan r1 F4 `nixarchy-clone` changes in the same way => fixed (plan/2026-12-22-2387-prebuild-variants.md)
- agy-plan r1 F5 O4 names no exact command => fixed (plan/2026-12-22-2387-prebuild-variants.md)
- agy-diff r1: 2 findings
- agy-diff r1 F1 the option text omits "as an ordinary run" => fixed (6aa910cb29)
- agy-diff r1 F2 the fields list omits `probesUnfree` => fixed (6aa910cb29)
