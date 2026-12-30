---
status: approved
issue: 2471
tiers:
  1: "standard: one CI step moves to another job, with a new check on the order"
  2: "light: notes only, no behaviour"
reviewers:
  - "codex (plan): agent-team plan review"
  - "codex (diff): agent-team diff review"
files:
  - plan/2026-12-30-2471-desktop-runner-cache.md
  - .github/workflows/build.yml
  - tests/cache-budget.nix
  - docs/internals/workflows.md
  - .github/AGENTS.md
dependencies: []
---

# Plan: the sandbox runners are uploaded by the job that builds them

## Why

`nixarchy vm run` should download a sandbox's runner. After every merge it builds `nixarchy-desktop` and
`nixarchy-clone` instead, because the cache does not have them:

- These two contain nixarchy itself, so their path changes with every commit.
- The upload runs in `system-checks`, after `checks.microvm-template`. That check never builds these four
  runners (KVM and `-tcg`). When a pull request already proved it, it builds none at all, and the upload
  prints `is not built` for every runner and exits 1, hidden by `continue-on-error`.
- `system-build` does build all of them, on every relevant push: `cache-budget.sh` builds the whole
  allowlist to measure it. Nothing uploads them from there.

## Proposed outcome

- **O1.** After a merge to `main`, the cache serves all runners of that commit, `nixarchy-desktop` and `nixarchy-clone` included.
- **O2.** The upload no longer prints `is not built` when nothing is wrong.

## Design

The step "Push the MicroVM template runners to cachix" moves, unchanged, from `system-checks` to the end of
`system-build`, after "The cache allowlist fits its budget". Every runner is in the store there, whatever a
pull request proved before.

Cost, measured on 16885e80: the four runners bring 88 MiB (compressed) that the system closures do not
already upload, and most of it changes rarely: 47 MiB is the initrd and 23 MiB the speech program. They are
already in the 1944 of 3072 MiB that `cache-budget.sh` counts. No job builds anything more than today.

Rejected:

- *Building the runners without the commit*, so that their path survives a merge. More code, the sandbox
  no longer knows its version, and a VM started inside it loses its prebuilt runner. The first draft had this.
- *Taking them off the allowlist.* Then everybody builds them, after every update.
- *Building what is missing in `system-checks`.* It repeats work that `system-build` already did.

Risk: the step runs only when the budget check passed. A commit over the budget uploads no runners, which is right.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 The cache serves all runners after a merge | a 200 for the four paths at the merge commit, before the next nightly | post-merge |
| O2 The upload does not print `is not built` | the log of the step in the same run | post-merge |

## Steps

1. `.github/workflows/build.yml`: move the step (about line 1790) to `system-build`, after the budget step
   (about line 1625), with its `if`, `continue-on-error`, limit of 5 minutes and token as they are; correct the
   comment on `checks.microvm-template`, which says that the job pushes what it builds.
   `tests/cache-budget.nix`: a small assertion that `cache-allowlist.sh runners` is pushed in the same job as
   `cache-budget.sh`, and after it → verify by `checks.cache-budget`, and red with the step back in `system-checks`.
   Deps: none
   Traps: the token stays in this step only. `cachix-push.sh` already does nothing outside `main` and
   the dated nixpkgs bumps. No trigger, required check or budget changes.
   Skills: none
2. `docs/internals/workflows.md` and one line in `.github/AGENTS.md`: an upload belongs in the job that builds the
   entry, because a check proven by a pull request builds nothing on `main` → verify by `checks.register-size`.
   Deps: 1
   Traps: every register stays under 22,000 bytes.
   Skills: none

## Post-merge

1. Read the step in `main`'s run, and ask the cache for the four paths. Tick O1 and O2 and close #2471.

## Tests

- `checks.cache-budget`, `checks.register-size`, `nix fmt -- --ci`, `statix check .`, `deadnix --fail .`

## Rollback

Revert the merge.

## Deviations

None yet.

## Evidence

- 1: `nix build .#checks.x86_64-linux.cache-budget` → rc 0, "the runners are uploaded after the step that builds them"
- 1 red: `the same check with build.yml from before the change` → "system-checks: push", 1 case(s) failed
- 1 red: `the same check with only the cachix-push.sh line removed` → "system-build: budget" alone, 1 case(s) failed
- 2: `nix build .#checks.x86_64-linux.register-size` → rc 0, 7 registers

## Review triage

- codex-plan r1: 5 findings
- codex-plan r1 F1 [blocker] the check could pass while the published runners still change => fixed (plan/2026-12-30-2471-desktop-runner-cache.md)
- codex-plan r1 F2 [blocker] system-build already builds the four runners => fixed (plan/2026-12-30-2471-desktop-runner-cache.md)
- codex-plan r1 F3 [blocker] the check would not see the workflow's own decisions => fixed (plan/2026-12-30-2471-desktop-runner-cache.md)
- codex-plan r1 F4 a runner without a commit changes VMs started inside it => fixed (plan/2026-12-30-2471-desktop-runner-cache.md)
- codex-plan r1 F5 the group argument would drop all but the first group => fixed (plan/2026-12-30-2471-desktop-runner-cache.md)
- codex-diff r1: 1 finding
- codex-diff r1 F1 the check passed when the upload itself was deleted => fixed (tests/cache-budget.nix)
