---
status: draft
issue: 2471
tiers:
  1: "standard: a local change to how two templates are built, with a new check on their paths"
  2: "standard: one CI step and one script argument, with a regression check on a stubbed cache"
  3: "light: notes only"
reviewers:
  - "codex (plan): agent-team plan review"
  - "codex (diff): agent-team diff review"
files:
  - plan/2026-12-30-2471-desktop-runner-cache.md
  - flake.nix
  - tests/microvm-template.nix
  - tests/cache-entries.nix
  - .github/scripts/cache-entries.sh
  - .github/workflows/build.yml
  - .github/AGENTS.md
  - docs/internals/flake.md
  - docs/manual/sandboxes.md
dependencies: []
---

# Plan: the desktop and clone sandboxes download instead of building after every merge

## Why

`nixarchy vm run` should download the runner of a sandbox. For `nixarchy-desktop` and `nixarchy-clone`
it builds one instead, after every merge:

- Their guest contains nixarchy itself, and nixarchy carries its commit. So their store path changes
  with every commit, also when nothing in the desktop changed.
- No job on `main` builds these four runners (KVM and `-tcg`). The nightly pushes them for one commit,
  and the next merge makes those copies useless.

The push step also prints `is not built` for every runner when a pull request already proved
`checks.microvm-template`, and exits 1. `continue-on-error` hides that, so a real failure looks the same.

## Proposed outcome

- **O1.** Two commits that differ only in their commit data give the same path for all four runners.
- **O2.** After a merge to `main` that changes a runner, the cache serves the new one.
- **O3.** The push step is quiet and green when the cache has every runner, and red when a push does not arrive.

## Design

**The published runners are built without the commit.** `flake.nix` already does this for the checks:
`checkInputs` replaces `self`'s commit data with fixed values, and that is why the result of
`checks.microvm-template` survives a merge. The packages get the same treatment, with `rev` and
`shortRev` left out instead of zero, because the guest uses them in three places and each has a fallback:

| Where | With the commit | Without it |
|---|---|---|
| links to the source (`modules/nixos.nix:385`) | that commit | `main` |
| the version label (`modules/revision.nix`) | the short commit | `unknown` |
| a VM started inside the VM (`pkgs/microvm.nix:90`) | that commit | `main` |

The price is that a sandbox does not say which commit it came from. The host still knows.

**`main` pushes what the cache lacks.** `cache-entries.sh` already finds missing entries, builds them,
pushes them and asks the cache again. It gets a group argument, and the step in `system-checks` uses it
for the group `runners`. Nothing is built when nothing is missing.

Rejected:

- *Pushing the runners as they are on every merge.* It costs build time and cache space each time, and
  every copy is used until the next merge only.
- *Taking them off the allowlist.* Simple, but then everybody builds them, after every update.

Risks: the paths still change when the desktop really changes, so such a merge has a gap of some minutes
until the push. The four runners are already counted by `cache-budget.sh`, so the budget does not grow.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 Two commits that differ only in commit data give the same runners | the new assertion in `checks.microvm-template` | pre-merge |
| O2 The cache serves a changed runner after the merge | the push step of `main`'s run, and a 200 for all four paths | post-merge |
| O3 The push step is quiet when nothing is missing and red when a push does not arrive | `checks.cache-entries` | pre-merge |

## Steps

1. `flake.nix`, the `microvm-<name>` packages (about line 1833) and `checkInputs` (about line 949):
   build the packages with inputs whose `self` has no `rev`, `shortRev`, `dirtyRev` or `dirtyShortRev`,
   and fixed `lastModified`, `lastModifiedDate` and `narHash`. Share the code with `checkInputs`; do not copy it.
   `tests/microvm-template.nix`: assert that the four paths are equal for two different values of the
   commit data → verify by `checks.microvm-template`, and red with the packages built from `inputs` again.
   Deps: none
   Traps: `lib.mkMicrovm` is public and keeps the real inputs. `microvm-shell` and the other templates
   must keep the paths they have. Mode A must not change.
   Skills: none
2. `.github/scripts/cache-entries.sh`: `probe [group...]` passes the groups to `cache-allowlist.sh`; none means
   all, as today. `.github/workflows/build.yml`, "Push the MicroVM template runners to cachix": on `main`,
   `probe runners`, then `repush` what it names, with a limit of 20 minutes; on a dated nixpkgs bump the step
   stays as it is. `tests/cache-entries.nix`: a group reaches the allowlist, and nothing missing builds nothing
   → verify by `checks.cache-entries`, and red with the argument ignored.
   Deps: none
   Traps: capture the list first and check its status, no `mapfile < <(...)` (AGENTS.md §4). `continue-on-error`
   stays: a failed upload must not fail the build (#235). `CACHIX_AUTH_TOKEN` stays in this step only.
   Skills: none
3. Notes: `docs/internals/flake.md` on the two runners per template, one line in `.github/AGENTS.md`, and in
   `docs/manual/sandboxes.md` that these two sandboxes show no commit → verify by `checks.register-size`
   and `checks.why-pointers`.
   Deps: 1, 2
   Traps: every register stays under 22,000 bytes.
   Skills: none

## Post-merge

1. Read the push step of `main`'s run, and ask the cache for the four paths.
2. After the next merge that does not touch the desktop, ask again: the same paths, still 200. Then close #2471.

## Tests

- `checks.microvm-template`, `checks.cache-entries`, `checks.cache-budget`, `checks.register-size`, `checks.why-pointers`
- `nix fmt -- --ci`, `statix check .`, `deadnix --fail .`

## Rollback

Revert the merge. The runners get their commit back, and the nightly pushes them as before.

## Deviations

None yet.

## Evidence

## Review triage
