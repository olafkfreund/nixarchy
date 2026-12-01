---
status: approved
issue: 2024
author: olafkfreund
---

# Intent: host folders in a MicroVM, read-only by default

Covers #2024 (disposable VMs) and #2025 (permanent machines) together. Both
need the same three things: a read-only share, an overlay in the guest, and
one list of refused paths. Part of epic #2031.

## Problem

An agent testing in a VM needs a real worktree or real config, and the host
must stay unchanged. Neither kind of VM can provide that today.

- **Disposable VMs (`nixarchy vm`) have no way to add a share.** A guest
  sees only two fixed shares (`modules/microvm/guest.nix:27-49`):
  - the host store, read-only, at `/nix/.ro-store`;
  - its own `<state>/share`, at `/mnt/host`.

  Getting a worktree in means copying it into `share/`.
- **Their runner is shared, so a per-VM share cannot be baked in.** `run`
  builds one closure per template, not per VM (`pkgs/microvm.nix:25`). The
  `share` slot works because its `source` is relative, resolved against each
  runner's working directory (`guest.nix:35-48`).
- **Permanent machines' shares are always read-write 9p.**
  `programs.nixarchy.services.microvm.machines.<name>.shares`
  (`modules/services/microvm.nix:149-180`) takes only `source`, `mountPoint`
  and `tag`. microvm.nix's defaults then apply: `proto = "9p"` and
  `readOnly = false`, although the option's text says "virtiofs tag".
  microvm.nix itself supports `readOnly`, which passes `--readonly` to
  virtiofsd (`nixos-modules/microvm/options.nix:435`).
- **A share under the owner's home cannot be read at all.** The home is
  `drwx------`, and a permanent machine runs as the module's `microvm` user,
  not as the owner.
- **Nothing stops the obvious mistakes.** nixarchy.microvm only *warns* on
  the whole home (`Model.js:1027`). The CLI and the module accept `$HOME`,
  `~/.ssh` or `/run/agenix` as a share without a word.

## Proposed outcome

- **Disposable:** `nixarchy vm create <name> --share <host-dir>:<guest-dir>[:ro|:rw]`,
  repeatable and stored with the VM, so every `run` uses it. `list --json`
  reports each VM's shares.
- **Permanent:** `shares.*.readOnly`, defaulting to `true`, and the share
  served over virtiofs.
- **Read-only by default, with a writable overlay in the guest.**
  - The guest can write and build in a shared folder.
  - Its writes live in memory and vanish when the VM stops.
  - The host files never change.
  - `:rw` (or `readOnly = false`) is explicit, and the only way to write
    through.
- **A share under the owner's home works without loosening its
  permissions.**
- **Refused, for both kinds:** the whole of `$HOME`, `~/.ssh`, `~/.gnupg`,
  the 1Password CLI's config, and `/run/agenix`. Secrets reach a guest
  through #2026 and #2027 instead.
- **The agent skills say how,** in the same PR (epic rule):
  - `microvm-sandbox` (#2037), or a stub of it if #2037 has not landed;
  - `ai-mirror`'s VM path, where it mentions `/mnt/host`.

## Affected users and systems

- Anyone using `nixarchy vm`, and every permanent machine that declares
  `shares`. Existing declarations become read-only by default (see Open
  questions).
- **Agents** that test in VMs, through the CLI now and through the MCP server
  (#2030) later.
- **Code:**
  - `pkgs/microvm.nix`: the CLI;
  - `modules/microvm/guest.nix`: the guest overlay;
  - `modules/services/microvm.nix`: the permanent-machine shares;
  - `tests/microvm-template.nix` and `tests/microvm-mutations.sh`;
  - the skills.
- **nixarchy.microvm** (#59) follows later, with a read-only switch per share.
- **Hosts:** p620 and razer through the usual edge, bump and deploy. p510 is
  not part of testing without the owner's OK.

## Constraints

- **One closure per template stays.** A share must not force a per-VM build.
  Per-VM shares use relative slots resolved against the runner's directory,
  the way `share` already does.
- **#1076 stays true.** The guest must never be able to write the VM's own
  directory (`current`, the runner). Every new share points outside it.
- **No `security_model`-less writable 9p share of a host path.** That is the
  hole #1076 closed for `share/`. New shares use virtiofs, or a read-only
  share.
- **The owner's home permissions are not loosened.** No `chmod` of `~`, and
  no ACL added to it.
- **Disposable VMs stay root-free.** Whatever serves a share for them runs as
  the user.
- The store share and `/mnt/host` are unchanged. `list --json` only gains
  fields (#762).
- The refused-path list is defined once and used by both the CLI and the
  module.

## Decisions

The owner approved the recommendations on 2026-12-01:

1. **Existing permanent machines' shares turn read-only on upgrade**
   (`readOnly` defaults to `true`), with a release note. A machine that
   really writes through says `readOnly = false`.
2. **A disposable VM has four fixed share slots,** `work0` to `work3`.
3. **The overlay's upper layer is tmpfs,** lost at shutdown. Keeping it on a
   volume is a later option.
4. **The whole of `$HOME` stays refused,** even read-only.

## Open questions

1. **Existing permanent machines with `shares`:** should they turn read-only
   on upgrade (`readOnly` defaults to `true`)?
   - Options: (a) default `true`, with a release note, since a machine that
     really writes then has to say `readOnly = false`; (b) default `false` for
     now, and `true` in a later release.
   - Recommendation: (a). Read-only is the safe state, and the owner's
     machines can be checked before the deploy.
2. **How many shares can a disposable VM have?** A shared runner needs fixed
   slots.
   - Options: (a) a small fixed number of slots, such as four (`work0` to
     `work3`); (b) one slot that mounts a host directory of symlinks.
   - Recommendation: (a). Four is simple to test, and covers a worktree plus
     a few config folders.
3. **Where does the overlay's upper layer live?**
   - Options: (a) tmpfs, lost at shutdown; (b) on the VM's volume, kept
     across runs.
   - Recommendation: (a), with (b) as a later option. Losing the writes is
     the point of a sandbox.
4. **Is refusing the whole of `$HOME` too strict?** A user may want all of
   it, read-only.
   - Recommendation: keep it refused. Even read-only, `$HOME` holds keys and
     sessions an agent could read and exfiltrate. Share the folders you need.
