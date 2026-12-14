---
status: approved
issue: 2264
author: x
---

# Intent: checks.session's menu summon and dismiss allow a busy shell

## Problem

`checks.session` fails at the nixarchy-menu step when another VM is running on
the host, while the derivation itself is unchanged. On 2026-12-14 it failed
this way twice on the #2258 edge carry, once on each Omarchy pin, each time with
a second VM check building beside it. The same derivations passed when run
alone.

```
machine # omarchy-shell is not responding
!!!     machine.succeed(on_desktop("omarchy-menu summon install"))
```

The menu module has just been switched to nixarchy-menu, and then
`tests/session.nix:1156` calls `omarchy-menu summon install` and line 1157
calls `omarchy-shell shell call omarchy.menu dismiss`. Both run under
upstream's default IPC budget of 2 seconds (`OMARCHY_SHELL_IPC_TIMEOUT`,
`bin/omarchy-shell`). The calls around them already allow for a busy shell:

- lines 1048 and 1089 wrap the same summon in `wait_until_succeeds(..., timeout=60)`;
- the plugin-list calls set `OMARCHY_SHELL_IPC_TIMEOUT=10s` or `30s`.

With another VM on the host, the guest's shell answers late, and a guest-side
timeout fails the check (AGENTS.md §6). A check that fails under load reads as a
regression in whatever change is in flight, as it did on the #2258 carry.

## Proposed outcome

- **O1.** The two calls at `tests/session.nix:1156-1157` allow a busy shell, as
  their neighbours do, so that a slow IPC answer does not fail `checks.session`.
- **O2.** Every other bare `omarchy-shell` or `omarchy-menu` IPC call in
  `tests/session.nix` either has such an allowance or is recorded as not
  needing one, with the reason.
- **O3.** `checks.session` passes with a second VM check running beside it on
  the host, which is the condition that failed it on 2026-12-14.

## Affected users and systems

- `tests/session.nix` only.
- Every PR and edge run that builds `checks.session`.
- The product's own 2-second default is not changed: it is upstream's choice
  for a person at a keyboard.

## Constraints

- Test-side only; no change to `omarchy-shell`.
- A raised budget must still fail when the shell never answers. A `succeed` that
  waits forever, or a `wait_until_succeeds` that never runs out, is not a check.
- O3's proof runs two VMs at once, which needs no busy self-hosted runner and no
  p620 system build (§6 tiers).

## Open questions

- Should a bare call get an environment budget (`OMARCHY_SHELL_IPC_TIMEOUT=10s`),
  or a retry (`wait_until_succeeds(..., timeout=60)`)? A retry re-sends the
  summon, which is harmless for summon but not obviously so for dismiss. The
  spec should choose; my default is the environment budget for both.
