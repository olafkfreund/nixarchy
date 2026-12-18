# Carrying a change onto edge

Edge follows Omarchy quattro; `main` pins a tag. A carry is a commit on
`edge-candidate` that adapts nixarchy to a new quattro commit. The incidents
behind each step are in
[§8's history](../../../docs/internals/lessons/08-commits-and-pull-requests.md).

1. **Pin what you classify.** A carry that adds rows for a new quattro commit
   also moves the pin: both copies in `flake.nix` (the input `url` and
   `omarchyVersion`) and `flake.lock`. A `from_candidate=true` dispatch keeps
   the candidate's own pin (#1498).
2. **Check it under both pins.** Edge's `main-pin` job rebuilds the cheap
   checks under `main`'s tag. Before pushing, run the generated checks again in
   a scratch tree (`git worktree add --detach`) with both pin copies taken from
   `origin/main`'s `flake.nix` and `nix flake update omarchy`. Nothing boots VM
   checks under the tag, so guard an edge-only subtest on the pin and run
   `session` there by hand (#1823, #1896). Then run
   `.github/scripts/readme-counts.sh --fix` and `--check` against the quattro
   `result`: edge's `prepare` runs it and the generated checks do not, so a
   new skill or a count past the last number word passes them all and still
   holds edge (#2281).
3. **Tell the pins apart by the source, not the branch.**
   `pkgs/omarchy/is-quattro.nix` holds for `main`'s 4.6.x tag too, so
   `edge = "only"`/`"absent"` cannot separate them. Test the source:
   `upstreamFile` in `data/bin-ledger.nix`, `upstreamFile`/`upstreamMissing`
   in `data/menu-actions.nix`, or `pending_allow` as the fallback (#2226).
4. **How a run finds your carry.** `.github/scripts/edge-carry.sh` starts a
   plain run from `edge-candidate` when a non-bot commit there descends from
   `origin/edge`; when `origin/edge` has moved past it, the run stops with
   `failed=candidate-diverged`. Use `from_candidate=true` after resolving a
   merge conflict by hand (#1578, #1602).
5. **A count conflict when edge merges `main`.** Resolve it on a branch off
   `edge-candidate`: take either side, run `.github/scripts/readme-counts.sh --fix`
   (it needs a `result` link to the quattro `omarchy` build), push, then
   dispatch with `from_candidate=true`.
6. **One run at a time.** A new dispatch cancels the run in flight. Check
   `gh run list -w omarchy-edge.yml -L 1` first; if the running one contains
   your carry (`git merge-base --is-ancestor`), let it finish.

Merging edge into `main` is a real merge: `gh pr merge --merge`, never a
squash (#1405). On the merged tree, restore `main`'s pin, run
`.github/scripts/readme-counts.sh --fix`, drop `data/omarchy-packages.nix`
rows only quattro installs, and make any line edge changed for its pin hold
under both pins (#1477, #1537).
