# §12. Issues, milestones and the board: history and cases

Moved verbatim from the root [`AGENTS.md`](../../../AGENTS.md) (#2302). The rule
itself stays in the root's §12, in a line or two; this page keeps the
incidents, measurements and reasoning behind it. Section references below
("§N", "above", "this file") are to the root as it stood when the text
was written.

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

### Where a thing belongs

Anything a check can verify goes **in the repo**, where CI enforces it: the
Roadmap row, the derived numbers in the README, the board row above. The
[wiki](https://github.com/olafkfreund/nixarchy/wiki) is a separate git
repository that **no check in this repo can see**, so nothing load-bearing
lives there. It carries orientation and reasoning — the parts that do not
drift on their own. If you find yourself wanting to put a rule in the wiki,
that is the signal it belongs in a check instead.
