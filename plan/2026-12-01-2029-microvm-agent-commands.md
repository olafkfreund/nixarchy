---
status: approved
issue: 2029
spec: spec/2026-12-01-2029-microvm-agent-commands.md
files:
  - plan/2026-12-01-2029-microvm-agent-commands.md
  - pkgs/microvm.nix
  - pkgs/microvm-commands.py
  - pkgs/microvm-agent-forwarding.py # Share the private launch directory and invalidate command authority when the runner stops.
  - modules/microvm/guest.nix
  - modules/microvm/templates/vsock-cid.sh
  - tests/microvm-ai-mirror.nix
  - README.md # If the derived count changes
  - modules/microvm/work-slots.nix
  - tests/microvm-template.nix
  - tests/microvm-mutations.sh
  - tests/microvm-commands.py
  - tests/microvm-commands-live.sh
  - tests/AGENTS.md
  - docs/manual/sandboxes.md
  - pkgs/omarchy/skills/microvm-sandbox/SKILL.md
  - pkgs/omarchy/skills/ai-mirror/SKILL.md
  - pkgs/omarchy/skills/nixos/SKILL.md
dependencies:
  - pkgs/microvm.nix # Bind the packaged CLI to Git and the Python interpreter from the existing pin.
coders:
  1: codex # Own the private owner record and coordinate lifecycle locking with #2030.
  2: codex # Follow the checked directory through to the real exporter.
  3: codex # Implement and test both ends of the command protocol together.
  4: codex # Integrate the protocol with the packaged CLI and runner lifecycle.
  5: codex # Exercise concurrent guests, restart, and the integrated credential contracts.
  6: codex # Align the packaged skills and manual with the verified CLI.
tiers:
  1: "heavy — private state, concurrent create/remove and compatibility with older VMs"
  2: "heavy — a path replacement can expose a writable host directory"
  3: "heavy — mutual authentication, byte framing and at-most-once dispatch"
  4: "heavy — launch replacement, descriptor ownership and detached runner cleanup"
  5: "heavy — security and concurrency invariants require live guest evidence"
  6: "standard — coordinated documentation across multiple guides checked against the packaged CLI"
reviewers:
  - "Claude Code, Opus medium, plan — check the launch, exporter and #2030 ownership contracts against the approved spec."
  - "Claude Code, Opus medium, fresh diff review — inspect the approved plan, implementation diff and reviewer contract, including the red/green evidence."
---

# Plan for #2029 — Run commands in agent-owned MicroVMs

`nixarchy vm wait-ready` will establish that the named VM’s **current launch** can accept a command as `dev`. `nixarchy vm exec` will run one literal argument vector in that launch, stream its output and report its result. Both commands work with labeled and unlabeled VMs. An owner label classifies a VM for the plugin and constrains its writable host shares.

## Implementation base and handoffs

Use the shipped share implementation from **#2039 (`54e3971c`)** and the shipped sandbox guidance from **#2041 (`fe61516b`)**. The line references below identify code on that baseline. Follow the named functions after integration.

1. Require both shipped commits in the implementation base. Retain the four work slots, read-only defaults, disposable guest overlays, owner-scoped serving and protected-path checks. Apply the new restriction at the effective exporter, including implicit exports.
2. Require **#2026 integrated, then #2027 integrated** for publication. The lifecycle, export, guest service and CLI binding may be rehearsed privately atop the exact #2027 implementation commit with #2026 already present. The export and CLI binding can use separate worktrees atop the same lifecycle commit. Reconcile their changes and recheck the real merged #2027 tree before publication. Confirm the actual per-VM secret interface, private per-launch record, lifecycle cleanup and single vsock device on that tree. Run their existing checks as the baseline. If the integrated interfaces require a different file set or transport, revise the draft before implementation.
3. Reuse #2027’s private, read-only launch-record delivery and its runner device hook. Every command-capable launch exports the private record directory, even with forwarding disabled. Keep `commands.json` and the forwarding record as separate files, each validated by its own guest consumer. Commands use a guest listener on the fixed port 7001, a host-to-guest connection and a fresh key, independent of AI Mirror’s guest port 7000 and forwarding’s guest-to-host kernel-assigned ports. Update the common `vsock-cid.sh` hook and `microvm-ai-mirror` assertions for ordinary command-capable launches and verify guests without any such feature still need no private export. A combined launch uses **one `vhost-vsock-pci` device** for commands, selected forwarding lanes and any existing AI Mirror use. Preserve endpoint and authentication separation.
4. Coordinate two identities with **#2030**. A VM instance survives stop/start and changes on removal/recreation. A command launch changes on every start. #2029 creates `$stateDir/.locks/$name.lifecycle` under verified owner-private state and atomically creates `<vm-state>/instance`, a mode-0600 random 128-bit ID in lowercase hex, with the initial owner record. Absent identity in an older VM is unverified for MCP and does not impair direct CLI use. Acquire the lifecycle lock before inspecting owner or instance for create, run startup, stop, rm and set-template. If the runner lifetime lock is needed during those mutations, take lifecycle first and try the runner lock nonblocking, releasing lifecycle before any wait for runner exit or a detached child. #2029 supplies the shared primitive and owner data contract and binds command dispatch to a live launch. #2030 owns the guarded destructive operation, trusted caller identity and MCP authorization. Its guard must revalidate owner and instance under the common lock and keep the target bound through the action. Listing a label grants no authority.

## Steps

1. **Publish ownership with VM creation.** In `pkgs/microvm.nix`, extend `list_vms` and `create_vm` (shipped lines 191 and 293) and the lifecycle paths around `take_lock`, `stop_vm` and `rm_vm`. Parse `--owner <agent-id>` as one nonempty, single-line literal. Validate all create operands before publishing the VM. Store the exact label in `<state>/owner`, mode `0600`, inside owner-private state outside guest exports. Serialize creation and removal so readers cannot combine an old owner with a replacement VM. Create the owner and instance together under the lifecycle lock. #2030 reuses that exact identity and lock for its guarded operations without creating an independent ID or lock. A start creates a separate launch identity in step 4.

   Add `owner` to each `list --json` object using the existing JSON encoder. An absent owner file yields `null`, including for legacy VMs. Preserve all fields shipped by the prerequisites, including forwarding status. Distinguish absent metadata from malformed or unreadable private state so damaged state cannot silently relax share restrictions.

   **Check:** Extend `tests/microvm-mutations.sh` and the JSON assertions in `tests/microvm-template.nix`. Cover private permissions, literal quotes and backslashes, rejected empty or multiline labels, legacy directories, failed creation and same-name recreation. A stale owner/instance snapshot must fail against the replacement, including when the replacement has the same label.

2. **Bind every labeled writable export to a verified Git worktree.** Extend `check_share_source`, `create_vm` and `start_share_daemons` in `pkgs/microvm.nix` (shipped lines 259, 293 and 449). Add `--worktree <root>`. For a labeled VM with a writable host-directory export, require an explicit selection. Resolve it to an existing canonical directory. Run Git with literal path operands and a clean discovery environment. Require a non-bare working tree, exact equality with its top level, and an exact canonical entry in its registered worktree list. Parse Git’s machine-readable, NUL-delimited output. Store the verified root privately. Revalidate the worktree and each effective writable source on **every launch**, before any writable export starts.

   Check containment by path components and apply the shipped forbidden-source rules as well. Bind validation and export to the same directory object. The shipped `start_share_daemons` opens the source, checks `/proc/self/fd`, closes the descriptor and passes the pathname to `virtiofsd`. That last lookup can select a replacement. Establish an exporter-supported binding, such as an owner-private pinned bind mount made from the still-open validated directory in the serving namespace. Keep it alive through exporter acquisition and tear it down on startup failure or exit. Begin this step with the actual pinned virtiofsd namespace and bind feasibility probe. The existing `/proc` descriptor path is unavailable in the daemon’s namespace. If no method can keep the validated inode bound, refuse the export in the probe and stop this step for plan revision before shipping reduced writable-share behavior. Keep the probe result with the PR and record any change under Deviations.

   Account for the implicit writable `share/` at `/mnt/host`, including its hostname and work-slot manifest consumers in `modules/microvm/guest.nix` and `modules/microvm/work-slots.nix`. For labeled VMs, expose required host-generated metadata read-only and omit the implicit writable exchange directory unless it meets the same worktree and forbidden-source checks. Preserve ordinary unlabeled launches, read-only overlay behavior and the separate credential exports.

   **Check:** In disposable Git fixtures, accept the registered root and a descendant, including a linked worktree. Reject an omitted selection, subdirectory selected as the root, bare repository, plain directory, fake `.git`, same-prefix sibling, forbidden path and escaping symlink. Set ambient `GIT_DIR` and `GIT_WORK_TREE` to a valid decoy and require the invalid selection to fail. Repeat after moving the tree and retargeting a source between create and run. Use a barrier at exporter startup to swap in a directory containing a distinct outside marker. Assert that the guest cannot read or modify that marker. Exercise implicit exports and attempted global overrides.

3. **Implement one authenticated command protocol.** Add `pkgs/microvm-commands.py` for the host client and guest handler, using the packaged Python standard library. In `modules/microvm/guest.nix`, integrate the guest handler with #2027’s private record mount and the template’s actual `dev` environment. Start the service only where the template supports it. Accept connections only from the host CID. Use fresh challenges in both directions and keyed, role-specific responses bound to the command protocol and handshake transcript. Verify proofs before transmitting argv or stdin. A readiness reply must come from the `dev` handler after authentication.

   Encode argv as a count followed by length-prefixed byte strings. Validate framing, handle partial reads and reject truncated requests. Resolve the executable on `dev`’s command path and invoke it directly from `dev`’s home, with the template’s UID, groups, restrictions and egress policy. Preserve empty and non-UTF-8 arguments. Use no shell fallback, including for a file the kernel cannot execute. Missing programs return 127 and invocation failures return 126.

   Forward stdin through EOF and drain stdout and stderr independently as binary streams without a PTY. Handle simultaneous input and output larger than pipe capacity. Complete only after both output streams have drained and a valid final status arrives. Return guest exits 0–255 exactly and map signal termination to `128 + signal`. Keep command credentials out of child argv and environment. Construct the guest command environment from the template and the access #2026 and #2027 grant `dev` for this launch.

   **Check:** Add `tests/microvm-commands.py` to the existing `microvm-template` check. Test fresh and stale challenges, role reversal, a forwarding credential presented to the command endpoint, a stalled peer, malformed framing and EOF before final status. Compare argv count and bytes at the receiving process. Exercise separate binary streams, output before exit, stdin EOF, executable lookup, signals and a program without an executable format.

4. **Pin the packaged CLI to one live launch.** Extend the foreground and detached paths around `exec_vm`, `run_vm`, `launch_vm`, `detach_vm` and `run_cmd` (shipped lines 511–592), stop/cleanup around line 640, and the dispatch and help tables in `pkgs/microvm.nix`. Under the integrated lifecycle protocol, generate a fresh random command key at each start and associate it with the name, VM instance, live runner, CID and command endpoint. Deliver it only through #2027’s private record to that guest. Keep it out of argv, diagnostics, shared workspace, Nix store and list output. Invalidate it on stop, failed startup or runner death. Guard cleanup by launch identity so late cleanup cannot revoke a successor.

   - `wait-ready <name> [--timeout s]` accepts positive whole seconds and defaults to 30. Apply one monotonic deadline to lookup, connection attempts, handshake and the full `dev` probe. Fail immediately for unknown or stopped VMs. A starting launch may become ready. Once selected, its termination or replacement ends that invocation.
   - `exec <name> [--result-fd N] -- <program> [arg ...]` requires `--` and a nonempty program. Preserve all subsequent operands, including another `--`. Validate a supplied result descriptor before connecting. It must be open, writable, separate from the data streams and numbered at least 3. Preserve it through wrapper dispatch, including the CLI’s internal lock-descriptor handling.
   - Bound connection and authentication to 30 seconds. Revalidate the authenticated connection against the pinned live launch immediately before dispatch and couple revalidation and first request send under `$stateDir/.locks/$name.launch`, also taken by stop and teardown to invalidate that launch. This short lock is separate from the lifetime lock. Stop takes lifecycle before launch and releases both before waiting for runner exit. The runner may take launch for teardown while holding its lifetime lock, but never waits for lifecycle there. Never wait for the runner lock while holding launch. Release launch immediately after a bounded first request send, and let result streaming continue without it. Send the request at most once. An accepted process may run longer than 30 seconds. Report unsupported templates explicitly for both verbs.
   - On a complete guest result, return its status and write one newline-terminated JSON record such as `{"kind":"exit","code":125}` when requested. On transport failure return 125, with `{"kind":"transport","outcome":"not-started"}` before possible dispatch or `{"kind":"transport","outcome":"unknown"}` once dispatch may have occurred. Without a result FD, diagnose transport failure on stderr. Never replay a possibly dispatched request. An incomplete or absent record gives the caller no confirmed result.

   **Check:** Exercise both public verbs through the packaged executable in `tests/microvm-template.nix`. Cover per-command help, missing operands, zero, negative, empty and non-integer timeout values failing before any connection, closed and read-only result FDs, a valid FD coinciding with an internal lock FD, unsupported templates, label-free use, stopped VMs, stalled handshakes and restart during a wait. Compare guest exit 125, pre-dispatch refusal and post-dispatch disconnect using both status and record. A transport-like line on guest stderr must leave the guest result intact.

5. **Prove the combined contracts in live guests.** Add `tests/microvm-commands-live.sh` alongside #2027’s live harness. Reuse its packaged runner selection, private state and cleanup. Record the host requirements and coverage in `tests/AGENTS.md`. Run the KVM and TCG variants on a capable host. Use temporary worktrees, synthetic secrets and synthetic forwarded agents throughout.

   Start two VMs concurrently with distinct guest markers. Probe each by name, read the corresponding marker through `exec`, and check effective user, home and template restrictions. Cross-connect the clients and require rejection before either guest receives argv or stdin. Count one vsock device on command-only and combined launches. Exercise commands and selected forwarding concurrently and verify their credentials do not authenticate across endpoints.

   Keep a runner alive with its command service unavailable, then with a peer that accepts and stalls. Measure `--timeout 1` against one second plus a documented scheduling tolerance. Restart under the same name during a wait and after a command has recorded a side effect. Exercise a stale endpoint and CID reuse. The old wait must fail, the interrupted command must report `unknown`, and the replacement must receive zero replays. A fresh call must reach its marker.

   Run the argv, stream and exit cases against a real guest. Verify the exporter-swap case, host-copy preservation under a read-only overlay, agent-template egress restrictions, scoped per-VM secret access, and only the forwarding selected for that run. Restart without forwarding and check that the old agent socket is unusable. Inspect process arguments, list output and captured diagnostics for the synthetic credential values and launch key without printing them.

6. **Update the operator and agent guidance under #2031.** In `docs/manual/sandboxes.md` and `pkgs/omarchy/skills/microvm-sandbox/SKILL.md`, show labeled creation with explicit worktree selection, detached startup, bounded `wait-ready`, literal `exec`, and a caller-owned result FD. Explain exit 125, incomplete records and the need to reconcile an unknown outcome before issuing a command again. Replace the unconditional writable `/mnt/host` advice for labeled VMs. Describe per-VM secrets and explicitly selected forwarding using the integrated prerequisites’ syntax.

   Update affected VM instructions in `pkgs/omarchy/skills/ai-mirror/SKILL.md` and `pkgs/omarchy/skills/nixos/SKILL.md` where they describe readiness, shared folders or hand off to the sandbox skill. Keep desktop control consent and declarative VM guidance intact. Check the downstream Nixi guidance covered by #2031 and record any required downstream correction there. Keep the MCP implementation and client registration in #2030.

   **Check:** Extend the packaged skill/help assertions in `tests/microvm-template.nix`. Run the documented command sequence against the disposable fixture and check that the examples use shipped flags and preserve a literal argument.

## Tests and red/green evidence

Run the fast checks through their normal entry points on the integrated implementation tree:

```bash
nix build .#checks.x86_64-linux.microvm-template \
          .#checks.x86_64-linux.microvm-ai-mirror \
          .#checks.x86_64-linux.microvm-refused-shares \
          .#checks.x86_64-linux.microvm-work-slots
```

Run `readme-counts.sh --check` and document the separately run live cases in the PR. The manager owns builds and live checks. Run the integrated #2026 secret checks and #2027 forwarding checks, including `bash tests/microvm-agent-forwarding-live.sh`. Run `bash tests/microvm-commands-live.sh` against each runner variant and record each outcome separately. A runner that cannot boot or open vsock leaves that live case unverified.

| Deliberate break in disposable verification state | Required red observation | Required green observation after restoration |
|---|---|---|
| Replace the authenticated readiness probe with a runner-lock check | The live-but-unresponsive fixture reports ready and fails its assertion | A stalled peer exhausts the single deadline and a ready `dev` handler succeeds |
| Omit command peer verification or reuse forwarding authentication | The wrong-launch or wrong-role fixture reaches the request boundary | Authentication fails before argv or stdin reaches either guest |
| Follow a replacement launch or retry after possible dispatch | The old wait succeeds on the replacement or its side-effect counter increments | The old wait fails, the in-flight result is `unknown`, and the replacement counter stays zero |
| Reuse an old instance ID across same-name, same-owner recreation, or relax the owner file mode | The stale snapshot still authorizes a replacement or the private-mode check fails | Instance identity changes and the owner file remains `0600` |
| Use string-prefix containment, inherit Git discovery variables, or omit launch revalidation | A same-prefix sibling, `GIT_DIR` decoy, or moved/retargeted source passes its rejection check | Each invalid fixture is refused before the exporter sees it |
| Keep the implicit writable staging share on a labeled VM | The guest modifies a host marker without an explicit verified worktree | The marker is read-only or unreachable, and host contents survive |
| Reopen the writable source by pathname after validation | The synchronized swap exposes the outside marker or modifies its host copy | The guest sees the pinned directory, or launch fails before export |
| Join argv into text, merge output streams, or discard the result record | Byte comparison, stream comparison, or guest-125 classification fails | Empty arguments, spaces, quotes, newline, leading dash, `--`, `*`, literal `$(...)` and non-UTF-8 bytes round-trip exactly. Binary streams and guest exits 0, 42, 125 and 255 match their records |
| Enable forwarding implicitly or carry the old launch record across restart | The ordinary replacement can reach the synthetic agent or use stale proof | Only the explicitly enabled launch can use the selected agent |

Confirm each deliberate break landed, run the specific assertion under Bash, and retain its failing output. Restore the implementation and rerun the same assertion. Include the red and green results in the PR without credential values.

## Rollback

Revert the #2029 implementation, tests and guidance together on top of the integrated prerequisites. If #2030 has already consumed the owner/instance contract, coordinate its rollback first so its guarded operations cannot run against a CLI missing that contract. End affected disposable launches through their normal owner-controlled lifecycle to revoke command keys and release pinned exports. Preserve VM volumes, worktrees and private owner metadata. An older CLI can ignore the owner metadata, so keep labeled VMs stopped until their writable shares have been reviewed before relaunch under the older behavior.

## Deviations

Step 3 installs the command service in the disposable-only `work-slots.nix`
and reuses the verified secret-export reader in `modules/microvm/secrets-shell.py`.
It preserves the template UID, groups and network policy. Commands started
by the service run with `NoNewPrivileges`, including on templates that give
the interactive console passwordless sudo. Test readiness across a console
logout with forwarding disabled as part of the live matrix.

The attached/detached lock fixture substitutes only the test runner's
namespace adapter. Hosted Nix sandboxes refuse the nested UID mapping.
The work-slot check and the live guest rehearsal still use the actual
labeled launch and exporter.

## Evidence

- 2 red: Run the disposable exporter swap fixture with a pathname reopened by virtiofsd → the targeted guest cannot find the original marker and never writes `guest-write` to the verified directory.
- 2: Run the same TCG guest with the verified directory bound before the swap → the original directory receives `guest-write`, the replacement retains `outside`, and the guest cannot write to its implicit metadata share.
- 3 red: `python3 -IB tests/microvm-commands.py` → a guest template variable overrode an explicitly scoped `KUBECONFIG` before correcting environment precedence.
- 3: `python3 -IB tests/microvm-commands.py` → 19 checks exercise the guest-side key, host CID, environment, framing and binary streams. `checks.microvm-template` invokes the same suite against the store copy.

- 3: `python3 -IB tests/microvm-commands.py` → all 12 standalone socketpair tests passed with synthetic keys, including simultaneous large streams, literal argv and transport status. The packaged integration remains dependent on #2027.
- 3 red: the same command against a disposable copy with host proof comparison removed → failed with `guest accepted an invalid host proof`.
- 4 red: Remove the immediate pre-send launch verification in the synthetic CLI fixture → a revoked launch returned guest exit 0 instead of a pre-dispatch transport result.
- 4 red: Replace the authenticated readiness probe with supervisor liveness → the stalled guest fixture reported ready.
- 4: Packaged `microvm-template` log on razer at `7ad02c8c` → all 28 forwarding and lifecycle tests and all 19 command protocol tests passed. The same run exposed the stale public JSON key assertion, now updated to check the added owner and unlabeled null.
- 5: `bash tests/microvm-commands-live.sh kvm <cli> <runner>` → the actual razer KVM runner and CLI from `7ad02c8c` passed scoped secrets, literal argv, separate binary streams, guest exit records, one vsock device per command-only and combined guest, old-key rejection and readiness after a console logout.
- 4: Exact reviewed package at `7bd2d18c` → 31 host/lifecycle and 19 protocol tests passed, including a closed input descriptor and ordinary launch on a host without vsock.
- 5: Exact reviewed KVM CLI and runner at `7bd2d18c` → the full command harness passed.
- 5: Exact reviewed TCG pair at `7bd2d18c` → command-only and combined launches exercised scoped credentials, concurrent commands, binary output, separate status and direct signing. One initial graceful stop stalled after dispatch and later exited on a second QMP power request. The separate same-name launch refused the old key, kept forwarding off, accepted commands after console logout, and stopped normally after logind reported its power-button watch.
