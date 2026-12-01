---
status: approved
issue: 2023
intent: intent/2026-12-01-2023-microvm-cli-help.md
---

# Spec: Make MicroVM help safe and validate names

## Design

The Bash CLI packaged by `pkgs/microvm.nix` handles subcommand help before
using any operand as a name. Leading `-h` and `--help` on `templates`,
`list`, `create`, `run`, `console`, `set-template`, `stop`, and
`rm` print usage for that subcommand and return success. Help performs
no state writes, lock acquisition, build, start, stop, or removal.

Name-taking operations require a leading ASCII letter, followed by ASCII
letters, digits, underscores, or hyphens. Keep the existing CLI length
behavior. A leading `--` ends options before the name. Preserve existing
argument positions, template defaults, the foreground path, and
`run --detach`. The internal `run --prebuilt` path uses the same name
validation. Preserve the top-level help text and the option patterns the
MicroVM plugin uses for capability detection. The existing JSON formats
remain usable.

For an existing path-safe name that the older CLI allowed, `stop -- <name>`
and `rm -- <name>` can perform the existing shutdown and removal steps.
This lets a user stop and clean up a running legacy guest without enabling
new guests or other actions under names that fail the leading-letter rule.
Keep the existing current-runner handling for stop and the running-guest
lock for removal. The escape still checks the prior name alphabet and
refuses slashes, empty names, and dot path components. Error messages for
rejected names describe the required leading letter and the allowed
remaining characters.

## Alternatives rejected

Checking only `create --help` leaves the same parser ambiguity in other
name-taking commands. Removing every legacy escape strands state from the
old CLI. A compatibility path for every action would extend the legacy
naming behavior beyond maintenance of existing guests.

## Risks

The detach launcher invokes the hidden `--prebuilt` form. Preserve that
path and its locking. The plugin relies on top-level usage text and its
existing JSON fields. The explicit `--` must keep `--help` available as
a literal name for cleanup of old state. Removing a running guest must
still fail even when the name is admitted by the compatibility path.

## Verification

Extend the stubbed packaged CLI section in `tests/microvm-template.nix`.
Check both help spellings for every subcommand and assert the state
directory and mocked runner activity stay unchanged. Refuse unescaped
dash-led creation and other invalid names. Seed a path-safe dash-led
legacy state in the fixture, refuse implicit removal and removal while
locked, then stop and remove it with the explicit delimiter. Check
traversal-style operands are refused and retain the existing runner,
JSON and top-level help assertions.

Run `checks.x86_64-linux.microvm-template` on the old command with the new
fixture and capture the failure, then run the same check with the fix and
capture success. The fixture inspects the built runner and uses stubbed
processes.
