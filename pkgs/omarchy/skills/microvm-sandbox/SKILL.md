---
name: microvm-sandbox
description: Create, run, and clean up disposable Nixarchy MicroVMs for isolated builds, tests, and agent workloads. Covers templates, file staging, and worktree sharing.
---

# Disposable Nixarchy MicroVMs

For graphical desktop testing, follow [ai-mirror](../ai-mirror/SKILL.md)
and its consent flow before starting a desktop VM.

## Choose a template and run it

- `nixarchy vm templates` shows built-in templates and registered host profiles. Use
  `nixarchy vm templates --json` and `nixarchy vm list --json` for automation.
  Check the installed capabilities with `nixarchy vm <subcommand> --help`.
- `nixarchy vm mcp` serves this guide over local stdio. A host-configured
  client launcher supplies its private owner file with
  `nixarchy vm mcp --owner-file "$owner_file"` when it needs VM tools.
  Use that launcher so stop and removal are scoped to the client's own
  disposable VMs. Older clients can read this guide from disk.
- `nixarchy vm create "$vm"` selects the default `shell` template. Put
  `--template` after the name to select another template, for example
  `nixarchy vm create "$vm" --template python`.
- Select an owner-registered dev twin the same way, for example
  `nixarchy vm create "$vm" --template portable` when `portable` is listed.
  It activates the owner's reviewed Home Manager modules in the guest's
  `/home/dev`. Shares, credentials and agent forwarding each need their own
  grant. For profile setup, see the [Sandboxes manual](https://olafkfreund.github.io/nixarchy/manual/sandboxes#reuse-a-development-environment).
- `nixarchy vm run "$vm"` attaches to the guest console. For a background
  VM, put `--detach` before the name with `nixarchy vm run --detach "$vm"`.
- When the operator requests signing, use `nixarchy vm run --ssh-agent --gpg-agent "$vm"`
  with just the requested flags. SSH uses the caller's agent and GPG its extra socket.
  Guest root can request signatures until stop, even after console detach. Signatures
  survive teardown. Agent templates still block SSH Git remotes. Read active lanes
  from the per-VM `forwarding` array in `nixarchy vm list --json`.
  Attach later with `nixarchy vm console "$vm"` and use Ctrl-] to detach.
- A `nixarchy-clone` VM is a clean desktop signed in as the owner. It exists
  only where the owner set `programs.ai-mirror.testDesktop.enable`; if it is
  not listed, ask the owner, and never write that setting yourself. To run the
  owner's own nixarchy code in it, use
  `nixarchy vm create "$vm" --template nixarchy-clone --checkout ~/src/nixarchy`.
- A clone forwards both agents by default. Leave one out with
  `nixarchy vm run --no-ssh-agent "$vm"` or `nixarchy vm run --no-gpg-agent "$vm"`.
- Drive a running clone's desktop over MCP with `nixarchy vm mcp-connect "$vm"`,
  which sends that launch's token; register it once with
  `claude mcp add ai-mirror-"$vm" -- nixarchy vm mcp-connect "$vm"`.
- `nixarchy vm set-template "$vm" python` switches a stopped VM. The next
  run uses the new selection. If volumes exist, the switch is refused by default.
  Use `nixarchy vm set-template "$vm" python --keep-volumes` only when you
  intend to reuse the volumes and have checked their compatibility.

Use `agent` when the workload should reach only destinations you approve.
The guest firewall routes outbound access through an allowlisting proxy.
Before boot, list approved hostnames one per line in the VM's host-side
`policy/allow-hosts`. A hostname also permits its subdomains. With an empty
or missing file, `agent` denies all destinations. Use `agent-claude` when
you need the bundled Codex or OpenCode clients. If authorized to use unfree
software, launch with `NIXPKGS_ALLOW_UNFREE=1 nixarchy vm run "$vm"` to include
Claude Code. The template uses the same proxy with Anthropic, OpenAI, and
GitHub endpoints already allowed. Workloads can send data to allowed hosts.

## Stage files

The guest mounts the host's `/nix/store` read-only. For file transfers, use
the VM's `share/` directory, mounted read-write in the guest at `/mnt/host`.
Get the VM directory from the `dir` field in `nixarchy vm list --json`. Copy
task inputs into its `share/` and retrieve outputs from there before cleanup.
For an owner-labeled VM, `/mnt/host` contains read-only launch metadata.
Use an explicit worktree share for task files in those VMs.
Guest workloads can read staged files and any credentials you grant them.
Stage only task-specific files and give authorized workloads narrowly scoped,
short-lived credentials.

## Giving a workload a credential

For an authorized credential, import into the named disposable VM before
launch, for example `nixarchy vm secret import "$vm" API_TOKEN --stdin < "$token_file"`.
Use `--op FIELD` or `--agenix ABSOLUTE_PATH` when host policy grants that
source. In the guest, start the workload as `dev` with
`nixarchy-secrets-shell -c 'exec my-tool'`. Inspect names on the host with
`nixarchy vm secret list "$vm"`. Clearing with `nixarchy vm secret clear "$vm"`
takes effect on the next launch. The workload can retain a copy.

## Run and clean up a task

For a task, follow the named cleanup below. The host operator can use
`nixarchy vm stop-agents` to request a graceful stop for all currently
running agent-owned disposable guests on this account.

Use a unique task name that starts with an ASCII letter and contains only
ASCII letters, digits, hyphens, or underscores, up to 40 characters. In a
Bash task script, register cleanup after `create` succeeds so a failed
creation cannot trigger removal of someone else's VM.

```bash
set -o pipefail
vm="sandbox-build-$(date +%s)-$$"
nixarchy vm create "$vm" || exit 1

cleanup() {
  local attempt
  for attempt in {0..30}; do
    if timeout 5s nixarchy vm list --json |
      jq -e --arg vm "$vm" 'any(.[]; .name == $vm and .running == false)' >/dev/null; then
      nixarchy vm rm "$vm" && return 0
      break
    fi
    if [ "$attempt" -eq 0 ]; then
      timeout 10s nixarchy vm stop "$vm" || break
    fi
    [ "$attempt" -eq 30 ] || sleep 1
  done
  printf 'Retained VM %s. Check its status before retrying cleanup.\n' "$vm" >&2
  return 1
}
trap 'cleanup || exit 1' EXIT

nixarchy vm run --detach "$vm" || exit 1
nixarchy vm wait-ready "$vm" --timeout 120 || exit 1
nixarchy vm exec "$vm" --result-fd 3 -- printf '%s\n' 'literal argument' 3>result.json
```

Use `nixarchy vm console "$vm"` for an interactive session. With
`nixarchy vm exec`, every argument after the program passes through
literally. The result descriptor distinguishes a guest exit of 125 from
a transport failure. If the record is incomplete or says the outcome is
`unknown`, inspect guest state before repeating the command.

`nixarchy vm stop "$vm"` requests shutdown and waits for the runner to exit.
It repeats the request for up to 60 seconds by default and fails if the guest
is still up. `NIXARCHY_VM_STOP_TIMEOUT` changes the limit up to 180 seconds.
Wait until `nixarchy vm list` shows the VM as `stopped` before calling
`nixarchy vm rm "$vm"`. Bound the wait and report the retained VM by name if
shutdown or removal fails. `nixarchy vm stop --force "$vm"` makes QEMU quit
at once, without a guest shutdown, so unsynced writes on the VM's volumes
are lost. Use it only after a graceful stop has failed, and say so in your
report.
Removal deletes the VM's staging files and volumes. Copy out what you need
before leaving the task script.

For an existing name that follows the older naming rule, use
`nixarchy vm stop -- <name>`, wait until it is stopped, then use
`nixarchy vm rm -- <name>`. Pass the name literally after `--`.

## Sharing folders

Create the VM from the worktree you intend to share:

```sh
vm="test-worktree-$(date +%s)-$$"
nixarchy vm create "$vm" --share "$(pwd -P):/work"
```

You can add up to four shares. A share is read-only by default. The guest
can write through an overlay in memory, and its changes vanish when the
VM shuts down. Add `:rw` only for a worktree you mean to change on the host.
For a labeled VM, select an exact registered Git worktree before granting
write access.

```sh
worktree=$(git rev-parse --show-toplevel) || exit 1
nixarchy vm create "$vm" --owner "$agent_id" --worktree "$worktree" --share "$worktree:/work:rw"
```

Use an operator-assigned `agent_id` and a fresh VM name for this command.

The whole home directory is refused. The CLI also refuses shares that
overlap `~/.ssh`, `~/.gnupg`, `~/.config/op`, `~/.password-store`,
`/run/agenix`, `/etc/ssh`, `/root`, or the VM state directory. These
paths hold credentials or host-owned VM state. A VM does not protect
what you share. Check the worktree for credentials before exposing it,
even read-only.

The guest path must be absolute, use only letters, digits, `.`, `_`, `-`
and `/`, and contain no `..`. It may not be, sit inside, or contain `/nix`,
`/mnt/host`, `/mnt/.work`, `/mnt/.share`, `/proc`, `/sys`, `/dev`, `/run` or
`/etc`. A running VM has one `virtiofsd` per slot, all four, even when fewer
folders are shared: the unused slots serve an empty folder.
