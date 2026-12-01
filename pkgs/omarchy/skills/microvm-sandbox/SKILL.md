---
name: microvm-sandbox
description: Share a worktree with a disposable Nixarchy MicroVM for isolated builds and tests.
---

# Sharing folders

Create the VM from the worktree you intend to share:

```sh
nixarchy vm create test-worktree --share "$(pwd -P):/work"
```

You can add up to four shares. A share is read-only by default. The guest
can write through an overlay in memory, and its changes vanish when the
VM shuts down. Add `:rw` only for a worktree you mean to change on the host.

The whole home directory is refused. The CLI also refuses shares that
overlap `~/.ssh`, `~/.gnupg`, `~/.config/op`, `~/.password-store`,
`/run/agenix`, `/etc/ssh`, `/root`, or the VM state directory. These
paths hold credentials or host-owned VM state. A VM does not protect
what you share. Check the worktree for credentials before exposing it,
even read-only.
