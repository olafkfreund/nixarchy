# §5. Git and flake mechanics that bite: history and cases

Moved verbatim from the root [`AGENTS.md`](../../../AGENTS.md) (#2302). The rule
itself stays in the root's §5, in a line or two; this page keeps the
incidents, measurements and reasoning behind it. Section references below
("§N", "above", "this file") are to the root as it stood when the text
was written.

## 5. Git and flake mechanics that bite

- **A heredoc inside an indented Nix string reindents the whole file.**
  nixfmt strips a `''…''` block's common indentation, and a heredoc body has
  to start at column zero — so one `cat <<'EOF'` added to a check's shell
  lowered that common indent and `nix fmt` rewrote 2,600 lines of
  `tests/options.nix` around it. The diff is noise no reviewer can read past.
  Write the file with `printf '%s\n' 'line' 'line'` instead, and run
  `nix fmt -- --ci` before pushing rather than after (#802).
- **A flake in a worktree sees only tracked or staged files.** A new file you
  have not `git add`ed fails evaluation with `path '…' does not exist` — not
  "untracked", *does not exist*. This cost three separate debugging sessions
  in one day. If a path you can `ls` "does not exist" to Nix, run `git add`
  before doubting anything else.
- **`installer/mkFlake.nix` requires a committed tree.** `git add` is not
  enough — it reads `self.rev`, which a dirty tree does not have, and throws:
  `flake-template: build from a committed tree; the generated flake pins
  nixarchy by commit`. Commit (the subject can be temporary; see §8) before
  building anything that pulls it in, which includes the installer checks.
- **Work in a worktree under `/mnt/data/vmtest/`, never `/tmp`.** `/tmp` is a
  32 GB tmpfs. A VM disk image or an ISO build there is competing with the
  machine's RAM, and loses quietly.
- **You cannot compare closures across commits.** `installer/cd.nix` collects
  `flake.outPath` into `inputSources`, so the source tree's own store path is
  in the closure and **every commit changes every derivation**. To prove a
  refactor changes nothing that ships, evaluate the old and new code **in the
  same tree** — check the old file out beside the new one (`git show
  <rev>:path > path-old.nix`), instantiate both, compare `drvPath`. Baselining
  before and comparing after looks obvious, produces a difference every time,
  and the difference means nothing. #479 lost an hour to reading that noise as
  a real change.
- **A NixOS module argument cannot have a `?` default.** `{ source ? {...} }`
  in a module reads as correct and fails with `error: attribute 'source'
  missing`, because an argument absent from `specialArgs` is resolved through
  `_module.args` rather than by the function default — the trace says so, two
  frames down. Pass it from the call site instead.
- **Two processes cannot share one worktree.** A background driver doing
  `git checkout` while you do the same in the same directory is a race, and
  git's refusal to check out a branch already held by another worktree turns
  a failed `checkout` into a `reset --hard` landing on whatever branch was
  there. That happened here twice: once discarding pushed work (recoverable
  from the remote), once rebasing the wrong branch. If something else may be
  driving the tree, `git worktree add` and work there.
- **A `git pull -q` you do not read the status of is a branch on an unknown
  base -- and `git reset --soft` then adopts everything between that base and
  your index.** #922 was opened claiming "one commit, one file, 24 insertions"
  and contained **34 files and 2548 insertions**: three already-merged pull
  requests, re-landed under somebody else's subject. The chain was
  `git checkout main 2>/dev/null; git pull -q --ff-only` -- whose failure was
  swallowed, so the branch was cut from a `main` four merges old -- followed by
  `git reset --soft <ref>` to tidy the commits, which re-parented onto that old
  base and swept everything since into the commit as if it were new work.

  What makes it dangerous is that **every signal agreed with the mistake.**
  The working tree was correct, so the check passed; `git diff origin/main
  --stat` printed one file, because at that moment it was comparing against the
  pre-merge `main`; the PR looked right until GitHub recomputed it. Only a
  trial merge showed four conflicts. So: **read the status of the `pull` that
  precedes a branch**, and after any `reset --soft` or rebase, check
  `git merge-base origin/main HEAD` is what you think and `git show --stat
  <commit>` lists only your files. `git diff origin/main` is not that check --
  it answers about whatever `origin/main` is in your local refs, which is
  exactly the thing that was stale.

- **A `cp -a` of a linked worktree shares its index.** A worktree's `.git` is
  a one-line pointer file (`gitdir: …/.git/worktrees/<name>`), so a copied
  directory's `git add` writes into the original's index. #1158's §1 proof
  did this to stage a foreign `flake.lock` for a scratch build, and the real
  worktree's index came back carrying it (`MM flake.lock`). For a scratch
  tree, use `git worktree add --detach <dir>`, which gets its own index. After
  any scratch work, check that `git diff --cached` is what you staged.

- **`git checkout -- <path>` restores the INDEX, not the commit.** So a
  break-it-and-watch-it-fail loop (§1) that does `git add -A` before running
  the check — which a flake evaluation requires, since it sees only tracked
  files — and then reverts with `git checkout -- modules`, restores the
  *break*. It looks like it worked: git reports nothing, the file is
  "restored", and the next iteration starts from the broken tree. Four
  deliberate breaks accumulated silently that way here, and the fifth run's
  failure was read as a fifth bug. `git checkout HEAD -- <path>`, or copy the
  files aside before you touch them — and commit a known-good baseline before
  starting the loop, so there is something to check out of.

- **`find` does not follow the `result` symlink.** `find "$out" -name X`
  where `$out` is `./result` returns nothing, silently. Use `find -L`.
  `readme-counts.sh` counted zero skills this way, and only failed loudly
  because it refuses on an implausible count.
- **A flake's INPUTS are not reachable through `#`.** `nix eval --raw
  ".#inputs.foo.outPath"` looks obviously right and is not: everything after
  `#` is an attribute path into the flake's *outputs*, so this fails with
  `does not provide attribute 'packages.x86_64-linux.inputs.foo.outPath'` --
  an error that reads as a broken flake rather than as the wrong question.
  `nix flake archive --json . | jq -r '.inputs["foo"].path'` is the command
  that prints an input's realised store path. Written into
  `readme-counts.sh` here and caught only because the count it derived then
  refused at zero (#888); as a silent fallback it would have been a green
  light.

- **`builtins.tryEval` does not catch a missing attribute.** It catches
  `throw` and `assert`, and nothing else — so `tryEval (v.${n})` around an
  attribute access reads as a guard and is not one. A walk over
  `config.programs.nixarchy` aborted with `attribute 'allowUnfreePredicate'
  missing`, thrown from an *option default*
  (`{ inherit (pkgs.config) allowUnfree allowUnfreePredicate; }`), with every
  access already wrapped. If you are walking evaluated configuration, bound
  the root to a subtree you know rather than trusting `tryEval` to make an
  unbounded walk safe.
- **`--impure` honours `NIXPKGS_ALLOW_UNFREE=1` from your shell.** An
  `import nixpkgs { config.allowUnfree = false; }` under `nix build --impure`
  still evaluates unfree packages if that variable is set, so "builds without
  unfree" passes for the wrong reason. Found on #709, where every local
  no-unfree build had been run that way. Prefix unfree-sensitive local builds
  with `env -u NIXPKGS_ALLOW_UNFREE`, and prove the check fails first (§1).
- **A background build's EVALUATION is not pinned to when you launched it,
  and a later run can rebuild the stale derivation.** A VM check was started
  in the background; the tree was then edited to set up a deliberate break
  (§1), and the build picked up the *dirty* tree -- so it failed describing a
  state the tree no longer had. The re-run afterwards, on a clean tree,
  rebuilt the **same stale `.drv`** rather than re-evaluating, and failed
  identically. Two invalid VM runs read as two real regressions. This is §5's
  two-processes-one-worktree rule in its quiet form: no git operation is
  involved and nothing errors. Evaluate once, visibly, before anything long
  starts -- `nix eval --raw .#checks.x86_64-linux.<name>.drvPath`, check it is
  the derivation you mean (`nix derivation show` and grep for the break), then
  `nix build '<drv>^*'`. Building by attribute path is what lets a stale
  evaluation back in.
  The loud form: editing a tracked file while a long batch still evaluates
  aborts it with `store path … was hashed to avoid a full copy at first, but
  upon reading it again, the contents have changed`, and the batch built
  nothing (#2270, a plan's evidence written mid-build). Commit first.
- **An editor or agent hook can reformat a `.nix` file in a style this repo
  does not use, silently.** On the owner's machines, Claude Code's managed
  settings run `nixpkgs-fmt` on every `.nix` file after an edit. This repo
  formats with `nixfmt` (`nix fmt`), so a three-line edit to
  `pkgs/omarchy/default.nix` came back as a 262-line leading-comma rewrite,
  and the edit tool reported plain success (#897). The tell is
  `nix fmt -- --ci` failing once and then passing: that is `nixfmt` reverting
  the hook, not a flaky formatter. After any edit to a `.nix` file, run
  `nix fmt` and read `git diff --stat` before committing.
- **In a Nix `''` string, `\$` is a literal backslash, not an escape.** Only
  `${` interpolates there (escape it as `''${`); `$(…)` and `$VAR` are already
  literal. A script edited by a tool that "escaped" every `$` built a unit
  whose shell died on a syntax error, the runner's `--out-link` silently kept
  the previous build, and four test boots ran the old guest (#1504). Check
  `nix build`'s exit status, never just its last line of output.
- **`set -e` does not reach inside `$(...)`.** Bash clears it in a command
  substitution, so a function called as `x=$(f)` runs past a failed command
  and returns the status of its last line. `edge-report.sh`'s `find_issue` did
  `out=$(gh issue list ...)` then `jq`, so a failed listing returned empty with
  status 0 and read as "no open issue". Its test passed, because its stub failed
  every `gh` call and a later one tripped the script; only a stub failing the
  listing alone could see it (#1602). Write `out=$(cmd) || return`.
- **An EXIT trap reads its variables when the shell exits, not when the trap
  is set.** `trap 'rm -f "$tmp"' EXIT` inside a function whose `tmp` is
  `local` removes nothing: by exit the local is gone, and `rm -f ""` succeeds
  silently. The planned fix for #1079 was written that way. Point the trap at
  a global, or expand the path when the trap is set.
- **Under nix 2.35, `nix flake metadata` reports a dirty tree's store path
  without writing it.** `nix flake archive` returns the same path and does
  write it. nix-update relied on the first to copy the tree after editing a
  version, so every real bump failed with `opening file "/nix/store/…-source":
  No such file or directory` (#1851). The first fix (#1775) archived before
  each updater and looked green for four nights, because nothing upstream
  released anything and an updater with nothing to bump never takes the
  broken path. A job that had no work to do proves nothing about the work:
  test the path with a fixture that forces it, as `checks.nix-update-archive`
  does.
- **A variable named like an exported one stays exported, even `local`.**
  A dev shell and every Nix builder export `$out`, and bash keeps the export
  attribute on a `local out` in a function. `schedule-watchdog.sh` held a
  250 KB API reply in `out`, so it went into every child's environment and
  `jq` failed with "Argument list too long" (E2BIG: Linux caps one string at
  128 KiB). Its fixtures were small, so the check passed; the first live dry
  run failed (#1942). Name such variables something no environment sets, and
  give a fixture one reply over 128 KiB.
