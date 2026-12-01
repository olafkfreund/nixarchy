---
status: approved
issue: 2027
author: x
---

# Intent: Forward signing agents to an opted-in MicroVM

## Problem

Tests in a MicroVM can need Git authentication or commit signing.
Sharing an SSH or GnuPG directory hands the guest private keys that can
outlive the test. Desktop vsock wiring alone gives the guest no signing
agent.

## Proposed outcome

An operator can request SSH forwarding for a single attached or
detached run and can separately opt in to the GPG extra socket. The
guest sees the requested agent socket and can use it while the VM is
running. The VM list reports active forwarding without revealing host
socket paths. Forwarding ends when the run exits.

## Affected users and systems

Operators and agents running disposable guests. The change follows the
share work under #2031 and complements the scoped secrets in #2026.

## Constraints

- Off by default on every run. Disconnect on shutdown or launch failure
  and isolate the bridge to the VM for which the operator requested it.
- Keep private key files on the host. Document that forwarding grants
  live signing authority and that the agent templates' HTTPS-only
  egress still blocks SSH Git remotes.
- Preserve existing desktop transport and runner behavior. Verify with
  temporary test sockets or throwaway keys in a disposable guest.

## Open questions

None. The spec will define supported runners and how active forwarding
is reported during shutdown.
