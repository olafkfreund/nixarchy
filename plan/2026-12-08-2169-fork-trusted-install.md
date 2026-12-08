---
status: approved
issue: 2169
spec: spec/2026-12-08-2169-fork-trusted-install.md
tiers:
  1: standard (new script logic with a regression check)
  2: light (one workflow step and docs)
reviewers:
  - codex: diff review, a provider other than the implementer (Claude)
---

# Plan: a fork PR's install check can see the maintainer's trusted run

Decisions as in the spec: the lookup is a script with a stub-`gh` check; the
guard runs the base commit's copy; only a run whose install step passed counts.

## Steps

1. `.github/scripts/fork-trusted-install.sh` and `tests/fork-trusted-install.nix`,
   wired in `flake.nix` beside `vm-host-free` → `nix build .#checks.x86_64-linux.fork-trusted-install`;
   then remove each filter alone and watch it fail (§1).
   Traps: capture `gh` before parsing (§4); `git checkout HEAD --` to restore (§5).
2. `install-check.yml` fork guard: sparse checkout of the base commit, then the script;
   `docs/internals/workflows.md` → actionlint on the file, `generated-checks.sh` targets.

## Tests

`checks.fork-trusted-install`, every generated check, actionlint, shellcheck, `nix fmt -- --ci`.

## Rollback

Revert the commit; the guard fails every relevant fork again, as before.
