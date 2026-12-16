# Lessons: has this broken before?

An index, not a copy. Find your symptom, then read the section it points to: that is where the
full story, the cause and the fix are written. Section references are to the root `AGENTS.md`.
Add a row when you add a lesson there.

## Checks that lie

| symptom | cause | read |
|---|---|---|
| my check passes with the bug back in | it measures something that cannot vary with the bug | §1 (Prove your check fails) |
| exit 0 after `nix build ... \| tail` | a pipeline reports the last command's status | §1 (Prove your check fails) |
| the loop passed for both the good and the broken case | run under zsh, which does not word-split | §1 (Prove your check fails) |
| the break stayed green | the `sed` matched nothing, or a second place provides the property | §1 (Prove your check fails) |
| "evaluates without unfree" but users see it fail | `--impure` read `NIXPKGS_ALLOW_UNFREE` from my shell | §5 (Git and flake mechanics that bite) |
| a check was added and never ran | nothing built it; the generated step now builds every new `checks.<name>` | §4 (A check that nothing runs is worse than no check) |
| a step's failure went unnoticed for weeks | `continue-on-error` with nothing loud elsewhere | §4 (A check that nothing runs is worse than no check) |
| "nothing to build" after a lookup script died | `mapfile < <(cmd)` cannot see `cmd` fail | §4 (A check that nothing runs is worse than no check) |
| a count check broke on an unrelated change | a derived number measured a proxy that gained a second meaning | §4 (A check that nothing runs is worse than no check) |
| a function returned success after a failed command | `set -e` does not reach inside `$(...)` | §5 (Git and flake mechanics that bite) |
| "Argument list too long" from a tool in a check | a variable named `out` stays exported, even `local` | §5 (Git and flake mechanics that bite) |
| a red check right after a deliberate design change | it encodes the old shape, not the property | §1 (Prove your check fails) |

## Git, flakes and Nix

| symptom | cause | read |
|---|---|---|
| a path I can `ls` "does not exist" | the flake sees only tracked files; `git add` it | §5 (Git and flake mechanics that bite) |
| `flake-template: build from a committed tree` | installer checks read `self.rev`; commit first | §5 (Git and flake mechanics that bite) |
| my PR re-landed three merged pull requests | a branch cut from a stale `main`, then `reset --soft` | §5 (Git and flake mechanics that bite) |
| restoring a file restored the break | `git checkout -- path` restores the index | §5 (Git and flake mechanics that bite) |
| `nix fmt` rewrote thousands of lines | a heredoc in an indented `''` string, or an editor hook with another formatter | §5 (Git and flake mechanics that bite) |
| `attribute 'x' missing` for a module argument with a default | module arguments cannot have `?` defaults | §5 (Git and flake mechanics that bite) |
| every derivation changed between two commits | the source tree is in the closure; compare in one tree | §5 (Git and flake mechanics that bite) |
| `.#inputs.foo` fails as a broken flake | inputs are not outputs; use `nix flake archive --json` | §5 (Git and flake mechanics that bite) |
| a shell line in a Nix string has a stray backslash | in `''` strings only `${` interpolates; `\$` is literal | §5 (Git and flake mechanics that bite) |
| `find` saw nothing under `result` | it does not follow the symlink; use `find -L` | §5 (Git and flake mechanics that bite) |
| two VM runs failed identically after I fixed the tree | a background build evaluated the dirty tree, and the rerun reused its `.drv` | §5 (Git and flake mechanics that bite) |

## Running checks and reading CI

| symptom | cause | read |
|---|---|---|
| a VM check times out on a line unrelated to my change | a guest-side timeout starved by other load on the host | §6 (How to run the checks, and what each one costs) |
| a job is `cancelled` with no failed step | a timeout, an eviction, or a queue cancel; the annotation says which | §6 (How to run the checks, and what each one costs) |
| auto-merge silently stopped | an evicted required job reads as failed; a new head commit is the escape | §6 (How to run the checks, and what each one costs) |
| "only one check failed", the rest look green | an evaluation error aborted the batch; the rest never ran | §13 (Reading what a tool is actually telling you) |
| the PR checks show failures I already fixed | GitHub has not moved the PR head yet | §6 (How to run the checks, and what each one costs) |
| the build hangs at 0% CPU | a wedged `nix build`; compare elapsed time with the check's timeout | §6 (How to run the checks, and what each one costs) |
| `main` is red on the Roadmap step | an `epic` issue without its README row, or a row whose epic closed | §10 (When a check fails for reasons unrelated to your change) |
| a timing changed when a pull request merged | a tool (the installer, a runner image) changed the same day | §13 (Reading what a tool is actually telling you) |
| the cache returns HTTP 522 | the public URL cannot tell missing from broken; ask the API | §13 (Reading what a tool is actually telling you) |
| a MicroVM check fails sometimes, on any pin | a TCG guest hangs in early kernel boot (#2193) | `testing.md` |

## Pull requests, issues and edge

| symptom | cause | read |
|---|---|---|
| CI never ran for the merged commit | a literal skip-CI marker in the squash message | §8 (Commits and pull requests) |
| "Closes #1, #2, #3" closed only #1 | repeat the keyword per issue | §8 (Commits and pull requests) |
| a stacked PR conflicts after its base merged | cherry-pick the branch's own commit onto the new `main` | §8 (Commits and pull requests) |
| edge is red under `main`'s pin after my carry | a carry runs under both pins | §8 (Commits and pull requests) |
| two green PRs broke `main` together | neither was green against the other; rebase after merges | §9 (Territory, and the failure no single PR can see) |
| a new issue nobody can find | no milestone or area label | §12 (Issues, milestones and the board) |
| my issue described something already true | search for the behaviour, not one spelling of it | §12 (Issues, milestones and the board) |

## The desktop and the user's machine

| symptom | cause | read |
|---|---|---|
| a feature silently does nothing on NixOS | it names a binary or a `/usr` path that does not exist here | §2 (A bug found by hand is not fixed until something can see it) |
| works in every VM, fails on real hardware | the suite never varied that machine's variable | §3 (Vary the variable that matters) |
| a user's own setting stopped applying | a priority problem: `mkDefault` on a list drops the contribution | §7 (Code rules the repo has already written down) |
| a build fails with a file collision, or a file silently wins | two packages in a merged environment | §14 (Coexist with the user's own config) |
| a setting copied from a working config does nothing | the tool never reads that key | §2 (A bug found by hand is not fixed until something can see it) |

Each row's full story, as the root once told it, is on that section's page in
[`docs/internals/lessons/`](../../../docs/internals/lessons/).
