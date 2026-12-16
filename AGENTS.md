# Working in this repository as an AI agent

Every rule below is here because an agent got it wrong in a specific,
repeatable way; the issue numbers say where. `CONTRIBUTING.md` covers the
human process. This file is what goes wrong at the keyboard.

Before editing under a folder, read every `AGENTS.md` from the root down to it.

| register | covers |
|---|---|
| `installer/AGENTS.md` | the ISO, the wizard, the phase chain, the flake it writes |
| `modules/AGENTS.md` | the option surface, Mode A, what each module owns |
| `pkgs/AGENTS.md` | the vendored tree, the patch rules, `runtimeInputs` |
| `tests/AGENTS.md` | what each check covers, and what only a cheap one can reach |
| `docs/AGENTS.md` | the site, the manual's three lists, the house style for pictures |
| `.github/AGENTS.md` | workflows, CI scripts, runners, the cache, the API budget |

| task | read |
|---|---|
| carrying a change onto edge | skill `nixarchy-contribute`, `carries.md` |
| CI or a workflow | `.github/AGENTS.md`, and the skill's `ci.md` |
| a VM check | `tests/AGENTS.md`, and the skill's `testing.md` |
| a module | `modules/AGENTS.md` |
| a package or a patch | `pkgs/AGENTS.md` |
| the installer | `installer/AGENTS.md` |
| the state of the work | `bash .github/scripts/status.sh` |

History and cases for section N: `docs/internals/lessons/NN-*.md`.

Each `CLAUDE.md` is a symlink to the `AGENTS.md` beside it, so Claude Code
reads the registers too (#836). Codex reads root-to-folder within 32 KiB and
agy 24,000 bytes a file: every `AGENTS.md` stays under 22,000 bytes, and the
root plus any one register under 32,768 (`checks.register-size`, #2302).

## Write back what cost you an hour

When something costs you an hour and the cause is general (it would bite
somebody else), write it back in the same PR as the fix. A specific fact
belongs in the commit message, where `git log -S` finds it.

- A new lesson first replaces, merges with, or becomes a check for an
  existing one; only then is anything appended.
- **The rule goes in the register, in a line or two with its issue number;
  the story goes in `docs/internals/`; a task-type lesson goes in the
  contributor skill.** Every register stays under 22,000 bytes
  (`checks.register-size`).
- **Never insert or renumber a section.** The numbers are cited from
  `build.yml`, `omarchy.yml`, `tests/bus-mcp.nix`, the PR template and the
  skill. Append a section only when nothing fits.
- **Prefer a check to a paragraph.**

## 1. Prove your check fails

The most important rule. A check for #133 passed, the bug was
reintroduced, and it passed again: it measured something that could not vary
with the bug. For any check, assertion or verification loop:

1. Break the thing the check is about: revert the fix, reintroduce the bug.
2. Run the check. Watch it fail. Capture that output.
3. Restore the fix. Watch it pass.
4. Put the failing output in the PR.

If you cannot make it fail, you have written a green light. The traps:

- A pipeline reports its last command's status: `set -o pipefail`, or do not
  pipe the command whose status you need.
- Verify under bash, as a script: zsh does not word-split unquoted expansions.
- Prove the break landed (`git diff`, `grep`): a no-op break and a blind check
  look the same.
- `--impure` makes your environment an input: `env -u NIXPKGS_ALLOW_UNFREE -u
  NIXPKGS_ALLOW_INSECURE` before concluding anything about unfree.
- A break that goes red may have broken something else: read why it failed.
- A green break may be a property provided twice: grep the tree for a second
  place that does it.
- A content test is not an ownership test: test `-L` before the content (#1304).

Read backwards: when a deliberate change turns a check red, first ask whether
it was testing the property or the arrangement, and say which in the PR (#220).

## 2. A bug found by hand is not fixed until something can see it

A user-visible bug found by using the thing is fixed only when the subsystem
it broke has a probe, at the highest layer that can see it: static checks on
every PR; `checks.session`, which boots a desktop; `pkgs/verify.sh` for what
only hardware can answer (#202). Anything we ship that names something else
needs a list or a check saying that something exists. A setting copied from
elsewhere needs the line in the tool that reads it: an ignored key fails
silently (#656).

## 3. Vary the variable that matters

A check that cannot vary proves nothing about the variable it holds constant.
For a bug from real hardware, first name the variable that separated that
machine from every one the suite boots (username, disk, NIC, virt type), then
vary it at the cheapest layer that reaches it. If none can, say so in
`tests/install-matrix.py` and `tests/AGENTS.md`.

## 4. A check that nothing runs is worse than no check

Add the `checks.<name>` entry and stop: the `omarchy` job builds every check
no other job claims, so no workflow edit is needed (#164, #166, #1015). Touch a
workflow only when the check needs a job it lacks. A check that cannot run
reads as a check that passes; a required check that concluded `skipped`
passes the merge gate; a gate that evaluates a subset cannot see a break
outside it. Any list naming things that exist elsewhere wants a comparison
that names the missing item, not discipline. The CI rules are in
`.github/AGENTS.md`.

## 5. Git and flake mechanics that bite

- A flake in a worktree sees only tracked or staged files: `git add` a new file.
- `installer/mkFlake.nix` needs a committed tree (`self.rev`).
- Work under `/mnt/data/vmtest/`, not the `/tmp` tmpfs.
- Closures differ across commits by design: compare old and new code in one tree.
- A module argument cannot have a `?` default.
- Two processes cannot share one worktree: `git worktree add` (and
  `--detach` for scratch; `cp -a` shares the index).
- Read the status of the `pull` before a branch; after a `reset --soft`
  or rebase, check `git merge-base origin/main HEAD` and `git show --stat` (#922).
- `git checkout -- <path>` restores the index: use `git checkout HEAD -- <path>`.
- `find` does not follow `result` (`find -L`); inputs are not reachable
  through `#`; `builtins.tryEval` catches only `throw` and `assert`.
- Evaluate once before a long build (`nix eval --raw …drvPath`, then
  `nix build '<drv>^*'`), and do not edit tracked files while it runs.
- A heredoc in an indented Nix string reindents the file; an edit hook may
  run `nixpkgs-fmt`. Run `nix fmt`, then `nix fmt -- --ci`, and read
  `git diff --stat` (#802, #897).
- In a Nix `''` string, `\$` is literal; only `''${` escapes (#1504).
- `set -e` stops at `$(...)`; an EXIT trap reads variables at exit; a variable
  named like an exported one stays exported (#1602, #1942).

## 6. How to run the checks, and what each one costs

Build checks one at a time by name; `nix flake check` is not how this repo
works: `nix fmt`, `statix check .`, `deadnix --fail .`, then
`nix build .#checks.x86_64-linux.<name> --print-build-logs`.
`tests/AGENTS.md` says what each check proves and costs.

| local build | when it may run |
|---|---|
| cheap: `runCommand`, static, evaluation-only, and their break proofs | any time, **one at a time** under `flock /mnt/data/vmtest/codex-build.lock` |
| a package build that is not cheap (the `omarchy` tree, say) | no p620 system build running, and the 1-minute load below 48, and no `install check` `install` job or `omarchy-edge` `verify` job in flight (#1365). Other in-flight CI does not block it |
| a VM check, or an options case shard or `options-files` (`options-shards` is cheap) | at most two at once, with no p620 system build and no self-hosted runner busy: `gh api repos/olafkfreund/nixarchy/actions/runners -q '[.runners[]\|select(.busy)]\|length'` prints `0`. Ask again when the slot is taken, not only before waiting for it, and read an API failure as busy |

Runners busy:
`gh api repos/olafkfreund/nixarchy/actions/runners -q '[.runners[]|select(.busy)]|length'`
(an API failure is busy). A p620 build:
`pgrep -fc '^(nix build|nh os build|nixos-rebuild).*p620'`.

Run every check the change can reach locally before you push; name in the
PR what could not run here. A wedged VM build looks alive: compare
`ps -o etime=,%cpu=` with its timeout, and kill the pid you started, never a
process name. A `cancelled` job: `.github/AGENTS.md`.

## 7. Code rules the repo has already written down

- **Module priorities** (header of `modules/services/default.nix`):
  `lib.mkDefault` on scalars, plain assignment on lists and attrsets, never
  `mkForce` on anything a user would set; `boot.kernel.sysctl` is at
  `mkOverride 1250` (#1615).
- **Mode A is real**: importing `nixosModules.nixarchy` into an existing
  configuration must change nothing opt-in; `tests/options.nix` asserts both
  states.
- **Reasoning lives in the registers and `docs/internals/`**; code keeps a
  short note at the line it protects, or `# Why: <dir>/AGENTS.md#<anchor>`.
  A comment that narrates the next line is noise.
- **`writeShellApplication` prepends `runtimeInputs` to the caller's PATH**:
  an undeclared command depends on what the caller has installed.

## 8. Commits and pull requests

- The final subject is a full sentence; no conventional-commit prefixes; no
  `wip:` on the last commit of a single-commit branch (it becomes the squash
  subject). Fill in the PR template, including the failing output (§1).
- Closing keywords take one issue each and ignore qualifiers: `Closes #555 in
  part` closes it, and `Closes #575, #576` closes only #575. A partial fix
  says `Refs #N`. Check that the issues actually closed.
- A skip-CI marker anywhere in a commit message, quoted or not, skips the
  workflows, and a squash takes the PR body as the message: name it as "a
  skip-CI marker" (#880).
- `auto=on` is not "will merge": check `gh pr view <n> --json mergeable`. A
  stacked PR whose base squash-merged: cherry-pick its own commit onto `main`.
- A PR that merges a long-lived branch into `main` uses a merge commit
  (`gh pr merge --merge`), never a squash (#1405). Edge carries and that merge:
  the skill's `carries.md`.

## 9. Territory, and the failure no single PR can see

Two PRs, each green against a `main` that lacked the other, broke `main`
(#137 + #141): after anything merges, rebase and let the checks run again. Read `#nixarchy-agents` on the agent bus
(`share/agent-bus/README.md`) before anything non-trivial, and post a cause, a
dead end or a decision before opening the PR, never progress. The room is
public and permanent: no credentials, tokens, internal hostnames or private
paths.

## 10. When a check fails for reasons unrelated to your change

First establish that it *is* unrelated: is `main` red too? One standing trap —
opening an issue with the `epic` label without adding a row to README's
Roadmap table breaks the roadmap guard, the "roadmap still matches the open
epics" step in `build.yml` (four times in one day: #105, #148, #159, #174).
It fails **both** ways: an open epic with no row, and a row whose epic has
since closed.

**Where it fails changed, and this paragraph used to say otherwise.** The step
carries `if: github.event_name != 'pull_request'`, so it runs on pushes to
`main` and weekly — never on a pull request. The sentence here used to say it
failed "on every subsequent PR", which sends a reader through PR runs looking
for a failure that only ever appears in main's push build.

It reads the **live issue list**, not the diff, so a red clears on a re-run once
the state is consistent — no new commit needed. `docs/internals/workflows.md`
has the filing and retirement orders and why each one avoids the red.

The same shape now guards milestones: "A milestone whose work is done is
closed" names any milestone with no open issues left. `Keeping the lights on`
is exempt by design (§12) — it sits at zero open issues whenever the queue is
briefly clear.

If the failure is unrelated: do not "fix" it inside your PR — that is scope
the reviewer did not ask for and a second thing to review. Say in the PR what
failed and why you believe it is unrelated, link the run, and if the cause is
a repo-wide state (like a roadmap row), flag it to a human rather than
editing README from a PR about something else.

Do not retry-until-green. A flaky pass is a bug report you deleted.

## 11. What not to do without asking a human

- **Destructive git**: `push --force` to any shared branch, deleting branches
  you did not create, rewriting published history, `git reset --hard` on work
  that is not yours.
- **Changing CI gates**: workflow triggers, required checks, the check
  coverage guard, timeouts on the install job. These are the repo's immune
  system; a PR may *propose* a change with reasoning, a human merges it.
- **Repository settings**: anything under `gh api` that mutates the repo —
  labels, protection, merge settings.
- **Posting to other people's repositories.** Upstream is
  `omacom/omarchy`, and the routing rules in
  `pkgs/omarchy/skills/nixarchy/contributing.md` apply to you exactly as to a
  human: never file anywhere unprompted, and a fix to how Omarchy itself
  behaves belongs upstream, not patched here — a patch carried here is
  re-applied at every source bump; a fix landed upstream arrives for free.
- **The `epic` label** — applying or removing it has CI consequences (§10,
  and the whole filing process is §12)
  that outlive your session. When a human does ask for an epic, the README
  Roadmap row is part of that change, not a follow-up: an epic opened with the
  label and no row turns `main` red and fails **every** subsequent PR until
  somebody notices. That has now happened five times (#105, #148, #159, #174,
  and #221/#230 in one evening), every time to an agent who had read §9 — which
  is filed under a check failing, and so is read by whoever finds the wreckage
  rather than by whoever causes it.

When in doubt, the cost asymmetry decides: a question costs a minute; an
unwanted force-push or a misrouted issue costs a human an evening.

## 12. Issues, milestones and the board

- **Check the premise before filing**, and **search for the behaviour, not the
  implementation you expect** (`programs.nh.clean` already collected
  generations when an issue said nothing did). Grep the file you are changing
  for the concept and read what nearby comments already measured.
- Every issue gets a milestone and an area label when it is filed; the
  nightly `board` row names any that lacks one. Milestones are per feature.
  `Keeping the lights on` is exempt from closing at zero open issues by design.
- Filing an epic is three things: the issue with the `epic` label, the README
  Roadmap row, and the milestone with its children (§11).
- A batch issue closes when every group has a merged PR; push a group's branch
  the day its plan is approved (#1098).
- What a check can verify lives in the repo, not the wiki. The board's own
  behaviour: `docs/internals/workflows.md`.

## 13. Reading what a tool is actually telling you

An answer can look like one thing and mean another: a cache 522, a green
sibling of an eval error, `2>/dev/null` leaving stdout dirty, a glob matching
a date. The cases: `docs/internals/lessons/13-reading-tools.md` and
`.github/AGENTS.md`. Name artifact files in full when approving them.

## 14. Coexist with the user's own config

Nixarchy runs beside a user's own NixOS configuration. When an option we set
can collide with one the user sets, the spec has a *Coexistence* section,
answered by a fixture in `tests/coexistence/fixtures.nix` that can fail
(`checks.coexistence`), plus an assertion or warning where warranted (#1162,
#1163). `hardware.graphics`'s merged envs fail the build on a file clash;
`environment.systemPackages` resolves one silently. A changed default users
commonly set is announced with its migration step. Count providers by what
the consumer reads, not by path: D-Bus picks by `Name=` (#2205).
