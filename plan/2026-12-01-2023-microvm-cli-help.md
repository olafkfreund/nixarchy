---
status: approved
issue: 2023
spec: spec/2026-12-01-2023-microvm-cli-help.md
coders:
  1: codex # Keep the shared Bash parsing and runner dispatch small.
  2: codex # Exercise the actual packaged CLI with stubbed runtime commands.
reviewers:
  - agy # Review the plan for the help, delimiter, and compatibility cases.
  - claude # Independently review the diff and red/green evidence.
files:
  - pkgs/microvm.nix
  - tests/microvm-template.nix
  - plan/2026-12-01-2023-microvm-cli-help.md
dependencies: []
---

# Plan: Make MicroVM help safe and validate names

Use branch `fix/2023-microvm-cli-help` in
`/mnt/data/vmtest/codex-2023-microvm-cli-help`. Treat help and option
delimiters before reading a VM name. Preserve the current runner, template,
listing, and locking behavior. The escaped legacy path remains available
for stop and removal.

## Steps

1. **Handle help and names at the CLI boundary.** At
   `pkgs/microvm.nix:216–509`, keep help handling in the
   existing dispatch path. For each public subcommand, handle a leading
   `--help` or `-h` and print its usage successfully before reading
   state, validating operands, or starting any operation. Keep the
   top-level `help` output and its plugin capability strings intact.
   Retain `list --json`, `templates --json`, no-argument template listing,
   and the existing internal `--check`.

   Consume a leading `--` in dispatch before handing positional
   arguments to the name-taking operation. Treat remaining arguments as
   operands. Keep `create -- NAME` and `set-template -- NAME TEMPLATE`
   valid and reject surplus operands after the delimiter. Keep the
   current option positions for invocations without a delimiter.
   In `run`, keep the current `--detach` and internal
   `--prebuilt` dispatch before consuming a delimiter for their name.
   Keep the default shell template, the existing create and set-template
   options, and current arguments of the foreground and console paths.
   Make `validate_name` enforce a leading ASCII letter and retain the
   existing allowed remainder and length behavior. Name failures explain
   both conditions.

   Opt into the prior path-safe alphabet only for a name explicitly
   escaped on `stop` or `rm`. Reuse the shared alphabet validation in
   both modes. The normal mode still rejects such names in all
   name-taking commands. Keep existing checks for an installed current
   runner, the actual shutdown command, and the stopped-VM lock. Pass
   paths as quoted operands with an option delimiter in the shell
   commands that act on the selected legacy path. A delimiter must
   still refuse dot or slash components, empty names, and other
   punctuation.
   Continue through the existing packaged Bash wrapper, with its
   ShellCheck and errexit behavior.

2. **Extend the existing packaged CLI fixture.** At
   `tests/microvm-template.nix:417–604,889–899`, use the current stubs
   and private XDG state. Exercise both leading help spellings for all
   public subcommands. Check success, the corresponding usage line, the
   unchanged state directory, and no runtime-stub side effects. Separately
   prove no directories are created for a dash-led, numeric-led, or
   traversal-style name. Assert the refusal explains the leading letter
   and allowed remaining characters. Exercise normal operands after
   delimiters in both create and set-template, including the template
   position and refusal of surplus operands. Preserve tests for
   the existing create and set-template flags, JSON, detached mode,
   and plugin top-level help parsing.

   Seed an isolated existing legacy name without going through create.
   Verify unescaped stop and removal are refused, and verify the removal
   lock still blocks explicit cleanup while the guest is held. Give the
   legacy fixture a stub current shutdown command and verify explicit
   stop reaches it. Release the lock and verify explicit removal
   deletes only that guest. Include a literal legacy `--help` name
   after the delimiter and representative escaped invalid paths. Prove
   the same escaped legacy name is rejected by create, foreground run,
   detached run, internal prebuilt launch, console, and set-template.
   In the prebuilt case, check the actual name error and absence of
   runner action.

   Build the new fixture on unchanged CLI code first, in a clean scratch
   worktree. Collect assertion failures with the fixture's existing
   failure flag so that a red help case cannot skip the later legacy
   cases. Use separate isolated test state where an old command might
   leave stray directories. Capture a named red failure for both the
   help and the explicit legacy cleanup groups. Build the same check
   with the fix and record success. The fixture inspects runner
   closures and mocks runtime commands.

3. **Review and land through a protected PR.** The manager records the
   exact red and green results and independent implementation review.
   Link intent, spec, and plan with `Closes #2023`. Require the
   repository's protected checks on the PR head before merge.

## Tests

- `nix fmt -- --ci` and `git diff --check`.
- `nix build --no-link .#checks.x86_64-linux.microvm-template` on the
  test-only and fixed trees. The first must fail for the help and
  legacy-name behavior, and the second must pass the existing and new
  assertions.
- Use a scratch worktree under `/mnt/data/vmtest` and the p620 package-tier
  gate before builds. Require free install and edge lanes, an idle
  shared runner and VM slot, and load below 48. Do not run the separate
  boot test for this parser change. Preserve command exit codes when
  capturing logs. Include the applicable generated and claimed checks
  and record hosted-only results at the exact PR head.

## Rollback

Revert the implementation and fixture through review. The parser change
does not migrate VM state, and rollback leaves existing guest directories
and templates in place.

## Deviations

None yet.
