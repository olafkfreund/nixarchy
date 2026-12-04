---
status: approved
issue: 2029
intent: intent/2026-12-01-2029-microvm-agent-commands.md
---

# Spec: Run commands in agent-owned MicroVMs

## Design

`nixarchy vm wait-ready <name> [--timeout s]` succeeds when the named VM’s current launch answers a command-service probe as the guest user `dev`. The default timeout is 30 seconds. `s` accepts a positive whole number of seconds. One monotonic deadline covers launch lookup, connection attempts and the full probe. An unknown or stopped VM fails immediately. A starting VM may become ready within the deadline. If that launch ends or changes, the wait fails. A new invocation can wait for its replacement.

`nixarchy vm exec <name> -- <program> [arg ...]` runs one command in the current launch. The `--` is required, and the program name must be nonempty. Every argument after the program name passes through literally, including an empty argument or another `--`. The host sends a count and length-prefixed byte strings. The guest resolves the executable using `dev`’s command environment and invokes it directly, with no shell parsing or shell fallback. On a template without the `dev` command service, both commands report it as unsupported. The process starts in `dev`’s home with the template’s user permissions, restrictions and egress policy. An owner label is optional for both commands.

**Launch identity.** Use a dedicated vsock service for commands. Each start creates a fresh random launch key and associates it with the VM name, the live runner instance and its assigned CID in owner-private runtime state. Only that guest receives the key through a launch-private boot channel. The guest accepts command connections from the host CID only. Both ends prove possession of the key using fresh challenges and role-specific responses before the host sends any argv or stdin. A readiness probe exercises this same handshake and receives a reply from the `dev` command handler. A runner lock, an open socket and a responsive CID cannot establish readiness on their own.

Each invocation pins one launch. The host checks that the authenticated connection still belongs to the selected live launch before dispatch. Stop invalidates that launch record. Cleanup may remove only state belonging to that launch. A stale socket, a reused CID and a restart under the same name must all fail the old invocation. `exec` sends a request at most once. If the connection breaks after dispatch, the host reports that the outcome is unknown and never replays the command.

**Streams and results.** `exec` forwards stdin until EOF and streams stdout and stderr independently as binary data, without a PTY. It drains both output streams before accepting the final guest status. An ordinary guest exit returns its exact code from 0 through 255. A signal returns `128 + signal`. A missing executable returns 127 and an executable the guest cannot invoke returns 126. Connection and handshake use the same 30-second bound as the default readiness probe. An accepted command may run longer.

For callers that need to distinguish every guest exit from a transport failure, the invocation is `nixarchy vm exec <name> --result-fd N -- <program> [arg ...]`. The caller supplies a separate writable file descriptor numbered 3 or higher. The CLI validates it before dispatch and writes one newline-terminated JSON record there. A completed guest command produces `{"kind":"exit","code":125}`, for example, and the CLI exits 125. A broken connection produces `{"kind":"transport","outcome":"unknown"}` after possible dispatch, or `{"kind":"transport","outcome":"not-started"}` before dispatch, and the CLI also exits 125. A missing or incomplete record means the caller has no confirmed guest result. Without `--result-fd`, the CLI reports transport failures on stderr. The numeric status alone is ambiguous at 125.

**Ownership and shares.** `nixarchy vm create <name> --owner <agent-id>` stores one nonempty, single-line label in `<state>/owner`, readable and writable only by the host owner. The CLI treats the label as literal data. `list --json` adds `owner` to each existing VM object, with the label as a JSON string or `null` for an unlabeled VM. An older VM needs no migration. The label supports plugin classification. MCP caller authorization belongs to #2030.

An owner-labeled VM with a writable host-directory share requires an explicit `--worktree <root>` at creation. The CLI resolves the selected directory and asks Git to identify its working-tree top level and its registered worktrees. The selected canonical path must equal the top level of a real, non-bare worktree and match a registered worktree entry. A parent repository, an arbitrary directory containing a `.git` marker, or the caller’s current directory alone supplies insufficient evidence. Git discovery uses literal path arguments and ignores ambient Git directory and worktree overrides.

The CLI records the verified canonical root in private VM state. At creation and again on every launch, it validates the worktree identity and resolves each effective writable source to an existing directory. Only the root itself and its descendants qualify, using path-component comparison. The exporter must use the directory that passed validation, so a symlink swap between validation and export cannot redirect the share. An implicit writable host-directory export must satisfy the same rule or be omitted for the labeled VM. Missing roots, invalid state, forbidden sources and changed paths that escape the root cause failure before export. No global setting can waive this check. Paths receive no shell evaluation.

The integration contracts under #2031 apply throughout. #2024 and #2025 supply the share rules, including read-only defaults, disposable guest overlays, owner-scoped serving and forbidden host paths. Worktree selection grants no exception to those rules. #2026 supplies scoped per-VM secrets. #2027 supplies forwarding explicitly selected for the current run. A command receives only the credential access those contracts grant `dev` in that launch. Command setup never imports the host environment wholesale or enables forwarding. Launch keys and credential values stay out of argv, logs and list JSON.

## Alternatives rejected

A runner-lock check or a connection to a fixed CID can succeed while the command service is unavailable or another guest holds the address. A remote shell command string loses argument boundaries and gives shell metacharacters meaning. Reserving an exit code for transport errors collides with a valid guest exit. A textual path-prefix check accepts sibling names and misses symlink escapes.

## Risks

The launch handshake depends on a private way to deliver a fresh key to exactly one guest. The integration checks must establish that the runner and `modules/microvm/guest.nix` support that handoff, a command endpoint distinct from forwarding, and execution under `dev`’s actual restrictions. The share integration must also establish that the exporter can retain the validated directory through launch. If either binding cannot be established, the affected operation must fail before exposing a command or writable share.

A disconnect after dispatch can leave a command running or its side effects complete. A caller receiving `outcome: unknown` must account for that possibility before issuing another command.

## Verification

Use disposable VM state, temporary Git worktrees and synthetic credential fixtures. The following are acceptance checks for implementation.

- Start two VMs concurrently with distinct guest markers. Probe both and read each marker through `exec`. Check the effective user is `dev`. Direct one launch’s client to the other endpoint and verify failure before either guest receives the command or stdin.
- Hold the runner open with its command service unavailable. Verify a one-second wait fails within that deadline plus scheduling tolerance, including when a peer accepts the connection and stalls. Verify a ready guest succeeds and invalid timeout values fail before connecting.
- Restart a VM under the same name while a wait is pending and while a command is in flight. Retain a stale socket and exercise CID reuse. The old wait must fail, the interrupted command must report an unknown outcome, and the replacement must receive no replay. A fresh invocation must reach the replacement.
- Round-trip empty arguments, spaces, quotes, newlines, a leading dash, `--`, `*`, literal `$(...)` and non-UTF-8 bytes through a guest argv recorder. Compare argument count and bytes exactly. Send binary stdin through EOF and verify distinct stdout and stderr streams, including output produced before exit.
- Compare guest exits 0, 42, 125 and 255 with a refused connection and a disconnect after dispatch. Check both the process status and the separate result record. Guest stderr containing a transport-like diagnostic must still classify as a guest result.
- Create labeled and unlabeled VMs and read legacy state with no owner file. Check private file permissions, exact JSON label escaping, `null` for missing labels and preservation of existing JSON fields. Verify launch keys and synthetic credential values stay out of metadata and diagnostics.
- Accept a writable share at a registered worktree root and one below it. Reject a missing selection, a plain directory, a fake `.git` marker, a sibling with the same path prefix, a forbidden source and an escaping symlink. Repeat after moving the tree or retargeting a share between creation and launch. A swap during export must never expose the outside directory. Exercise implicit shares and global overrides against the same boundary.
- Verify that read-only shares preserve the host copy, `dev` retains the template’s egress restrictions, and synthetic secret and forwarding fixtures follow the per-VM and per-launch contracts. Restart without forwarding and verify that the previous launch’s agent socket is unusable.
