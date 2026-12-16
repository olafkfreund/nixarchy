# §1. Prove your check fails: history and cases

Moved verbatim from the root [`AGENTS.md`](../../../AGENTS.md) (#2302). The rule
itself stays in the root's §1, in a line or two; this page keeps the
incidents, measurements and reasoning behind it. Section references below
("§N", "above", "this file") are to the root as it stood when the text
was written.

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
