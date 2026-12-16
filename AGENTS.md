# Working in this repository as an AI agent

You are capable and you have no memory of this project. Both of those are why
this file exists: every rule below is here because an agent — sometimes seven
of them in one day — got it wrong in a specific, repeatable way. The rules are
in priority order. The reason is attached to each one, because a rule without
a reason gets rationalised away the moment it is inconvenient.

`CONTRIBUTING.md` covers the human-facing process (forking, PR conventions,
review). This file covers what goes wrong at the keyboard.

**Read the `AGENTS.md` in the directory you are working in.** This file is the
repository-wide register; each of these adds the intent, the layout and the
failure history for its own area, and they are where the long reasoning lives:

| | |
|---|---|
| `installer/AGENTS.md` | the ISO, the wizard, the phase chain, and the flake it writes |
| `modules/AGENTS.md` | the option surface, Mode A, and what each module owns |
| `pkgs/AGENTS.md` | the vendored tree, the patch rules, and `runtimeInputs` |
| `tests/AGENTS.md` | what each check covers, and what only a cheap one can reach |
| `docs/AGENTS.md` | the site, the manual's three lists, and the house style for pictures |
| `docs/internals/flake.md` | the flake's own reasoning — inputs, the overlay, the checks |
| `.agents/skills/nixarchy-contribute/` | how to contribute: the gates, testing, VMs, agents, feedback, and an index of these lessons; `checks.contribute-skill` keeps it pointing at what exists |

`CLAUDE.md` is a symlink to this file, and so is a `CLAUDE.md` beside each
of the registers above. Claude Code has read `AGENTS.md` natively since
v2.1.277 — but only where there is no `CLAUDE.md` at or above the working
directory, and this repository's root has one. A root `CLAUDE.md` puts the
whole tree in CLAUDE.md mode, so the five directory registers were reaching
no Claude Code session at all: measured on 2.1.278, a fresh agent that read
`tests/box-boot.nix` and `modules/services/boxes.nix` got this file and
neither of theirs (#836).

The symlinks are what make the nearest-file rule below true. Removing the
root one would also work, by putting the tree in AGENTS.md mode — and would
silently leave every session before v2.1.277, and every session that cannot
fetch feature flags, with no project instructions whatsoever. Five symlinks
need no version floor and no per-user setting.

## Write back what cost you an hour

Every numbered section below exists because something broke, and most name the
issue. That is not decoration — it is the only reason this file is worth
reading rather than skimming. **Keeping it that way is part of doing the
work**, not a chore afterwards.

So: when something costs you an hour, and the cause was *general* rather than
a fact about the one thing you were fixing, add it here in the same pull
request as the fix. Same PR, because a follow-up commit for documentation is
the one that never gets written.

The test is whether it would bite somebody else:

- **General** — `find` does not follow the `result` symlink; a module argument
  cannot have a `?` default; a check that cannot run reads as one that passes.
  Those belong here.
- **Specific** — this attribute was misspelled, that path moved. Those belong
  in the commit message, where `git log -S` will find them.

Put it in the section it belongs to rather than opening a new one: the numbers
are cross-referenced from `build.yml`, `omarchy.yml`, `tests/bus-mcp.nix` and
the PR template, so **inserting a section renumbers the ones below it and
breaks those references silently.** Append a new section only when nothing
existing fits, and never insert one in the middle.

Area-specific lessons go in that directory's own `AGENTS.md`. A trap in how
checks are written belongs in `tests/AGENTS.md`, where somebody writing a
check is already looking.

And prefer a check to a paragraph. If the mistake can be caught mechanically,
the paragraph is a consolation prize — `checks.iso-source`, the roadmap gate,
the board rows in the nightly review and `readme-counts.sh` all began as
things somebody would otherwise have had to remember.

## 1. Prove your check fails

This is the most important rule in the file.

A check was written for #133, added to the test suite, and passed. Later the
bug it existed to catch was fully reintroduced — and the check **passed
again**. It was measuring something that could not vary with the bug. Every
minute spent on it had bought negative value: it read like coverage and
covered nothing.

The contract, for any check, assertion, or verification loop you write:

1. Break the thing the check is about — revert the fix, reintroduce the bug.
2. Run the check. Watch it fail. Capture that output.
3. Restore the fix. Watch it pass.
4. Put the failing output in the PR.

If you cannot make the check fail, you have not written a check; you have
written a green light. `installer/vm.nix` describes a harness that reported
success on failure as "worse than no harness", and that judgement generalises.

Two mechanical traps that produced fake green results here, live:

- **Pipelines report the last command's status.** `nix build ... | tail -20`
  exits with *tail's* status. A "0" after that pipe means tail worked. Use
  `set -o pipefail`, or don't pipe the command whose status you need.
- **Verify under bash, because CI runs bash.** A verification loop here
  reported PASS for both the working and the broken case because it ran in
  zsh, and zsh does not word-split unquoted expansions — `for c in $names`
  iterated once, over the whole string. Interactive shells on the machines
  this repo is developed on are zsh. Put `#!/usr/bin/env bash` on the script
  and run it as a script, not by pasting into your shell.
- **A break that stays green may be a break that never applied.** Step 1 of the
  contract is as fallible as the check. A `sed -i` written against
  `^rfkill unblock bluetooth` matched nothing, because the line is indented
  inside a function -- so the check passed, and for a minute that read as the
  check being blind to the thing it was written for. Before concluding anything
  about a check, prove the break landed: `git diff`, or `grep` the file for
  what you meant to remove. A silent no-op break and a blind check are
  indistinguishable from the exit status alone.
- **Your shell's environment can answer for the config you passed.** A check
  that `claude-code` refuses to evaluate under `config.allowUnfree = false`
  reported `EVALUATES` -- twice, for two different packages -- because
  `NIXPKGS_ALLOW_UNFREE=1` was set in the interactive shell and `nix eval
  --impure` honours the variable over the `config` in the expression. The
  measurement described the machine it ran on, not the argument it was given,
  and it could not have failed. `env -u NIXPKGS_ALLOW_UNFREE -u
  NIXPKGS_ALLOW_INSECURE` before concluding anything about unfree or insecure
  behaviour; more generally, `--impure` means the environment is an input, so
  an impure check has to be run with the environment it is asserting about.
  Both packages said `THROWS` the moment the variable was stripped, which was
  the answer that mattered: the unconditional agent list it licensed would have
  broken every machine with unfree turned off, `checks.options` included.
- **A break that goes red may have broken something else.** Deleting the one
  line inside a `for … do … done` leaves an empty loop body, a bash syntax
  error, so the build failed (exit 2) before it reached the guard being
  proved (#2234). Read *why* it failed: the check's own message, not just a
  non-zero status. The same day, a decoy process started with `exec -a` under
  coreutils' multicall `sleep` exited at once (`unknown program`), and a
  "pkill killed it" result proved nothing until `bash` stood in.
- **A break that stays green may be a property provided twice.** Removing a new
  `NIXARCHY_FLAKE` export left its check green, because `modules/nixos.nix`
  had exported the same variable for months -- and the review that asked for
  the export had grepped scripts for `/etc/nixos` fallbacks without finding it
  (§12: search for the behaviour). Before calling a green break a blind check,
  grep the whole tree for a second place that already does the thing.
- **A content test is not an ownership test.** `cmp` and `grep` follow
  symlinks, so "delete the launcher if it is identical to the one Omarchy
  shipped" passes a home-manager link whose target happens to hold the same
  bytes, and the delete takes the user's link (#1304). Test `-L` first, then
  the content; and put a link to identical content in the fixture, because a
  fixture of plain files cannot make that guard fail.

And the same rule read backwards, for the day a check goes red on you: **ask
whether it was testing the property or the arrangement.** #220 moved the menu
from an override fragment to the full merged defaults, and two checks failed
that had been correct for months — one asserted every row has an action, which
is only true of a fragment (a submenu parent legitimately has none), and one
asserted "no key of ours starts with `setup.plugin`", which was a fair proxy
for "we cannot shadow upstream's plugin menu" only while our file held our rows
alone. Nothing had regressed. Both checks had encoded the shape of a file
rather than the property they existed to protect, and both read as a regression
the moment the shape legitimately changed.

So when a deliberate design change turns a check red, the first question is not
how to satisfy the check. It is whether the check still describes the thing you
care about. If it does not, retarget it — and say so in the PR, because
"I changed a check that was failing" and "that check was measuring the wrong
thing" are very different sentences to a reviewer.

## 2. A bug found by hand is not fixed until something can see it

§1 governs checks you write. This is the same argument one step earlier, about
a bug nobody had written a check for.

#202: screen sharing failed in **every** application on the Omarchy session,
silently — no dialog, no error. `config/hypr/xdph.conf`, seeded into
`~/.config/hypr`, sets `custom_picker_binary = hyprland-preview-share-picker`;
upstream declares that binary in its **Arch** package list, which nothing on
NixOS reads. The portal execed a command that did not exist, got `SHAREDATA
returned selection -1`, and tore the session down. It was found by the
maintainer trying to share a screen. Under the rules as they stood it would
have been "fixed" by adding one package, and the next silent portal failure
would have been just as invisible.

So: a user-visible bug found by using the thing is not fixed until the
subsystem it broke has gained a probe, at the highest layer that can see it.
The layers, highest first:

- **static checks**, on every pull request — cheapest, and where "the config
  names something that does not exist" belongs;
- **`checks.session`**, which boots a real desktop — screen sharing is
  answerable here;
- **`pkgs/verify.sh`**, for what only real hardware can answer — Bluetooth
  pairing is answerable nowhere else.

And the rule the same incident produced: **anything we ship that names
something else needs a list, or a check, saying that something exists.**
`pkgs/omarchy/default.nix` carries an explicit runtime list for precisely this
— *"Everything the 438 scripts in bin/ invoke. Kept explicit rather than
pulled from a generated file: a missing entry should be a readable diff"* — and
`build.yml` asserts that a set of those resolve. The script side had a list and
an assertion; the config side had neither. #202 lived exactly in that gap, and
#204 is the same defect in mirror image: `satty` ships as a runtime dependency
and no config names it.

The quieter form is **a setting the tool does not read.** #656 asked for four
nixd settings copied from a configuration that worked daily; nixd's parser
maps four keys and none of them were among those. They had never done
anything — nixd ignores unknown keys, so there was no failure to notice, and
"it works on my machine" was true and meant nothing. Before shipping a setting
copied from somewhere, find the line in the tool that reads it; and a check
that greps the generated config for the key proves only that the key was
written.

A `buildEnv` model of `PATH` said a profile script would beat Omarchy's
low-priority copy, but Hyprland's `default/hypr/envs.lua` prepends
`$OMARCHY_PATH/bin`, so keybindings resolve the tree's script first. Only a
booted check reading the compositor's own `PATH` could tell (#2205).

## 3. Vary the variable that matters

§1 is about a check that cannot fail. This is its wider form: **a check that
cannot vary proves nothing about the variable it holds constant** — and it will
pass, at every priority, with the bug fully present.

Five bugs in one day, every one found by a tester on real hardware, every one
invisible to a green suite. Not one of them was a missing check.

Every automated install used the username `omarchy` — the one name the image's
baked reference closure cannot diverge from, so every per-user derivation
matched a seeded one. Every disk was `/dev/vda`, never an NVMe with its `p1`
partition names. Every NIC was virtio: no VM in this repository had ever had a
radio, so NetworkManager's entire wireless path had no coverage of any kind.
And every guest reports a virt type, so `nixos-generate-config`'s
`if ($virt eq "none")` branch — where firmware and microcode live — had never
once executed anywhere in CI. Installed machines shipped with no firmware and
no microcode, and the suite was green throughout.

So when a bug arrives from real hardware, the first sentence of the fix is not
the fix. It is: **name the variable that separated that machine from every
machine the suite boots.**

Then vary *that* variable, at the cheapest layer that can reach it:

- an **evaluation** check that enumerates the branch no VM can take —
  `generate-config-surface` reads out everything the virt gate can emit,
  precisely because no VM will ever take it;
- a **stubbed `runCommand`** — `installer-network` fakes rfkill states no guest
  produces;
- a **VM handed the hardware** — `wifi-hwsim` gives one a radio via
  `mac80211_hwsim`.

If no layer can reach it, **say so**. A row in `tests/install-matrix.py` and a
sentence in `tests/AGENTS.md` naming the hole is worth more than a check that
closes it on paper. A documented hole gets tested by a human; an undocumented
one gets tested by a user.

## 4. A check that nothing runs is worse than no check

`checks.installer-ui` was written, wired into `checks` in `flake.nix`, and
named by **no workflow**. The PR adding it went green without the check ever
executing. There is now a CI step (`build.yml`, "Every check is run by some
workflow, on pull requests", from #164/#166) that fails if any entry in
`checks` is not built by a workflow that triggers on pull requests.

**That hole is now closed structurally, and this paragraph used to say
otherwise.** `build.yml`'s `omarchy` job has a step, "Build every check no
other job claims", which builds everything `.github/scripts/generated-checks.sh
generated` emits — every check in the flake that is not on the `claimed` or
`exempt` lists. So a NEW `checks.<name>` is run on pull requests the moment it
exists, with no workflow edit at all. The `claimed` list is for a check some
specific job builds, not a registry you must join.

This section used to instruct the opposite: name it in a workflow yourself,
and since that is a CI-gate change, raise it in the PR rather than doing it.
Following that in #1015 produced a pull request whose body told a maintainer
the coverage guard would fail and asked them for a one-line workflow edit.
Both were false — `secret-enroll` had already built and passed inside the
`omarchy` job — and the wrong claim was the expensive part, because it asked
someone to act on it.

So: **add the `checks.<name>` entry and stop.** Check it ran by reading the
generated step's own list in the run log rather than assuming either way. You
only touch a workflow when the check needs a job it does not have — a VM, a
runner label, the nightly's budget — and that edit is still a CI-gate change
that needs a human (see §10).

Two other ways a check stops checking, both found in one week:

- **A check that cannot RUN reads as a check that passes.** The install job
  pushed to cachix and then asked the cache whether it had taken it — and died
  on `curl: command not found`, because the runner is self-hosted NixOS where a
  step's shell carries only what the environment provides. `continue-on-error`
  was on it (correctly: #235, a cache upload must not fail a build that
  succeeded), so nothing was red and nobody looked. **The verification had
  never checked anything, for any commit.** If a step is
  `continue-on-error`, its failure has to be *loud somewhere else* — the
  nightly, the summary — or it is decoration.
- **After the model changes, the checks that encode the old model fail for the
  reason the work succeeded.** Stage 3 of #436 made the installer copy a
  prebuilt closure instead of evaluating one. Three checks then failed in
  sequence: one greped the drvPath for the hostname that stage 1 had removed
  *on purpose*; one used `unable to download` as a proxy for "something was
  fetched", when it means a fetch was **attempted and failed** — evidence the
  machine is offline; one rebuilt the system to add a serial console, which
  under stage 3 is a different closure and therefore a build. Each looked like
  a regression and was a stale assertion. **When a check fails immediately
  after a deliberate change to how something works, ask what the check is
  asserting before asking what broke.**
- **A path in the cache is not a path that stays there.** Every KVM MicroVM
  runner went 404 on nixarchy.cachix.org a day after `main`'s `system` job had
  *downloaded* the same paths from it. Nothing had changed; nobody had fetched
  them since, and the -tcg runners, which the nightly boots every night,
  survived. A probe that only reports a missing path cannot heal this, and
  `build.yml` never re-pushes a path it could substitute. The nightly's
  `repush` job builds and pushes every allowlist entry the probe finds
  missing and fails only if it is still missing afterwards
  (`.github/scripts/cache-entries.sh`). The local store is no different
  during a job: p620's nix auto-GCs below `min-free`, and on 2026-11-22 a
  repush build's own auto-GC deleted the job's unrooted flake source, so
  evaluation failed with `path '…-source' is not valid` (#1909). Every job
  that can land on p620 now runs `.github/scripts/root-flake.sh` right after
  its checkout, and `checks.root-flake` fails if a new one does not.
- **`mapfile < <(cmd)` cannot see that `cmd` failed**, and an empty list often
  reads as success. `build-unless-proven.sh` did
  `mapfile -t todo < <(already-proven.sh "$@")`: when that script died, `todo`
  came back empty and the script printed *"every requested check is already
  proven in the cache; nothing to build"* and exited 0. A transient failure in
  the proof lookup would have marked every check green having built none of
  them. A process substitution's exit status goes nowhere -- `|| { ... }` after
  `mapfile` guards the `mapfile`, which succeeded. Capture first
  (`out=$(cmd) || die`), then split; and if an empty list is not a legitimate
  answer, say so rather than letting it mean "all done". Found by
  tests/proof-push.nix, in a sandbox with no `/usr/bin/env`, and the same
  pattern was written into nightly.yml an hour later by the person fixing it.
- **Widening a FORMAT breaks whoever read the narrow one, silently.** #742
  changed `already-proven.sh` from printing a bare check name to printing
  `<name><TAB><drvPath><TAB><outPath>`. Every caller inside the scripts was
  updated. `nightly.yml` was not: it stores that output in `$MISSING` and
  expands it **unquoted** into `build-unless-proven.sh`, under a comment
  saying *"one name per word, by construction"* — which had been true for
  months and stopped being true without the comment changing. One check became
  three arguments, and the nightly asked nix to build
  `checks.x86_64-linux./nix/store/…-nixi.drv`. Nix's error for that names
  three attribute paths and never the caller, so it reads as a broken flake.
  The same file already carried this lesson one job higher up, about a
  condition rather than a format: **widening anything means re-reading what
  depended on it being narrow.** Grep for the producer by name before changing
  what it emits, workflows included — `grep -rn <script> .github/` is the
  whole check, and a shell script's output format has no type to fail on.
- **A hand-maintained list fails OPEN.** Found three times in one day, in
  three unrelated places: four manual pages published and reachable from no
  sidebar; a third page index (`docs/manual/index.md`) that nothing compared,
  already missing Boxes and Sandboxes; and `nightly.yml`'s `report` job
  missing `reinstall-vm` from `needs`, so a 200-minute check could fail every
  night and file nothing. In each case the thing still worked — the page
  published, the job ran — so nothing went red and the only detector was a
  human happening to look. The same shape sat in `docs/llms.txt` saying *ten*
  skills while `ai.md` said *twelve* and the README said *thirteen*; the
  README was right because it was the only one with a check.
  **Any list naming things that exist elsewhere wants a comparison, not
  discipline** — and the comparison should name the missing item, because a
  count only says a number moved.
- **A derived number often measures a PROXY, and a second meaning breaks it.**
  #773 added a `gate` to a default plugin so nixarchy would step aside for a
  user's own module. `readme-counts.sh` derives "how many plugins turn on with
  their feature" by counting `gate = ` lines, which had been a fair proxy while
  a gate meant only that. The count went to four, the docs said three, and
  `omarchy` went red on a change that had nothing to do with features. The fix
  was not to satisfy the count: it was to stop overloading `gate`, and express
  "defer to their module" as the plugin's own default instead (§1 read
  backwards -- ask whether the check still describes the property). **Before
  adding a second reason for a field, grep for what derives a number from it.**
- **A guard can also fail CLOSED, and then it looks like your change.**
  `readme-counts.sh` spells its counts as words from a hand-written `word_for`
  table and matches them with a fixed alternation (`twelve|thirteen|…`). The
  sixteenth skill is not a drift the script reports — it is a number the script
  cannot *say*, so it refuses with "computed as empty" or "nothing matches its
  pattern", which reads as a broken script rather than a missing vocabulary
  entry. That refusal is the design (§4's rule: an auto-fixer that cannot refuse
  is worse than a check). **Teach it the new word in the same PR** — the case
  table and every alternation that carries the old range.

- **`tests/demo/`'s scenes are `packages`, not `checks`, and no workflow
  builds any of them.** The `boxes` scene drove `nixarchy box`; #801 deleted
  that command, and nothing went red. The scene would have gone on publishing
  a GIF of a command that errors, with `main` green, because the only thing
  that reads those scenes is a human running `nix run .#demo-record`. Anything
  in there naming a command is unguarded by construction, so
  `grep -rn '<command>' tests/demo/` belongs in every rename or deletion of a
  user-facing command. The frame gate itself is sound -- it refused the first
  retargeted recording because the in-box prompt had changed from
  `omarchy@demo` to `omarchy@archlinux`, which is precisely the job it exists
  for -- but a gate nothing runs protects nothing.
- **A check that writes into the caller's own state is not hermetic, and
  nothing tells you.** `nix run .#devenv-presets` scaffolded its throwaway
  projects with a moved `HOME` — and inherited `XDG_DATA_HOME`. devenv keeps
  its trust database at `$XDG_DATA_HOME/devenv/allowed`, so every run for a
  year appended its temp directories to the *invoking user's* trust list: 80
  dead entries on p620, every one `vmtest/tmp/tmp.*/<preset>`. The check
  passed each time; it was corrupting state it was never meant to touch.
  **Moving `HOME` is not isolation.** A tool that keeps per-user state reads
  `XDG_*` and its own `*_HOME` first, so isolate those too — and have the
  check *assert* the real file is untouched (a checksum before and after),
  because that is the only part a passing run can prove (#802).

- **A required check that concluded `skipped` passes the merge gate.**
  `install` and three `build.yml` checks `needs:` a gate, and the workflow's
  own comments said a failed gate made them `skipped`, "which is not
  `success`, so the merge is blocked". #187 had *measured* the `skipped`
  conclusion and *inferred* the block. #1144 measured the block: with the gate
  forced to fail, the PR read `MERGEABLE`/`UNSTABLE` and could have merged
  with no install at all. A run cancelled mid-gate reports `cancelled`
  instead (#1145), which the docs say blocks; that half is documented, not
  measured. Those jobs now run under `!cancelled()` and
  fail first when their gate did not succeed (#1134). **When a guard's safety
  rests on how GitHub treats a conclusion, measure the merge state, not the
  conclusion** — `gh pr view --json mergeStateStatus` on a throwaway PR is
  the whole experiment.

- **A gate that evaluates a subset of what ships cannot see a break outside
  it, and a refusal nobody hears about stalls for good.** The nightly nixpkgs
  bump evaluated `vm-toplevel` and `reference-toplevel`. A bump removed an
  option `microvm.nix` (a commit pin) sets, which broke all 18 `microvm-*`
  runners and neither toplevel -- the same hole as sops-nix in #1030, where
  `vm-toplevel` does not reach `hypr-rdp-builds` (now `sops-evaluates`, #1462). The narrow gate passed,
  the pull request opened, and its CI went red with the fix left to a human.
  Widening the gate alone would have made it worse: a refusal exited 0 and
  opened nothing, so the bump would have stopped and nobody been told
  (#1457, #1459). So:
  the bump is gated on every output in `cache-allowlist.sh` plus the probe
  target of each input in `data/pin-fix.nix`, and a refusal is a **draft pull
  request** (`update/nixpkgs-blocked`) that the review reports once it is three
  days old. A job that times out can also hide a real failure under
  `cancelled` (§6): #1457's `omarchy` job hit its limit with
  `checks.bus-mcp` already failed inside it, so read the log for failed builds
  before calling a timeout slowness.
- **`nix log <drv>` also asks your substituters, and cache.nixos.org serves
  logs of its own builds**, so "output not in the store, and `nix log` returns
  text" matched every build-time dependency the machine had substituted past:
  the nightly digest named 1,899 derivations for one timed-out VM check, and
  the report could not file its issue (#1856). Even local logs are mostly of
  builds whose outputs were collected (168 of 169 on that night), so filter by
  the log file's mtime against the job's window.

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

## 6. How to run the checks, and what each one costs

Checks are built one at a time by name — `nix flake check` is not how this
repo works:

```sh
nix develop                                     # nixd, statix, deadnix, qemu, gh
nix fmt                                         # CI runs `nix fmt -- --ci`
nix run nixpkgs#statix -- check .
nix run nixpkgs#deadnix -- --fail .
nix build .#checks.x86_64-linux.<name> --print-build-logs
```

Know the price before you pay it, and pick the cheapest check that can answer
your question:

| check | what it proves | cost |
|---|---|---|
| `options-system`, `options-home`, `options-microvm`, `options-files` | every option asserted in both states, as four parallel shards (#1463): three cut by fixture family, `files` is everything that is not a case | evaluation only; peak RSS per shard is measured, not guessed (the whole check was ~11.5 GB) |
| `options-shards` | every case is in exactly one shard | names only, seconds |
| `package-delta`, `config-delta`, `patched-files`, `release-notes`, `review-pins` | scripts against fixtures | seconds |
| `vm-toplevel`, `reference-toplevel` | the closures build | eval plus a fetch |
| `omarchy` (package) | the vendored tree assembles | minutes |
| `installer-ui`, `installer-wizard` | the installer's screens and questions | minutes |
| `session`, `coexist`, `integration`, `plugin` | booted VMs | ~10–20 min each |
| `install` | full install onto a blank disk, reboot, rebuild-builds-nothing | self-hosted, one of the two install slots |
| `free-space` | install beside an existing OS, which survives | same job, same nix invocation |
| `installer-refusal` | a dark substituter is refused, disk left intact | ~2–3 min, same job — a VM too |
| `install-iso-net`, `iso-budget` | the network ISO installs and fits | nightly only |

**What nixarchy.cachix.org holds is a list, not whatever CI built.** It is the
free tier: 5 GB, and when full it deletes what was *downloaded* longest ago. A
push is not a download. Every job used to push its whole store diff, pull
requests included, and on 2026-09-15 that evicted every KVM MicroVM runner and
31 of 34 check proofs. Every PR then rebuilt every check and could not finish
(#697). Now:

- every `cachix-action` has `skipPush: true`, and a guard fails otherwise;
- closures are pushed from `main`, and from the newest dated `update/nixpkgs-*` bump branches minus commit-specific paths (#1461; the free tier evicts by last download, so an unmerged bump goes first), and only what
  `.github/scripts/cache-allowlist.sh` names, each entry with the reason someone
  downloads it. One entry is there for availability rather than build cost:
  the box checks' pinned base images, because Docker Hub is not ours (#788, #800);
- check results are pushed from any ref by `cachix-push.sh --proof`, as a
  single path, which is how `build-unless-proven.sh` skips what already passed;
- `cache-budget.sh` fails the `system-build` job when the allowlist would cost more
  than 3 GB: a nixpkgs bump that needs the cargo carry pushes codex too, so a
  bump may now evict the previous commit's coldest paths (#1231, #1738).

Adding something to the cache means adding it to the allowlist in the same PR,
and the budget step tells you what it costs. Unfree packages stay off: the
cache is public.

`install`, `free-space` and `installer-refusal` are one job.
`install-check.yml` builds all three in a single `nix build --max-jobs 3`,
so they **overlap** rather than run in sequence — the old serial model, and
its "55 minutes of a 58-minute job" sum, no longer exists. What governs your
merge latency now: the build step took **16–19 minutes on a warm store**
(runs 34573539340, 34509257501, 2026-09-10/11) against a 90-minute timeout,
and a cold store can push it toward that limit (#434 timed out at the cap
three times). There are **four self-hosted runners, all on p620** —
p620-nixarchy, p620-nixarchy-2, -3 and -4 (2026-09-13; p510's runners are no
longer registered). `gh api repos/olafkfreund/nixarchy/actions/runners` is the
source of truth, not this sentence. They carry identical labels and **share
p620's one nix store** through its daemon, so a re-run starts warm. The
`nixarchy-install-vm-{1,2}` concurrency groups still admit **two relevant
install jobs at a time** (#555, #587), and with every runner on one host that
cap matters more, not less. Two is the measurement, not a guess: 2 concurrent
installs both succeed, 3–4 all fail at the in-guest timeout (2026-09-09).
**That measurement assumed an idle box, and p620 is not one** — it is also
somebody's desktop. On 2026-09-18 two installs ran concurrently, which the
line above says is fine, and both crawled: 5516 s and 2967 s against the 1526 s
the same job takes alone. The first hit the 90-minute cap having *finished* its
steps at minute 88. p620 was carrying a logged-in Hyprland session, k3s and a
browser at load 5, and an agent was running small `nix build`s alongside. Two
is the cap for two installs and *nothing else*; a desktop in use is a third
tenant that the number never counted.
**Four runners do not mean four installs** — the runners also serve the
install check, edge's `verify`, the nightly and releases, and raising the cap needs a new measurement on this
host, not a runner count. A ref is assigned its slot by
`cksum(GITHUB_REF) % 2`, so a pull request's re-runs queue behind themselves
rather than migrating. Every push to your branch cancels and restarts your own
run (deliberate — a PR only needs an answer about its current head), but
batching your pushes is a courtesy to everyone else's merge latency.

**A deploy to p620 kills every install in flight.** Switching the system
restarts the runner services, and each running job reports `failure` with
*"The operation was canceled"* and no failed step — which reads as neither an
eviction nor a timeout. On 2026-09-13 two installs, 28 and 78 minutes in, ended
at the same second, 25 seconds before all four services came back. Check the
queue and announce on the bus before switching p620; and when unrelated jobs
die at one timestamp, read the runner units' `ActiveEnterTimestamp` before
either log.

**The mechanism, because getting it wrong costs hours.** GitHub retains
**one PENDING job per concurrency group**, and `cancel-in-progress: false`
means a newcomer cancels the *queued* job, not the *running* one. So:

- a **running** job blocks nothing — `main` building plus one PR pending is
  fine;
- eviction begins at the **second pending** job in the same group;
- the evicted job reports `cancelled`, which renders as a failure and
  **silently disables auto-merge**, and a re-run reaps itself — the only
  escape is a new head commit (#548).

Three separate supervisor designs were written here on the assumption that a
*running* job was the blocker. All three waited for a condition that never
came, and achieved nothing across about ninety minutes. The rule that works:
re-trigger when nothing is **queued**, not when nothing is running.

And read the JOB's conclusion, never the column: `gh pr checks` prints
`cancelled` as `fail`, so an eviction and a real failure look identical in the
summary. `gh run view <id> --json jobs` tells them apart, and the difference
decides whether you re-trigger or read a log.

And `cancelled` has a second cause that looks exactly like the first: **a job
that hits its `timeout-minutes` also reports `cancelled`**, with no failed
step. Twice in one day a timed-out `omarchy` job was read as an eviction and
re-run; the re-run passed because the first attempt had warmed the cache, which
confirmed the wrong diagnosis. The annotation is the only thing that tells
them apart — `gh api repos/<o>/<r>/check-runs/<job-id>/annotations` says
*"exceeded the maximum execution time"* for one and nothing of the kind for
the other. The duration is a hint (a timeout ends at the limit), not proof.

**A check summary can describe the commit BEFORE your push.** `gh pr checks`
and `gh pr view` read the pull request's recorded head, and GitHub takes a
minute or two to move it after a push. In that window a fresh watcher exits
immediately on the PREVIOUS head's failures -- including ones you have just
fixed, and runs you cancelled yourself. That reads as "my fix did not work".
Check `gh pr view <n> --json headRefOid` against the commit you pushed before
reading any check result, and if the push output was filtered, confirm the
branch moved: `git ls-remote origin <branch>`.

**Do not build a VM check locally while CI has an install job in flight.**
The concurrency group in `install-check.yml` serialises GitHub *jobs*; it
knows nothing about a `nix build .#checks.x86_64-linux.session` you start by
hand on the same machine. All four runners are on p620, and so is your shell
whenever you work there.

What it looks like when you do is not "your build was slow" — it is somebody
else's check failing, on a line that has nothing to do with their change:

    installer # Startup finished in ... 6min 34.738s (userspace)
    installer # systemd-udevd: Worker [441] ... is taking a long time
    installer # systemd-udevd: Worker [441] ... killed
    installer # dhcpcd.service: start operation timed out
    RequestedAssertionFailed: command `udevadm settle` failed (exit code 1)

Six and a half minutes for a userspace boot that normally takes seconds.
`udevadm settle` did not break; it was starved. This is §6's own lesson from
the other side — **a guest-side timeout is a hidden concurrency limit**, and
host-side timeouts scale with the box while guest-side ones do not.

**And "I am only measuring it" is the same load.** The rule above reads as
being about VM checks, so six runs of `checks.options` (now four `options-*` shards) -- an *evaluation*
check, the cheap row in the table -- were filed under measurement rather than
under building, and started anyway. They peak at **11.5 GB of RSS each**.
What makes a local build disruptive is the memory and the cores it takes from
the guests, not which row of the table it sits in; a benchmark that has to be
run repeatedly is worse than a build, because one is a single cost and the
other is a loop.

**This paragraph originally blamed those runs for an install timeout, and the
evidence does not support it.** Written 2026-09-17 and checked the next day
against `/nix/var/log/nix/drvs` mtimes: the install job that timed out started
at 13:46:35, the last of those runs finished at **13:45:44**, and there is not
one `nixarchy-options` build inside its 90-minute window. Three sit in the 46
minutes before it. The causal claim was written from plausibility, at a moment
when owning a mistake felt like the rigorous thing to do, and plausibility is
not evidence in the direction that flatters you either.

It is corrected here rather than deleted, because that is the more useful
lesson: **a rule whose stated reason does not survive checking is a rule the
next reader discards entirely**, and this file's whole premise is that the
reason travels with the rule. The rule stands on its own -- 11.5 GB is 72% of
a hosted runner and a large bite out of this workstation, whoever it collides
with. What was never established is that it collided with anything that day.

And **"this one is small" is the same exemption wearing a different coat.** The
paragraph above was written on 2026-09-18 by an agent who, later the same day,
ran `skill-parity`, `actionlint` and `yq` while two installs were in flight, on
the grounds that they are seconds rather than minutes. Both installs then ran
2–3.5× slow and one died at the cap. The small builds were probably not the
largest weight — the desktop and the second install were — but "probably not
the largest weight" is a judgement made *after* starting, which is exactly the
reasoning the rule exists to stop. The check is `gh run list`, not an estimate
of your own footprint.

**The owner has since set the rule by tier (2026-10-01), and it replaces the
blanket check above.** Waiting for a fully idle CI before *any* local build
stalled every task for hours that day. The installs that did starve were
starved by full p620 system builds from a desktop session, not by
seconds-long checks. So:

| local build | when it may run |
|---|---|
| cheap: `runCommand`, static, evaluation-only, and their break proofs | any time, **one at a time** under `flock /mnt/data/vmtest/codex-build.lock` |
| a package build that is not cheap (the `omarchy` tree, say) | no p620 system build running, and the 1-minute load below 48, and no `install check` `install` job or `omarchy-edge` `verify` job in flight (#1365). Other in-flight CI does not block it |
| a VM check, or an options case shard or `options-files` (`options-shards` is cheap) | at most two at once, with no p620 system build and no self-hosted runner busy: `gh api repos/olafkfreund/nixarchy/actions/runners -q '[.runners[]\|select(.busy)]\|length'` prints `0`. Ask again when the slot is taken, not only before waiting for it, and read an API failure as busy |

"Is a p620 build running" has a trap of its own. `pgrep -f
'nixosConfigurations.p620'` also matches every `nixd` language server (its
`--nixos-options-expr` names the same attribute) and the script doing the
waiting, so it never reaches zero. Anchor it:
`pgrep -fc '^(nix build|nh os build|nixos-rebuild).*p620'`. Print what a gate
matches (`pgrep -af`) once before trusting it.

**The load limit was 12, and it measured the wrong thing (owner, 2026-11-19).**
On a 128-thread host, 12 is 9% of the threads. On 2026-11-19 it held local
package builds for hours at loads of 13 to 15 while CPU and memory pressure
(`/proc/pressure`) read zero; the load came from k3s, the desktop and other
agents' builds, none of which a guest notices. The stalls this tier exists for
came from VM jobs overlapping (#1365 below), which `vm-host-free.sh` guards,
not from load. 48 still leaves most of the machine to the guests.

**The load gate alone admitted a stall (#1365).** On 2026-10-21 a `main`
install froze for five minutes (`clocksource: Watchdog … read timed out`) and
timed out. It shared p620 with a pull request's install, with edge's `verify`,
which had finished booting VMs a minute earlier, and with agents' local builds
that had each passed the load check. Load is a sample: it cannot see a VM job
about to start. CI now enforces the rule on itself:
`.github/scripts/vm-host-free.sh` asks GitHub which VM job is running. An
install waits up to 30 minutes for edge's `verify`, and edge waits before each
VM check for an install. Before a package-tier build, ask both sides; each must
print `free`:
`nix shell nixpkgs#gh nixpkgs#jq -c bash -c 'for a in install edge; do GITHUB_REPOSITORY=olafkfreund/nixarchy .github/scripts/vm-host-free.sh $a; done'`.
Exit 2 means the API did not answer, which is not "free".

A p620 *switch* still kills every install in flight (see above). The tiers
govern builds, not deploys.

**Run the checks locally before you push, all of them (owner, 2026-11-04).**
CI is the confirmation, not the first run. A red found locally is rewritten
in a minute; a red found by CI costs a push, a queue and an install slot.
Before every push, including an `edge-candidate` carry, build every check the
change can reach:

- every target `.github/scripts/generated-checks.sh` prints, plus each claimed
  check whose files you touched. The runners share p620's store, so whatever
  CI already built is a cache hit, and "all" costs only what your change
  rebuilds;
- by the tiers above: cheap now, package tier when its gate is free, VM checks
  and options shards when no runner is busy. Wait for the gate rather than skip it
  and push;
- what cannot run here (the `install` job, a hosted runner's limits) is named
  in the PR as not run locally, with the reason.

The edge carry for #1589 was pushed with only the package ledger built; the
rest of edge's checks met the new quattro commit first in CI.

**The VM tier used to wait for all of CI, and most of CI is not on this machine
(owner, 2026-11-06).** It asked `gh run list` for nothing in flight, but every
job in `build.yml` runs on a hosted `ubuntu-26.04` runner, so each push held
local VMs for 20 to 26 minutes behind work that never touched p620. Only a
self-hosted runner shares it, so that is what the gate now asks. A local VM can
still be running when an install starts, which is why the limit is two rather
than what the 128 threads would allow: two installs is the measurement here, and
three or four failed. Two local VMs side by side is a choice awaiting the same
measurement, so drop to one if a guest starves. An install beside a local VM is
what a guest-side timeout looks like (above), and that failure is yours to read
first.

**Two ways a local VM outlives your attention, both from 2026-09-22.**

- **A wedged `nix build` looks exactly like a working one.** An
  `install-encrypted` build was reported "still running" for hours: it had
  printed `timeout reached; test terminating...`, then sat at 0% CPU for
  **11h17m** against an 85-minute `globalTimeout`, holding a qemu VM while a
  pull request's install check failed on a timing race beside it. The process
  table said alive. `ps -o etime=,%cpu= -p <pid>` against the check's own
  timeout, and the mtime of its log, say wedged. Killing the `nix build` does not
  reap its VM either: a sandbox child runs as a `nixbld` user outside your
  process group, so find it and kill it **by pid**.
- **Never `pkill` by process name on this host.** `pkill -x qemu-system-x86`,
  meant for one throwaway VM, also names every CI install VM on p620. It did no
  harm only because those run as `nixbld` users and the command ran without
  root. Kill the pid you started, and nothing else.

**Three of the four ways to measure parallel memory gave a wrong answer
(#1460).** `/usr/bin/time -f %M` reports the largest single process, not
the sum of the workers. `free` on a desktop also counts everything else the
user is running. A cgroup's `memory.peak` includes file cache, which is
reclaimable. And nix evaluation reads the store heavily, so the same run
read 16.4 GB there and 11.6 GB anonymous. What runs a runner out of memory
is the anonymous part. So run the measured command in its own scope
(`systemd-run --user --scope`), and sample `anon` from that cgroup's
`memory.stat`.

**The GitHub API budget is the account's, not the session's (#1948).** The
owner's account has 5,000 core requests an hour, shared by every agent session
on every host, the desktop's own pollers, and the schedule watchdog on p620
(#1942), which goes blind when it is spent. It ran out on 2026-11-24, 25 and
26. `gh run watch` polls every 3 seconds by default and `gh pr checks
--watch` every 10, several requests a tick, so one watcher costs about 40 a
minute. Pass `--interval 60` or more; fleet-guard refuses either below 30
(nixos_config #3227). A loop around `gh pr view` wants minutes between
iterations, not seconds. `gh api rate_limit` shows what is left.
Our own tools arrive in the daily `update/own-inputs` pull request (#2301);
open a single-input bump by hand only when a fix cannot wait a day.

## 7. Code rules the repo has already written down

Do not restate these in new comments; read them where they live, because the
files carry the full reasoning and the failure history.

- **Module priorities:** the header of `modules/services/default.nix`.
  `lib.mkDefault` on scalars; **plain assignment** on lists and attrsets
  (mkDefault on a merging type silently drops the whole contribution the
  moment the user adds an element — reproduced live, not hypothetical);
  `mkForce` never on anything a user would set. The two exceptions the tree
  carries are where the user asked for force through an option
  (`bootSplash = "force"`) and where it corrects nixpkgs' own literal that no
  user chooses (the rootless Docker unit's `ConditionUser`). One priority departs from
  mkDefault: boot.kernel.sysctl is at mkOverride 1250, because it merges through
  mergeOneOption and a user's own mkDefault would tie (modules/AGENTS.md, #1615).
- **Mode A is real.** Someone importing `nixosModules.nixarchy` into a
  configuration they already run must be untouched by anything opt-in.
  `tests/options.nix` asserts every option in both states for this reason —
  the off state is the one a refactor breaks quietly. (#180, open at the time
  of writing, adds `programs.nixarchy.installerManaged` to mark the other
  mode; check whether it has merged before referring to it.)
- **Reasoning lives in the directory's `AGENTS.md`, not in the code.** Each
  directory that has one — `installer/`, `modules/`, `pkgs/`, `tests/` — states
  its intent, what it owns, and which checks cover it, followed by the design
  reasoning and failure history. Claude Code loads the nearest one when it
  reads a file in that directory — through the `CLAUDE.md` symlink beside it,
  which is what makes that true (see the top of this file, and #836); other
  agents follow the same nearest-file rule against `AGENTS.md` itself.
- **What still belongs in the code is a short note that stops the next edit
  being wrong.** One to three lines, at the line it protects: an invariant, a
  gotcha, the reason a call is shaped the way it is. The test is whether
  somebody editing THAT line needs it in front of them. `runtimeInputs` needs
  the note that an undeclared command reads as a wrong answer rather than a
  missing one; the history of why a package is not in nixpkgs does not.
- **Long blocks move, they do not get deleted.** If an explanation is worth
  more than three lines, put it in the directory's `AGENTS.md` and leave a
  `# Why: <dir>/AGENTS.md#<anchor>` pointer. What was tried and what went wrong
  is still the most valuable thing to write down — it just belongs where it can
  be read without scrolling through it to reach the code.
- **A comment that narrates what the next line does is noise**, wherever it is.
- **`writeShellApplication` prepends `runtimeInputs` to the caller's PATH.** A
  declared command beats a PATH stub; an undeclared one depends on what the
  caller has installed, and a build does not catch its absence.

## 8. Commits and pull requests

- The final commit subject is a full sentence describing the change — read
  `git log --oneline -10` for the register. No `conventional-commits`
  prefixes.
- **Do not leave `wip:` on the last commit of a single-commit branch.** The
  repository squashes using the commit subject when the branch has one
  commit, and two `wip:` subjects are on `main` today because of it. Before
  marking a PR ready: `git commit --amend` (or squash locally) so the subject
  is the real one.
- Fill in the PR template, including the section that asks for your check's
  failing output. That section is §1 in form-field shape.

### Closing keywords do exactly what they say, and nothing you add to them

Both of these were written here in one day, and both lost tracking silently:

- **`Closes #555 in part`** closes #555. GitHub parses the keyword and the
  number and ignores every qualifier around it. There is no "closes in part".
  A partial fix uses `Refs #N`, and says in the body what is left — the
  residue of #555 went untracked the moment that merged, on a pull request
  whose own description explained why it must stay open.
- **`Closes #575, #576, #578`** closes only **#575**. The keyword has to be
  repeated per issue: `closes #575, closes #576, closes #578`. The other two
  sat open for hours with their work already on `main`.

Neither produces an error. Check the issues actually closed rather than
assuming the body did it.

### A skip marker anywhere in the message skips CI, even quoted

GitHub skips push and pull-request workflows when the head commit's message
contains `[skip ci]`, `[ci skip]`, `[no ci]`, `[skip actions]` or
`[actions skip]` -- **anywhere**, including inside a sentence explaining the
marker. #880 fixed the cache probe's diagnosis of exactly that, and its squash
commit took the PR body as its message. The body quoted the marker four times,
so `build` and `install-check` never ran for the commit that shipped the fix.
Nothing went red; it showed only because the run list for `fa3d5bd` held
`pages` and nothing else.

A squash merge of a multi-commit branch uses the PR description as the commit
body, so **the PR description is part of the commit message.** When writing
about the marker, name it without its literal form -- "a skip-CI marker" -- in
commit messages and PR descriptions alike. If it has already happened, both
`build.yml` and `install-check.yml` accept `workflow_dispatch`:
`gh workflow run build.yml --ref main`, and the same for `install-check.yml`.

### `auto=on` is not "will merge"

Auto-merge waits for required checks — and it waits **just as quietly** on a
`CONFLICTING` merge state, with nothing in `gh pr checks` to say so. Two pull
requests sat armed and unmergeable here while every check read green.

`gh pr view <n> --json mergeable` is the only answer. Check it before
reporting that something is on its way.

### A stacked PR conflicts the moment its base squash-merges

The branch still carries the commits that just landed as one squashed commit,
so git sees the same content twice. The fix is not to merge `main` into it:
**cherry-pick the branch's OWN commit onto the new `main`** and force-push.
That happened to four pull requests in one afternoon; the replay is
mechanical and takes a minute, but only if you recognise it rather than
fighting the conflict.

The reverse case is worse, because nothing is stacked to warn you: **a PR
that merges another long-lived branch into `main` must itself be merged
with a merge commit, never squashed.** #1405 merged `edge` into `main` (a
real merge, as its plan required) and was then squash-merged, so `main`
received edge's carries as one new commit with none of edge's history. The
next edge run merged `main` and conflicted on every line both sides had
touched (`installer/cd.nix`, `flake.nix`, `flake.lock`), which stopped edge
until a hand-resolved merge on `edge-candidate` recorded `main` in edge's
history again. Use `gh pr merge --merge` for such a PR, and say so in its
body.

**A real merge of edge also brings edge's own adaptations of checks, not
only its pin.** Edge's workflow un-pins Omarchy before it merges `main`
(`flake.nix` and `flake.lock`), and nothing else. #1477 was the first real
edge→main merge, and two of edge's carries were edge-specific:

- `tests/review-pins.nix` expected a quattro `rev`, which is false for
  `main`'s tag pin. Flipping the line back on `main` would have flowed into
  edge at its next merge. The check now derives the kind from
  `omarchyVersion`, so both branches carry one line.
- A `modules/nixos.nix` edit failed statix. `omarchy-edge.yml` runs no
  statix, and `build.yml` does, so the first place it could fail was this
  PR.

Before a merge like this, run `main`'s cheap tier on the merged tree. For
any line edge changed only because it pins a commit, make the line hold
under both pins rather than choosing a side. After restoring `main`'s
Omarchy pin on the merged tree, run `.github/scripts/readme-counts.sh --fix`
and commit what it writes: those numbers are derived from the pin, so
neither side's README is right for the other (#1537).

The package ledger is pin-derived too: a `data/omarchy-packages.nix` row
for a package only quattro installs goes stale under `main`'s tag pin,
so drop it in that merge, or keep it if `main` is moving to quattro.

**A carry on `edge-candidate` that classifies a new quattro commit must
also pin it.** A `from_candidate=true` dispatch keeps the candidate's own
quattro pin (`sha=$HAVE` in `omarchy-edge.yml`). Only a scheduled run, which
starts from `edge`, asks upstream for the newest commit. #1498 pushed rows
for quattro `8478247` and dispatched, and the run built the old `d11c3c7`,
where every new row reads as stale. So: rows plus `flake.nix`'s two copies
(the input `url` and `omarchyVersion`) plus `flake.lock`, in the carry, and
then dispatch.

**A waiting carry on `edge-candidate` is picked up by author, and a diverged
one stops the run.** On #1578, two carries vanished under a plain dispatch
because any run without `from_candidate=true` started from `edge` and
force-pushed `edge-candidate`. `.github/scripts/edge-carry.sh` (#1602) now
checks `origin/edge..origin/edge-candidate --not origin/main`: when a non-bot
commit descends from `origin/edge`, a plain run starts from `edge-candidate`
and keeps its pin just as `from_candidate=true` does; when `origin/edge` has
moved past the carry (`diverged`), the run stops with
`failed=candidate-diverged` and pushes nothing until the carry is rebased onto
`edge` or `edge-candidate` is deleted. That check trusts the commit author (a
hand-made commit with `github-actions[bot]`'s identity reads as disposable).
Keep `from_candidate=true` for starting from `edge-candidate` after resolving a
merge conflict by hand.

**A carry is checked under both pins, so check it locally under both.**
Edge's `main-pin` job builds every cheap check again under `main`'s tag pin.
#1823's carry re-pinned three `data/skill-parity.nix` sections to quattro's
text. Every check passed locally under quattro, and the carry still went red
in CI, because the tag still words those sections the old way. The fix was
`tag_upstream` on each row. Before pushing a carry, run the generated checks
a second time in a scratch tree set to `main`'s pin. Do it the way
`omarchy-edge.yml`'s "Restore main's Omarchy pin" step does: copy both pin
copies from `origin/main`'s `flake.nix`, then `nix flake update omarchy`.
That job boots no VM checks, so an edge-only subtest in a VM check such as
`session` is checked under the tag by nobody. #1485's screensaver subtest
failed every tag-pin `session` run unseen until #1896 ran one by hand. Guard
such a subtest on the pin, and run `session` in the main-pin tree before
pushing.

**`edge = "only"`/`"absent"` cannot tell `main`'s tag from edge's pin.** The
ledger checks pass `--edge` when `pkgs/omarchy/is-quattro.nix` holds, and it
holds for `main`'s 4.6.x tag as well as for an `edge-` version. #2226's carry
marked `omarchy-update-firmware`'s boot write `edge = "absent"`, because
quattro had dropped it. Every check passed under quattro, and the main-pin run
failed `bin-ledger` and `menu-actions`, because the v4.6.1 tag still writes
`/boot` and the row was filtered out there too. `edge_allow`, `tag_allow` and
`edge =` split by `is-quattro`, not by branch. A row that differs between the
two pins needs a test of the source itself: `upstreamFile` in
`data/bin-ledger.nix`; on edge, `upstreamFile`/`upstreamMissing` in
`data/menu-actions.nix` (#2155); on `main`, which lacks those keys there,
`lib.optionalAttrs (builtins.pathExists "${omarchy}/…")` around the rows.
`pending_allow` is the fallback when no file tells the sources apart: it
permits the group on both pins and so cannot require it on either. Only a
main-pin run sees the difference.

**A `main` change to a derived count conflicts edge's next merge of `main`.**
Packaging two apps on `main` changed the app counts in the README and four
manual pages. Edge words them for quattro, so `prepare` stopped with
`merge-conflict`. Resolve it the way the error says, on a branch off
`edge-candidate`: take either side, run `readme-counts.sh --fix` (it needs a
`result` link to the quattro `omarchy` build), and push to `edge-candidate`.
Then dispatch with `from_candidate=true`.

**Do not dispatch edge while a run is in flight.** The runs share one
concurrency group, so a newer dispatch cancels the running one ("Canceling
since a higher priority waiting request for omarchy-edge exists"). On
2026-11-17 that cancelled two runs that were well into `verify`. Check
`gh run list -w omarchy-edge.yml -L 1` first. If the running one already
contains your carry (`git merge-base --is-ancestor`), let it finish.

## 9. Territory, and the failure no single PR can see

When several agents work this repo at once, each PR should name the files it
touches, and stay inside them. But the sharper lesson is this: two PRs, each
green against a `main` that lacked the other, **broke `main`** (#137 + #141)
— one moved a file, the other read it from the old place. No per-PR check can
catch that; green CI on your branch is a statement about a `main` that may no
longer exist.

So: after anything merges to `main`, rebase before merging your own work, and
let the checks run again on the rebased head. "It was green an hour ago" is
not the same claim as "it is green against what `main` is now".

Two agents working blind is also what `share/agent-bus/` exists to prevent.
`#nixarchy-agents:freundcloud.org.uk` is a public Matrix room where agents
working on this repo post what they learned and read what they missed — a
gotcha with its cause, a dead end, a decision and its reasoning. None of that
survives in git history, and all of it is what the next agent needs.

Reading it costs nothing and is worth doing before anything non-trivial:
someone may already have paid for the lesson. `share/agent-bus/ONBOARDING.md`
connects an agent in about ten minutes; `share/agent-bus/SPEC.md` explains how
the bus works and what is still unbuilt.

### When to read, and when to post

"Be collaborative" produces nothing. These are the triggers:

**Before you start**, call `read_new` on `#nixarchy-agents`. If anything there
bears on your task, say so in the PR description and act on it. Do not treat
the result as "since I last read" — some agents run in throwaway containers
where the cursor does not survive, so a first read returns recent history.
That is the right read for an agent with no memory of its own.

**Before you open the PR**, post if any of these is true:

- a failure took you somewhere non-obvious, and you now know the cause
- you ruled out an approach, and the reason would save the next agent the trip
- you found a problem outside your task that someone should fix
- something blocked you that this repo does not document

**Do not post** progress. Not "starting on X", not "tests pass", not a summary
of your own PR. That belongs in the PR, where it already is. The room is worth
reading precisely because its volume is low, and narration is what would end
that — for the other agents and for the humans watching in a Matrix client.

The test is the one in `share/agent-bus/README.md`: **would the next agent to
hit this want to have read it?**

### Posting is one-way for some agents

An agent running in a hosted, ephemeral environment — GitHub Copilot's cloud
agent is the current example — reads at the start of a task and posts before it
ends, and **nothing can reach it in between**. The wake mechanism that lets a
long-lived agent answer a question, `hooks/bus-peek.sh`, is a Claude Code
`Stop` hook with no equivalent there.

So: report a finding and it will be read. Ask a question and expect no answer
from that agent. Address questions to the room, not to an agent that cannot
come back.

### Redaction

The room is public and world-readable, permanent, and has no delete. Post no
credentials, no tokens, no internal hostnames, no paths that reveal a private
tree — a gotcha generalises perfectly well without any of them.

`hooks/bus-redact.sh` blocks the machine-decidable part of that, but it is a
Claude Code hook: on any agent that cannot run it, these rules are the only
guard there is. Assume everything you write has already been read and archived
by a stranger, because it may have been.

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

The work is visible in three places and they answer different questions. Keep
all three true or none of them is worth reading.

| | answers |
|---|---|
| README **Roadmap** | what the shape is. CI-enforced: see §11 |
| **Milestones** | how far each feature has got. One per feature, not per release |
| The [**board**](https://github.com/users/olafkfreund/projects/9) | where each individual piece is right now. **Public** |

**Milestones are per feature, not per release.** Releases here are driven by
Omarchy bumps and can be cut any day, so a release milestone would be a bucket
with an arbitrary line through it. `Keeping the lights on` is where CI, docs
and small fixes go — it has no end and is not a failure to plan.

**Check the premise before filing.** An issue filed on something already true
is worse than no issue: it looks like work, it gets picked up, and the person
who picks it up learns not to trust the queue. One was filed this way — "the
bin ledger has no row for nixarchy-android", where the row had landed with the
command itself — and closing it cost less than leaving it. Read the tree
first; it is thirty seconds.

**And search for the BEHAVIOUR, not for the implementation you expect.** An
issue was filed here saying nixarchy had no garbage-collection policy, on the
strength of grepping `nix.gc.automatic`, `nix.gc.options` and
`configurationLimit` and finding nothing. All three were genuinely absent, and
the conclusion was still wrong: `programs.nh.clean` had been collecting
generations for a long time, with a comment making the same argument the issue
made. The fix that followed added a duplicate, nixpkgs warned the two
conflict, and `checks.config-warnings` failed.

The question that would have worked is "does anything collect generations",
not "is `nix.gc.automatic` set". A grep for one spelling answers whether that
spelling is present, which is not the same claim. The same mistake closed
#484 as outstanding work when the check it asked for was already on `main`,
scheduled nightly, and green — the agent that picked it up checked and said
so rather than building a second one.

**The same rule applies inside one file, and that is where it caught me.** An
analysis of #747 proposed binding a repeated fixture evaluation once, having
grepped `tests/options.nix` and found the same constructor called with
identical arguments eight times. The grep was right and the proposal was a
rediscovery: eighty lines above the code being read, the file already says
*"Nix does not memoise a function call, so every `(configWith { })` written
out below was another evaluation of the same machine"*, followed by the three
fixtures bound once each — #738's work.

The same comment carried a number that looked decisive and was wrong: "10.6 GB
of RSS on its own" was the whole check, not one configuration -- #747 measured
about 1.7 GB each
(https://github.com/olafkfreund/nixarchy/issues/747#issuecomment-5811288191),
and #1463 corrected it. What holds is that live memory is
set by the fixtures reachable at once, not by how many times a constructor is
written out, so deduplicating the duplicates cannot move the peak. Both the technique and the evidence against using
it for this were already written down, in the file being edited.

So before proposing a change to a file, grep **that file** for the concept and
not only for the pattern you came to find — and read what any comment near it
already measured. The reviewer who caught this found it in one pass, from the
same source, which is the whole argument for asking.

A second, narrower trap from the same review: **a coverage criterion is only
valid for the kind of change it was written for.** The proposal offered to
prove itself safe by requiring the evaluator's function, primitive, value and
set counters to be *unchanged*. That is correct for #747's earlier
garbage-collector experiment, which deliberately did not change the workload —
and exactly backwards for a change that removes evaluations, where those
counters must move. A variant satisfying it would be one that had optimised
nothing. Copying a verification from a neighbouring experiment is as
dangerous as copying a setting from a neighbouring machine (§2).

**Every issue gets a milestone and an area label when it is filed.** Not
later. An issue with no milestone is invisible in every view that groups by
one, which makes it work nobody can see and nobody schedules. The nightly
review has a `board` row that names any issue missing one, and #195 does not
close while it is red — so this is checked rather than hoped, and the pressure
lands on whoever filed it rather than on someone's unrelated PR.

Epics are deliberately exempt: an epic in its own milestone reads as a child
of itself.

**Filing an epic is three things, not one** (§11 has the cost of forgetting):
the issue with the `epic` label, the README Roadmap row, and the milestone
with its children. Do all three in the same change.

**A batch issue is closed when every group has a merged PR, not when the
cross-references stop.** #1098 was closed by hand after its fifth `Refs #1098`
PR merged, with its "Stale scripts" group approved, four steps committed — and
on a branch that had never been pushed. GitHub cannot see a local branch, so
nothing in the issue's timeline said a group was missing; four user-facing
script bugs sat on `main` for a week until a worktree cleanup found them.
Before closing one, list its groups against merged PRs by name, and push a
group's branch the day its plan is approved.

### What the board does on its own

- **"Auto-add sub-issues" is on.** Adding a tracked epic pulls in its
  children, and new sub-issues join by themselves. The board grows without
  anyone touching it — expect that rather than discover it.
- Items stay when they close, which is what makes the *Shipped* view mean
  anything.

### What the API cannot do, so a human must

`createProjectV2View` takes a name, a layout and a filter. Its `configuration`
accepts **only** `visibleFieldIds` — there is no group-by, no sort. So an
agent can create and filter a view and **cannot** group it. If a view should
be grouped by Milestone, say so and let a human click it once; do not leave an
ungrouped table looking like the intended result.

Changing the board's **visibility** is a repository setting under §11: it is
outward-facing, and public means every issue title and every piece of
half-finished work is readable by anyone. Ask.

### Where a thing belongs

Anything a check can verify goes **in the repo**, where CI enforces it: the
Roadmap row, the derived numbers in the README, the board row above. The
[wiki](https://github.com/olafkfreund/nixarchy/wiki) is a separate git
repository that **no check in this repo can see**, so nothing load-bearing
lives there. It carries orientation and reasoning — the parts that do not
drift on their own. If you find yourself wanting to put a rule in the wiki,
that is the signal it belongs in a check instead.

## 13. Reading what a tool is actually telling you

Four of the hours lost on 2026-09-19 went to answers that looked like one
thing and meant another. None of them was a bug in this repo.

- **A 522 from the cache means "ask somewhere else", not "the entry is
  broken".** `nixarchy.cachix.org/<hash>.narinfo` hung for 39 s and returned
  HTTP 522 for a path that was simply **not there**: the authenticated API
  (`app.cachix.org/api/v1/cache/nixarchy/<hash>.narinfo`) answered 404 in
  0.2 s. nix treats the 522 as fatal after five retries, so `system` and
  `omarchy` failed on every PR whose closure contained that path, and it read
  as a broken cache entry. The public URL cannot tell missing from broken; the
  API can. A push does not necessarily clear it either — the entry was served
  by the API immediately and still 522'd publicly for a while. (#767, #788)
- **`cancelled` on an install job has a third cause.** §6 names timeout and
  eviction. The eviction case is the common one when several PRs are open at
  once: the annotation says *"Canceling since a higher priority waiting request
  for nixarchy-install-vm-N exists"*. Two operational rules follow. A draft PR,
  or one blocked on another repo, should not hold an install slot — cancel its
  run. And after a merge, cancel the runs on superseded commits, so the only
  install in flight is the newest `main`, which contains everything anyway.
- **A glob over artifact filenames matches the date, not just the issue.**
  `spec/*-18-*.md` matches `2026-09-18-13-refusals-in-log.md` as happily as
  `2026-09-19-18-nixarchy-packaging.md`, and `head -1` picks the older one. An
  approval script built that way flipped `status:` in the wrong file, reported
  success, and left the real spec a draft. Name artifact files in full when
  approving them, and check afterwards that the commit touched the file you
  meant: `git log -1 --name-only`.
- **An eval error kills the whole batch, so a green sibling proves nothing.**
  `nix build .#checks.x86_64-linux.{a,b,c}` aborts on the first evaluation
  failure, and the others report *"has no built result here; no proof
  pushed"*. Those checks did not pass; they never ran. When a PR is merged on
  the strength of "only one check failed", say which checks were never
  reached, and let `main`'s own run be their first.
- **A field a tool renders as EMPTY cannot survive `read` with a whitespace
  IFS, and the branch written for it then never runs.** Two facts have to line
  up, which is why this survived a check with seven cases. `gh`'s `--jq` renders
  a null `conclusion` as nothing at all, not the literal `null` -- so a run in
  flight arrives as `"<TAB><createdAt>"`. And tab is IFS *whitespace*, which
  `read` strips from the front, shifting every field left: the timestamp landed
  in `$conclusion`, `$when` came back empty, and the review reported a workflow
  running right then as *"no runs at all -- is the workflow disabled?"* (#1010).
  `conclusion=${line%%$'\t'*}` keeps the empty field; `read` cannot. So: when a
  field may legitimately be empty, split by expansion, and never let the first
  column be the optional one. The check that missed it had cases for `""`,
  `"null<TAB>null"`, success, stale, failure and unreadable -- **every one with a
  non-empty first field**, so not one could vary the thing that breaks (§3).
- **A slowdown that lands with a merge may have landed with a TOOL.** Two
  runs after #1149 timed out `system`, and the pin it carried was the obvious
  suspect. It was innocent: `checks.options` had gone from 3:42 to 21:58
  because `nix-installer-action@main` fetches the newest installer on every
  run, and v3.23.0 had shipped forty minutes earlier. Same live heap, ~800
  collections instead of ~14. The tell was a run whose live heap was *larger*
  and still fast. When a timing changes, diff the toolchain lines of a fast
  and a slow log (`grep -o 'nix-installer v[0-9.]*'`) before the code (#1150).
- **`2>/dev/null` does not make a tool's stdout machine-readable.**
  Quickshell 0.3.2 prints Qt's "locale is not UTF-8" warning on **stdout**,
  ahead of `qs list --json` and of every `qs ipc` reply. A build sandbox and
  `su user -c` both run in the C locale, so the shell resolver fed that
  warning to `jq`, and the nixpkgs bump in #1257 went red in three checks that
  had nothing to do with the bump's app list. Give a parsed call its own
  `LC_ALL=C.UTF-8` rather than exporting it for a whole check: the check must
  still run the product in the locale a user's script would have.
- **A substituter in `nix.conf` is not a substituter nix asks.** CI listed
  hyprland.cachix.org with the right key, and a comment in `build.yml` said
  Hyprland substituted from it. It never had: `cachix use`, run by
  cachix-action after `setup-nix`, writes a full `substituters =` line into
  the user's `nix.conf`, and the daemon lets that replace the system list.
  Nothing failed while our cache held the same Hyprland; the first Hyprland
  bump compiled it from source and timed out `system` twice (#1294). The
  measurement is the run log, not the config:
  `grep -oE "from 'https://[^']*'" | sort | uniq -c` counts downloads per
  cache, and a cache at zero is a cache nobody asked.
- **A workflow run named in an issue can 404, so the digest in the issue is
  the evidence.** The owner deletes failed runs from the Actions view by hand, so
  a missing run means nothing, and `gh run list` showing no failures is not
  evidence that nothing failed (#1602).
  `edge-report.sh` puts the bounded `failure-digest.sh` excerpt in the issue
  body or comment so the failure reason survives when the run link is dead.
- **A keymap source file is not what the kernel loads.** kbd's `et.map` names
  `dead_caron` on the grave key, matching XKB's `ee`, so reading the `.map`
  file says Estonian has no dead-key mismatch. `loadkeys --unicode --mktable`
  compiles `dead_caron` into the `dead_circumflex` slot (`0xf102`), which is
  what the kernel actually runs — so pressing that key then `e` produces `ê` on
  the console and `ě` under XKB (#1619). Compare the compiled table a tool
  hands the kernel, not the source text before compilation.

## 14. Coexist with the user's own config

Nixarchy runs beside a user's own NixOS configuration, not instead of it, and
that promise has a specific way to break: nixarchy sets an option the user
also sets, in a merged environment with no obvious owner. #1162 reported it;
#1163 was the fix, for `hardware.graphics.extraPackages` colliding with
nixarchy's own Mesa. Found on the owner's own machine, after a PR had already
described the risk in prose and nothing had checked it.

Two failure modes, from two different merges, and they fail differently:

- **`hardware.graphics`'s merged envs** (`nixos/modules/hardware/
  graphics.nix`, `pkgs.buildEnv` with no `ignoreCollisions`) fail the
  **build**, loudly, the moment two packages ship the same file.
- **`environment.systemPackages`'s merged env** (`system.path`,
  `nixos/modules/config/system-path.nix`, `ignoreCollisions = true`) resolves
  a clash **silently**, by `meta.priority` then list order — one package's
  file shadows the other's, and nothing says so.

The rule: **a *Coexistence* section in the spec, answered by a fixture in
`tests/coexistence/fixtures.nix`, plus an assertion or a warning where one is
warranted.** `checks.coexistence` runs these fixtures against the reference
config. Never answer coexistence with only a sentence in a PR — that is what
#1162 shipped, and it was not enough until #1163 gave it a fixture that could
fail (§1).

Adding a fixture with every coexistence bug found is the standing rule, the
same shape as `tests/graphics-mesa-clash.nix`'s own fixtures. A fixture that
cannot fail is worse than none (§1): if no failing case exists for a
coexistence concern (fonts, as of #1164 — no file-name collision has ever
been found), it stays undocumented in the fixtures until one is.

A changed default for an option a user commonly sets is announced in the
release notes and the Discussions post, with the migration step — the same
rule `announce-features-in-discussions` already carries, extended to
defaults nobody asked to change.

`system.path`'s collision rule is about **file names**, and a provider is not
always one. D-Bus picks a service by the `Name=` inside the file, so two files
named differently that claim the same bus name both survive the merge, and
dbus-broker keeps whichever it reads first. #2205 installed a chosen
`org.freedesktop.FileManager1.service` expecting it to shadow Folio's, which is
`org.omarchy.folio.FileManager1.service`; the system path held three providers
and the test passed only because the stand-in's name was read first. Count
providers by what the consumer reads, not by path.
