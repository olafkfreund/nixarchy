---
status: draft
issue: 2205
author: olafkfreund
---

# Intent: a user's chosen file manager takes over everywhere Folio is wired in

## Problem

A user who runs another file manager (the reporter uses Strata, a flake input)
wants the desktop to treat it as *the* file manager, without overlaying `folio`.
Today, Folio is wired in at six places, and only some of them can be changed:

| place | today | can a user change it? |
|---|---|---|
| `inode/directory` | `xdg.mime.defaultApplications`, set with `mkDefault` (`modules/nixos.nix:2740`) | yes, and `tests/coexistence` covers it |
| `org.freedesktop.FileManager1` | Folio ships the `.service`; the system profile is `ignoreCollisions`, and the Omarchy tree and Folio are `lowPrio` (`modules/nixos.nix:1562`) | yes: a normal-priority package with a file of the **same name** wins. The reporter confirmed this on hardware. Nothing documents it or checks it |
| `SUPER + SHIFT + F`, `SUPER + ALT + SHIFT + F`, menu rows | `omarchy-launch-files{,-cwd}` exec `folio` | **no.** `default/hypr/envs.lua:30-36` puts `$OMARCHY_PATH/bin` first on Hyprland's PATH, so the store's launcher always wins over a profile one |
| file chooser portal | the seeded `~/.config/xdg-desktop-portal/hyprland-portals.conf` says `FileChooser=folio;gtk`, and the user file beats `xdg.portal.config` | only by hand-editing a seeded file |
| dock pin | app id `"folio"` in `~/.config/omarchy/shell.json` | by hand |
| Dropbox panel | `uwsm-app -- folio <path>` in `shell/plugins/panels/dropbox/Service.qml:148` | no (upstream's code) |

Our reply on #2205 said the keybindings would follow a normal-priority
`omarchy-launch-files`. That was wrong: it was checked against a `buildEnv`
model, not a booted session, and the compositor's PATH defeats it. The
reporter found this on real hardware. Nothing in the suite can see any of the
six places, so a later change to the `lowPrio` or to `envs.lua` would break the
rest silently (CLAUDE.md §2, §3).

## Proposed outcome

- **O1.** A user can make another file manager answer folders, `FileManager1`, both file-manager keybindings and the file chooser, using only their own NixOS or Home Manager config. They need no overlay of `folio` and no maintained copy of Omarchy's `bindings.lua`.
- **O2.** A check can see each of those four in a booted session, the keybinding's PATH included, and it fails when any of them falls back to Folio.
- **O3.** The manual has a recipe for this, using a stand-in name rather than Strata. It names the caveats: the bus service file name, the desktop id, a user-level `mimeapps.list` entry, and that the change takes effect at the next login. It also names what still reaches Folio (the Dropbox panel, and the dock pin unless the user changes it).
- **O4.** The #2205 thread is corrected about the keybindings and the contributor is thanked. The still-hardcoded launchers point to upstream's issue (omacom/omarchy#10478), with nothing filed upstream by us.
- **O5.** Nothing changes for a user who chooses nothing: Folio stays the default everywhere, as today.

## Affected users and systems

- Users who pick a file manager other than Folio, and every user through O5.
- `modules/nixos.nix` and possibly the Home Manager module, the seeded Hyprland and portal files, `docs/manual/`, `tests/coexistence`, and `checks.session` or a new VM check.

## Constraints

- Mode A (§7): nothing opt-in may touch a configuration that does not ask for it.
- Coexistence (§14): the spec needs a *Coexistence* section, answered by a fixture in `tests/coexistence/fixtures.nix`.
- No overlay of `folio`, and no carried patch whose only job is to delete a file.
- Nixarchy names no third-party file manager. Every value is user-supplied or the pin's own.
- The hardcoded `folio` in upstream's launchers and Dropbox panel is upstream's to fix. We do not file there (§11).
- VM checks run under the §6 tier gate.

## Open questions

1. **Option or recipe for the keybindings?** The profile-priority route cannot
   reach the keys. Either nixarchy adds an option (for example a
   `programs.nixarchy.fileManager.command` that the session's launcher
   honours), or the manual documents the reporter's `o.rebind(...)` in
   `~/.config/hypr/layouts.lua`. Upstream's own `bindings.lua` shows that as
   the supported route. The spec will weigh both; this is your call if you
   already have a preference.
2. **Is the file-chooser portal in scope?** It was not in the original
   request, but the reporter calls it the fourth place Folio shows up. This
   intent includes it in O1 and O2.
