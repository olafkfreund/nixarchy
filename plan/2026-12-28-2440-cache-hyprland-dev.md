---
status: approved
issue: 2440
tiers:
  1: "standard: a new package entry and a cache entry across four files, with a regression check"
reviewers:
  - "codex (plan): agent-team plan review"
  - "codex (diff): agent-team diff review"
files:
  - plan/2026-12-28-2440-cache-hyprland-dev.md
  - flake.nix
  - .github/scripts/cache-allowlist.sh
  - .github/workflows/build.yml
  - tests/cache-budget.nix
dependencies: []
---

# Plan: the cache serves Hyprland's dev output, so a plugin change does not compile Hyprland

## Why

A change to `omarchy-hyprland-titlebars` makes every CI job that needs the plugin compile Hyprland, about
25 minutes each. During the Ninja change the `greetd` job ran past its 75 minutes three times, and that
part was dropped.

The plugin builds against Hyprland's `dev` output. Of its 46 build inputs that is the only one no cache
serves. `cachix-push.sh` pushes the closures of the allowlist's entries, and no closure refers to `dev`.

## Proposed outcome

- **O1.** `nixarchy.cachix.org` serves the `dev` output of the Hyprland on `main`.
- **O2.** With that cache, a change to the titlebars plugin builds the plugin and not Hyprland.
- **O3.** The allowlist stays within its 3072 MiB.

## Design

A new package, `hyprland-dev`, is `nixarchy-hyprland.dev`: the patched Hyprland the plugin builds against.
It joins the `system` group of `cache-allowlist.sh`, next to `box-test-image`. The step in `build.yml` that
builds the box image before the push builds this too, because `cachix-push.sh` does not build.

Tried in a scratch tree: `nix build .#hyprland-dev` gives only the `dev` path, and `cache-budget.sh` can
measure it. It adds 1.9 MiB, plus any small library in its closure that the system closures do not
already hold. The allowlist used 1931 MiB on `main` in run 52252183638.

A Hyprland or nixpkgs bump still compiles Hyprland on its own pull request, as today. The nightly's
cache probe reads the same allowlist, so it notices if the entry is evicted.

Rejected:

- **Pushing every output of every entry.** It would add files nobody downloads.
- **Taking Hyprland from `hyprland.cachix.org`.** Ours carries a patch, so its path is not there.

Risk: `build.yml` is a CI gate file. The change adds one build to an existing step and touches no trigger,
condition or limit. While `dev` is missing from the cache, `system-build` compiles Hyprland on every run
until `main` has pushed it: the budget step builds every entry too, so moving the build would not avoid
that. It fits: two runs that compiled Hyprland (jobs 161416345524 and 161415472224) took 46 and 47 minutes
of the job's 75, and runs that did not take 10 to 31, plus about 32 for the compile.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the cache serves the output | `checks.cache-budget` holds that `hyprland-dev` is the plugin's own build input; the narinfo of that path answers 200 | post-merge |
| O2 a plugin change does not compile Hyprland | a changed plugin on an empty store: the plugin among the builds, that exact `dev` path among the downloads, no Hyprland build | post-merge |
| O3 the allowlist fits | `cache-budget.sh` in the pull request's `system-build` job, which ends within its 75 minutes with `dev` uncached | pre-merge |

## Steps

1. `flake.nix` (line 1583, beside `box-test-image`): add `hyprland-dev`.
   `.github/scripts/cache-allowlist.sh`, group `system`: add `.#hyprland-dev` with the reason.
   `.github/workflows/build.yml` (line 1610): build `.#hyprland-dev` in the same command, and name both in
   the step. `tests/cache-budget.nix` (line 56): require both entries exactly once, and require that the
   path of `hyprland-dev` is among the plugin's `buildInputs` and `nativeBuildInputs` (the test's call in
   `flake.nix`, line 2852, passes both packages) → verify by building `checks.cache-budget`.
   Red first, twice: with the allowlist line removed, and with `hyprland-dev` set to Hyprland's `out`.
   Each must fail and name `hyprland-dev`.
   Deps: none
   Traps: AGENTS.md §4 (no new job), §5 (a flake sees only tracked files), `.github/AGENTS.md` (the cache).
   `eval-gate.sh` evaluates every allowlist entry, so the attribute must exist in the same commit.
   Skills: none

## Post-merge

1. After `main`'s build: ask nixarchy.cachix.org for the path of `.#hyprland-dev` (200). Then change the
   plugin's `postInstall` in a scratch tree and run `nix build --dry-run` with `--store` pointing at a new
   empty folder. The plugin must be under "will be built", the same `dev` path under "will be fetched", and
   no Hyprland under "will be built".
2. Retry the Ninja change to the plugin.

## Tests

`nix fmt`, `statix check .`, `deadnix --fail .`, `checks.cache-budget` red and green,
`checks.cache-entries`, and the build workflow on the pull request.

## Rollback

Revert the commit. The cached path is evicted when nobody downloads it.

## Deviations

- Step 1: `checks.cache-budget` also compares the path with `nixarchy-hyprland.dev`. Being one of the
  plugin's build inputs is not enough: CMake is one too.

## Evidence

- 1 red: `nix build .#checks.x86_64-linux.cache-budget`, allowlist line removed → `hyprland-dev is missing or duplicated in the system cache allowlist`
- 1 red: the same, `hyprland-dev` set to Hyprland's `out`, and again to `cmake` → `hyprland-dev is not the Hyprland dev output omarchy-hyprland-titlebars builds against`
- 1: `nix build .#checks.x86_64-linux.cache-budget` → exit 0
- 1: `nix fmt`, `statix check .`, `deadnix --fail .` → clean
- 1: every generated check, `cache-entries` among them → exit 0
- O3: `cache-budget.sh` in job 161772074698 → 1933 MiB of a 3072 MiB budget; the job compiled Hyprland and took 25m38s of its 75 minutes

## Review triage

- codex-plan r1: 2 findings
- codex-plan r1 F1 [blocker] O1 and O2 pass if the entry selects the wrong output or `dev` is already local => fixed (plan/2026-12-28-2440-cache-hyprland-dev.md)
- codex-plan r1 F2 The budget step also builds the entry, and no timing shows a cold job fits its 75 minutes => fixed (plan/2026-12-28-2440-cache-hyprland-dev.md)
- codex-diff r1: 1 finding
- codex-diff r1 F1 The check accepts any build input of the plugin, CMake for one => fixed (tests/cache-budget.nix)
