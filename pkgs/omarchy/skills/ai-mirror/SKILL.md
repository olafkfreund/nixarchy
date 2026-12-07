---
name: ai-mirror
description: >
  REQUIRED before driving a graphical desktop with the ai-mirror MCP tools —
  testing an app by clicking through it, taking screenshots of it, typing into
  its UI. It first asks whether to use a disposable microVM or this host's real
  desktop, and never starts a VM or asks for control before the answer.
  Triggers: test this app, test this application, try it on the desktop, click
  through, drive the UI, ai-mirror, microvm, in a VM, screenshot the app.
  For configuring the desktop itself use `nixarchy`.
---

# ai-mirror: a disposable VM or the real desktop

## 1. Ask first

Ask one question, then wait for the answer:

> Test in a disposable microVM (`nixarchy-desktop`), or on this host's real desktop?
> - **microVM:** nothing on your desktop is touched and control needs no dialog; the first run can be a long build and rendering is software-only.
> - **Real desktop:** instant and with the real GPU, but it moves your mouse and keyboard, and you approve a dialog.

If the person has already stated a standing preference, follow it without asking.
Do not start a VM or call `control` before the answer.

## 2. Host path

1. `ai-mirror index` first (keys, plugins, gotchas for this machine).
2. `control {mode: agent}` asks a human. Poll `status` until `owner` is `agent` or `off`; `off` means no. Say so and stop.
3. Prefer `shell_state`, `windows` and `a11y_find` to screenshots. Use the frame of the latest screenshot for `input`.
4. After a keypress that should open something, confirm with `wait` before depending on it.
5. `control {mode: off}` when done.

Rules: `not_owner` or `stale_generation` means the human stopped you, or another client holds control (a grant belongs to the connection that asked): stop, observe, never retry blindly. `wrong_target`: you still have control but aimed wrong; observe and aim again. An `input` error with `delivered`/`of` means part of the batch landed; observe before retrying.

## 3. VM path

See [microvm-sandbox](../microvm-sandbox/SKILL.md) for the VM lifecycle,
file staging, and bounded cleanup. Record the task's literal VM name for
later commands, which may run in a new shell.
When using the host-configured `nixarchy-vm` MCP server for the VM lifecycle,
keep the same per-task VM and follow the graphical control choice above.

```sh
vm="mirror-app-test-$(date +%s)-$$"
printf 'Task VM: %s\n' "$vm"
nixarchy vm create "$vm" --template nixarchy-desktop --share "$(pwd -P):/work" &&
  nixarchy vm run --detach "$vm"                            # then wait ~45 s for the vsock port
```

- After the operator chooses a disposable VM, use an owner-registered profile
  only if the operator wants it and its runner includes the graphical desktop
  and AI Mirror vsock service. Profile selection gives no access to projects,
  credentials or signing agents by itself.
- If the app needs an authorized credential, import it into this VM between `create` and `run` using the sandbox skill. Start the app from `nixarchy-secrets-shell` in the guest so the value stays out of desktop input and staging.
- If the operator authorizes host-agent signing, add the requested agent flag to the detached run as described in the sandbox skill. Disconnecting AI Mirror leaves the signing lane active until VM stop.
- Run the example from the worktree you want to share. The guest can write in `/work`, and those writes stay in the guest until shutdown. Omit `--share` when you only need the host’s Nix store.
- Build the app on the host, then `launch` a terminal in the guest (`foot.desktop`) and type the store path into it: MCP `launch` starts only installed desktop entries. Use `nixarchy vm wait-ready "$vm"` before CLI commands. AI Mirror still needs its own desktop connection. For owner-labeled VMs, use an explicit share for hand-offs. The writable `/mnt/host` staging directory belongs to unlabeled VMs.
- Tell the person if the first build is long rather than waiting silently.
- Drive the guest with `mirror-vm`, next to this file (`~/.claude/skills/ai-mirror/mirror-vm`; `~/.agents/skills/…` for other agents; it is not on `PATH`). One call is one connection, so one batch is one session: control is granted automatically, then released at the end.

```sh
~/.claude/skills/ai-mirror/mirror-vm "$vm" steps.json --out ./shots     # "-" reads steps from stdin
```
A `launch` only reports that the desktop entry was activated; it does not say which window appeared, and typing needs a window address. So launch, `wait` for its window class and look in one batch (a `not_confirmed` wait means it has not mapped yet: look again before typing), then type in the next, using the address the first batch's `windows` line printed:

```json
[
  {"tool": "launch", "args": {"desktop_id": "foot.desktop", "timeout": 10, "generation": "@generation"}},
  {"tool": "wait", "args": {"window_class": "foot", "timeout": 10}},
  {"tool": "windows"}
]
```
```json
[
  {"tool": "input", "args": {"generation": "@generation", "window": "0x55d0c0ffee00",
    "actions": [{"type": "type", "text": "echo ok\n"}]}},
  {"tool": "screenshot"}
]
```

`"@last"` is the latest screenshot's frame id. `"@generation"` is the latest generation seen. `"@window"` is the window the latest launch returned; launches by desktop id return none, so it fills only for a launch that does. It is cleared by a launch that did not return exactly one window or by closing it in the batch (`window` with `action: close`, `address: "@window"`; a window that exits on its own stays set, and typing then fails `wrong_target`). Each screenshot is saved as `--out/NN-screenshot.png` (default `.`) and printed as a path; look at it with your image reader. Output is one JSON line per step. A tool error or any other failure stops the batch (exit 1); exit 2 means the VM was never started (no CID file), 3 means no grant within 30 s. A VM that was started and then stopped still has its CID file: that fails as exit 1, "socat closed the connection". Screenshots overwrite earlier `NN-screenshot.png` files in `--out`; give each run its own directory.

## 4. Cleanup

Once the task VM is created, plan to clean it up unless the person wants to
keep it. Follow the [bounded cleanup steps](../microvm-sandbox/SKILL.md#run-and-clean-up-a-task)
using the task VM's name. If an `ai-mirror-<name>` MCP entry was registered,
remove it with `claude mcp remove ai-mirror-<name>`.

## 5. Limits

- `nixarchy vm templates` is the source of truth for the notes below.
- The guest is 1280x800 `Virtual-1` with software rendering: GL apps are slow.
- Notifications start on do-not-disturb; run `omarchy-shell notifications setDnd off` to test them.
- The first `nixarchy-desktop` run realises a 17.7 GiB closure unless the host already has most of it.
- The guest's ai-mirror still says "your real desktop" and "human-confirmed". In the VM path that is the guest, not the host.
- An MCP server added with `claude mcp add` mid-session is not usable until Claude Code restarts, so use `mirror-vm`.
