---
status: approved
issue: 2205
intent: intent/2026-12-10-2205-file-manager-choice.md
---

# Spec: a user's chosen file manager takes over everywhere Folio is wired in

## Design

A new `programs.nixarchy.fileManager` option, shaped as the issue's proposal 1.
Every default is the pin's own value, so `{ }` builds the same derivations as
today (O5).

```nix
programs.nixarchy.fileManager = {
  desktop = "<id>.desktop";   # default: pin.fileManagerDesktop
  command = "<exe>";          # default: null = the pin's own launchers
  service = <package>;        # default: pin.fileManager
  chooserPortal = "<name>";   # default: null = leave the seeded folio;gtk
};
```

| place | mechanism | where |
|---|---|---|
| folders | `xdg.mime.defaultApplications."inode/directory" = mkDefault cfg.fileManager.desktop` (today's line, fed from the option) | `modules/nixos.nix:2740` |
| keybindings, menu rows, `-cwd` | when `command != null`, `omarchyTree` stops linking `bin/` whole. It links each entry except `omarchy-launch-files` and `-cwd`, and writes those two as `exec setsid uwsm-app -- <command>` and `… <command> "$(omarchy-cmd-terminal-cwd)"`. `envs.lua` puts `$OMARCHY_PATH/bin` first, and `OMARCHY_PATH` is this tree (`modules/nixos.nix:215`), so the keybindings resolve to the user's launcher. The same two scripts also go into `environment.systemPackages` at normal priority, for callers that use the system PATH (the tree is `lowPrio`, `modules/nixos.nix:1563`) | `modules/apps.nix:1471` (`omarchyTree`), `modules/nixos.nix` |
| `FileManager1` | when `service` is not the pin's package, a normal-priority `runCommand` installs the one `.service` in it whose `Name=` is `org.freedesktop.FileManager1` as `share/dbus-1/services/org.freedesktop.FileManager1.service`. The profile is `ignoreCollisions`, so it replaces Folio's same-named file and dbus sees one provider. The build fails, naming the package, if no such file exists. This is the reporter's tested recipe, done by the module | `modules/nixos.nix` |
| file chooser | the Home Manager activation, right after `seed_dir` (`modules/home.nix:1295`), owns the `FileChooser=` line of `~/.config/xdg-desktop-portal/hyprland-portals.conf`. That is before the session starts, so the portal reads the new value at its first start. A post-boot hook would run after `autostart.lua` has started the shell, which can already have activated the portal. The line counts as nixarchy's while it reads the shipped `folio;gtk` or the value nixarchy last wrote, which is recorded in `~/.local/state/nixarchy/file-chooser`. If it is nixarchy's, it is set to `<name>;gtk`, or back to `folio;gtk` when `chooserPortal` is `null` again. Any other value is the user's own and is never touched. Registering the portal stays the user's `xdg.portal.extraPortals`, which already merges | `modules/home.nix`, a script beside the seed (`modules/file-chooser.sh`) |

The `bin/` mirror is built only when `command` is set, so the default tree's
derivation is unchanged. A pin without a file manager (`hasFiles = false`)
evaluates: `desktop` and `service` default to `null` there.

Docs: a "Use another file manager" section in `docs/manual/configuration.md`,
with a stand-in name. It covers the options, that the change takes effect at the
next login, the desktop-id caveat (use the file's real id), and a user-level
`~/.config/mimeapps.list` entry beating the system default. It also names what
still reaches Folio: the Dropbox panel (upstream's code) and the dock pin
(`shell.json`, changed by the user).

CLAUDE.md §2 gets the lesson: a `buildEnv` model of PATH said a profile script
wins, and the compositor's own PATH said otherwise.

## Coexistence

`tests/coexistence/fixtures.nix` gets a `file-manager-own` fixture: a stand-in
package with a binary, a desktop file and a `FileManager1` service under a
**non-standard** file name (the Strata shape). It asserts that:

- `inode/directory` is the stand-in's id;
- the system path's `org.freedesktop.FileManager1.service` is the stand-in's;
- `$OMARCHY_PATH/bin/omarchy-launch-files{,-cwd}` exec the stand-in;
- the profile's `omarchy-launch-files` is the stand-in's.

The existing `xdg-mime-own-files-editor` fixture keeps proving that a user's
own `inode/directory` beats the option's `mkDefault`.

## Alternatives rejected

- **A documented `o.rebind` in `layouts.lua`.** The owner chose the option,
  which is the issue's proposal 1.
- **Patch `omarchy-launch-files` to read an env var or an `/etc` file.** This
  would change the shared tree for every user, carry a patch at every Omarchy
  bump, and rely on the env reaching Hyprland's dispatcher (`envs.lua` notes
  that `hyprctl setenv` does not). The per-machine tree already exists for
  exactly this.
- **A filtered `folio` without its `.service`** (the issue's suppression
  route). Profile priority already leaves one provider, which the reporter
  confirmed on hardware, and a filter would need re-checking at every Folio
  bump.
- **`service = null` meaning "no provider".** Without that filter, Folio's
  file would still answer, so `null` would mislead. `service` takes a package.
- **A `cwdTemplate` option.** Every file manager in the thread takes a
  directory argument. Add it when one does not.
- **Rewriting the dock pin.** Not in the intent's O1. A pin is one click to
  change, and the manual says so.

## Risks

- **`omarchyTree` reaches every machine.** A mistake in the `bin/` mirror
  breaks every `omarchy-*` command for users who set `command`. The
  coexistence fixture and the booted check below cover that path, and the
  default path is proven unchanged by comparing `drvPath` within the same tree
  (§5).
- **A script that edits a user's file.** It touches the line only while it
  is the shipped value or the one nixarchy recorded, and never follows a
  symlink (a home-manager link is somebody else's). Its check has fixtures for
  a user edit, a symlink, A to B, and back to `null`, and each one asserts
  that no write happened where none should (inode and mtime, not only bytes).
- **Screen sharing shares the portal file.** `hyprland-portals.conf`'s
  `default=hyprland;gtk` line is what routes ScreenCast to xdph. The script
  rewrites only the `FileChooser=` line, atomically (a temp file then `mv`).
  Its fixture check asserts that every other line survives byte for byte. The
  booted check asserts that `default=hyprland;gtk` is still there after the
  script runs. The `bin/` mirror links every other entry, and xdph's
  `custom_picker_binary` (`hyprland-preview-share-picker`) comes from the
  system profile, not the tree. `session`'s existing ScreenCast guard
  (`tests/session.nix:3105`) keeps running.
- **Mode A.** The option is under `programs.nixarchy`, and a configuration
  that does not set it is unchanged. `tests/options.nix` asserts the option in
  both states.

## Verification

- O1, O2: a booted check with the stand-in configured. It reads Hyprland's
  own `PATH` through `hyprctl dispatch exec_cmd`, resolves
  `omarchy-launch-files` there, launches it through the keybinding path and
  sees the stand-in's window class. Then `gdbus call` on
  `org.freedesktop.FileManager1` reaches the stand-in, `xdg-mime` reports its
  id for `inode/directory`, and on the first login a real `FileChooser.OpenFile` request is answered
  by the stand-in's portal backend, not Folio's, while the portal file still
  has `default=hyprland;gtk`. The existing `session` launcher subtest gains the same
  compositor-PATH resolution for the default, so a change to `envs.lua` or
  the tree is seen either way. Which VM carries the stand-in (`coexist`, or a
  `session` specialisation) is the plan's choice, by cost. §1 red proof: with
  the `bin/` mirror removed, the booted check fails on the window class.
- O2 (cheap tier): the coexistence fixture above, the portal script's fixture
  check, and `tests/options.nix` in both states.
- O3: the manual section exists and `checks.docs-lists` passes.
- O4: done (issue comment 7592979736). The issue gets the PR link when it
  merges.
- O5: the default configuration's `omarchyTree` `drvPath` is identical before
  and after. `system.path` may differ only through the NixOS options index
  (`modules/apps.nix:232` installs it, and a new option is a new entry there),
  which `nix-diff` shows. Both are evaluated from the same source tree with old
  and new module wiring (§5).
