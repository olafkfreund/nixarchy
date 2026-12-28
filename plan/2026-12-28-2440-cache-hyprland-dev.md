---
status: draft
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
condition or limit. While `dev` is missing from the cache, that step compiles Hyprland, about 25 minutes,
on every run until `main` has pushed it once.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the cache serves the output | the path's narinfo at nixarchy.cachix.org answers 200 | post-merge |
| O2 a plugin change does not compile Hyprland | a dry run of a changed plugin lists no Hyprland build | post-merge |
| O3 the allowlist fits | `cache-budget.sh` in the pull request's `system-build` job | pre-merge |

## Steps

1. `flake.nix` (line 1583, beside `box-test-image`): add `hyprland-dev`.
   `.github/scripts/cache-allowlist.sh`, group `system`: add `.#hyprland-dev` with the reason.
   `.github/workflows/build.yml` (line 1610): build `.#hyprland-dev` in the same command, and name both in
   the step. `tests/cache-budget.nix` (line 56): require both entries exactly once → verify by building
   `checks.cache-budget`, and `nix build --dry-run .#hyprland-dev`.
   Red first: `checks.cache-budget` with the allowlist line removed must fail and name `hyprland-dev`.
   Deps: none
   Traps: AGENTS.md §4 (no new job), §5 (a flake sees only tracked files), `.github/AGENTS.md` (the cache).
   `eval-gate.sh` evaluates every allowlist entry, so the attribute must exist in the same commit.
   Skills: none

## Post-merge

1. After `main`'s build: ask nixarchy.cachix.org for the path of `.#hyprland-dev` (200). Then change the
   plugin's `postInstall` in a scratch tree and check, on a store without the `dev` path, that a dry run
   lists only the plugin.
2. Retry the Ninja change to the plugin.

## Tests

`nix fmt`, `statix check .`, `deadnix --fail .`, `checks.cache-budget` red and green,
`checks.cache-entries`, and the build workflow on the pull request.

## Rollback

Revert the commit. The cached path is evicted when nobody downloads it.

## Deviations

None yet.

## Evidence

## Review triage
