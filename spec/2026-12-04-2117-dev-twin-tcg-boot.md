---
status: approved
issue: 2117
intent: intent/2026-12-04-2117-dev-twin-tcg-boot.md
---

# Verify disposable dev twins through their command channel

## Design

Keep real SSH for the declared guest. On an SSH timeout, capture guest
userspace, IPv4 and listener status alongside the outer launch unit,
forwarded listener and CPU pressure. Keep that timeout a failure.

Use the shipped authenticated `nixarchy vm wait-ready` and `exec` commands
for the disposable guests. Their previous TCP forwarding existed only for
this test. The nightly guest reached multi-user and sshd but returned no SSH
banner. A later instrumented replay spent about 16 minutes without a usable
IPv4 address before the first disposable SSH session. A fixed-address
experiment still showed only loopback more than nine minutes into the same
boot phase. The cause of the original address delay is unresolved.

Keep the disposable checks under `dev` with the normal login shell and
enable lingering in the test profiles so the user's service manager can
start without PAM SSH login. Use the unprivileged mount table for the private
launch mount's read-only assertion. Wait for a published launch generation
before the authenticated readiness check. Keep all four boots, the original
timeouts, and the Home Manager, share, root and isolation assertions.

## Alternatives rejected

Raising the SSH deadline leaves a slow test-only dependency. A static
SLiRP address did not appear during the comparison window. A console
readiness marker alone would not authenticate commands or run the assertions.

## Risks

The command service sets the `dev` identity but cannot elevate privileges.
Do not weaken the launch mount or user-unit checks to accommodate it.
Diagnostics print only system state and socket endpoints. The generation
readiness guard checks file existence and length without printing its contents.

## Verification

Preserve the exact baseline replay and deliberate SSH failure evidence.
Verify the missing-generation race before adding the wait, then run all four
cases on razer and the corrected test on p620 after Edge verification. Check
the real `dev` shell, user manager, included control and read-only private
launch mount through the command path.
