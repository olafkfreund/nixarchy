---
name: nixarchy
description: >
  REQUIRED for end-user customization of the Nixarchy desktop, window manager, or
  desktop config on NixOS. Use when editing ~/.config/hypr/, ~/.config/omarchy/,
  ~/.config/alacritty/, ~/.config/foot/, ~/.config/kitty/, or ~/.config/ghostty/.
  Triggers: Hyprland, window rules, animations, keybindings, monitors, gaps, borders,
  blur, opacity, omarchy-shell, bar, terminal config, themes, background,
  night light, idle, lock screen, screenshots, reminders, layer rules, workspace
  settings, display config, and user-facing omarchy commands. For installing
  packages or changing anything outside ~/.config, use the `nixos` skill instead.
---

# Nixarchy Skill

Manage [Nixarchy](https://github.com/olafkfreund/nixarchy) systems — the
[Omarchy](https://omarchy.org/) desktop vendored for NixOS, with its menus rewired
to Nix instead of pacman.

This skill is for end-user customization of the **desktop** on an installed system.
For installing packages or editing the system configuration, use the `nixos` skill.
This skill is not for contributing to Nixarchy or Omarchy source code.

## Read This First: How Nixarchy Differs From Omarchy

Nixarchy runs Omarchy's real tree, unmodified where it can be. The commands, menus,
themes, keybindings and shell are upstream's. What changes is everything that
assumed Arch:

| Upstream Omarchy | Here |
|---|---|
| Files live in `/usr/share/omarchy/` | Files live in `$OMARCHY_PATH`, a `/nix/store` path |
| `omarchy pkg add <pkg>` installs via pacman | Prints the declarative route and **exits non-zero**; nothing is installed imperatively |
| Install menu runs `pacman -S` | Install menu edits `~/.config/nixarchy/apps.nix`; nothing is built until you apply |
| `omarchy update` runs a pacman upgrade | Runs `nix flake update` then `nixos-rebuild switch` |
| Rollback via snapper snapshots | Rollback via NixOS generations (`nixos-rebuild --rollback`, or the boot menu) |
| AUR | No equivalent. `omarchy pkg aur add` explains rather than installs |

**The most important consequence:** nothing you install imperatively survives a
rebuild. If a task involves adding a package, it is a `nixos` skill task, not this
one. Do not reach for `omarchy pkg add` to "just install" something — it is a
replacement script that deliberately refuses, so that a caller which would go on to
configure what it thinks it installed stops there instead of half-completing.

## When This Skill MUST Be Used

**ALWAYS invoke this skill for end-user requests involving ANY of these:**

- Editing ANY file in `~/.config/hypr/` (window rules, animations, keybindings, monitors, etc.)
- Editing `~/.config/omarchy/shell.json` (status bar layout, widgets)
- Editing terminal configs (alacritty, foot, kitty, ghostty)
- Editing ANY file in `~/.config/omarchy/`
- Window behavior, animations, opacity, blur, gaps, borders
- Layer rules, workspace settings, display/monitor configuration
- Themes, backgrounds, fonts, appearance changes
- User-facing `omarchy` commands (`omarchy theme ...`, `omarchy refresh ...`, `omarchy restart ...`, etc.)
- Screenshots, screen recording, reminders, night light, idle behavior, lock screen

**If you're about to edit a config file in ~/.config/ on this system, STOP and use this skill first.**

**Do NOT use this skill for:**
- Installing packages or changing system configuration — use the `nixos` skill
- Nixarchy or Omarchy source development

## Topic Guides

Deeper instructions for common areas live next to this file. Read the
matching guide before starting:

- [`hyprland.md`](hyprland.md) - keybindings, monitors, window rules, and other Hyprland config
- [`plugins.md`](plugins.md) - the Omarchy shell: bar layout, widgets, plugins, idle behavior
- [`theming.md`](theming.md) - themes, backgrounds, and fonts
- [`apps.md`](apps.md) - default apps, web app and TUI launchers, installing and removing software
- [`system.md`](system.md) - environment variables, toggles, language, power, network, audio, security, updates
- [`hooks.md`](hooks.md) - automation hooks that run on system events
- [`capture.md`](capture.md) - screenshots, screen recordings, OCR text capture, and file sharing
- [`contributing.md`](contributing.md) - reporting Nixarchy and Omarchy bugs

## Critical Safety Rules

For privileged commands, follow the Privilege Escalation rules below: `sudo` when a
terminal is available for the password prompt, `pkexec` when it is not. Do not wrap
commands that already manage privilege elevation themselves.

Before any action that interrupts the session, including sleep, locking, restarting
the shell, or audio recovery, tell the user what will happen and wait for their
go-ahead.

**`$OMARCHY_PATH` is a read-only `/nix/store` path. Reading it is safe and
encouraged; writing to it is impossible.**

This is stronger than upstream's rule. On Arch the package directory is merely
overwritten on update; here the store is mounted read-only and a write fails
outright. If a command or an edit is trying to write there, the approach is wrong —
find the `~/.config/` equivalent.

```
$OMARCHY_PATH/            # READ-ONLY /nix/store path (reading is OK)
├── bin/                    # Command source (packaged binaries are on PATH)
├── config/                 # Default config templates
├── themes/                 # Stock themes
├── default/                # System defaults
├── shell/                  # Omarchy shell source and defaults
├── migrations/             # Update migrations
└── install/                # Installation scripts
```

**Reading `$OMARCHY_PATH` is SAFE and useful** - do it freely to:
- Understand how omarchy commands work: `omarchy theme set --help` or `cat $(which omarchy-theme-set)`
- See default configs before customizing: `cat "$OMARCHY_PATH/config/omarchy/shell.json"`
- Check stock theme files to copy for customization
- Reference default hyprland settings: `cat "$OMARCHY_PATH"/default/hypr/*`

Always resolve it through the variable. Never hardcode a store hash: it changes on
every Omarchy or nixpkgs bump, and a path written down today is wrong after the next
rebuild.

**Always use these safe locations instead:**
- `~/.config/` - User configuration (safe to edit)
- `~/.config/omarchy/themes/<custom-name>/` - Custom themes
- `~/.config/omarchy/hooks/` - Custom automation hooks

If the request is to develop Nixarchy itself, this skill is out of scope.

## Privilege Escalation

For an interactive script or command run in a visible terminal, use `sudo` for
privileged work. The terminal is the appropriate place to request a password when
one is needed.

Use `pkexec` only when the caller cannot interact with a terminal or cannot
enter a password there, such as a command launched by an agent or a graphical
background process. Do not replace `sudo` with `pkexec` merely because a
command changes system state.

When you run `pkexec` yourself, if `omarchy-shell` has the `omarchy.polkit`
target, give the password dialog a reason. Without one, the dialog shows who is
asking and the command, which tells the person what will run but not why. Build
the command as an array and set the reason directly before `pkexec`, in the
same shell command:

```bash
cmd=(install -d -m 0755 /etc/myapp)
omarchy-shell -q omarchy.polkit expect "${cmd[*]}" "Claude needs a system configuration directory for MyApp"
pkexec "${cmd[@]}"
```

The reason appears only on a prompt whose command line matches `${cmd[*]}` —
the command after `pkexec` with arguments joined by single spaces (keep
`pkexec`'s own options out of the array, e.g. `pkexec --user postgres
"${cmd[@]}"`). Using one array keeps the two in step; if they do not match, or
if the shell has no `omarchy.polkit` target, the call fails quietly and the
dialog simply has no reason. The reason replaces the line naming who is asking
on a single line while your command still appears beneath it, so name yourself,
keep it short, and do not repeat the command. Each reason applies once, to the
next matching prompt within a minute, and only the latest one is kept. Give
each `pkexec` its own reason and run them one at a time.

## System Architecture

Nixarchy is built on:

| Component | Purpose | Config Location |
|-----------|---------|-----------------|
| **NixOS** | Base OS | The flake (see the `nixos` skill), `~/.config/` |
| **Hyprland** | Wayland compositor/WM | `~/.config/hypr/` |
| **Omarchy shell** | Status bar + notifications (Quickshell) | `~/.config/omarchy/shell.json` |
| **Launcher/menus** | Quickshell menu | `programs.nixarchy.menu.extraEntries` — the jsonc is generated, see below |
| **Alacritty/Foot/Kitty/Ghostty** | Terminals | `~/.config/<terminal>/` |
| **Omarchy OSD** | On-screen display | Quickshell plugin |

Two config systems coexist and the boundary matters: **anything under `~/.config/` is
yours, imperative, and edited in place. Anything else is declared in the flake and
only changes at a rebuild.** Getting this backwards is the most common way to do
something on this system that silently does not last.

## Command Discovery

Nixarchy ships Omarchy's single `omarchy` CLI, which dispatches to all `omarchy-*`
binaries via `omarchy <group> <action>`. Always prefer this form — it is
self-documenting and stable. The underlying `omarchy-*` binaries still exist on
`PATH` and remain safe to read for source.

```bash
# List every documented command and its summary (--all includes hidden commands)
omarchy commands

# Show the commands inside a group
omarchy theme --help
omarchy refresh --help
omarchy restart --help

# Show help for a specific command (does not execute it)
omarchy theme set --help

# Machine-readable listing (binary, route, summary, args, aliases)
omarchy commands --json

# Read a command's source to understand it
cat $(which omarchy-theme-set)
```

Some `omarchy-*` commands are Nixarchy replacements rather than upstream's. They
keep upstream's name and contract; reading the source is the quickest way to see
which is which — a replacement says so in its header comment.

### Command Groups

Run `omarchy --help` for the full list. The most common groups:

| Group | Purpose | Example |
|-------|---------|---------|
| `omarchy default` | Default browser, terminal, editor, dictation, agent | `omarchy default browser firefox` |
| `omarchy refresh` | Reset config to defaults (backs up first) | `omarchy refresh shell` |
| `omarchy restart` | Restart a service/app | `omarchy restart shell` |
| `omarchy toggle` | Toggle feature on/off | `omarchy toggle nightlight` |
| `omarchy theme` | Theme management | `omarchy theme set <name>` |
| `omarchy font` / `icons` | Monospace font; app icon set (quattro) | `omarchy font set <name>` |
| `omarchy bar` | Bar layout and widgets | `omarchy bar move omarchy.clock --section right` |
| `omarchy dock` | Dock layout and pinned apps | `omarchy dock position bottom` |
| `omarchy hyprland` | Windows, monitors, layouts | `omarchy hyprland monitor scaling 1.6` |
| `omarchy display` | Text scaling everywhere | `omarchy display text size 14` |
| `omarchy device` | Touchpad and touchscreen toggles (quattro) | `omarchy device touchpad off` |
| `omarchy plugin` | Manage/clone shell plugins | `omarchy plugin clone omarchy.clock` |
| `omarchy hook` | Install automation hooks | `omarchy hook install theme-set <script>` |
| `omarchy install` | Queue an app into the Nix selection (see the `nixos` skill) | `omarchy install docker dbs` |
| `omarchy remove` | Drop preinstalled launchers or fingerprints (packages use `nixarchy-app-remove`) | `omarchy remove preinstalls` |
| `omarchy webapp` / `tui` | Launchers for web apps and terminal apps | `omarchy webapp install` |
| `omarchy launch` | Launch apps | `omarchy launch browser` |
| `omarchy capture` | Screenshots and recordings | `omarchy capture screenshot` |
| `omarchy language` / `region` | Display language; date and number formats (quattro) | `omarchy language da` |
| `omarchy powerprofiles` | Power profile per power source | `omarchy powerprofiles set battery power-saver` |
| `omarchy reminder` | Desktop notification reminders | `omarchy reminder 15 "Pickup Jack"` |
| `omarchy pkg` | **Explains the declarative route; installs nothing** | `omarchy pkg add <pkg>` |
| `omarchy setup` | Interactive setup wizards | `omarchy setup hostname` |
| `omarchy security` | Fingerprint and FIDO2 enrollment, the SSH agent (`omarchy setup security` on older pins); sudo, login, sshd and Secure Boot are NixOS configuration | `omarchy security fingerprint` |
| `omarchy agent` | Coding agents and accounts; local models (quattro) | `omarchy agent account list` |
| `omarchy update` | `nix flake update` + `nixos-rebuild switch` | `omarchy update` |
| `omarchy snapshot` | Home directory snapshots (system rollback is generations) | `omarchy snapshot list` |

## Ask The Shell What Is Open — Do Not Screenshot To Find Out

If you toggle a panel, **check the result instead of assuming it**. Two
read-only IPC calls answer it directly, and both are cheap:

```bash
omarchy-shell shell isOpen nixarchy.pkg   # true | false | unknown
omarchy-shell shell openPanels            # ["id", ...], every open panel
```

`unknown` means **no panel answers to that id** — a typo, or a variable that
was never set. It is not `false`. Treating it as "the panel did not open" is
the mistake these calls exist to prevent: a click that missed, followed by
keystrokes aimed at a panel that was never there, once queued a package
removal into `~/.config/nixarchy/apps.nix` with nothing surfacing it.

So, after any `toggle` or `summon`:

```bash
omarchy-shell shell toggle nixarchy.pkg '{}'
case "$(omarchy-shell shell isOpen nixarchy.pkg)" in
  true)    ;;                                   # proceed
  false)   echo "it did not open" >&2; exit 1 ;;
  unknown) echo "no such panel; check the id" >&2; exit 1 ;;
esac
```

**Do not use `listPlugins`'s `active` field for this.** It reports which clone
owns a singleton slot — in practice, which bar is live — and reads `false` for
every panel and overlay in every state, including immediately after a
successful toggle. It will never say yes.

Taking a screenshot to find out what happened is the fallback, not the method:
it costs a capture and a model call to answer what one IPC call answers exactly.

## Configuration Locations

Hyprland config lives in `~/.config/hypr/` — see [`hyprland.md`](hyprland.md).
The Omarchy shell (bar, notifications, plugins, idle) is configured in
`~/.config/omarchy/shell.json` — see [`plugins.md`](plugins.md).

### Terminals

```
~/.config/alacritty/alacritty.toml
~/.config/foot/foot.ini
~/.config/kitty/kitty.conf
~/.config/ghostty/config
```

**Command:** `omarchy restart terminal`

`~/.config/kitty/kitty.conf` is a short stub: it includes the theme and
overrides Omarchy's kitty defaults, which live in `/etc/xdg/kitty/kitty.conf`
(font, padding, the shift+enter bindings, the remote-control socket). Put
changes in the stub; the `/etc` file is replaced on every rebuild.

### Other Configs

| App | Location |
|-----|----------|
| btop | `~/.config/btop/btop.conf` |
| fastfetch | `/etc/fastfetch/config.jsonc` default; `~/.config/fastfetch/config.jsonc` user override |
| lazygit | `~/.config/lazygit/config.yml` |
| starship | `~/.config/starship.toml` |
| git | `~/.config/git/config` (name and email: `omarchy setup git`) |
| tmux | `~/.config/tmux/tmux.conf` (`omarchy restart tmux`) |
| Shell aliases and exports | `~/.bashrc` |
| Desktop environment variables | `~/.config/uwsm/env.d/` (or `home.sessionVariables`; see [`system.md`](system.md)) |
| Which app opens a file type | `~/.config/mimeapps.list` (see [`apps.md`](apps.md)) |

Note that `/etc` on NixOS is generated from the system configuration. A file there
may be a symlink into the store, in which case it is not editable and its content
belongs in the flake — see the `nixos` skill.

## Safe Customization Patterns

### Edit User Config Directly

For simple changes, edit files in `~/.config/`:

```bash
# 1. Read current config
cat ~/.config/hypr/bindings.lua

# 2. Backup before changes
cp ~/.config/hypr/bindings.lua ~/.config/hypr/bindings.lua.bak.$(date +%s)

# 3. Make changes with Edit tool

# 4. Apply changes
# - Hyprland: auto-reloads on save, but MUST validate with `hyprctl reload` and `hyprctl configerrors`
# - Omarchy shell: shell.json and user plugin code under ~/.config/omarchy/plugins/ hot-reload on save
# - Menus/launcher: NOT editable here -- see "The menu is generated" below
# - Terminals: apply with `omarchy restart terminal` (reloads running terminals; foot picks changes up in new windows)
```

None of this needs a rebuild. That is the point of the boundary: desktop
customization is immediate, and only the flake half requires `nixos-rebuild`.

### A rebuild does not update a running session

`OMARCHY_PATH` and `PATH` are set at login and keep pointing at whichever store
path was current then. A `nixos-rebuild switch` installs a new package at a new
path and **cannot change the environment of a session that is already running**,
so every `omarchy-*` command the desktop executes — every keybinding, every menu
row — comes from the old build until the user logs out and back in.

```bash
# what the session is running vs what is installed
echo "$OMARCHY_PATH"
readlink -f /run/current-system/sw/bin/omarchy | sed 's|/bin/omarchy$||'
```

If they differ, say so and stop. **Do not conclude a fix failed**, and do not
test one by running the script at its absolute installed path — that path works
while the keybinding still does not, which looks like the fix working and is the
most misleading result available here.

This is NixOS-specific. On Arch the tree lives at a fixed `/usr/share/omarchy`
that is overwritten in place, so a running session picks up a new version at
once. Here the path itself changes.

`nixarchy-doctor` reports this under **Session**.

### The menu extension is yours, and the defaults are nixarchy's

Omarchy's menu is two files, and the shell merges the second over the first by
id:

```
defaults   $OMARCHY_PATH/default/omarchy/omarchy-menu.jsonc   generated
user       ~/.config/omarchy/extensions/omarchy-menu.jsonc    yours
```

Nixarchy's rewrite -- the one pointing every `install.*` row at the Nix app
selection instead of pacman -- is in the **defaults**. `$OMARCHY_PATH` is a
per-machine tree built from the Omarchy package with that one file replaced, so
the rewrite tracks the package and the app selection without anything having to
touch your file.

**`~/.config/omarchy/extensions/omarchy-menu.jsonc` is therefore entirely
yours.** Nothing regenerates it, a rebuild never touches it, and it
hot-reloads on save exactly as upstream documents. Plugins write it too; that
is the path `shell/plugins/README.md` names. Reuse an id from the defaults
there and your row wins:

```jsonc
{
  "install.package": {"icon": "󰉉", "label": "My own installer", "action": "my-thing"}
}
```

To keep a row in the configuration rather than in the file -- so a fresh
machine gets it too -- declare it instead:

```nix
programs.nixarchy.menu.extraEntries = {
  "personal.notes" = {
    icon = "󰎞";
    label = "Notes";
    action = "omarchy-launch-editor ~/notes";
  };
};
```

Those are generated into the defaults, not written into your file.

`shell.json`, the themes and the plugins directory are real, writable and
yours too, and nothing regenerates them at all.

If a file under `~/.config/` turns out to be a symlink into `/nix/store`, it is
managed by Home Manager and editing it is not possible. Change it in your Home
Manager configuration instead — that is a `nixos` skill task.

### Reset to Defaults -- ALWAYS SEEK USER CONFIRMATION BEFORE RUNNING

When customizations go wrong:

```bash
# Reset specific config (creates backup automatically)
omarchy refresh shell
omarchy refresh hyprland

# The refresh command:
# 1. Backs up current config with timestamp
# 2. Copies default from $OMARCHY_PATH/config/
# 3. Restarts the component where the refresh needs it (e.g. `refresh shell`)
```

## Verify Desktop Changes

- Read the running value or observe the requested behavior in the desktop.
- Read the saved setting and check that it matches the running state and the user's request.
- Report any mismatch or check you could not make.

## System Commands

```bash
omarchy update                  # nix flake update + nixos-rebuild switch
omarchy version                 # Show Omarchy version
omarchy debug --no-sudo --print # Debug info (ALWAYS use these flags)
omarchy system lock             # Lock screen
omarchy system shutdown         # Shutdown
omarchy system reboot           # Reboot
```

**IMPORTANT:** Always run `omarchy debug` with `--no-sudo --print` flags to avoid
interactive sudo prompts that will hang the terminal.

## What Version Am I On, and What Changed?

This is the most common question reaching the **Ask** menu entry, and it has a
precise answer that guessing gets wrong.

### Step 1 — what this machine actually is

```bash
nixarchy-version
```

```
Omarchy   4.0.3
nixarchy  8053b82a1f...  2026-09-09
```

Two separate facts, and conflating them is the usual mistake:

- **Omarchy** is the upstream desktop version this build vendors.
- **nixarchy** is the revision of *this port*, plus the date it was built.

Two machines can both report Omarchy `4.0.3` and differ by every commit in this
port. `omarchy --version` answers only the first, which is why
`nixarchy-version` exists.

**It prints a revision, not a tag, and that is deliberate** — a flake cannot
know its own tag, and most machines are not on one. Do not invent a version
number from the rev.

### Step 2 — what shipped since then

Releases carry the notes. Match on the **date**, since the machine reports a
rev rather than a tag:

```bash
# Every release, newest first: tag, date, and notes
curl -fsSL https://api.github.com/repos/olafkfreund/nixarchy/releases \
  | jq -r '.[] | "\(.tag_name)  \(.published_at[0:10])\n\(.body)\n---"'

# Just the newest tag
curl -fsSL 'https://api.github.com/repos/olafkfreund/nixarchy/releases?per_page=1' \
  | jq -r '.[0].tag_name'
```

**Use the list endpoint, never `/releases/latest`.** Every nixarchy release is
published with `--prerelease` and a human promotes it once it has been proven
on real hardware — and GitHub's `/latest` *skips prereleases*. So `/latest`
answers with an older tag than the newest release, and a user on the current
release would be told they are behind something they already have. Verified on
2026-09-09: `/latest` returned `v4.0.2-12` while `v4.0.3-1` was published.
`installer/try.sh` uses the list endpoint for this same reason.

A release still carrying the prerelease flag has not yet been confirmed on
physical hardware. That is worth saying when recommending an upgrade — it is
not a reason to avoid it, it is what "(experimental)" in the title means.

Anything published **after** the date `nixarchy-version` printed is a change
this machine does not have yet. Summarise those release bodies — they are
written to be read by users and already say what was added, changed and fixed.

Tags read `v4.0.3-1`: the first component is the **Omarchy** version vendored,
and the `-1` counts this port's packaging revisions against an unchanged
upstream. So `v4.0.2-12` → `v4.0.3-1` is an upstream desktop bump, while
`v4.0.2-11` → `v4.0.2-12` is this port changing alone.

If the network is unavailable, say so rather than guessing — the machine's own
rev is still answerable offline, the release notes are not.

### Step 3 — what an update would actually move

Installed machines follow the `release` branch, which moves only when a release
is cut. So a user is never "behind main" in a way that matters; they are behind
the newest **release**.

```bash
omarchy update              # both: package set and desktop
omarchy update --system     # nixpkgs only -- your packages, not the desktop
omarchy update --nixarchy   # nixarchy only -- the desktop, on the packages you have
```

Those two axes are independent by design. `--system` is the one that moves the
**kernel**, which matters for anything hardware-related (see below).

### Answering "is my problem already fixed?"

The useful shape of the answer, in order:

1. `nixarchy-version` — what they have
2. Release notes newer than that date — what they would get
3. Whether any of those notes names their symptom
4. If yes: `omarchy update` (or `--nixarchy` to move only the desktop)
5. If no: it is unreported — `omarchy debug --no-sudo --print` produces the
   report to attach to an issue

Never claim a fix landed without finding it in a release body. "It may have
been fixed" sends someone through a rebuild for nothing.

## Hardware and Drivers

Driver and hardware questions are **not** this skill — they are system
configuration. Use `nixos-doctor`, which has the wireless and out-of-tree
driver material, including the Broadcom `broadcom_sta` case and how to keep it
working across kernel updates.

Start every hardware question the same way regardless:

```bash
nixarchy doctor
```

It reports graphics, wireless, Bluetooth and audio from sysfs and names which
of several similar-looking situations the machine is actually in. One thing
worth knowing here: **kernel updates arrive through `omarchy update --system`**,
not through the desktop half, so "my Wi-Fi broke after an update" is almost
always a nixpkgs move rather than a nixarchy one — and
`nixos-rebuild --rollback` puts the previous kernel back immediately.

## Troubleshooting

```bash
# Get debug information (ALWAYS use these flags to avoid interactive prompts)
omarchy debug --no-sudo --print

# Reset specific config to defaults
omarchy refresh <app>

# Refresh specific config file
# config-file path is relative to ~/.config/
# eg. `omarchy refresh config hypr/hyprland.lua` will refresh ~/.config/hypr/hyprland.lua
omarchy refresh config <config-file>
```

**`omarchy reinstall` exists but cannot finish here.** Its first act is
`omarchy-reinstall-pkgs`, which runs `pacman -Suu`. The shim refuses, `set -e` aborts
the script, and `omarchy-reinstall-configs` never runs. The ordering is safe — it
fails before touching anything — but it does mean the command is not a recovery
route, despite prompting as though it were.

To reset configs, use `omarchy refresh <app>` above. For anything else, the previous
working system is still on disk as a generation:

```bash
sudo nixos-rebuild --rollback switch    # back to the previous generation
```

Or pick an older generation from the boot menu. See the `nixos` skill.

## Decision Framework

When user requests system changes:

1. **Is it a stock omarchy command?** Use it directly
2. **Is it a config edit under `~/.config/`?** Edit it there, never `$OMARCHY_PATH`
3. **Is it a theme customization?** Follow [`theming.md`](theming.md); create a NEW custom theme directory
4. **Is it automation?** Follow [`hooks.md`](hooks.md); use `omarchy hook install` and the hook `.d` directories
5. **Is it a package install, or any change outside `~/.config/`?** **Use the `nixos` skill.** Do not run `omarchy pkg add` expecting an install, and never install imperatively — it will not survive the next rebuild (see [`apps.md`](apps.md))
6. **Is it which app opens something?** Use `omarchy default ...` or `xdg-mime`; see [`apps.md`](apps.md)
7. **Is it an environment variable?** `~/.bashrc` for terminals, `~/.config/uwsm/env.d/` for the desktop, or `home.sessionVariables` in Home Manager across machines; see [`system.md`](system.md)
8. **Is it built-in shell/plugin code?** Follow [`plugins.md`](plugins.md); clone it with `omarchy plugin clone`, never edit the packaged copy
9. **Unsure if command exists?** Run `omarchy commands` (or `omarchy <group> --help` for one group)

### Reminder Requests

When the user asks to set a reminder, use `omarchy reminder <minutes> [message]` directly. Convert natural language durations to minutes and title-case short reminder labels when appropriate.

```bash
omarchy reminder 15 "Pickup Jack"
omarchy reminder 60 "Check laundry"
omarchy reminder show
omarchy reminder clear
```

## Out of Scope

This skill intentionally does not cover:
- Package installation or system configuration — use the `nixos` skill
- Nixarchy or Omarchy source development
- Editing anything under `$OMARCHY_PATH` (`bin/`, `config/`, `default/`, `shell/`, `themes/`, `migrations/`) — which is read-only anyway
- Creating or editing migrations

## Example Requests

- "Change my theme to catppuccin" -> `omarchy theme set catppuccin`
- "Add a keybinding for Super+E to open file manager" -> Check existing bindings first, call `hl.unbind` if needed, then `o.bind` in `~/.config/hypr/bindings.lua`
- "Configure my external monitor" -> Edit `~/.config/hypr/monitors.lua`
- "Make the window gaps smaller" -> Edit `~/.config/hypr/looknfeel.lua` (`omarchy hyprland window gaps toggle` turns them off entirely)
- "Make windows square" -> `omarchy hyprland corners sharp`
- "Turn on night light" -> `omarchy toggle nightlight` (for time-based schedules, edit `~/.config/hypr/hyprsunset.conf` profiles, then `omarchy restart hyprsunset`)
- "Make Firefox my default browser" -> `omarchy default browser firefox` (queues it in `~/.config/nixarchy/apps.nix` and runs `nixarchy-apply` first if it is missing)
- "Use Ghostty instead of foot" -> Enable Ghostty in `~/.config/nixarchy/apps.nix` (`nixarchy-app-enable ghostty && nixarchy-apply`, see the `nixos` skill), then `omarchy default terminal ghostty`
- "Open PDFs in another app" -> `xdg-mime default <app>.desktop application/pdf`
- "Add YouTube as an app" -> `omarchy webapp install "YouTube" https://youtube.com <icon-url>`
- "Show a 12-hour clock" -> `omarchy bar set omarchy.clock format "h:mm AP"`
- "Move the bar to the bottom" -> `omarchy bar position bottom`
- "Keep my laptop awake" -> `omarchy toggle idle stay-awake`
- "Add a Danish keyboard layout" -> `kb_layout = "us,dk"` in `~/.config/hypr/input.lua` (or `omarchy setup keyboard`)
- "Set an environment variable for all apps" -> A file in `~/.config/uwsm/env.d/` (applied at next login), or `home.sessionVariables` in Home Manager across machines (see `system.md`)
- "Make text bigger everywhere" -> `omarchy display text size <9-20>`
- "Set a reminder to pickup jack in 15 minutes" -> `omarchy reminder 15 "Pickup Jack"`
- "Show my reminders" -> `omarchy reminder show`
- "Clear all reminders" -> `omarchy reminder clear`
- "Customize the catppuccin theme colors" -> Overlay: put an edited `colors.toml` in `~/.config/omarchy/themes/catppuccin/`, then re-apply the theme (see `theming.md`)
- "Run a script every time I change themes" -> Install it with `omarchy hook install theme-set <script>`
- "Change how workspace labels are rendered" -> Clone `omarchy.workspaces`, which switches the bar to `<username>.workspaces`, then edit the clone
- "Lock after ten minutes" -> Set `idle.lock` to `600` in `~/.config/omarchy/shell.json`
- "Reset shell/bar to defaults" -> `omarchy refresh shell`
- "Record my screen" -> `omarchy screenrecord --fullscreen`, then `omarchy screenrecord --stop-recording` (see `capture.md`)
- **"Install Ghostty" -> NOT this skill. Use the `nixos` skill: it is a declarative change, not a command**
- **"My change disappeared after a reboot" -> it was installed imperatively. Use the `nixos` skill to declare it**
- "Report this bug" -> Work out whether it is Nixarchy's or Omarchy's first (see `contributing.md`)
