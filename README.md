# nixarchy

[Omarchy](https://omarchy.org) vendored for NixOS — the whole desktop, with its
menus rewired to Nix instead of pacman.

![The Omarchy desktop on NixOS](docs/screenshots/00-desktop.jpg)

> 📖 **[Read the manual](https://olafkfreund.github.io/nixarchy/)**

**[Install](#install)** ·
**[Try it in a VM](#try-it-in-a-vm)** ·
**[Getting started](https://olafkfreund.github.io/nixarchy/manual/getting-started)** ·
**[Roadmap](#roadmap)** ·
**[Discussions](https://github.com/olafkfreund/nixarchy/discussions)**

Omarchy 4.x is not a dotfiles repo, it's an application: **755 shell commands**,
a QuickShell desktop shell, 22 themes, and Hyprland configured through the Lua
API introduced in 0.55. Nixarchy packages that tree as a derivation and replaces
the parts that assume Arch, rather than reimplementing it in Nix.

Tracking an upstream release is a source bump, not a re-port.

What that buys you: the Install menu writes to a Nix config instead of running
pacman, **88 applications** are selectable that way, **every other package and
NixOS option is one `Install ▸ Search` away**, plugins and themes still install
from a git URL at runtime the way upstream intends, and every command that
assumed `/usr` either points at what NixOS uses or says why it cannot.

![nixarchy-app-enable helix writing a declaration into ~/.config/nixarchy/apps.nix, grep showing the uncommented line, then nixarchy-apply copying it into the flake and stopping at "Not switching. Run: nh os switch /etc/nixos"](docs/img/features/install.gif)

*The whole model in one clip: a pick becomes a declaration in
`~/.config/nixarchy/apps.nix`, `nixarchy-apply` copies it into your flake, and
only then does anything build.*

## What you can do with it

Every row ships today. The left column links to the feature's page in
**[the manual](https://olafkfreund.github.io/nixarchy/)**; what each one is
made of, and which are on by default, is in [What works](#what-works) below.

| | |
|---|---|
| **[Install apps from a menu](https://olafkfreund.github.io/nixarchy/manual/other-packages)** | a pick writes a *declaration* — `Install ▸ Search` covers all of nixpkgs |
| **[Try an app before installing it](https://olafkfreund.github.io/nixarchy/manual/try-it-first)** | `nixarchy try <name>` |
| **[Look before you switch](https://olafkfreund.github.io/nixarchy/manual/preview)** | `nixarchy preview` boots the pending configuration in a VM window |
| **[Disposable VMs](https://olafkfreund.github.io/nixarchy/manual/sandboxes)** | `nixarchy vm run` |
| **[Arch or Debian, when NixOS will not do](https://olafkfreund.github.io/nixarchy/manual/boxes)** | the Distrobox panel — `Super+Alt+D` |
| **[Run the binary you just downloaded](https://olafkfreund.github.io/nixarchy/manual/python)** | `nix-ld`, `envfs` and AppImages, on by default — `nixarchy-doctor <binary>` names what is still missing |
| **[Get this machine back](https://olafkfreund.github.io/nixarchy/manual/reinstall-image)** | `nixarchy reinstall iso` — an install image built from your own configuration |
| **[One flake, many machines](https://olafkfreund.github.io/nixarchy/manual/many-machines)** | roll a change out to a fleet from one repository |
| **[Stable or unstable](https://olafkfreund.github.io/nixarchy/manual/channels)** | `Update ▸ Nixpkgs`: nixos-26.05 or unstable, per machine or per package |
| **[Omarchy edge, or your own checkout](https://olafkfreund.github.io/nixarchy/manual/omarchy-channels)** | `Update ▸ Channel`: Omarchy's next release, built and booted here first, or your own checkout |
| **[A toolchain per project](https://olafkfreund.github.io/nixarchy/manual/per-project-environments)** | `nixarchy dev init react`, or the panel on `Super+Alt+E` |
| **[Your phone on the desktop](https://olafkfreund.github.io/nixarchy/manual/android)** | `nixarchy android`, mirrored or emulated |
| **[The desktop from anywhere](https://olafkfreund.github.io/nixarchy/manual/remote-desktop)** | `gliff` between two Hyprland machines over SSH, installed by default with a bar widget that checks each machine |
| **[Ask the machine](https://olafkfreund.github.io/nixarchy/manual/ai)** | agent skills written for NixOS, even against a [local model](https://olafkfreund.github.io/nixarchy/manual/ai#running-the-model-locally) |

| the menu (Super+Space) | Install |
|---|---|
| ![menu](docs/screenshots/01-menu-root.jpg) | ![install](docs/screenshots/02-install.jpg) |
| **Remove** | **Update** |
| ![remove](docs/screenshots/09-remove.jpg) | ![update](docs/screenshots/10-update.jpg) |
| ![greeter](docs/screenshots/15-greeter.jpg) | ![app selection](docs/screenshots/16-app-selection.jpg) |

More in [`docs/screenshots/`](docs/screenshots) — and more recordings, of boxes,
sandboxes, themes and plugins, throughout
[the manual](https://olafkfreund.github.io/nixarchy/).

## How it works — read this first

1. **Pick.** An Install row uncomments one line in a file you own. Nothing
   is built.
2. **Apply.** `Install ▸ Apply changes` copies that file into your flake.
3. **Rebuild.** `nh os switch` builds the machine — the only step that
   installs anything, and one rebuild for one app or twenty.
4. **Roll back** if you dislike it: every rebuild is a NixOS generation, in
   the boot menu and one `nixos-rebuild --rollback` away.

Themes and plugins are the deliberate exception: `omarchy theme install <url>`
and `omarchy plugin add <url>` still clone at runtime the way upstream intends,
because trying one should be a command, not a rebuild. Where the line falls,
and why, is [the NixOS philosophy](https://olafkfreund.github.io/nixarchy/manual/philosophy).

### Runtime themes

Nixarchy includes [omatheme](https://github.com/olafkfreund/nixarchy-omatheme)
as its default runtime theme plugin. The NixOS module owns the theme daemon and
application bridges; Nixarchy owns the plugin manifest, so one declaration
installs it once. It works with or without Stylix: Stylix can remain the
declarative template source, while omatheme switches the generated runtime
files immediately.

The default is enabled for a configured `programs.nixarchy.user`. Disable it
with `programs.nixarchyThemeEngine.enable = false;`, or opt out of only the
plugin with `programs.nixarchy.defaultPlugins.omatheme = false;`.

### Hyprland settings, previewed live

Nixarchy ships [Hyprforge](https://github.com/AbdulazizAlwabel/omarchy-hyprforge)
by Aziz as a default plugin: gaps, borders, blur, animations with a curve
editor, per-app rules, profiles and every Hyprland option, previewed on your
real windows before anything is saved. It is **Super+Space ▸ Hyprforge**, and
what it saves is loaded by nixarchy's session. Opt out with
`programs.nixarchy.defaultPlugins.hyprforge = false;`.

Omarchy's Install menu runs `pacman -S`. Here it edits a file you own.

Every app Omarchy offers is written to `~/.config/nixarchy/apps.nix` at first
login, fully populated and **entirely commented out**:

```nix
{
  programs.nixarchy.apps = {
    # ── Browser ───────────────────────────
    # firefox.enable    = true;  #@ firefox    # a NixOS module, so policies are declarative too
    # ── Service ───────────────────────────
    # tailscale.enable  = true;  #@ tailscale  # a daemon
    # _1password.enable = true;  #@ _1password # unfree — needs the module for its setuid helper
  };
}
```

Picking an app from the menu uncomments one line and tells you so. Pick as many
as you like — **nothing is built until you apply**, which is the point of a
declarative system:

```
Install ▸ Zen            →  "zen queued — not installed yet"
Install ▸ VSCode         →  "2 app(s) selected"
Install ▸ Apply changes  →  nh os switch <flake>
```

The notification is clickable and runs the rebuild.


### Anything the menu does not offer

The 88 apps in the selection are the ones Omarchy's own menu lists, and a few
it does not. Everything else in nixpkgs —
and every NixOS option — is behind **`Install ▸ Search`**, or `nixarchy-search`
from a terminal:

```
  nixarchy > tailscale
  ┌──────────────────────────────────────────┬──────────────────────────────────┐
  │ app  tailscale    Tailscale (Service)    │ NIXOS OPTION                     │
  │ pkg  tailscale    Node agent for Tails…  │ services.tailscale.enable        │
  │ opt  services.tailscale.enable           │                                  │
  │ opt  services.tailscale.useRoutingFea…   │ type:     boolean                │
  │ opt  services.tailscale.authKeyFile      │ default:  false                  │
  │ …                                        │ example:  true                   │
  │                                          │                                  │
  │                                          │ Whether to enable Tailscale      │
  │                                          │ client daemon.                   │
  │                                          │                                  │
  │                                          │ declared in:                     │
  │                                          │   nixos/modules/services/…       │
  └──────────────────────────────────────────┴──────────────────────────────────┘
  enter to select · tab for several · esc to cancel
```

**About 137,000 rows on a default install: some 25,000 NixOS options, 112,000
packages, and 82 of the 88 apps** (the six with no nixpkgs equivalent cannot be
indexed). The exact count is each machine's own, because the index is built from
that system's options and package set. Three kinds,
one picker, because you should not have to know which kind you want before you
can look. They are not interchangeable and the rows say so — picking Tailscale
from the app rows gets you `services.tailscale` with its daemon; picking
`tailscale` from the package rows gets you the CLI and nothing running.

Selecting routes to whichever writer is right:

| row | what it writes |
|---|---|
| `app` | `<name>.enable = true;` in the app selection — the module, if the app needs one |
| `pkg` | an entry in `environment.systemPackages`, validated against nixpkgs first |
| `opt` | the option itself, as a line of its own |

Or by hand, if you already know the name:

```sh
nixarchy-pkg-add ripgrep fd     # refuses anything nixpkgs does not have
nixarchy-apply                  # one rebuild for these and your menu picks
```

**Options are only written where they can be written honestly.** An option's
value is arbitrary Nix — a submodule, a function, a package, a list of them — so
booleans and enums get a value picker and land uncommented, and anything more
complicated is written *commented out*, with its type, default, example,
description and declaring file as comments beside it:

```nix
  services.tailscale.enable = true;  #@opt services.tailscale.enable

  # NIXOS OPTION  services.nginx.virtualHosts
  #
  # type:     attribute set of (submodule)
  # default:  { localhost = { }; }
  #
  # Declarative vhost config
  #
  # declared in:
  #   nixos/modules/services/web-servers/nginx/default.nix
  # services.nginx.virtualHosts = ;  #@opt services.nginx.virtualHosts
```

The tool does the discovery and the placement; the expression stays yours.
Neither form can break a build — the scaffold is inert, and every edit is
reverted as a unit if `nix-instantiate` cannot parse the result.

**The index is built from this machine, not from search.nixos.org.** Its own
nixpkgs and its own options — about a minute, once each time nixpkgs changes, and
it buys the one property that matters: the picker cannot offer you a package
that this machine then refuses to build. The options half substitutes from
`cache.nixos.org`, so only the nixpkgs half is real work.

## Install

> [!WARNING]
> **This is in active development. Expect to hit problems.**
>
> **The ISO installer is the least settled part of it.** It writes partition
> tables and bootloaders on real disks, it is the hardest thing here to test,
> and it is where the bugs have been. Treat it as something to try on a spare
> machine or a VM — not on a laptop you need working on Monday, and not on a
> disk holding anything you have not backed up.
>
> **The flake route is the mature one.** Adding
> `nixarchy.nixosModules.nixarchy` to a machine that already runs NixOS is the
> path that has had the most use and the most testing, it changes nothing about
> your disk or your bootloader, and a bad result is one `nixos-rebuild
> --rollback` away. If you already run NixOS, start there — see
> [Adding it to a machine you already run](#on-nixos-you-already-run).
>
> Everything is being worked on and tested continuously; the four VM install
> checks in CI exist precisely because this is the part that needs proving.
> Please [file what you hit](https://github.com/olafkfreund/nixarchy/issues) —
> `omarchy debug --no-sudo --print` collects the useful details for you.

### On NixOS you already run

Start here:

```sh
nix run github:olafkfreund/nixarchy#doctor
```

It reads the running system and prints the configuration that machine needs --
before nixarchy is an input anywhere. It changes nothing.

Then, in order:

1. **Add the input**, and import the NixOS module. Pin a release unless you
   want `main` moving under you -- see [Releases](#releases) for what the
   version means.

   ```nix
   inputs.nixarchy.url = "github:olafkfreund/nixarchy/release";
   # in your host's modules:
   imports = [ inputs.nixarchy.nixosModules.nixarchy ];
   programs.nixarchy.enable = true;
   ```

   `release` follows the newest tagged release; to pin one exactly,
   use its tag instead, for example `github:olafkfreund/nixarchy/v4.5.0-1`.

2. **Paste what the doctor printed.** On a machine that already runs Hyprland
   behind greetd, that is:

   ```nix
   programs.nixarchy.displayManager = false;                        # keep your greeter
   programs.hyprland.package = lib.mkForce pkgs.hyprland;           # keep your Hyprland
   programs.hyprland.portalPackage = lib.mkForce pkgs.xdg-desktop-portal-hyprland;
   ```

3. **Import the Home Manager module** for the user who will run the desktop.
   Without it there is no app selection, no theme state and no seeded config.

   ```nix
   home-manager.users.you = {
     imports = [ inputs.nixarchy.homeManagerModules.nixarchy ];
     programs.nixarchy.enable = true;
   };
   ```

4. **Rebuild.** `nixos-rebuild switch` will tell you about anything the doctor
   missed: every remaining conflict is an evaluation failure, not a broken
   machine.

5. **Log out and pick "Omarchy"** at your greeter. If you already have a
   Hyprland config, this is the step that matters -- see
   [what defers to you](https://olafkfreund.github.io/nixarchy/manual/configuration#on-a-machine-you-already-run).

6. **Optional: choose an Omarchy channel.** Your `nixarchy.url` decides it:
   `…/release` (stable releases), no branch (`main`), or `…/edge` (Omarchy's
   development branch, tested here first). See
   [Omarchy channels](https://olafkfreund.github.io/nixarchy/manual/omarchy-channels#on-a-nixos-machine-with-your-own-flake).

What the doctor's three silent findings mean, what the module defers to your
existing configuration, and keeping a `hyprland.lua` you already have:
[Configuring nixarchy](https://olafkfreund.github.io/nixarchy/manual/configuration#on-a-machine-you-already-run).
Then, from inside the session, `nix run github:olafkfreund/nixarchy#verify`
asks the questions no VM check can — hardware rendering, Bluetooth, the
RetroArch cores — and prints what it found rather than a verdict.

### On a blank machine

There is an ISO now. Download it, write it to a stick, boot it,
and answer seven questions.

> [!CAUTION]
> **This is the least mature part of nixarchy, and it partitions disks.**
>
> The installer is under active development and is where most of the recent
> bugs have been. It is covered by four VM install checks in CI — blank disk,
> free space beside an existing OS, encrypted, and a boot of the real ISO —
> and those checks are the reason problems get found, not a promise there are
> none left.
>
> Use a spare machine or a VM first. Back up anything on the target disk. If
> the machine already runs NixOS, you do not need this at all — use
> [the flake route](#on-nixos-you-already-run), which touches
> neither your partitions nor your bootloader and rolls back in one command.

**[Releases](https://github.com/olafkfreund/nixarchy/releases)** carry prebuilt
images from `v4.0.1-3` onward, built and install-tested by CI on the machine
that runs the nightly checks. Download the network image and write it to a stick:

```
sha256sum -c SHA256SUMS
sudo dd if=nixarchy-*.iso of=/dev/sdX bs=4M status=progress oflag=sync
```

`#iso-net` is about 2 GB and downloads the desktop as it installs. The target
needs a network; the first screen offers Wi-Fi if there is no cable.

Boot it: no boot menu, no login prompt, the installer is what comes up. The
questions, one by one, are in
[Getting started](https://olafkfreund.github.io/nixarchy/manual/getting-started).
Writing the stick from Windows or macOS, Secure Boot, Ventoy, answering the
questions from a file, and what the installer leaves in `/etc/nixos`:
[The ISO in depth](https://olafkfreund.github.io/nixarchy/manual/the-iso).
Keeping Windows on the same disk:
[dual boot](https://olafkfreund.github.io/nixarchy/manual/dual-boot-install).

### Try it in a VM

The front door needs no repository knowledge at all -- it boots the same
installer ISO a release ships, in a local UEFI VM, and you answer the wizard
yourself:

```sh
nix run github:olafkfreund/nixarchy#try            # network image, ~2 GB download
```

The image fetches the desktop from binary caches during the install. It writes
to `nixarchy-try.qcow2` in the current directory (up to 32 GB), and when the
install finishes, `-- --boot` starts the installed system from that disk;
`-- --fresh` wipes it and installs again. `-- --help` lists the rest.

Before anything heavy starts it says what is about to happen and refuses what
cannot work: whether the image is a download or would be a source build --
and when the commit you are on has no cached image, it falls back to the
latest release's prebuilt, install-tested one (verified against the
release's checksums) instead of quietly compiling for hours. It checks there
is enough RAM (8 GB by default, `--memory` to shrink it) and disk first,
and whether `/dev/kvm` is usable -- without it the VM still runs, with a
loud warning, several times slower. On a machine with no display it serves
the screen over VNC on `127.0.0.1:5900` instead of dying.

#### No Nix yet? Try it from any Linux

`#try` above is a `nix run` app, so it needs Nix installed. If you are on
Ubuntu, Fedora, Arch or anything else and would rather look first, there is a
script that needs only `qemu` and `curl` from your own package manager:

```sh
curl -fLO https://raw.githubusercontent.com/olafkfreund/nixarchy/main/installer/try-nixarchy.sh
less try-nixarchy.sh          # it is going to download an image and start a VM
bash try-nixarchy.sh
```

It fetches the latest release's installer image, checks it against the
release's own `SHA256SUMS`, and boots it in a UEFI VM. `--boot` starts the
machine you installed, `--fresh` wipes it and starts again, `--help` lists the
rest.

It takes the latest release and cannot resolve a particular commit — if you
have Nix, `#try` is the better door and knows it.

### Platforms

**x86_64-linux** is the supported platform: every check, the ISO, the
installer and the binary cache are built and tested on it.

**aarch64-linux** is community-supported. nixarchy's own packages build every
week on GitHub's arm64 runners, and a failure shows up in the nightly review.
There is no aarch64 binary cache, ISO or VM test, and releases are not
verified on ARM, so expect to build locally. If something does not build or
run, [open an issue](https://github.com/olafkfreund/nixarchy/issues) with the
build log.

## Vendored, not reimplemented

Omarchy is **vendored, not reimplemented** — the desktop is the real thing,
tracked by a source bump rather than a re-port. Its Install menu writes a
declaration and rebuilds, so you get a menu *and* a reproducible machine. A
runtime install menu is not against NixOS; a menu that installs at click time
is, and this one does not.

Everything upstream resolves through a single environment variable:

```lua
-- default/hypr/bootstrap.lua
package.path = home.."/.local/state/?.lua;"..home.."/.config/?.lua;"
  ..(os.getenv("OMARCHY_PATH") or "/usr/share/omarchy").."/?.lua;"
```

Point `OMARCHY_PATH` at a store path and the bins, the QML shell, the themes and
the Lua defaults all follow. Only **64 of 746 scripts** actually run
`pacman`/`yay` — that's the entire distro-coupling surface.

Nine of those are replaced outright, in `pkgs/omarchy/nix-bin/`: package
management, the update check, migrations and the default agent. The rest manage Arch release channels, keyrings and orphan
pruning, none of which have a Nix meaning worth reimplementing — your flake
input *is* the release channel, and the store has no orphans. Those fail either
way, so a `pacman` shim only changes *how*: instead of `command not found`, you
get told what replaced the command. It keeps pacman's contract (stderr,
non-zero), so `omarchy version` and `omarchy debug`, which already wrap it in
`2>/dev/null || fallback`, are unaffected.

### Two names, on purpose

The desktop is Omarchy's. The port is nixarchy's. The commands say which is
which, and `nixarchy` is the way in:

```sh
nixarchy                     # what this port adds, and what it defers to
nixarchy search tailscale    # nixarchy-search
nixarchy pkg add ripgrep     # nixarchy-pkg-add
nixarchy apply               # nixarchy-apply
nixarchy dev init react      # nixarchy-devenv — a devenv project, here
nixarchy theme set catppuccin   # → omarchy theme set catppuccin, unchanged
```

Anything `nixarchy` does not own it `exec`s through to `omarchy`, so both names
work and the exit status, terminal and signals stay the command's own.

**Upstream's 755 commands keep upstream's name, deliberately.** `omarchy theme
set` is the same script here as on Arch — a bug in it is a bug to report there,
and renaming it would say otherwise. It would also cost the property this repo
is built on: tracking a release is a source bump because nixarchy replaces 19
scripts and patches ~100 strings, and renaming would make all 5,365 occurrences
of `omarchy` a patch to re-apply on every bump. `omarchy.*` is also a reserved
plugin namespace that `omarchy plugin validate` enforces and third-party
plugins target.

The branding you *do* see is nixarchy's: the session is **Nixarchy**, the menu
button wears the snowflake, and the screensaver and About window carry the
NIXARCHY banner. The session's id stays `omarchy` so a greeter that already
remembers it keeps remembering it — `Name=` is what a greeter prints, the
basename is what it stores.

## What works

The panels below are described in prose further down and are easier to believe
in motion. Each is a real session, recorded in a VM (Flatpak & Snap: on a test
laptop, since it needs Flathub and the Snap Store) and gated on what the frames
actually show (`tests/demo/`).

| | |
|---|---|
| ![The Packages panel: searching nixpkgs, adding a package, and applying without a terminal](docs/img/features/pkg.gif) | ![The Flatpak and Snap panel: pasting a Flathub link, reading the app's card, and queueing it](docs/img/features/flatsnap.gif) |
| **Install ▸ Packages** — `Super+Alt+N` | **Install ▸ Flatpak & Snap** |
| ![The Distrobox panel: creating an Arch box from a template and entering it](docs/img/features/boxes.gif) | ![The Herdr panel: agent sessions and what each one is doing](docs/img/features/herdr.gif) |
| **Nixarchy ▸ Boxes** — `Super+Alt+D` | **Nixarchy ▸ Herdr** — `Super+Alt+H` |
| ![The Dev environments panel: scaffolding a devenv project and entering it](docs/img/features/devenv.gif) | |
| **Nixarchy ▸ Dev environments** — `Super+Alt+E` | |

More under [`docs/img/features/`](docs/img/features), and the rest of the tour
is on [the site](https://olafkfreund.github.io/nixarchy/).

| | |
|---|---|
| Hyprland session, QuickShell bar, 22 themes | as upstream ships them |
| `omarchy` CLI | all 755 subcommands, `omarchy commands --check` green |
| **Install menu** | picks write to a Nix config, not pacman |
| **Install ▸ Search** | one picker over 137k rows — every nixpkgs package, every NixOS option, and the app selection |
| **Install ▸ Packages** | the same catalogue in a panel ([nixarchy-pkg](https://github.com/olafkfreund/nixarchy-pkg)): search, add, draft and apply without a terminal. **On by default**, Super+Alt+N on a new install; `programs.nixarchy.defaultPlugins.pkg = false` removes it |
| **Nixarchy ▸ GitLab Pipelines** | project pipelines, stages and jobs in a panel ([nixarchy-gltui](https://github.com/olafkfreund/nixarchy-gltui)), with `glab`. **On by default**, Super+Alt+P on a new install; `programs.nixarchy.defaultPlugins.gitlab = false` removes it |
| **Nixarchy ▸ GitHub Actions** | repository workflow runs, jobs and steps in a panel ([nixarchy-ghtui](https://github.com/olafkfreund/nixarchy-ghtui)), with `gh`. **On by default**, Super+Alt+A on a new install; `programs.nixarchy.defaultPlugins.github = false` removes it |
| **Nixarchy ▸ Herdr** | your herdr sessions and their agents in the bar ([nixarchy-herdr](https://github.com/olafkfreund/nixarchy-herdr)), with `herdr`. **On by default**, Super+Alt+H on a new install; `programs.nixarchy.defaultPlugins.herdr = false` removes it |
| **Install ▸ Apply changes** | the rebuild itself in a panel (`pkgs/rebuild-panel/`, shipped with nixarchy): it asks before it starts, then shows the elapsed time and the log tail while `nixarchy-rebuild` runs, and keeps the exit code and the log if it fails. Closing it does not stop the rebuild. **On by default**; its bar icon shows only while one is running — `programs.nixarchy.defaultPlugins.rebuild = false` removes it |
| **Super+Space** | a palette over the whole menu ([nixarchy-menu](https://github.com/olafkfreund/nixarchy-menu)): apps, Omarchy's rows, sums, conversions, files, hotkeys, a hand-off to your agent. **Installed, off by default**: Omarchy's own menu is the default, and Setup ▸ Defaults ▸ Menu switches to the palette with no rebuild |
| **Hyprforge** | every Hyprland setting, previewed live on your real windows ([Hyprforge](https://github.com/AbdulazizAlwabel/omarchy-hyprforge), by Aziz). **On by default**, and what it saves is what the session loads |
| **Gliff-Manager** | your gliff machines in the bar: ready or not, headless or mirror, connect ([Gliff-Manager](https://github.com/28allday/Gliff-Manager), by Gavin Nugent, through [a NixOS-ready fork](https://github.com/olafkfreund/nixarchy-gliff-manager)). **On wherever nixarchy installs gliff** |
| **Setup ▸ Plugins ▸ Add Plugin** | the plugin marketplace, audited in a sandbox before anything installs ([nixarchy-plugin-browser](https://github.com/olafkfreund/nixarchy-plugin-browser)). **On by default**, Super+Alt+U |
| **Runtime themes** | the active palette across supported apps without a rebuild ([omatheme](https://github.com/olafkfreund/nixarchy-omatheme)). **On by default** |
| **ai-mirror** | let an agent use your real desktop, and stop it ([ai-mirror](https://github.com/olafkfreund/ai-mirror)) — it works through the desktop a person sees, so the thing it drives is the dialog or the unlabelled button, not an API. **On by default**, and it asks a human before it takes control, and it can work in a window you are not using without moving your cursor — [the page](https://olafkfreund.github.io/nixarchy/manual/plugins#ai-mirror) |
| **Voice** | operate the desktop by talking to it ([nixarchy-voice](https://github.com/olafkfreund/nixarchy-voice)). **Opt-in** — [the page](https://olafkfreund.github.io/nixarchy/manual/plugins#voice) |
| **`nixarchy` command** | this port's own commands, and a way through to Omarchy's 755 |
| **Remove menu** | deselects apps, never touches your own config |
| **Update menu** | `nh os switch --update <flake>` |
| 88 apps in the selection | 59 from nixpkgs, 7 as NixOS modules, 16 built here, 6 with no equivalent |
| Learn menu | NixOS wiki, `search.nixos.org` packages and options |
| Shell functions | bash and zsh source the chain; fish derives it from the same files |
| RetroArch | 13 libretro cores, resolved from the store rather than `/usr/lib` |
| **Plugins** | `omarchy plugin add <url>` works as upstream ships it, and `programs.nixarchy.plugins` pins one in your flake |
| **Themes** | `omarchy theme install <url>` clones and applies a published theme at runtime |
| 13 language toolchains | Go, Rust, Node, Bun, Deno, Java, Elixir, Zig, Clojure, Scala, .NET, OCaml, Python — from nixpkgs, not from `mise` |
| **Per-project environments** | `nixarchy dev init react` scaffolds a [devenv](https://devenv.sh) project that activates on `cd` in bash, zsh and fish, and the **Dev environments** panel (`Super+Alt+E`) lists, creates, enters and removes them — [the page](https://olafkfreund.github.io/nixarchy/manual/per-project-environments). Off by default |
| **Boxes** | the Distrobox panel (`Super+Alt+D`) creates, enters and promotes an Arch or Debian userland via rootless podman and [distrobox](https://distrobox.it), for software NixOS will not run — [the page](https://olafkfreund.github.io/nixarchy/manual/boxes). Off by default |
| **Nixarchy ▸ Boxes** | your distrobox boxes in a panel ([nixarchy-distrobox](https://github.com/olafkfreund/nixarchy-distrobox)), created from nixarchy's own templates. **On wherever Boxes are**, Super+Alt+D on a new install; `programs.nixarchy.defaultPlugins.distrobox = false` removes it |
| **Nixarchy ▸ Sandbox** | disposable and permanent MicroVMs in one panel ([nixarchy-microvm](https://github.com/olafkfreund/nixarchy-microvm)). **On by default**, Super+Alt+V on a new install; `programs.nixarchy.defaultPlugins.microvm = false` removes it |
| **Nixarchy ▸ Podman** | containers, images, volumes and networks in a panel ([nixarchy-podman](https://github.com/olafkfreund/nixarchy-podman)). **On wherever podman is** — the Podman services row or Boxes — Super+Alt+O on a new install; `docker` stays Docker |
| **Remote desktop** | `gliff user@host` shows another Hyprland machine's session over SSH, **installed by default**, with a Gliff-Manager bar widget (Setup ▸ Remote desktop ▸ Manage gliff machines) — [the page](https://olafkfreund.github.io/nixarchy/manual/remote-desktop) |
| **Sandboxes** | `nixarchy vm run` boots a disposable NixOS MicroVM with read-only access to the host's `/nix/store`. Reuse reviewed Home Manager modules in a permanent guest or a disposable host profile — [the page](https://olafkfreund.github.io/nixarchy/manual/sandboxes) |
| **Prebuilt binaries** | `nix-ld` with a curated library set — a downloaded binary finds `libGL`, the X/Wayland stack, NSS and friends; `envfs` resolves `/bin` and `/usr/bin` shebangs; binfmt makes AppImages double-clickable — [the page](https://olafkfreund.github.io/nixarchy/manual/prebuilt-binaries). **On by default** |
| Branded boot splash | the wordmark animates in with [ttfx](https://github.com/omacom/ttfx), over a progress bar that is on for every boot |
| **The guide** | [nixi](https://github.com/olafkfreund/nixi-nixarchy) — a card over the desktop with a hands-on tour and a tutor grounded in your machine (Claude Code by default), from the ✨ in the bar or `nixi`, and an optional [snowflake companion](https://olafkfreund.github.io/nixarchy/manual/ai#the-snowflake-companion) that listens and talks, through the same trust levels — [the page](https://olafkfreund.github.io/nixarchy/manual/getting-started#the-guide). **On by default**; `services.nixi.enable = false` removes it entirely |
| **Agent skills** | from `nixarchy` and `nixos` to `nixos-gpu` and `nixos-android` — rewritten for NixOS, not Omarchy's Arch originals |
| **LocalSend** | the firewall opens 53317 as upstream's `firewall.sh` does — Share ▸ Receive is reachable, not merely listening |
| Disk Usage, screensaver | `dua` and `ttfx` are runtime dependencies, so the launcher row and `SUPER + Esc` do something |
| **Fresh-machine install** | a bootable ISO, seven questions, and the machine is a flake you own — with no network |
| **Android** | `scrcpy` mirrors the phone you own, `nixarchy android` gets it paired over Wi-Fi, and Waydroid runs Android without one — [the page](https://olafkfreund.github.io/nixarchy/manual/android). Off by default |
| Lock screen on sleep/wake | quickshell pinned to 0.3.1; 0.3.0 aborts on DPMS and leaves the compositor locked with no way in |

## AI agent skills

Omarchy ships skills for coding agents, and `omarchy-provision-user` symlinks every
one of them into `~/.claude/skills`, `~/.agents/skills`, `~/.codex/skills` and
`~/.pi/agent/skills`. Whatever is in that directory is what an agent on this machine
is told to do.

Upstream's are written for Arch. They point at `/usr/share/omarchy`, and their
decision framework answers "install a package" with `omarchy pkg add` — a script
this repo replaced with one that deliberately refuses. Shipping them unchanged means
an agent confidently doing imperative things the next rebuild wipes, which is the
one failure mode that looks like success.

So twenty-six skills ship here instead, with ten Nix skills beside them:

| skill | owns |
|---|---|
| **`nixarchy`** | The desktop: Hyprland, the bar, themes, capture. Upstream's `omarchy` skill, renamed and corrected |
| **`nixos`** | Packages and system changes: `apps.nix`, the Install menu, `nixos-rebuild`, generations, rollback, option search |
| **`nixos-gpu`** | NVIDIA/CUDA, AMD/ROCm, Intel — as three layers, because almost every "the GPU does not work" report is one specific layer and skipping to the last one is why they stay unsolved |
| **`nixos-ai`** | Ollama, Open WebUI, llama.cpp, model sizing, pointing an agent at a local endpoint |
| **`nixos-services`** | systemd units, the firewall, containers, why a service will not start, why a rebuild will not evaluate |
| **`nixos-secrets`** | agenix, sops-nix, `*File` options, `LoadCredential`, and why a leaked secret is rotated rather than deleted |
| **`nixos-performance`** | Kernel choice, zram and swappiness, governors, storage, Nix build speed, boot time |
| **`nixos-security`** | Firewall and nftables, SSH, sudo and the groups that are root in a costume, systemd sandboxing, kernel hardening |
| **`nixos-doctor`** | The sweep to run *before* you have a theory: failed units, `-p err`, disk, memory, and what changed between generations |
| **`nixos-config-repo`** | Getting the configuration into git and keeping it there, and the two things that bite: untracked files are invisible to the build, and git refuses a repository owned by somebody else |
| **`nixos-android`** | scrcpy over USB and over Wi-Fi, Waydroid and what it will not run, and the two traps: `programs.adb.enable` is inert on current nixpkgs, and `adb mdns services` cannot work because android-tools is built without an mDNS backend |
| **`nixos-binaries`** | Why a downloaded binary, an AppImage or a pip wheel will not run, and the ladder out: nix-ld's curated library set, envfs, an FHS environment, a box, packaging it — including the correction that nix-ld cannot help an interpreter nixpkgs built |
| **`nixos-gaming`** | Steam as a module rather than a package, Proton per title, the 32-bit graphics stack that is the usual cause, controllers, gamescope, and thirteen libretro cores that live in the package rather than `/usr/lib` |
| **`nixos-fleet`** | One flake, several machines: the `hosts/<name>/` layout, what is shared and what is per-machine, `nixarchy-apply`'s hostname match, pulling on a timer, and where `--target-host` stops |
| **`devenv`** | Per-project environments: `devenv.nix`, the lockfile, and the judgement call of whether a requested tool belongs to the project or to the machine |
| **`omarchy-diagnose-crash` / `diagnose-crash`** | Upstream's, patched; the tag ships it as `diagnose-crash`. Keeps upstream's name because `omarchy-agent-crash` reads that path literally |
| **`omarchy-app`** | Upstream's, new in 4.5: scaffolds a C++ and Qt Quick app that follows the Omarchy theme. Nixarchy rewrites its packaging half, so the app gets a `flake.nix` and `package.nix`, runs with `nix run`, and installs by adding the flake to your configuration |
| **`omarchy-make-app`** | Upstream's `omarchy-app` under its quattro name, with the same rewrite: the app is a flake that builds and runs with `nix run` |
| **`omarchy-make-game`** | Upstream's, new in quattro (was `web-game`): a browser game or 3D toy as one HTML file with three.js, saved under `~/Games/vibes` and played from Game Vibes, checked in a headless browser |
| **`omarchy-make-plugin`** | Upstream's, new in quattro: a shell plugin (bar widget, popup card or panel) in QML under `~/.config/omarchy/plugins`, checked with `omarchy agent look plugin` |
| **`omarchy-make-screensaver`** | Upstream's, new in quattro: a QML screensaver the GPU draws in the theme's colors, under `~/.config/omarchy/screensavers`, checked with `omarchy agent look screensaver` and picked under Appearance > Screensaver |
| **`omarchy-make-theme`** | Upstream's, new in quattro: a theme's `colors.toml` and wallpapers under `~/.config/omarchy/themes`, copied from a stock theme in `$OMARCHY_PATH/themes` |
| **`omarchy-contribute`** | Upstream's, new in quattro: reporting a bug or sending a fix, rewritten here to route NixOS problems to Nixarchy and the rest to Omarchy |
| **`omarchy-computer`** | Upstream's, new in quattro: sees and operates desktop apps with `omarchy agent computer` (windows, screenshots, a window's text and controls, clicks and keys), through the AT-SPI tools nixarchy packages for NixOS (#2295) |
| **`omarchy-browser`** | Upstream's, new in quattro: does a task on the web with `omarchy agent browser` in the agent's own Chromium on its hidden workspace, out of the person's way (#2297) |
| **`omarchy-phone`** | Upstream's, new in quattro: sees and operates an Android phone with `omarchy phone` (open apps, list and press controls, read the screen, tap and type). Enable Phone first with Install > Phone or `nixarchy-app-enable phone`, apply the change, then run `omarchy setup phone` (#2351) |
| **`ai-mirror`** | Testing an app or driving a desktop with ai-mirror. It asks first: a disposable microVM from the `nixarchy-desktop` template, or this host's real desktop with a human-granted control. Then it runs that path end to end, with `mirror-vm` driving the guest over vsock |
| **`microvm-sandbox`** | Running disposable MicroVMs for builds, tests, and agent workloads, including file staging, worktree sharing, and cleanup |

What each skill corrects, how **Menu ▸ Trigger ▸ Ask** routes to them, and
running them against a local model with no account and no network:
[the AI page](https://olafkfreund.github.io/nixarchy/manual/ai). The reasoning
behind the split, and the measurements behind refusing a CPU-only model, are in
[docs/internals/design.md](docs/internals/design.md#ai).

## Staying current with Omarchy

Almost nothing here waits on a maintainer.

**66 of the 88 apps never touch this repo.** Chrome, VSCode, Signal and the rest
are installed as `pkgs.<name>` from **your** nixpkgs, and the five
module-backed ones (Steam, 1Password, Tailscale, Firefox, Xbox controllers)
come from there too — the module is NixOS', not this repo's. Your own
`nix flake update` moves all of them. Nixarchy is not in that path, so there
is nobody to wait for.

**Omarchy itself is checked daily.** `omarchy.yml` asks GitHub for the newest
release, and if it differs from the pin it bumps the input and re-runs every
assertion against the new tree:

```
v4.0.0 -> v4.0.1
  ✓ the vendored tree builds
  ✓ every bin this port replaces is still there
  ✓ every substituteInPlace anchor still matches   (--replace-fail)
  ✓ every menu row it overrides still exists
  ✓ all 37 Install rows are still mapped in data/apps.nix
  ✓ a booted session renders its wallpaper   (delta 10, threshold 120)
```

Each line is a different way upstream can break this port, and each has caught
a real one. The last is the reason the others are not enough on their own: the
desktop once rendered pure black while every other check passed — a wallpaper
wider than `GL_MAX_TEXTURE_SIZE` draws nothing at all while Qt still reports
the image `Ready`. So the session test boots a machine, screenshots it through
qemu, and compares the screen's average colour to the wallpaper's own.

If they all pass, the bump merges itself. When one fails, the run summary
names which of them broke and which file to edit.

**And something watches the watchers.** `review.yml` runs at 06:00, after the
others have finished, and asks two questions in one place: is anything this
repo pins behind what upstream ships, and did the jobs that are supposed to
answer that actually run and pass? Findings go into a single issue, edited in
place each night and closed automatically when everything is green.

It exists because the daily check above once failed for three nights running
and nobody heard: twice it was killed by its own timeout -- which GitHub
records as *cancelled*, and `if: failure()` does not catch -- and once it
failed on a false positive in a copy of a check that had drifted from the
original. A security release sat unadopted the whole time. The same script
runs at a prompt:

```
nix run .#review
```

**A new app in Omarchy's Install menu is usually one line** in
`data/apps.nix` — `attr` for a plain nixpkgs package, `option` for something
that needs a NixOS module. The menu rewiring and its Remove row are generated
from that entry.

### Run Omarchy edge, or your own checkout

Stable follows Omarchy's releases. Two other channels let you run ahead of
them, chosen in **Update ▸ Channel** or from a terminal:

```bash
nixarchy channel omarchy edge          # Omarchy's quattro branch, built and booted here first
nixarchy channel omarchy dev ~/omarchy # Omarchy from your own git checkout
nixarchy channel omarchy stable        # back to the release
```

**Edge** is a nixarchy branch that moves at most once a day, and only after
that day's `quattro` has built with every NixOS patch and booted three
desktops. When edge refuses a new `quattro` commit, it keeps publishing `main`
on the last good pin and an
[`omarchy-edge-held`](https://github.com/olafkfreund/nixarchy/issues?q=label%3Aomarchy-edge-held)
issue says why; [`omarchy-edge`](https://github.com/olafkfreund/nixarchy/issues?q=label%3Aomarchy-edge)
means edge itself did not publish. **Dev** builds your checkout's committed
work with nixarchy's patches applied. Both are independent of your nixpkgs
channel (**Update ▸ Nixpkgs**).

**With your own NixOS flake**, the channel is the `url` of your `nixarchy`
input. Change it, then `nix flake update nixarchy` and rebuild:

```nix
nixarchy = {
  url = "github:olafkfreund/nixarchy/edge";   # …/release for stable; no branch follows main
  inputs.nixpkgs.follows = "nixpkgs";
};
```

The whole story (dev by hand, trying edge on one machine, going back):
**[Omarchy channels](https://olafkfreund.github.io/nixarchy/manual/omarchy-channels)**.

## Keeping applications updated

Most of it is not our job, and should not be:

| where the app comes from | who updates it |
|---|---|
| nixpkgs (66 of 88 apps) | **nobody** — your own `nix flake update` |
| pinned in this repo (2) | a nightly bot, opening a PR |
| `zen` | upstream's own flake |
| `retroarch` | nixpkgs, via this flake's own pin — it is a rebuild with cores |

For the handful pinned here by version and hash, `.github/workflows/update.yml`
runs `nix run .#update` nightly — every package with an `updateScript`, listed
by `nix eval .#update.pinned` — builds each of them, and opens a
PR. Those PRs are **not** auto-merged: a build proves a package assembles, not
that it still launches, and two of them are proprietary Electron bundles that
can do the first without the second.

Every app also exposes a `package` option, so a newer version is yours to take
without a fork or a PR:

```nix
programs.nixarchy.apps.once.package =
  nixarchy.packages.${system}.once.overrideAttrs (old: rec {
    version = "0.4.0";
    src = pkgs.fetchurl {
      url = "…";
      sha256 = "…";
    };
  });
```

## Releases

```nix
inputs.nixarchy = {
  url = "github:olafkfreund/nixarchy/release";
  inputs.nixpkgs.follows = "nixpkgs";
};
```

`release` follows the newest tagged release; to pin one exactly,
use its tag instead, for example `github:olafkfreund/nixarchy/v4.5.0-1`.

A tag also publishes the network ISO and a `SHA256SUMS` to
the [Releases](https://github.com/olafkfreund/nixarchy/releases) page, so a tag
is both something to pin and something to install from.

**The version names the Omarchy it vendors**, because that is the first thing
anyone needs to know about a packaging repo: `v4.0.1-1` is Omarchy 4.0.1. The
suffix counts packaging releases against that upstream — a fix here that does
not move Omarchy becomes `v4.0.1-2`, and Omarchy 4.0.2 becomes `v4.0.2-1`. A
plain semantic version would leave you reading the changelog to answer the
question the tag should answer on sight.

`inputs.nixpkgs.follows` is worth setting. The module takes its package from
`pkgs.extend`, so following your nixpkgs keeps Omarchy's ~80 runtime
dependencies as the store paths your system already has, rather than a second
copy built from nixarchy's own.

Tracking `main` instead is reasonable while you are trying things — it is what
the machines this is developed on do — but it moves, and the option surface has
been moving with it.

The `nix run` commands in this README are deliberately left unpinned.
`doctor`, `verify` and `vm` are one-shot and change nothing, so the newest is
the one you want; it is flake *inputs*, which decide what your system is built
from, that are worth holding still.

**There is no 1.0 yet, deliberately.** `plugins`, `preinstallsExclude` and
`bootSplash` were all added within a day of each other. 1.0 is a promise that
the options have stopped changing, and they have not; that number is worth
keeping until it means something. Until then, expect options to be added and
occasionally reshaped between releases, and read the release notes before
bumping.

**Two kinds of "stable".** `nixarchy channel stable` picks your *nixpkgs*
(26.05 instead of unstable; see
[Stable or unstable](https://olafkfreund.github.io/nixarchy/manual/channels)).
The `release` branch picks your *nixarchy*. Every installed machine follows
`release`, so `nix flake update nixarchy` moves it to the latest release and
never to `main`. The two choices are independent.

### Releasing

`main` takes every merge; `release` is what users get. It moves only when a
`v*` tag is pushed, and `release.yml` fast-forwards it to the tag. It never
moves backwards.

Every Monday a workflow (`weekly.yml`) updates one issue labelled
`release-candidate`. The issue names the newest commit that nightly built,
installed and booted, the tag it would be, and what would ship. Cutting the
release is the two commands in that issue. Nothing tags automatically.

A release is either the tip of `main` or that newest green nightly. The
release job refuses any other commit behind `main`: that is how `v4.0.2-7`
shipped without a fix that was already merged.

**A hotfix**, when one fix cannot wait for everything else on `main`:

1. Merge the fix to `main` as usual.
2. `git switch -c hotfix/<issue> origin/release`, then `git cherry-pick` it.
3. Tag the branch head with the next packaging number (`v4.0.4-1` becomes
   `v4.0.4-2`) and push the tag. `release.yml` publishes it and moves
   `release`, because the commit is not on `main` and descends from `release`.
4. Merge the tag back into `main` with a merge commit, keeping `main`'s tree:
   `git merge -s ours <tag>` on a branch, opened as a pull request and merged
   with **Create a merge commit**. Without this, `release` is no longer an
   ancestor of `main`, and the next normal release cannot move it. The weekly
   issue warns when this step was missed.

## What it takes to keep this working

Every pull request installs nixarchy onto a blank disk, boots a desktop and runs its checks, so CI is most of the
work. These charts are drawn each night from the timings GitHub already records, over up to 30 days of recorded history
([`ci-stats.yml`](.github/workflows/ci-stats.yml), [the numbers](https://github.com/olafkfreund/nixarchy/blob/ci-stats/summary.md)).
Self-hosted jobs run on one workstation; hosted ones are GitHub's runners.

![CI hours per day, hosted and self-hosted](https://raw.githubusercontent.com/olafkfreund/nixarchy/ci-stats/hours.svg)

![The jobs that take the most CI time](https://raw.githubusercontent.com/olafkfreund/nixarchy/ci-stats/slowest.svg)

![Install check: median wait for a runner, and median run, per day](https://raw.githubusercontent.com/olafkfreund/nixarchy/ci-stats/installs.svg)

![Hours spent re-running jobs](https://raw.githubusercontent.com/olafkfreund/nixarchy/ci-stats/reruns.svg)

Failed runs deleted by hand before the nightly reads them are not counted. Nor is a re-run of a run more than two days old, unless a backfill (`since`) reaches back to it: the API lists runs by when they were first created.

## Roadmap

What is being worked on, and what is planned. The issues are the detail; this
is the shape. The [project board](https://github.com/users/olafkfreund/projects/9)
is the same work with its state attached -- what is in flight, what is waiting,
and what each feature has left. It is public, and the *Shipped* view is the
honest answer to "is this thing alive".

When something lands, it is announced in
[Discussions](https://github.com/olafkfreund/nixarchy/discussions/categories/announcements)
with a changelog: what was added, what changed, and what is coming. This
section says what is PLANNED; a merged pull request announces nothing to
somebody who only uses nixarchy, and that is the gap those posts fill.

### Recently finished

[Agent sandboxes (#2031)](https://github.com/olafkfreund/nixarchy/issues/2031)
lets agents work in isolated MicroVMs with read-only project shares, scoped
credentials and agent tools. An optional dev twin brings the owner's selected
Home Manager configuration into the guest. The MicroVM panel shows owners
and offers a confirmed stop action for running agent-owned guests.

### What is deliberately not planned

**Snap.** `nix-snapd` exposes three options and none of them is a package
list, so a snap cannot be declared at all — it would be an imperative
side-channel in a project whose whole claim is that nothing imperative
survives a rebuild. It also ships a patch its own authors named
`bubblewrap-insecure.patch`, and
[fails on Hyprland](https://discourse.nixos.org/t/snap-apps-fail-with-d-bus-x11-errors-on-nixos-hyprland-nix-snapd/75544),
which is the desktop this is. Nothing worth having is snap-only. See
[#105](https://github.com/olafkfreund/nixarchy/issues/105) for the reasoning
in full.

**Anything that edits a configuration nixarchy did not write.** Adding the
module to a machine you already run means nixarchy is one import among yours,
and the backup and reset work in
[#112](https://github.com/olafkfreund/nixarchy/issues/112) refuses to run
there rather than warning about it.

[Every open issue](https://github.com/olafkfreund/nixarchy/issues) is the
authoritative list. CI verifies that the roadmap lists every open epic.

## Under the hood

What used to be the rest of this file, moved where it can be read without
scrolling past it:

| | |
|---|---|
| [Configuring nixarchy](https://olafkfreund.github.io/nixarchy/manual/configuration) | every option worth a decision: shell functions, plugins, RetroArch cores, the binary cache, Neovim, the boot splash, and what defers to a configuration you already have |
| [The ISO in depth](https://olafkfreund.github.io/nixarchy/manual/the-iso) | writing the stick, the network image, the answers file, and the caveats |
| [Design notes, status, and what running it found](docs/internals/design.md) | each bug that shipped and is now guarded by CI; what proves every claim in *What works*; the AI measurements; the screencast and the development checks |
| [How this is tested](https://olafkfreund.github.io/nixarchy/manual/how-this-is-tested) | what CI runs, when, and what each check does not prove |

## The manual

Every page the site publishes. CI keeps this list honest against
`docs/manual/` — a page added there and not named here fails a pull request,
by name (`build.yml`, "Every manual page is in the sidebar").

**Start here** — what nixarchy is, how to install it, and what a declarative machine changes about your habits

  [Getting Started](https://olafkfreund.github.io/nixarchy/manual/getting-started) · [Try it in a VM](https://olafkfreund.github.io/nixarchy/manual/try-it-in-a-vm) · [The NixOS philosophy, and what it changes](https://olafkfreund.github.io/nixarchy/manual/philosophy) · [The ISO in depth](https://olafkfreund.github.io/nixarchy/manual/the-iso) · [Updating NixOS](https://olafkfreund.github.io/nixarchy/manual/updating-nixos)

**Installing software** — from the menu, from all of nixpkgs, without installing at all, and when the thing is not packaged

  [Other packages](https://olafkfreund.github.io/nixarchy/manual/other-packages) · [Flatpak and Snap](https://olafkfreund.github.io/nixarchy/manual/flatpak-and-snap) · [Try It First](https://olafkfreund.github.io/nixarchy/manual/try-it-first) · [Preview changes](https://olafkfreund.github.io/nixarchy/manual/preview) · [Prebuilt Binaries](https://olafkfreund.github.io/nixarchy/manual/prebuilt-binaries) · [Python](https://olafkfreund.github.io/nixarchy/manual/python)

**Development** — toolchains per project, an Arch or Debian userland, a disposable VM, a phone

  [Development tools](https://olafkfreund.github.io/nixarchy/manual/development-tools) · [Per-project environments](https://olafkfreund.github.io/nixarchy/manual/per-project-environments) · [Boxes](https://olafkfreund.github.io/nixarchy/manual/boxes) · [Sandboxes](https://olafkfreund.github.io/nixarchy/manual/sandboxes) · [Android](https://olafkfreund.github.io/nixarchy/manual/android)

**The desktop** — options, panels, your own files, your own theme, agents, and games

  [Configuring nixarchy](https://olafkfreund.github.io/nixarchy/manual/configuration) · [nixarchy's Plugins](https://olafkfreund.github.io/nixarchy/manual/plugins) · [Dotfiles](https://olafkfreund.github.io/nixarchy/manual/dotfiles) · [Making your own theme](https://olafkfreund.github.io/nixarchy/manual/making-your-own-theme) · [AI](https://olafkfreund.github.io/nixarchy/manual/ai) · [Gaming](https://olafkfreund.github.io/nixarchy/manual/gaming)

**Keeping it running** — updating, stable or unstable, going back, and what to do when something breaks

  [Updates](https://olafkfreund.github.io/nixarchy/manual/updates) · [Stable or unstable](https://olafkfreund.github.io/nixarchy/manual/channels) · [Omarchy channels](https://olafkfreund.github.io/nixarchy/manual/omarchy-channels) · [System snapshots](https://olafkfreund.github.io/nixarchy/manual/system-snapshots) · [Troubleshooting](https://olafkfreund.github.io/nixarchy/manual/troubleshooting) · [How this is tested](https://olafkfreund.github.io/nixarchy/manual/how-this-is-tested)

**Security and access** — the firewall and disk encryption, credentials that are not world-readable, and the session from elsewhere

  [Security](https://olafkfreund.github.io/nixarchy/manual/security) · [Secrets](https://olafkfreund.github.io/nixarchy/manual/secrets) · [Remote desktop](https://olafkfreund.github.io/nixarchy/manual/remote-desktop)

**More than one machine** — one flake for several hosts, an image of this machine, sharing a disk, and installing hands-free

  [Many machines, one repo](https://olafkfreund.github.io/nixarchy/manual/many-machines) · [A reinstall image of this machine](https://olafkfreund.github.io/nixarchy/manual/reinstall-image) · [Dual boot install](https://olafkfreund.github.io/nixarchy/manual/dual-boot-install) · [Unattended installs](https://olafkfreund.github.io/nixarchy/manual/unattended-installs)
## Contributing

Contributions are welcome, and the process is written down rather than
assumed. [`CONTRIBUTING.md`](CONTRIBUTING.md) is the way in for people;
[`AGENTS.md`](AGENTS.md) is the way in for the AI agent most people bring
with them — a priority-ordered list of the mistakes that have actually
happened here, with the reasons attached. Bug reports are routed before they
are filed, because two projects share this desktop:
[the routing rules](pkgs/omarchy/skills/nixarchy/contributing.md) are the
same ones the agents on an installed machine follow.

The short version of the whole process: a fix that would also fix Arch
belongs upstream, and a check that has never been seen failing has never
been seen working.

### The contributor skill

If you work with an AI agent, it picks up the
[`nixarchy-contribute`](.agents/skills/nixarchy-contribute/SKILL.md) skill
from this repository: `.agents/skills/` for agents that read the shared
location, and a link at `.claude/skills/` for Claude Code. Humans can read
it the same way.

**Why it exists.** `AGENTS.md` records what went wrong. The skill records
how we work: the intent, spec and plan gates and why each one is there, which
checks to run and what they cost, VM and MicroVM checks, how to use agents
well (and what they must never do), how to file and answer feedback, and an
index from a symptom to the section that already explains it.

**What it does.** A short entry file routes the agent to the one guide its
task needs, so a typo fix reads one page and a feature reads three.
`checks.contribute-skill` fails on any pull request where the skill names a
file, an `AGENTS.md` section or a template field that no longer exists.

**Making it better.** Change it like any other code: open a pull request.
A new lesson goes in the `AGENTS.md` it belongs to, with one row in the
skill's `lessons.md` pointing at it. If the skill sent you the wrong way,
open an issue saying where. That is exactly the feedback it needs.

## License

[MIT](LICENSE). Vendored Omarchy is MIT, © Basecamp — see [NOTICE](NOTICE).
