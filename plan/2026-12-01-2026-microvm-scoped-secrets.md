---
status: approved
issue: 2026
spec: spec/2026-12-01-2026-microvm-scoped-secrets.md
coders:
  1: "codex — implement the caller-owned state transaction and exercise it through the packaged CLI"
  2: "codex — route both authorized provider reads through the transaction from step 1"
  3: "codex — integrate snapshot lifetime, the fixed export and the guest shell across the existing runner paths"
  4: "codex — exercise the complete boundary with two real disposable guests and document the verified interface"
tiers:
  1: "heavy — secret storage, atomic replacement and concurrent removal share a filesystem trust boundary"
  2: "heavy — authorization, byte preservation and narrowly elevated reads must hold on provider failure"
  3: "heavy — export isolation and crash recovery depend on lock ownership across multiple processes"
  4: "heavy — guest isolation, read-only enforcement and agent egress need independent runtime proof"
reviewers:
  - "Claude (plan) — check the design against the approved spec, especially provider authority, lock ordering and the landed share contract"
  - "Claude (diff, fresh independent session) — review the Codex implementation against the approved plan and inspect the deliberate-failure evidence"
files:
  - plan/2026-12-01-2026-microvm-scoped-secrets.md
  - pkgs/microvm.nix
  - pkgs/microvm-secrets.py
  - modules/services/microvm.nix # Declarative provider policy
  - modules/microvm/work-slots.nix
  - modules/microvm/secrets-shell.py
  - tests/microvm-template.nix
  - tests/options.nix
  - tests/microvm-refused-shares.nix
  - tests/microvm-mutations.sh
  - tests/microvm-secrets.py
  - tests/microvm-work-slots.nix
  - docs/manual/sandboxes.md
  - pkgs/omarchy/skills/microvm-sandbox/SKILL.md
  - pkgs/omarchy/skills/ai-mirror/SKILL.md
  - pkgs/omarchy/skills/nixos/SKILL.md
dependencies:
  - pkgs/microvm.nix
  - modules/microvm/work-slots.nix
---

# Plan for #2026 — Scope credentials to one disposable MicroVM

## Required base and ordering

The approved intent is `8cbfdf20` and the approved spec is `e0c81db9`. Implementation depends on merged PR **#2039**, merge commit `54e3971c`. The spec branch at `e0c81db9` does not contain that merge. Before implementation, integrate the merged base and require `git merge-base --is-ancestor 54e3971c HEAD` to succeed. Line references below refer to `54e3971c`.

Use the disposable slots from `ee78feef`, CLI manifest and launch validation from `8d64e708`, permanent-share boundary from `a2f814d7`, share review fixes from `a7510999`, direct TCG fixture from `8229f72f` and mount-failure isolation from `0bd9179b`. The host `work` manifest describes up to four ordinary exports. `share/work` is the guest-visible projection. Neither is a credential transport.

Implement **1 → 2 → 3 → 4**. Step 1 defines the sole publication operation. Step 2 proves that a provider can participate in it. Step 3 consumes only committed files and coordinates removal with the runner. Step 4 exercises the assembled behavior through the packaged CLI. Use the existing Python interpreter from pinned nixpkgs and the existing flake checks. No input or lockfile change is needed. Begin from current `origin/main` including #2039 and #2041. Land #2026 before #2027 integrates edits to dispatch, listing and detach. Keep `secrets` (names only) and `forwarding` (active lanes only) additive. Share the lifetime-lock and runner-capability checks. The separate fixed secrets slot serves file bytes. #2027 and #2029 share private protocol launch data through their own conditional channel.

## Steps

1. **Implement private storage, stdin import and name inspection.** Extend `pkgs/microvm.nix` around lines 86–106, 191–253, 369–378 and 651–744. Package `pkgs/microvm-secrets.py` as the byte-oriented filesystem helper. Expose `nixarchy vm secret import VM NAME --stdin`, `secret list VM` and `secret clear VM`. Add sorted names to ordinary VM listing and an additive `secrets` array to `list --json`. Older VMs start with an empty list. Derive names from committed entries so replacement and listing have one source of truth.

   Validate the VM through the existing CLI rules. Full-match each variable name against ASCII `[A-Za-z_][A-Za-z0-9_]*` before any filesystem or metadata operation. Anchor the VM and its private directory beneath verified caller-owned state. Reject substitutable parents, symlinks, wrong owners, incorrect private modes and unexpected entry types. Keep stored values under a `0700` directory separate from staging, work shares and snapshot storage. Each committed name denotes one caller-owned `0600` regular file.

   Serialize import, clear, removal and launch preparation with the existing per-VM configuration lock independent of the runner lock. Use a separate stable per-VM lock file in the same private lock directory for the committed name set. Derive its name with a dot suffix, which cannot collide with a valid VM name. Listing takes only a shared lock on that file and validates the VM and private directory after acquisition. Import streams under the configuration lock, then takes the committed-name lock exclusively for verification and atomic publication. Clear holds it exclusively through deletion of the full committed name set. Removal holds it exclusively through deletion of the VM directory itself. Acquire locks in the order lifetime, configuration, committed names. Never acquire an earlier lock while holding a later one. Validate the lock files with the existing ownership, mode and descriptor checks. Release the shared lock before emitting listing output. Opening or streaming from a provider must leave the last committed names available to both direct and aggregate listing. After acquiring a lock, verify the selected directory still identifies the named VM so a waiter cannot operate on a removed or recreated VM. Stream stdin through EOF into a fresh exclusively created `0600` temporary file. Accept empty and non-UTF-8 values, preserve whitespace and reject NUL. Keep temporary entries outside the committed name set. Validate the destination and replace it atomically relative to the verified descriptor. Apply the same descriptor discipline to cleanup and deletion. A failed import leaves the previous bytes and name set intact.

   **Acceptance.** Invoke the packaged CLI from `tests/microvm-template.nix` near line 1188, using `tests/microvm-secrets.py` alongside the existing mutation fixture. Exercise create, replace, list, clear, remove and recreate. Compare bytes and modes, reject invalid names including a final newline, and reject a NUL replacement. Exercise unsafe parents, private-directory and destination-link swaps against an outside sentinel. Assert the sentinel, the prior committed bytes and the other VM survive. Include a waiter racing removal. Hold a synthetic stdin import open after its temporary file appears. Assert direct listing, ordinary VM listing and JSON VM listing still return the prior committed names, exclude the uncommitted name and include another VM. Close stdin and assert all listings report the new committed name. Verify the check fails on the assembled implementation before changing the locking, then passes through the packaged CLI after the fix. Preserve the existing tests for snapshot preparation waiting behind a pending import and for removal identity. Hold the committed-name lock exclusively from the fixture, then start a lister and wait for it to open the lock file and the original VM directory. Recreate the VM before releasing the lock and assert the stale lister fails without reporting names from the replacement. Assert removal preserves the lock inode. Also hold the committed-name lock while a real clear is queued; verify the full set remains before release and is empty after clear completes.

   **Traps.** Shell variables and command substitution lose data. A mode check on a pathname followed by an ordinary open has a race. A temporary filename made from a valid variable name can appear in a listing. The runner’s lifetime lock would prevent clearing a running VM.

2. **Add atomic 1Password and agenix imports.** Extend the import dispatch from step 1 in `pkgs/microvm.nix` around lines 683–744 and its provider handling in `pkgs/microvm-secrets.py`. Require exactly one of `--stdin`, `--op FIELD` or `--agenix ABSOLUTE_PATH`. Keep provider configuration in host runtime policy. Declare an optional host-only provider policy in `programs.nixarchy.services.microvm.secretProviders` and render it as root-owned `/etc/nixarchy/microvm-secret-providers.json`. The policy contains a list of allowed exact account/field pairs, the provisioned absolute `op` executable, and configured trusted agenix runtime roots. It contains no secret values. Keep `_1password-cli` out of CLI runtime inputs. Test the disabled and enabled policy settings in `tests/options.nix`. Validate policy ownership, mode and paths when loading. An absent profile or absent grant denies that source. Keep this policy and all input references out of VM metadata.

   For 1Password, authorize the exact account and field **before starting the provider**. Use a private stdout pipe and a supported raw field-read mode that adds no terminator. Consume the pipe as bytes, suppress provider stderr, wait for the producer and check its exit status. Only then may step 1 publish the validated file. Treat unavailable tooling, unsupported byte-preserving mode, partial output, NUL and nonzero exit as failures. Remove temporary data and report the failed operation without reproducing provider output.

   For agenix, require one absolute literal path beneath an authorized runtime directory. Reject traversal, globs, directories, special files and unsafe links. Establish a trusted directory descriptor, including verification of the root-managed generation if the runtime alias rotates. Walk below it without following links and verify the opened leaf is regular before reading. Prevent a FIFO from blocking validation. Run the read as the caller. For agenix material that currently requires elevated access, only the host administrator can make the specific authorized file readable by an approved caller through agenix’s file ownership or mode settings. Add no sudo or privileged reader to the CLI. Report unreadable files as refused, preserving the previous value.

   **Acceptance.** Extend `tests/microvm-secrets.py` using a stub executable, a synthetic host profile and a synthetic agenix tree. Assert a denied field starts no process. Exercise an authorized empty field, raw multiline bytes, wrong account, missing provider and unsupported raw mode. Make the stub emit distinct dummy markers on stdout and stderr and then exit nonzero. Require the previous file and listing to survive, both markers to stay out of diagnostics and all temporary files to disappear. Exercise a rotated generation, unsafe parent, linked leaf, special file and path swap. Assert no outside bytes are returned and all VM files retain caller ownership. Verify unreadable credentials are refused without spawning a privilege helper.

   **Traps.** EOF can precede a failed provider exit. Authorization to unlock a 1Password client does not grant a field. Never give an elevated process a caller-selected policy root, provider executable or VM output path. Keep test provider configuration isolated from the operator’s account.

3. **Attach one fixed snapshot and implement the guest shell.** Extend `pkgs/microvm.nix` around lines 253–279, 411–592 and 651–665, the helper from step 1, and `modules/microvm/work-slots.nix` around lines 15–48. `modules/microvm/guest.nix` around lines 15–84 supplies the shared store, staging share and guest user. `flake.nix` around lines 985–1007 and 1781–1801 already applies `work-slots.nix` to both disposable runner variants. Put the new export and `modules/microvm/secrets-shell.py` there so the permanent machines that also use `guest.nix` retain their own share contract.

   Acquire the existing VM lifetime lock before the configuration lock whenever both are needed. Under the configuration lock, copy the complete committed set into a fresh caller-owned private snapshot. Release that lock before waiting for the runner. Create an empty snapshot for an unconfigured VM. At launch, validate the staging directory **before any write through `share/`**, and validate every ordinary work source, including empty fallback slots. Compare resolved, component-bounded paths against the protected state of **all VMs**, including snapshot directories. Reject equality, ancestors, descendants and redirected staging paths that expose private state. Create the snapshot beneath a caller-owned, non-shared `0700` parent under `stateDir`, with every ancestor verified and no inherited ACL granting untrusted write access. Keep the parent protected for the entire export and recheck the directory identity immediately before daemon startup. The invoking UID controls its own credentials and process. A fixture must prove access and substitution are denied to a different UID and through every configured share.

   Give the snapshot its own fixed virtiofs tag and socket. Start its daemon with `--readonly` and the existing caller-to-`dev` identity mapping. Mount it directly, read-only, at `/run/nixarchy-secrets`. Preserve all four ordinary slots and their mount-failure isolation. Check the runner capability on foreground, detached and `--prebuilt` paths. Reject a stale runner when secrets are configured and give a rebuild diagnostic. Preserve the existing legacy empty-config launch path for older prebuilt runners. Every newly built disposable runner supplies the empty mount.

   Let the runner retain its existing lifetime lock and give the secrets exporter a separate inherited snapshot lease FD. Confirm a real exporter retains the lease across startup and namespace entry. Reclamation requires both the lifetime lock and the lease to be acquirable; fail closed if this mechanism cannot be verified. Keep the configuration lock in a stable name-keyed directory outside the removable VM directory. On normal exit, signal, partial daemon startup or runner failure, stop and reap the run’s processes before deleting its snapshot. Recover an abandoned snapshot under lock only after establishing that the runner has exited and the export has been released. Refuse removal as busy during detached handoff or an active export. On successful removal, delete verified snapshot and secret state before reporting success. Clearing during a run affects the next launch.

   Install `nixarchy-secrets-shell` for guest `dev`. Verify the expected mount, validate each entry and read regular files as bytes. Use a byte environment and direct `execve` of the guest shell. Keep values out of argv, shell assignments, tracing and error messages. A missing export must give a diagnostic distinguishable from a successfully mounted empty snapshot.

   **Acceptance.** Extend `tests/microvm-mutations.sh` around lines 154–245 and 270–276 to cover the new socket, read-only daemon flag, stale runners, launch failures, orphaned processes and busy removal. Use barriers to race launch with replace and clear. Require a complete before-or-after snapshot, continued access for the active runner, and the updated contents at the next launch. Kill the launcher while the runner lives and verify recovery preserves the snapshot. Verify reclamation after the last holder exits. Extend `tests/microvm-template.nix` around lines 93–103 and 135–166 to check the separate socket for every inventory entry and both variants, and its absence from the permanent fixture.

   **Traps.** The ordinary `ro` work mount uses a writable guest overlay. Closing an inspected directory descriptor and reopening a mutable path loses its identity. A dead launcher, a reused PID and a stale socket each give insufficient evidence for reclamation. Avoid passing imported variables to the host runner, provider or export daemon.

4. **Prove the guest boundary and document its operation.** Extend the direct TCG fixture in `tests/microvm-work-slots.nix` around lines 9–98. Keep its broken-work-slot regression. Use the packaged CLI, two distinct VM names, the same variable name and different dummy bytes. Use the disposable `agent` template for one of those two names. In that run verify the installed policy and probe a denied direct destination using an isolated local fixture. Keep successful access to an allowed destination in a separate live probe if the sandbox cannot provide it. Use the egress policy defined in `modules/microvm/templates/agent.nix` around lines 118–131 and 194–237. Drive template coverage from `data/microvm-templates.nix` and the existing runner enumeration.

   Generate marker bytes at test runtime. In each guest, check the actual mount and compare its files and the launched shell environment byte for byte. Include empty input, spaces, embedded and trailing newlines, non-UTF-8 bytes, quotes, dollar signs, backticks and literal command substitution. Check that a side-effect sentinel is absent. As guest root, require an attempted write to fail with `EROFS`. From staging and ordinary work shares, test reachability of both stored files and snapshots, including another VM’s state. Attempt launches with a shared ancestor and a redirected staging path. Exercise agent access as `dev` and verify the existing egress allowlist and direct outbound denial using local fixtures.

   Inspect manifest records, human and JSON listings, host process arguments and environments, diagnostics, runner logs and legacy migration output. The only credential-related metadata permitted is the variable name. Assert absence of runtime markers, field references and agenix source paths where the spec excludes them. Record only pass/fail evidence. Update `docs/manual/sandboxes.md` around lines 147–165 with the tested command forms, runtime policy, guest shell, next-launch semantics, stale-runner behavior and removal. Explain that a workload can copy its credentials, sufficiently privileged guest processes can inspect its environment, and clearing cannot revoke a copied credential. Document scoped, short-lived credentials in the packaged sandbox guide. Update related AI Mirror and NixOS instructions in the same PR and check the pinned Nixi guide for affected downstream instructions. Verify the packaged documentation against CLI help and the repository count check.

   **Acceptance.** Run the checks below. Independently direct VM B to VM A’s snapshot and remove read-only enforcement through both host and guest layers. Each deliberate change must make its own assertion fail for the expected reason. Restore each protection, rerun the same check and record the failing assertion and restored pass.

   **Traps.** A guest write failing with `EACCES` does not prove a read-only filesystem. A permanent agent passing an egress test does not exercise the disposable export. Keep marker values out of shell command lines and test logs so a leak detector measures the implementation.

## Tests

`microvm-work-slots` is nightly-only. The manager runs it at the repository’s VM tier before push, records its non-PR coverage in the PR and attaches the red/green results. Put the cheap separate-socket, read-only invocation and permanent-guest exclusion checks in the PR-run `microvm-template` and extend `microvm-refused-shares` where the existing `stateDir` check applies. Run formatter, deadnix, statix, the generated checks covering changed outputs and `readme-counts.sh --check`.

Run after implementing the corresponding steps, from a tree containing merged #2039:

```bash
git merge-base --is-ancestor 54e3971c HEAD
nix build --no-link .#checks.x86_64-linux.microvm-template
nix build --no-link .#checks.x86_64-linux.microvm-work-slots
nix fmt -- --ci
```

The first build must execute the packaged CLI transaction, provider, race and recovery fixtures and inspect both runner variants for every template. The second must obtain success evidence from inside each booted guest. A runner exit alone is insufficient. Run with isolated home, XDG state and provider configuration, synthetic paths and local network fixtures. Never use live credentials. Verify deliberate changes landed in the diff before collecting red/green evidence for isolation and read-only enforcement.

## Rollback

Stop affected runs and confirm their export leases have released. Before downgrading, use the feature’s `secret clear` on each affected VM and verify the name list is empty and abandoned snapshots have been reclaimed. Preserve unrelated work shares, volumes, templates and policy files. Revert steps 4 through 1 in reverse order, retain merged #2039, and rebuild matching CLI and disposable runners. Rotate a credential at its provider if a workload may have copied it.

## Deviations

The final diff review of `316fc00f` identified an aggregate-list stall, reproduced with an import waiting on synthetic stdin. This amendment revises Steps 1 and 3 for the lock split in `pkgs/microvm-secrets.py` and extends `tests/microvm-secrets.py`. The existing direct and aggregate callers in `pkgs/microvm.nix` keep their output shape and use the revised shared helper. The packaged pre-amendment CLI timed out in the pending-import listing check. The same fixture passed against the rebuilt CLI, and the complete `microvm-template` check passed. The final assembled two-guest rerun is separate.
