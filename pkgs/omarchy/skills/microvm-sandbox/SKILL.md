---
name: microvm-sandbox
description: Run code in a disposable nixarchy microVM with host folders shared into it, read-only by default. Use when asked to test something in a VM, isolate an agent or a build from this machine, or give a sandbox access to a checkout. Triggers: nixarchy vm, microVM, sandbox, --share, "run it isolated", "test in a VM".
---

# microvm-sandbox: a disposable VM with shared folders

`nixarchy vm` creates throwaway NixOS guests with no root and no rebuild. The
guest sees the host's `/nix/store` read-only, one hand-off folder at
`/mnt/host`, and whatever folders you share. Nothing else.

## Sharing folders

```sh
nixarchy vm create t1 --template shell --share ~/src/project:/work      # read-only
nixarchy vm create t2 --share ~/src/project:/work:rw                    # writes reach the host
nixarchy vm run t1
```

- **Read-only is the default.** The guest still sees a writable folder: its
  writes go to a tmpfs layer and are gone when the VM stops. The host folder
  never changes. Copy results out through `/mnt/host` (the VM's `share/`
  folder on the host).
- **Use `:rw` only for a worktree you mean the guest to change.** Prefer a
  separate `git worktree` over your real checkout.
- **At most four shares per VM.** The guest path must be absolute, and may not
  be or contain `/nix`, `/mnt/host`, `/proc`, `/sys`, `/dev`, `/run` or
  `/etc`.
- **Refused sources**, checked at `create` and again on the real path at
  `run`: your home directory itself, `~/.ssh`, `~/.gnupg`, `~/.config/op`,
  `~/.password-store`, `/run/agenix`, `/etc/ssh`, `/root` and the VMs' own
  state directory, plus anything inside or containing one. They hold the keys
  and secrets that a sandbox exists to keep away from the code in it. Pass the
  one secret a test needs through `/mnt/host` instead, and delete it after.
- `nixarchy vm list --json` shows each VM's `shares` (`guest`, `mode`,
  `host`).

**A VM does not protect what you share.** Code in the guest can read every
shared file and, with `:rw`, change or delete it. Share the narrowest folder
that works.

## Permanent machines

A declared machine (`programs.nixarchy.services.microvm.machines.<name>`)
takes `shares = [ { source = "/home/me/src"; mountPoint = "/work"; } ]`,
read-only unless `readOnly = false`. The same sources are refused, at
evaluation and again when its virtiofs daemon starts. Use the `nixos` skill to
change it.

## Cleanup

`nixarchy vm stop <name>`, wait for `nixarchy vm list` to show it `stopped`,
then `nixarchy vm rm <name>`. Shared host folders are never touched by `rm`.
