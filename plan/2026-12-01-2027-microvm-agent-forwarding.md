---
status: approved
issue: 2027
spec: spec/2026-12-01-2027-microvm-agent-forwarding.md
coders:
  1: "codex — Implement and prove the shared QEMU device and private launch-data channel on both runners."
  2: "codex — Implement the host bridge and test endpoint identity, authentication and revocation with synthetic sockets."
  3: "codex — Connect the guest sockets to the verified transport and exercise the normal client interfaces as dev."
  4: "codex — Integrate the bridge with the existing CLI lock, runner, detached unit, stop and list paths."
  5: "codex — Exercise the complete launcher with disposable agents and guests on capable hosts."
tiers:
  1: "heavy — Guest isolation depends on a private read-only transport that has yet to be proven on KVM and TCG."
  2: "heavy — Socket identity, peer authentication and concurrent stream revocation protect signing authority."
  3: "heavy — Guest socket ownership and GnuPG socket activation determine who can use the forwarded authority."
  4: "heavy — Lock transfer, readiness, interruption and same-name relaunch create concurrency and secret-lifetime risks."
  5: "heavy — Cross-guest isolation and loss of signing authority on stop require live security regression tests."
reviewers:
  - "Claude (plan) — Check endpoint pinning, private delivery and ownership at each handoff against the approved spec."
  - "Claude (diff, fresh session) — Review the Codex implementation independently using the approved plan, diff and reviewer contract."
files:
  - plan/2026-12-01-2027-microvm-agent-forwarding.md
  - modules/microvm/guest.nix
  - modules/microvm/templates/ai-mirror-guest.nix
  - modules/microvm/templates/vsock-cid.sh
  - pkgs/microvm.nix
  - pkgs/microvm-agent-forwarding.py
  - tests/microvm-ai-mirror.nix
  - tests/microvm-template.nix
  - tests/microvm-agent-forwarding.py
  - tests/microvm-agent-forwarding-live.sh
  - tests/AGENTS.md
  - README.md # Only if a derived count changes
  - docs/manual/sandboxes.md
  - pkgs/omarchy/skills/microvm-sandbox/SKILL.md
  - pkgs/omarchy/skills/ai-mirror/SKILL.md
  - pkgs/omarchy/skills/nixos/SKILL.md
dependencies:
  - pkgs/microvm.nix
---

# Plan for per-run MicroVM signing-agent forwarding

`nixarchy vm run [--detach] [--ssh-agent] [--gpg-agent] <name>` grants signing access for one launch. Both lanes start disabled. `create`, `console`, an existing VM directory and a prior run grant no authority. The operator selects the agents. The guest can use an enabled lane and cannot select a host endpoint. Guest root is inside the trust boundary.

## Steps

1. **Prove the runner transport.** Start at `modules/microvm/guest.nix` lines 15–65, `modules/microvm/templates/ai-mirror-guest.nix` lines 15–27 and `vsock-cid.sh` lines 1–25. Give the common guest module one `extraArgsScript` path. Have that hook emit the conditional `-fsdev` and `virtio-9p` device arguments with a validated private path reference. Keep the existing virtiofs work-slot device and socket handling independent. Reuse the existing validated, per-VM CID and its `vhost-vsock-pci` device. Desktop requests that device for AI Mirror even on ordinary launches. Other guests request it only when a launch feature needs it. For this PR that feature is forwarding. Let #2029 request the same device through the same hook. For an opted-in run, have the runner additionally export a launch-specific host directory through a separate, read-only 9p tag. Pass a private directory reference through the runner environment. Use a fixed relative export path in the runner working directory if needed for argument quoting. Keep the secret, ports and enabled lanes in a private file inside the export. Mount the tag only when present. `share/`, `policy/`, the Nix store and QEMU arguments must never contain its contents.

   **Acceptance.** Extend `tests/microvm-ai-mirror.nix` around lines 65–115 to exercise the ordinary and opted-in device arguments, CID persistence, bounds and symlink refusal. In the standalone host-side live harness, use the actual runners built by `flake.nix` around lines 1769–1798, boot KVM and TCG with distinct synthetic markers. Read each marker inside its intended guest, attempt a write as guest root and confirm the host file is unchanged. Verify exactly one vsock device, the expected CID and absence of the marker from the workspace, process arguments and logs. Boot without launch data and confirm normal startup. Treat failure of either private-delivery probe as a design blocker before integrating the launcher.

2. **Bind each host lane to one endpoint and one launch.** At the packaging boundary in `pkgs/microvm.nix`package a standard-library helper in `pkgs/microvm-agent-forwarding.py`. In the caller’s environment resolve only the requested endpoints. SSH uses `SSH_AUTH_SOCK`. GPG uses the socket returned by `gpgconf --list-dirs agent-extra-socket`. Open and retain a Linux `O_PATH` descriptor to each selected inode, then `fstat` that descriptor for socket type and operator UID. Connect through the retained descriptor’s `/proc/self/fd` reference. Prove this works for Unix sockets on the target kernel. Fail closed if identity-preserving connection is unavailable. Never reopen the original pathname to service a guest.

   Bind and listen on one kernel-assigned AF_VSOCK stream port per enabled lane. Read back the assigned port and keep the bound descriptor until revocation. Exclude port 7000. Prepare all requested lanes before publishing launch data. Generate a fresh cryptographic secret for each launch. On every accepted connection, check the kernel-reported peer CID and a bounded, timed authentication frame for this launch and lane before connecting to the pinned socket. Keep the protocol free of host path fields. Track accepted sockets, incomplete handshakes and established relays so revocation closes them all.

   **Acceptance.** Run `tests/microvm-agent-forwarding.py` from the existing lightweight fixture in `tests/microvm-template.nix`. Use distinguishable Unix responders with accept counters. Cover missing endpoints, wrong type or owner, partial two-lane failure, replacement at the same pathname, malformed requests, expired authentication and revocation during handshake and streaming. Assert the replacement receives zero connections. Prove both ports can be rebound after teardown. Use real kernel peer CIDs for the cross-guest proof in step 5.

3. **Expose only the requested sockets to `dev`.** In `modules/microvm/guest.nix` around lines 67–116, start the guest side of the helper after private launch data becomes available. Validate the complete record before creating sockets. For SSH, create a private Unix socket under `dev`’s runtime directory and make `SSH_AUTH_SOCK` reach it from the normal login session. For GPG, use the ordinary agent socket location reported by guest `gpgconf` for `dev`. Order the relay against local GnuPG activation so the first client cannot accidentally start a competing agent. A disabled GPG lane preserves normal local GnuPG behavior. Each guest socket connects to the host CID on its assigned port and authenticates before passing client bytes. Keep sockets and launch data inaccessible to unrelated guest users. Signal readiness only after every requested guest socket is bound.

   **Acceptance.** Extend the step 2 fixture with absent, single-lane, dual-lane and invalid records. In a disposable guest, check effective socket ownership and access from `dev` and an unrelated UID. Exercise the login environment and normal GnuPG socket lookup. Confirm no forwarded socket or stale `SSH_AUTH_SOCK` survives an ordinary relaunch. Preserve the desktop listener defined in `ai-mirror-guest.nix` around lines 44–54.

4. **Make the CLI own launch, handoff, observation and revocation.** Update `pkgs/microvm.nix`. Parse the three public run flags before the existing name dispatcher. Preserve help, `--`, name validation, internal `--prebuilt`, `current` as the GC root and ordinary KVM/TCG selection. Under the existing VM lock, resolve and pin endpoints in the invoking process before detached handoff. Check the selected runner supports the private export and device hook, and the host can open the vsock device and bind a listener. Name the missing capability on failure, including when a fallback build yields an older runner.

   For attached forwarding, keep a supervisor holding the VM lock while its child executes the runner with its existing terminal. For detach, use a mode-0700 runtime directory and a private Unix control socket for this launch. Transfer pinned endpoint descriptors with `SCM_RIGHTS` to the supervisor inside the existing user unit. Authenticate the receiving process and associate the exchange with the pending launch. The invoking process owns cleanup until the unit takes ownership and acknowledges it. Preserve the existing lock-to-active-unit protection while the unit acquires the VM lock. Report success only after the runner is alive and the bridge confirms every requested guest lane is ready. Bound the entire startup wait. Console detach affects only the dtach client.

   Route `stop` through the current owner. Serialize stop with startup so a pending launch cannot enable a lane after revocation. Close listeners and all accepted streams, reap relay children, withdraw lane status and acknowledge revocation before invoking `microvm-shutdown`. Hold ownership through runner exit. Apply the same teardown on failed `exec`, failed transfer, timeout, interruption and early guest exit. Remove only this launch’s control socket and private data. Prevent a late cleanup or shutdown request from touching a successor with the same name.

   Have both list formats query the current owner for live lane and runner status without opening a host-agent connection. Report empty lanes during build, after revocation, for dead owners or runners, and for stale records. Preserve `name`, `template`, `running` and `dir` in JSON. Add `forwarding` as an array with stable `ssh`, `gpg` ordering. Text names the same active lanes. Expose no endpoint paths, ports or secrets. Update the CLI section of `docs/manual/sandboxes.md` with the flags, listing and signing consequences. Update the packaged sandbox skill and any affected AI Mirror and NixOS instructions in the same PR. Check the pinned Nixi guide for stale forwarding instructions and record any downstream work it needs. Require the existing `microvm-template` skill/help fixture to cover both flags in the packaged `run` example, and run `readme-counts.sh --check`. Record any Nixi correction against #2031 and coordinate the new `forwarding` list field with `olafkfreund/nixarchy-microvm#59`. A signature remains valid after teardown. Agent-template HTTPS-only egress still blocks SSH Git remotes.

   **Acceptance.** Extend `tests/microvm-template.nix`. Force failure on either side of handoff, runner `exec` failure, partial readiness, startup timeout, interruption, stop during startup and early exit. Delay shutdown to observe `running: true` with `forwarding: []`. Check existing help and legacy-name fixtures, both listing formats, detached caller environment changes and stale same-name records. Verify a second run cannot acquire the lock during handoff and can acquire it after cleanup.

5. **Prove the complete boundary on real runners.** Add `tests/microvm-agent-forwarding-live.sh` using the runner and CLI assumptions exercised in `tests/microvm-template.nix`, and the guest probes in `tests/microvm-boot.nix` around lines 120–151. Use a disposable operator environment with private HOME, XDG directories, GnuPG home and SSH agent. Run the actual CLI against the candidate runners. Record which variant ran and independently confirm usable host vsock. An unavailable variant is an outstanding verification item.

   **Acceptance.** Complete the live matrix below on capable KVM and TCG hosts. Capture a failing assertion with the relevant guard deliberately removed, then its passing result after restoration. Use only synthetic responders and freshly generated throwaway keys. Keep credentials, launch secrets and signing-agent traffic out of test output.

## Dependency ordering

Require #2039 (`54e3971c`) and #2041 (`fe61516b`) in the implementation base and recheck their packaged CLI fixtures on the current main. #2026 and #2027 can develop independent probes in parallel. Land #2026 first and integrate its shared CLI, fixture and documentation edits before finishing #2027. Keep the #2026 secret shares separate from #2027’s private per-launch record for protocol data. #2029 reuses the #2027 launch-record delivery and vsock device hook. It defines a separate command endpoint, ports and authentication material. Verify the combined launch has one device, disjoint listeners and both feature checks passing.

Step 1 establishes and proves the shared runner contract. Step 2 can develop its Unix-socket identity tests independently, but its vsock integration requires step 1. Step 3 consumes the verified launch record and wire protocol from steps 1 and 2. Step 4 follows steps 1–3 because detached success depends on guest readiness and endpoint ownership transfer. Step 5 requires all four preceding steps. Run each step’s acceptance checks before relying on it in the next step.

## Tests

- Run `nix build .#checks.x86_64-linux.microvm-ai-mirror .#checks.x86_64-linux.microvm-template` for the device, bridge, CLI and lifecycle regressions. Run `bash tests/microvm-agent-forwarding-live.sh` against each candidate runner variant. Document the live-only KVM and TCG requirements in `tests/AGENTS.md` and record the hardware, runner and observed result separately.
- For attached and detached runs, exercise neither lane, SSH only, GPG only and both. Use a valid requested endpoint alongside an invalid unrequested endpoint to prove selective resolution. Request both with one invalid endpoint and verify complete rollback. Reject explicit forwarding on an incapable host with a diagnostic naming the missing capability. Verify an ordinary launch retains its existing selection behavior.
- Run two guests concurrently, then stop and relaunch one under the same name and CID. Try the other guest’s port with otherwise valid synthetic credentials, a previous launch secret from the correct CID, the wrong lane and a guest-supplied host path. Inspect each responder’s accept count before and after. Every rejected attempt must leave it unchanged. Change the caller environment after handoff and restart an agent at the original path. The replacement must receive zero connections until a fresh opt-in.
- Hold a synthetic stream open across console detach, exchange bytes, then stop with guest shutdown delayed. Confirm EOF on the held stream, failure of new connections and immediate removal from both listings. Across all failure paths check that reserved ports can be rebound, relay processes exit, launch files and control sockets disappear, and the VM lock becomes available after runner exit. Check a concurrent guest continues serving throughout. Inspect the workspace, list output, runner and unit arguments, and logs for disclosure without printing the test secret.
- Generate throwaway SSH and GPG signing keys in the isolated host environment. Give the guest only public material. As `dev`, sign a fresh challenge independently through each lane and verify it against the expected public key. Check that no private key files reached the guest. With forwarding active, complete an AI Mirror request on guest port 7000 and confirm an agent-template guest still cannot reach an SSH Git remote using a controlled reachable test destination.

## Rollback

Stop each opted-in test VM through its owning launcher and verify stream closure, port release and cleanup before reverting the implementation. Restore the previous CLI and runner together. Preserve VM directories, persistent disks, workspaces, policy files and saved desktop CIDs. Discard the disposable test agents and keys. Revocation ends future use of the forwarded sockets. Previously issued signatures remain valid.

## Deviations

- Step 4 reconciles #2088. Lists include launch timing alongside forwarding. Forwarded detach records the owner handoff under the existing generation guard, and the lifecycle handshake stays the same. The fixture checks the combined keys and the live branch timing shape.
- Step 5 adds `modules/microvm/work-slots.nix` to request evdev early on disposable x86 guests. The TCG guest exposed the ACPI Power Button in sysfs but lacked event devices for logind. Loading evdev inside that guest created both event nodes. The runner check asserts the boot-time module on both variants and the live check exercises normal shutdown.

None.

## Evidence

- 5: On razer, the unforwarded TCG baseline at `427702bf` entered the dev shell before logind registered the Power Button. QMP acknowledged the first request but `nixarchy vm stop` timed out after 180 s. After the guest showed logind watching the button, the same CLI stopped in 30 s and the VM was removed. The live forwarding harness now checks that readiness before starting its stop assertions. The full updated forwarding matrix is separate.

- 4: The packaged `microvm-template` check passed at `7488cef1` with the exact `forwarding` field. An ordinary VM reports an empty array.
- 5: The p620 KVM shell matrix passed against the actual CLI and runner built at `7488cef1`. It exercised attached and detached lane combinations, concurrent guests, revocation, same-name relaunch and offline verification of the synthetic signatures after stopping the guest.
- 5: The attached TCG SSH case booted and signed, but `nixarchy vm stop` exceeded 180 seconds. An ordinary TCG shell guest with both lanes disabled reproduced the timeout. In a separate test of the ordinary runner, QMP accepted `system_powerdown` and emitted `POWERDOWN`. No `SHUTDOWN` event appeared during the monitor read window. Each disposable guest and its synthetic fixture state were cleared. This records a lifecycle failure, and TCG acceptance remains open.

The desktop AI Mirror and agent SSH egress cases require their own live verification.
