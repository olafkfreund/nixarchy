---
status: approved
issue: 2027
intent: intent/2026-12-01-2027-microvm-agent-forwarding.md
---

# Spec for per-run MicroVM signing-agent forwarding

## Design

`nixarchy vm run [--detach] [--ssh-agent] [--gpg-agent] <name>` lets the operator forward either agent, both agents, or neither. Every launch starts with both lanes off. `create`, a previous run, and reattaching a console grant no authority. If any requested lane cannot start, the launch fails and releases everything it acquired.

| Flag | Host endpoint selected at launch | Interface for the guest user `dev` |
| --- | --- | --- |
| `--ssh-agent` | The invoking operator’s `SSH_AUTH_SOCK` | `SSH_AUTH_SOCK` names a private guest Unix socket |
| `--gpg-agent` | The extra socket reported by `gpgconf --list-dirs agent-extra-socket` in the invoking operator’s GnuPG environment | GnuPG clients reach the forwarded extra socket through their normal guest agent socket |

The launcher resolves only the requested endpoints, before handing a detached run to the user unit. Each must be a Unix socket owned by the operator. The launch binds authorization to that socket’s identity for its lifetime. Changing the environment, replacing the socket at the same path, or restarting the host agent cannot redirect new connections. A replacement requires a fresh opt-in. The guest can request a connection only on an enabled lane. It cannot supply a host path. The GPG lane always uses the extra socket.

Forwarding supports the repository’s QEMU KVM and TCG runners when the selected runner and host can provide virtio-vsock. An explicit request on an incapable runner fails with a diagnostic naming the missing capability. Ordinary runs retain their existing runner selection. The guest integration belongs with `modules/microvm/guest.nix`. Desktop guests reuse the device and CID handling in `modules/microvm/templates/ai-mirror-guest.nix` and `vsock-cid.sh`, with one vsock device per guest. AI Mirror keeps port 7000.

Each enabled lane gets a distinct host vsock port reserved for that launch. Before opening the host agent socket, the bridge checks the kernel-reported peer CID and authenticates a fresh launch secret. The intended guest receives its enabled lanes, ports and secret through private, read-only launch data. The guest-writable workspace, VM list, command-line arguments and logs carry none of that data. The trust boundary includes processes with root access inside the opted-in guest. The runner’s ability to deliver private launch data on both variants is an integration assumption to verify.

`pkgs/microvm.nix` owns the forwarding lifetime through its existing VM lock and detached user-unit handoff. An attached run keeps a supervisor alive across runner `exec`. A detached run transfers ownership to the unit before the invoking process returns. Detaching the console leaves forwarding available. On stop, the owner revokes both lanes before waiting for guest shutdown. Runner `exec` failure, handoff failure, startup timeout, interruption and early guest exit also close listeners and established connections, reap relay processes, and remove private launch data. Cleanup applies only to the launch that owns those resources.

`nixarchy vm list` names the active lanes. `list --json` preserves the existing fields and adds a `forwarding` array containing `ssh`, `gpg`, both, or neither. Both views report a lane only while the current runner and its bridge can serve it. A build in progress, a stopped VM and a stale runtime record report no active lanes. During shutdown a lane disappears as soon as it is revoked, even if the VM still reports running. Neither view exposes host socket paths.

## Alternatives rejected

Sharing `~/.ssh` or `~/.gnupg` would expose host files beyond the run. A persistent per-VM setting would let a later launch inherit signing authority. A common listener that accepts a guest-supplied path would let the guest choose which host socket to reach. A CID alone can recur when the same VM launches again.

## Risks

A process with access to a forwarded guest socket can ask the host agent to sign while the lane is active. Private keys stay on the host, but a signature made during the run remains valid after shutdown. The GPG extra socket preserves the host agent’s restrictions. Agent templates keep their existing HTTPS-only egress policy, so SSH Git remotes remain blocked even when `SSH_AUTH_SOCK` works.

## Verification

Use synthetic Unix sockets with distinguishable replies to exercise all four flag combinations in attached and detached mode. Run two disposable VMs concurrently and relaunch one under the same name. Only the authorized guest and lane may reach each responder. Try the other guest’s port, a previous launch secret and a guest-supplied host path. Each attempt must leave the host responder’s connection count unchanged. Change the caller’s environment after detached handoff and replace an endpoint at its original path. The replacement must receive no connections.

Hold a synthetic connection open across console detach, then across stop. It must survive detach and close on stop. Exercise failed `exec`, failed handoff, startup timeout and early guest exit. Check that open streams close, new connections fail, relay processes exit, reserved ports and the VM lock are released, and private launch data disappears. Check text and JSON listing during startup, service, shutdown and relaunch, including a stale-record case.

In a disposable guest, use an isolated host SSH agent and GnuPG home containing only throwaway keys. Sign a fresh challenge through each lane independently and verify each signature with its public key. Confirm the guest receives no private key files. Exercise KVM and TCG on hosts with usable vsock, and check the diagnostic with vsock unavailable. With forwarding active, verify that Desktop AI Mirror still answers on port 7000 and an agent guest still cannot connect to an SSH Git remote.
