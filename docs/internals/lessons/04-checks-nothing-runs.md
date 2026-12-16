# §4. A check that nothing runs is worse than no check: history and cases

Moved verbatim from the root [`AGENTS.md`](../../../AGENTS.md) (#2302). The rule
itself stays in the root's §4, in a line or two; this page keeps the
incidents, measurements and reasoning behind it. Section references below
("§N", "above", "this file") are to the root as it stood when the text
was written.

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
