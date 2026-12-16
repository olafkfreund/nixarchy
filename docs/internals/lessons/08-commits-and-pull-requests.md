# §8. Commits and pull requests: history and cases

Moved verbatim from the root [`AGENTS.md`](../../../AGENTS.md) (#2302). The rule
itself stays in the root's §8, in a line or two; this page keeps the
incidents, measurements and reasoning behind it. Section references below
("§N", "above", "this file") are to the root as it stood when the text
was written.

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
