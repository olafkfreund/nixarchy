---
status: approved
issue: 2170
spec: spec/2026-12-08-2170-rename-previous-filename.md
tiers:
  1: light, two files and about 30 lines, with checks.install-gate
---

# Plan: a rename counts its old path

Both listing calls in `pr-touches-build.sh` also emit `previous_filename`; the denylist judges it like any other path.

## Steps

1. `.github/scripts/pr-touches-build.sh` (the compare call, around line 84, and the pull-request call, around line 99): `--jq` emits `.filename, (.previous_filename // empty)`. `tests/install-gate.nix`: add `jq`, a stub `gh` that applies the passed `--jq` to a fixture, and three cases (PR rename into docs, push rename into docs, rename inside docs). Verify with `nix build .#checks.x86_64-linux.install-gate`, then revert the script alone and watch both rename cases fail.
   Traps: in a Nix `''` string write stubs with `printf` (no heredoc); the stub shebang is `${pkgs.bash}/bin/bash`.

## Tests

`checks.install-gate`, `checks.grep-q-pipefail`, shellcheck on the script, `nix fmt -- --ci`.

## Rollback

Revert the commit; the gates return to reading `.filename` alone.
