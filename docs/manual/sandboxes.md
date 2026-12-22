---
title: Sandboxes
---

# Sandboxes

`nixarchy vm create shell-1` and, seconds later, `nixarchy vm run shell-1`
puts you at a prompt inside a fresh NixOS — no root, no `nixos-rebuild`, and
nothing left on the machine when you `nixarchy vm rm` it. Try a package set
you do not trust, run a build that wants root, check whether a config
actually boots, reproduce someone's bug report: today, off this feature,
each of those either happens on your real machine or does not happen.

It is [microvm.nix](https://github.com/microvm-nix/microvm.nix) underneath,
booted with your host's `/nix/store` mounted read-only over 9p rather than
copied into a disk image — a sandbox costs megabytes, not gigabytes, and the
packages inside it are the same store paths as the ones outside it.

![The MicroVMs panel running demo-shell: the guest's closure copied and built, streaming into the panel until it reports the VM running in the background](../img/features/microvm.gif)

## What it is not

**Not a desktop VM.** Headless, no display. If you want a GUI machine with a
window and a disk you manage, [virt-manager](other-packages) from the
catalogue is the tool for that — this is a console, and the console is the
whole interface.

**Not a container.** A sandbox boots its own kernel, which is slower to
start than `podman run` and is the entire point: a kernel parameter, a boot
sequence, a module that wants `CAP_SYS_ADMIN` — none of that is answerable
inside a container, on this machine or anywhere else.

**Not a security boundary you should design a threat model around.** The
shared folder is your own home directory's worth of state — a `share/`
directory inside each VM's own, and the guest can write everything under
`/mnt/host` — and KVM escapes exist. Isolation from a package you do not trust yet; not
isolation from an attacker who already has a foothold in the guest.

**Not nixarchy's own test VM.** `nix run .#vm` boots the desktop itself, to
test *this repository*. A sandbox is a machine for you, running whatever
template you picked, and the two share nothing but qemu.

## Turning it on

`nixarchy vm` is a command, not a service — it is installed on every
nixarchy machine, the same as `nixarchy dev init`, so there is nothing to
enable for the disposable half above. What you are turning on by using it is
whatever templates you pick, one machine at a time, and nothing runs until
you do.

**`Nixarchy ▸ Sandbox` opens the MicroVMs panel**, on by default
(Super+Alt+V on a new install): disposable VMs from `nixarchy vm` and the
permanent machines you declare, in one list. Create, run in the background,
attach to the console, stop and remove from there. See
[nixarchy's plugins](plugins#microvms). If you turn the panel off in
Setup → Plugins, the same row opens `nixarchy vm list` in a terminal instead,
and `programs.nixarchy.defaultPlugins.microvm = false` stops nixarchy
installing it.

The menu row is the one thing that needs a moment: `Nixarchy ▸ Sandbox`
is generated into the merged menu defaults at rebuild time, and Omarchy's
shell reads that file once, at login. Rebuilding with this feature already
on your system does not make the row appear in an already-open session —
log out and back in, or `omarchy menu summon vm` from a terminal to skip the
mouse. Search also finds it by alias: type "vm", "sandbox" or "microvm" from
the root of the menu.

## The templates

`nixarchy vm templates` lists the built-in catalogue below and any registered
host profiles. To add your own, see [Reuse a development environment](#reuse-a-development-environment).

| template | what it adds | note |
|---|---|---|
| `shell` | nothing beyond the base guest | the fastest way to a throwaway prompt, and the template every other one starts from |
| `python` | `python3`, `uv`, 3 GiB RAM | ephemeral — `uv venv /mnt/host/.venv` if the venv should outlive the VM |
| `podman` | rootless-capable podman, Docker-compatible | `/var/lib/containers` is a 20 GiB volume that survives a restart; the rest of the root filesystem does not |
| `agent` | `shell` plus git, curl, and an egress allowlist | nothing in the guest reaches the network except through a local proxy that only permits hosts you name — see [Running an agent that cannot phone home](#running-an-agent-that-cannot-phone-home) |
| `persistent` | `shell` plus `/home` on its own volume | the volume goes when the VM does; the root filesystem is still thrown away every boot |
| `node` | `nodejs` (LTS), `pnpm`, 3 GiB RAM | ephemeral — `pnpm install` inside `/mnt/host` if `node_modules` should outlive the VM |
| `agent-claude` | `agent` plus codex and opencode, with the model endpoints and GitHub pre-allowed | `claude-code` only when unfree is allowed — `NIXPKGS_ALLOW_UNFREE=1 nixarchy vm run <name>`, or `allowUnfree` on a permanent machine; never in the public cache |
| `k3s` | single-node k3s server, 4 GiB RAM, 2 vCPU | `/var/lib/rancher` is a 20 GiB volume, so the cluster and its generated token survive a restart; traefik and servicelb off; `kubectl` inside the guest only |
| `hyprland` | a Wayland compositor with `grim`, `tesseract`, `wtype` and an accessibility-forced Chromium, on one 1920x1080 virtual monitor | for testing desktop tooling without a real session. No omarchy shell — this is plain NixOS. The first template that asks for a GPU, and the largest: about 5.2 GiB to realise, so the first run is a long one. The guest renders in software (no host GPU is behind its virtio GPU, #1506), so WebGL and other GL-heavy apps are slow. The compositor is a user service under `start-hyprland`, which exits 0 even when Hyprland fails — `journalctl --user -u hyprland` from the ttyS0 console if a capture comes back empty |
| `hyprland-ai-mirror` | `hyprland` plus ai-mirror, listening on vsock port 7000 | an MCP agent on the host drives this desktop instead of yours. Control is granted without asking — starting the VM is the consent. Each VM picks its own vsock CID, so several can run at once. The first grant after a cold boot takes up to ~20 s, while Hyprland starts. Its ai-mirror still words things as "your real desktop" and "human-confirmed" |
| `nixarchy-desktop` | the stock nixarchy desktop for `dev`, plus ai-mirror on vsock port 7000 | an MCP agent drives nixarchy itself: its keybindings, bar and `omarchy-*` commands. Control is granted without asking — starting the VM is the consent. 8 GiB of RAM, 4 vCPUs, software rendering, a 1280x800 monitor. The largest template (17.7 GiB closure, most of it already in the store of a nixarchy host on the same revision), and its vsock port opens only after omarchy's first run, about 45 s after a cold boot under KVM (longer under TCG); a client that connects earlier fails, so connect after that. Notifications start on do-not-disturb. Its ai-mirror still words things as "your real desktop" and "human-confirmed" |
| `nixarchy-clone` | `nixarchy-desktop` running on a copy of your own home, with your ssh and gpg agents forwarded | a shadow copy of your desktop: your settings, browser profiles and logins. Choosing it is the opt-in, and an agent can create one. Each launch copies `$HOME` minus a denylist (Documents, the llm-index database, VM state, private keys, password stores, caches) plus `~/.config/nixarchy/clone-exclude`; the guest's writes never reach your files. Sessions and plain-text tokens it uses stay valid after it stops. Connect with `nixarchy vm mcp-connect <name>` |

Every template but two is a plain NixOS module — nothing there invents
nixarchy vocabulary. If you outgrow one, copy `module` out of the catalogue
entry into a flake of your own and grow it from the NixOS manual and
microvm.nix's own options reference from there. The exceptions are
`nixarchy-desktop` and `nixarchy-clone`, which are nixarchy itself: outgrow
those from the flake the installer generates.

### Driving one with ai-mirror

Your real desktop and the sandbox are two MCP servers with the same tools.
Add the sandbox next to the one you already have:

```sh
claude mcp add ai-mirror-<name> -- socat - VSOCK-CONNECT:$(cat ~/.local/state/nixarchy/microvm/<name>/vsock-cid):7000
```

Run it after the VM's first start, which is when it picks its vsock CID and
writes it to that file. A declared machine keeps it in
`/var/lib/microvms/<name>/vsock-cid`. The CID never changes after that, so a
VM you delete and create again under the same name gets a new one: add the
server again. If two VMs ever share a CID (a copied VM directory does), qemu
refuses to start the second. Delete its `vsock-cid` and it picks a new one.

Inside the guest, control is granted without asking: starting the VM is the
consent. Your real desktop still asks every time. Stopping the VM is the kill
switch. Several can run at once, each on its own CID.

`nixarchy-desktop` gives the agent nixarchy's own keybindings, bar and
`omarchy-*` commands, so `ai-mirror index` there describes nixarchy rather
than a bare compositor.

Any local user on the host can reach its port, and whoever connects is
granted control: that is `dev` in the guest, with passwordless sudo, the
VM's `share/` folder and its outbound network. On a single-user desktop that
is you; on a shared machine, do not run it. The first grant after a cold
boot takes up to ~20 s, while Hyprland starts.

## What is inside

Every guest, regardless of template, gets the same four things from
`modules/microvm/guest.nix`:

- **A `dev` user**, autologin on the serial console, in `wheel` (not in the
  `agent` templates; see below), with no password — there is no other way in
  (no SSH, no host network surgery), so a password would gain nothing.
- **The host's `/nix/store`**, read-only, mounted over 9p. This is the whole
  reason a sandbox is cheap: no disk image is ever built for it.
- **The network is NAT out, nothing in.** User-mode (SLiRP) networking:
  `curl`, `git clone`, a package fetch all work; nothing on the host, and
  nothing on your LAN, can reach in. No bridge, no tap device, no firewall
  rule to write. The `agent` template is the one that restricts the *outbound*
  half of this.
- **A root filesystem on tmpfs.** Gone at every boot, along with anything
  you installed imperatively with `nix-env` or wrote outside a path a
  template explicitly persists. `shell` and `python` persist nothing at
  all; `podman` persists `/var/lib/containers`; `persistent` persists
  `/home`.

## Sharing a folder

Share a worktree when you create a disposable VM:

```sh
nixarchy vm create test-worktree --share "$(pwd -P):/work"
nixarchy vm run test-worktree
```

Repeat `--share HOST:GUEST[:ro|:rw]` for up to four folders. The default
is `ro`. The guest can write in `/work` through an overlay in memory.
The host files stay intact, and guest writes vanish at shutdown. Use
`:rw` only for a worktree the guest may change on the host. For unlabeled
VMs, use `/mnt/host` for small hand-offs through the staging directory.
An owner-labeled VM gets read-only metadata at that mount. If one folder fails
to mount, the guest still boots and mounts the others. Check
`mountpoint /work` and `journalctl -u nixarchy-work-mounts` in the guest.

Label a disposable VM with `--owner` to identify its owner in the inventory.
To give this VM a writable host folder, select the exact registered Git
worktree with `--worktree`. The writable source must be that worktree root or
a descendant that satisfies the normal share rules.

```sh
worktree=$(git rev-parse --show-toplevel) || exit 1
nixarchy vm create test-worktree --owner "$agent_id" --worktree "$worktree" --share "$worktree:/work:rw"
```

The entire home directory is refused. Shares also cannot overlap the
owner’s `~/.ssh`, `~/.gnupg`, `~/.config/op`, `~/.password-store`,
`/etc/ssh`, `/run/agenix`, `/root`, or the VM state directory. An ordinary
worktree such as `~/src/project` can be shared. The guest can read files
you share even when the host copy is read-only.

The guest path must be absolute, use only letters, digits, `.`, `_`, `-`
and `/`, and contain no `..`. It may not be, sit inside, or contain `/nix`,
`/mnt/host`, `/mnt/.work`, `/mnt/.share`, `/proc`, `/sys`, `/dev`, `/run` or
`/etc`. A running VM has one `virtiofsd` per slot, all four, even when fewer
folders are shared: the unused slots serve an empty folder.

## Giving one disposable VM a credential

After creating the VM, import a value under the environment variable name
your workload expects. Choose one source per import. These examples all
set the same name on a VM called `test-worktree`:

```sh
nixarchy vm secret import test-worktree API_TOKEN --stdin < /private/path/to/token
nixarchy vm secret import test-worktree API_TOKEN --op 'op://Development/Test/token'
nixarchy vm secret import test-worktree API_TOKEN --agenix /run/agenix/test-token
nixarchy vm secret list test-worktree
```

Stdin preserves bytes through EOF, including trailing newlines and empty
values. NUL is refused. The host administrator can grant provider access
with `programs.nixarchy.services.microvm.secretProviders`. For 1Password,
set `opExecutable` to the trusted CLI and list exact field references in
`opFields` under the account that holds them. For agenix, set `agenixRoots`
to the permitted runtime directories and give the caller read access to
the specific file. Keep values out of the flake and ordinary shares.

Launch with `nixarchy vm run test-worktree`. Inside the guest, `dev` can
read the snapshot at `/run/nixarchy-secrets`. Run `nixarchy-secrets-shell`
to start a shell with those values in its environment. For one workload,
use `nixarchy-secrets-shell -c 'exec my-tool'`.

Importing a replacement or running `nixarchy vm secret clear test-worktree`
changes the next launch. The running guest keeps its read-only snapshot.
If a prebuilt runner lacks the secrets mount, a configured VM needs a
rebuilt runner before it can launch. Removing a stopped VM with
`nixarchy vm rm test-worktree` deletes its private credential state.

Use short-lived credentials scoped to the task. A workload can copy a
credential, and sufficiently privileged guest processes can inspect its
environment. Clearing the VM cannot revoke a copy. Revoke it at the
provider if needed.

## A shadow copy of your desktop

`nixarchy-clone` boots the desktop template with a copy of your home in it:
your Hyprland settings, theme, application profiles and logins. It is for
testing and for work done on your behalf, by you or by an agent; agents can
create one through the MCP server like any other template.

```sh
nixarchy vm create shadow --template nixarchy-clone
nixarchy vm run shadow
```

Each launch copies your home with rsync into the VM's directory
(`~/.local/state/nixarchy/microvm/shadow/home`), then serves that copy
read-only. The guest puts a writable layer in memory over it at `/home/dev`,
so dev can change anything, and the changes are gone at the next boot.
Nothing the guest does reaches your real home. Your own user profile
(`/etc/profiles/per-user/$USER`) is on dev's PATH, without the host's system
extras. Home Manager does not run for dev: your copied files are the config.

### What is left out

This list is built in, and is applied verbatim:

```text
- *.ppk
- *.p12
- *.pfx
- /Documents
- /.local/state/llm-index
+ /.ssh/
+ /.ssh/config
+ /.ssh/config.d/
+ /.ssh/config.d/**
+ /.ssh/known_hosts*
+ /.ssh/authorized_keys
+ /.ssh/*.pub
- /.ssh/**
+ /.gnupg/
+ /.gnupg/pubring.kbx
+ /.gnupg/trustdb.gpg
+ /.gnupg/gpg.conf
+ /.gnupg/gpg-agent.conf
+ /.gnupg/dirmngr.conf
+ /.gnupg/sshcontrol
+ /.gnupg/common.conf
+ /.gnupg/public-keys.d/
+ /.gnupg/public-keys.d/**
- /.gnupg/**
- /.config/op
- /.password-store
- /.config/sops
- /.age
- /.config/age
- /.config/syncthing
- /.local/state/syncthing
- /.config/systemd/user
- Singleton*
- /.cache
- /.local/share/containers
- /.local/share/Trash
- *.qcow2
- *.img
- *.iso
```

`+` lines are the only files kept in `.ssh` and `.gnupg`: no private key is
copied. The CLI also leaves out your VM state directory, anything a symlink in
your home points to that is listed above (`notes -> Documents`), and the
mount points below your home. It refuses to start when a file in your home is
a hard link to a left-out file, or when a mount shows your whole home.

To leave more out, list paths in `~/.config/nixarchy/clone-exclude`, one per
line, relative to your home:

```text
/.ssh/github_work
/Projects/client-x/
```

Only paths go in that file: a line that looks like an rsync rule is refused.

Before the guest starts, the copy is scanned for private keys (PEM `PRIVATE
KEY` blocks and age secret keys). A hit refuses the launch and names the files;
add them to your exclude file and run again. A launch over 40 GiB is refused
too and lists the five largest entries; leave them out or pass
`--clone-max-gib N`. rsync may warn that a file vanished while it copied: the
copy is of a running home, taken file by file, not a snapshot.

### What is copied on purpose

Plain-text tokens are copied, so the clone is logged in where you are:
`.config/gh/hosts.yml`, `.aws/credentials`, `.netrc`, `.git-credentials`,
`.kube/config` and every browser and application session. Encrypted
password-manager stores (`.config/1Password/`, `*.kdbx`) are copied too;
list them in your exclude file if you do not want them there.

Your login keyring is copied locked. To unlock it in the guest, give the VM
its password: `nixarchy vm secret import shadow KEYRING_PASSWORD --stdin`. That
password then sits in the VM's secret state, readable by anything running as
dev in the guest, until you clear it.

To unlock every clone without typing the password, let the host name a file
that holds it, for example an agenix secret readable by your account only:

```nix
programs.nixarchy.services.microvm.cloneKeyringPasswordFile =
  config.age.secrets.login-keyring-password.path;
```

Every launch of a clone reads that file again, so a changed password needs no
step per VM, and the value is not kept in the VM's secret state. A password you
imported by hand wins. If the file is missing or unreadable, the launch says so
and goes on with the keyring locked. If the password is wrong, the clone shows
a notification.

Either way the password is not hidden from the clone. Like every VM secret, it
is in the environment of whatever `nixarchy-secrets-shell` and `nixarchy vm
exec` start there. On the host, any program running as you can read the file.

### Agents and MCP

A clone forwards your SSH and GPG agents by default, so signing works without
copying keys. Turn either off with `--no-ssh-agent` or `--no-gpg-agent`. Over
MCP, leave `forwarding` out for this default; a list, `[]` included, forwards
exactly the agents it names.

The guest's ai-mirror listener asks for a token each launch makes. Connect
with `nixarchy vm mcp-connect shadow`, which sends it for you:

```sh
claude mcp add ai-mirror-shadow -- nixarchy vm mcp-connect shadow
```

### Limits

- The network is open, as on the desktop template.
- A writable share is outside the no-write-back guarantee: the guest writes
  straight to it. `/home/dev` itself cannot be a share target.
- The hard-link and mount-point checks run at launch. A hard link or bind
  mount your host processes make in a live share afterwards is not caught.
- Logging in from a second machine can rotate a token, and services that track
  devices may notice the clone or sign the session out.
- The copy is crash-consistent at best: an app writing its database during the
  copy can leave it torn in the clone.
- The copy stays on disk, in the VM's directory, until `nixarchy vm rm`.
  Sessions and tokens used from the guest outlive it: revoke them at the
  provider if needed.
- The first copy can take minutes. While it runs, `stop`, `rm`, `list` (CLI
  and MCP) and `stop-agents` for that VM wait for it (`stop-agents` gives up
  after 30 seconds and says so), and an MCP `run` blocks until it ends, which
  can be longer than a client's tool timeout. Start the first launch from the
  CLI.

## Running an agent that cannot phone home

The `agent` template exists for one job: running an AI coding agent — or any
program you are willing to let loose on a checkout but not on your network —
where the filesystem boundary is not the only boundary.

The filesystem half is the same one every template gets, and it is the strong
half: the guest sees your host `/nix/store` read-only, its staging directory
at `/mnt/host`, and any folders you explicitly share. Those folders are
read-only on the host by default.

What `agent` adds is the network. Every other template inherits "NAT out,
nothing in", which is no constraint at all on a process you are running
*because* you do not fully trust it. Here, the guest's own firewall drops
everything outbound except the local proxy's traffic, and the proxy refuses
any host you did not name.

You name them one per line in the VM's host-side `policy/` directory before
you start it. The guest sees this directory read-only at `/mnt/agent-policy`:

```sh
nixarchy vm create review-bot --template agent
cat > ~/.local/state/nixarchy/microvm/review-bot/policy/allow-hosts <<'EOF'
api.anthropic.com
github.com
EOF
nixarchy vm run review-bot
```

Subdomains of a listed host are allowed (`github.com` covers
`api.github.com`), nothing else is, and `#` starts a comment. Inside the
guest, `http_proxy` and `https_proxy` are already set, so `curl`, `git`,
`pip`, `uv`, `npm` and every model SDK route through the proxy without being
told.

**No file, or an empty one, adds no hosts.** The `agent` template then denies
all destinations. `agent-claude` still allows its built-in model and GitHub
hosts. If your agent cannot reach its own API, check the policy path first.

### What this does and does not contain

It **does** stop a process in the guest from reaching anything but the hosts
you listed. Not by asking it politely — there is no socket to the outside
world for any user but the proxy's, DNS included, so an agent cannot resolve
a name, let alone open a connection. DNS tunnelling is off the table for the
same reason.

It **does not**:

- **Stop data leaving through an allowed host.** You allowed your model
  endpoint; everything you hand the agent goes there. That channel is the
  point of the exercise, and an allowlist cannot tell a prompt from an
  exfiltration.
- **Work for `ssh://` git remotes.** The proxy speaks HTTP `CONNECT` and is
  restricted to port 443. Use an `https://` remote and a token.
- **Verify what is on the other end of an allowed name.** The allowlist
  matches the hostname the client asks for; TLS is end to end, so nothing
  here inspects or re-signs it. That is the right trade — a sandbox that
  terminated your TLS would be a sandbox that could read your model traffic.
- **Survive root inside the guest, mostly.** `dev` is not in `wheel` here
  (#1083), and DHCP is allowed only to SLiRP's own server and its broadcast
  renewals, not to any address on port 67. A process that gains root some
  other way -- a kernel bug, for instance -- can still flush the ruleset. It
  still cannot leave the VM, which is the boundary that matters, but treat
  the allowlist as a policy for an agent doing what agents do, not as a cage
  for an attacker with guest root: root can flush the guest's nftables
  ruleset. The ordinary `dev` user cannot edit the host policy through the
  read-only share.
- **Restrict the work directory.** Use an explicit share for an owner-labeled
  VM. In an unlabeled VM, keep only task data in the writable staging
  directory. Keep policy files in `policy/`.

### And when it does get out and break something

Worth saying once, because nobody markets it and it is free: on a NixOS
machine an agent's damage to the *system* is undone by

```sh
sudo nixos-rebuild --rollback switch
```

or by picking the previous generation in the boot menu. Whatever it added,
removed or reconfigured through the system's own configuration is gone, in
one command, atomically. That is not a sandbox — it does not touch your home
directory, your git working tree, or anything installed imperatively — but it
is the reason "let an agent edit my configuration" is a much smaller bet here
than on a distribution where it is not reversible.

## Getting back in, stopping, destroying

To let the guest sign with your host agents for one run, use
`nixarchy vm run --ssh-agent --gpg-agent shell-1`. Either flag works alone
or with `--detach`. SSH uses the invoking shell's `SSH_AUTH_SOCK`. GPG uses
the invoking user's agent extra socket. The guest needs no private key files.

Any process with access to the guest socket, including guest root, can ask
the agent to sign. Leaving a detached console keeps that access open.
`nixarchy vm stop shell-1` revokes it before guest shutdown. Signatures
already issued stay valid. Agent templates still allow only HTTPS egress,
so SSH Git remotes remain blocked.

`nixarchy vm list` names the active agents. In `list --json`, each VM has
a `forwarding` array in SSH then GPG order, for example `["ssh","gpg"]`.
The array is empty during startup and after revocation.

```sh
nixarchy vm list                  # what you have, and which are running
nixarchy vm run shell-1           # attach again — Ctrl-A X leaves the
                                   # console without stopping the VM
nixarchy vm stop shell-1          # ask it to shut down
nixarchy vm rm shell-1            # delete it and its state
```

### When a VM does not stop

`nixarchy vm stop` sends the guest an ACPI power-off. A power-off that
arrives while the guest is still booting is lost, so `stop` sends it again
every 10 seconds. If the guest is still up after 60 seconds, `stop` gives up
with an error that names the VM. A guest that is still running can be
stopped again. The command reports success once the runner has exited.

- `NIXARCHY_VM_STOP_TIMEOUT=<seconds>` changes the 60-second limit, up to
  180 seconds for a guest that needs longer to shut down cleanly.
- The limit starts once `stop` has the VM. A `stop` issued while
  `run --detach` is still building that VM waits for the build first.
- `nixarchy vm stop --force shell-1` makes QEMU quit at once, with no guest
  shutdown. Anything the guest had not written to its volumes is lost, so
  use it only when a normal stop has failed. A VM whose runner has no QEMU
  control socket, such as a host profile's own runner, is refused rather
  than reported as stopped.

`nixarchy vm stop-agents` requests a graceful stop for the current host
user's running agent-owned disposable VMs. The host checks that each
selected launch still matches before it sends the request. The command
reports changed or failed targets by name and preserves the VM state and
volumes. Check `nixarchy vm list` to see when each guest finishes stopping.

A second `run` of a name that is already attached refuses rather than racing
a second qemu over the same shared directory — you get "already running",
not a wedged guest.

### In the background, and back in later

```sh
nixarchy vm run --detach shell-1  # build here, then run it with no terminal
nixarchy vm console shell-1       # attach — Ctrl-] leaves it running
nixarchy vm set-template shell-1 python   # a stopped VM, rebuilt next run
```

`--detach` builds in front of you, so a build error is yours to read. Then a
user unit, `nixarchy-vm-<name>`, owns the guest, and the command returns once
the guest holds its lock. If it never does, the command says so and names
`journalctl --user -u nixarchy-vm-<name>`. Ctrl-A X still stops the guest
from its console.

`set-template` refuses while the VM runs, and refuses if the VM has volume
images (`*.img`) the old template made — a k3s disk under a node VM helps
nobody. Pass `--keep-volumes` to switch anyway.

### Run a guest command

```sh
nixarchy vm run --detach test-worktree
nixarchy vm wait-ready test-worktree --timeout 120
nixarchy vm exec test-worktree --result-fd 3 -- printf '%s\n' 'literal argument' 3>result.json
```

`wait-ready` waits for the current launch to accept commands. Its default
timeout is 30 seconds. `exec` runs the program as `dev` in the guest home
with scoped credentials and the signing lanes selected for that launch.
Arguments after the program are literal. Commands cannot gain privileges
through `sudo` or a set-user-ID program.

Stdin, stdout and stderr remain separate. The optional result descriptor
must be writable and numbered 3 or higher. A complete `exit` record gives
the guest exit status, including 125. A `transport` record distinguishes
failure before dispatch from an `unknown` outcome. If the record is
incomplete or the outcome is unknown, inspect the guest before repeating
the request.

### Connect a coding agent over MCP

On a Nixarchy host with `programs.nixarchy.mcp` enabled, Home Manager
registers the `nixarchy-vm` server for Claude Code, Codex, and OpenCode. It
also registers Pi when the installed version supports MCP. Reopen the
client after activation so it reads the registration.

Each registered client gets its own persistent identity under
`$XDG_STATE_HOME/nixarchy/vm-mcp/owners`. The client labels its disposable
VMs on creation, and the host checks that identity before the client can
stop or remove a VM. Direct operator commands retain their usual behavior.
Shares, credentials and signing agents still require a per-VM grant.

Clients with MCP Skills support can fetch the sandbox guide over the same
connection. Other clients can read the installed `microvm-sandbox` skill
from their normal skills directory. Use plain `nixarchy vm mcp` over stdio
when you only need the guide.

### For scripts: `--json`

`nixarchy vm list --json` includes `name`, `template`, `running`, `dir`,
`shares`, `secrets`, `forwarding`, `timing` and `owner`. The owner is
`null` for an unlabeled VM. Each share reports its `host`, `guest`, and
`mode`. A VM with no extra folders reports `shares: []`. `timing` is the last
run's `{build_ms, start_ms, source, at}`, or `null` before the first run:
`build_ms` is the build step, `start_ms` the time until the runner was up
(`null` for an attached run), `source` is `prebuilt` or `flake`, and `at` is
the Unix time.

`nixarchy vm templates --json` prints `[{"name", "label", "note"}]`. Host
profiles use their name as the label and `Host profile` as the note. Both
formats include built-ins and profiles. The nixarchy.microvm panel relies
on the field names.

## Faster starts

By default, `nixarchy vm run` builds a built-in template's runner with
`nix build github:olafkfreund/nixarchy/<rev>#microvm-<template>`. When the
runner is already built, that step is still a flake evaluation: about 8 s on
a workstation, and it needs the network. To skip it for the templates you use
most, build their runners with the system:

```nix
programs.nixarchy.vm.prebuild = [ "agent-claude" "python" ];
```

After `nixarchy-apply`, `run` builds those templates from their store path
instead, which needs no evaluation and no network, and `list --json` reports
`"source": "prebuilt"` in `timing`.

- **It costs disk.** Each template adds its runner's closure to the system:
  about 1.6 GiB for `shell`, and 17.7 GiB for `nixarchy-desktop`. The
  default is none.
- **The runner is built from this system's inputs.** If your flake makes
  nixarchy's `nixpkgs` follow your own, the prebuilt runner uses that
  `nixpkgs`, which matches the system it ships with.
- **With `NIXPKGS_ALLOW_UNFREE` set**, `run` uses a second runner built with
  unfree allowed: for `agent-claude` that is the one with `claude-code`, and
  for a template with nothing unfree it is the same runner, so it costs no
  extra disk. It is built only when the system allows unfree
  (`programs.nixarchy.allowUnfree`, on by default); without it, an unfree
  run builds as before.
- **It is not used** on a machine without KVM (the TCG runner still
  builds), or when nixarchy came from a dirty tree. Those runs build as
  before.
- **To measure it**, run `tests/bench/microvm-start.sh [template...]` from a
  nixarchy checkout. It creates `bench-<template>`, starts it three times,
  prints the timings and removes it again.

## On-disk layout, and the GC root

Everything a VM has lives at
`~/.local/state/nixarchy/microvm/<name>/`: the template it was created from,
`share/` (writable by unlabeled guests at `/mnt/host`),
`policy/` (read-only to agent guests at `/mnt/agent-policy`, holding
`allow-hosts`), and — after the first `run` —
`current`, a symlink into the store that is also this VM's
garbage-collection root. Both the built-in template build and the host profile
launch register it with Nix to keep the runner and its dependencies available
while the guest uses them over 9p.

### Upgrading from before #1076

Guests used to see this whole directory,
`current` included. That was a way from a guest to your host, as you or as
root. They now see `share/` only. Nothing was moved or deleted: files a
guest wrote before are still one level up, and the guest no longer sees
them. Move work files into `share/`. Recreate any VM that ran untrusted code
before this change: it could already have replaced `current` or planted a
symlink somewhere in its directory, and neither is undone by upgrading.

### Upgrading from before #1100

An old `share/allow-hosts` is ignored. Inspect it and copy only the entries
you still want into `policy/allow-hosts` on the host; the command and guest
journal warn if the old file exists. It is never copied automatically because
the guest could have edited it. An `agent` VM with no policy file reaches
nothing beyond any closure-side defaults. Declarative machines use
`/var/lib/microvms/<name>/policy/allow-hosts`; ordinary host users need root
to maintain it.

The consequence worth knowing: a template dropped from a later release of
this flake keeps running here, for any VM that already built its `current`
link, until you `rm` that VM's directory. There is no separate cleanup step
and no image left behind once you do — `rm -rf` on the directory is the
entire teardown, root included.

### Upgrading: shares are now read-only

Each entry in `machines.<name>.shares` now uses virtiofs and defaults to
`readOnly = true`. Guest writes to those shares are temporary.
Set `readOnly = false` on a share if the guest must write through to the
host. Existing host files are kept. Use an absolute directory path outside the
MicroVM state directory. Guest paths use letters, digits, dots,
underscores, hyphens and slashes. The mount service refuses the same
reserved guest paths as `--share`: `/nix`, `/mnt/host`, `/mnt/.work`,
`/mnt/.share`, `/proc`, `/sys`, `/dev`, `/run`, `/etc`, and any parent of
one.

**If a guest service uses a share, change its ordering.** The folder at your
`mountPoint` is an overlay or bind mount made by
`nixarchy-work-mounts.service`. It has no NixOS mount unit of its own, so
`RequiresMountsFor = [ "/work" ]` alone no longer waits for it: the service
can start early and write underneath, and the mount then hides those files.
In the machine's `modules`, require the mount service and check each path.

```nix
programs.nixarchy.services.microvm.machines.build-box.modules = [
  {
    systemd.services.my-build = {
      requires = [ "nixarchy-work-mounts.service" ];
      after = [ "nixarchy-work-mounts.service" ];
      unitConfig.AssertPathIsMountPoint = [ "/work" ];
    };
  }
];
```

Keep any existing mount requirements for parent storage. The mount service
can succeed with an individual share missing. List each required share in
`AssertPathIsMountPoint` so systemd checks it before setting up the consumer's
private mount namespace or running its start commands. If a share is missing,
systemd refuses to start `my-build`. Read `journalctl -u nixarchy-work-mounts`
in the guest, fix the share, rebuild, and restart the machine. Restarting the
mount service by itself can stack a second layer over mounted shares.

## The declarative half

Everything above is the machine you create and destroy on a whim. For one
you want to *keep* — up at every boot, without you starting it —
`programs.nixarchy.services.microvm` is the other half of this feature,
off by default:

```nix
programs.nixarchy.services.microvm = {
  enable = true;
  machines.build-box = {
    template = "podman";
    memory = 4096;
    cores = 2;
    sshPort = 2222;
  };
};
```

For a declarative machine, `machines.<name>.memory` defaults to `null`.
Leave it unset to use its template's RAM setting (`agent` uses 2560 MiB),
or 1024 MiB for a template without one. Disposable VMs keep microvm.nix's
512 MiB default when their template does not set memory. An explicit
`machines.<name>.memory` uses `mkForce` and overrides `microvm.mem` even in
`machines.<name>.modules`.

A declarative machine gets a forwarded SSH port compiled into its own
closure — the one door the disposable half deliberately does not have,
since every disposable VM of a template shares one closure and so cannot
each carry a different port. State lives under `/var/lib/microvms/<name>`,
root's to manage, and the machine comes up under systemd the moment you
rebuild. Turning this on for the first time also grants the `kvm` group to
`programs.nixarchy.user` (or whoever `programs.nixarchy.services.microvm.user`
names) and switches on `microvm.host.enable` upstream — both stay off, and
nothing about a machine you have not declared runs, until `machines`, or a
`microvm.vms` of your own, is non-empty. If you run only imperative
`microvm -c` machines, set `microvm.host.enable = true` yourself.

### Reuse a development environment

A dev twin activates your selected Home Manager modules in the guest-owned
`/home/dev`. Pin a Home Manager revision compatible with the guest's pinned
nixpkgs. If your flake supplies that nixpkgs, have both `nixarchy` and
`home-manager` follow it. Pass `inputs` to this host module through
`specialArgs`. Set `home.stateVersion` for the guest and keep it stable across
upgrades.

Write a portable module for the guest and name any exclusions explicitly.
`mkDevTwin` removes excluded names before Home Manager imports the selection
and rejects unknown names. Review selected modules and their changes,
including transitive imports, file sources, packages, services and activation
actions. Keep private content out of store inputs. The guest can read the
shared host store through its read-only backing mount.

Add this module to a host with `programs.nixarchy.enable = true`. It uses
one selection for a permanent `dev-twin` machine with KVM and a disposable
`portable` profile with TCG. `./host-home.nix` represents an existing
host-only module.

```nix
{ inputs, pkgs, ... }:
let
  nixarchy = inputs.nixarchy;
  twin = nixarchy.lib.mkDevTwin {
    homeManagerModule = inputs.home-manager.nixosModules.home-manager;
    portableModules = {
      cli = { pkgs, ... }: {
        home.stateVersion = "26.05";
        home.packages = [ pkgs.git pkgs.ripgrep ];
        programs.bash.enable = true;
        programs.bash.shellAliases.gs = "git status --short";
        xdg.configFile."git/ignore".text = "*.local\n";
      };
      hostOnly = ./host-home.nix;
    };
    exclude = [ "hostOnly" ];
  };
in
{
  programs.nixarchy.services.microvm = {
    enable = true;
    machines.dev-twin = {
      template = "shell";
      modules = [ twin ];
    };
    profiles.portable.tcg = nixarchy.lib.mkMicrovm {
      system = pkgs.stdenv.hostPlatform.system;
      template = "${nixarchy}/modules/microvm/templates/shell.nix";
      modules = [
        "${nixarchy}/modules/microvm/work-slots.nix"
        "${nixarchy}/modules/microvm/disposable-tcg.nix"
        twin
      ];
    };
  };
}
```

For a caller with writable `/dev/kvm`, register `profiles.portable.kvm` with
the same runner declaration and omit the `disposable-tcg.nix` module from
that variant. You can register both. Hosts using only disposable profiles
can omit `enable = true` and `machines.dev-twin`. Apply the host configuration,
then select the registered profile and run it.

```sh
nixarchy vm create twin --template portable
nixarchy vm run twin
```

The twin uses its own home and activation state. Project directories, scoped
credentials and per-run SSH or GPG forwarding each require an explicit grant.
Use the separate controls in [Sharing a folder](#sharing-a-folder),
[Giving one disposable VM a credential](#giving-one-disposable-vm-a-credential)
and [Getting back in, stopping, destroying](#getting-back-in-stopping-destroying).

See also: [Per-project environments](per-project-environments) for the
other "an environment vs. a machine" tool on this desktop — devenv answers
"I want this directory's toolchain," a sandbox answers "I want a machine."
