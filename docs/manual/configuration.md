---
title: Configuring nixarchy
---

# Configuring nixarchy

Every option the module exposes that is worth a decision, and what each one
defers to. The install paths are in [Getting Started](getting-started); this
page is what to read once the desktop is up and you want it to be yours. It
used to be the middle of the README, and moved here unchanged.

## The module, in one flake


```nix
{
  inputs.nixarchy.url = "github:olafkfreund/nixarchy/release";

  outputs = { nixpkgs, nixarchy, ... }: {
    nixosConfigurations.mymachine = nixpkgs.lib.nixosSystem {
      modules = [
        nixarchy.nixosModules.nixarchy
        {
          programs.nixarchy.enable = true;
          # Where nixarchy-apply copies your app selection before rebuilding.
          programs.nixarchy.flake = "/home/you/nixos-config";
        }
        ./nixarchy-apps.nix # the generated selection
      ];
    };
  };
}
```

`release` follows the newest tagged release; to pin one exactly,
use its tag instead, for example `github:olafkfreund/nixarchy/v4.5.0-1`.

And in Home Manager:

```nix
{
  imports = [ nixarchy.homeManagerModules.nixarchy ];
  programs.nixarchy.enable = true;
  programs.nixarchy.defaultTheme = "tokyo-night";
}
```

With Home Manager inside NixOS and several users, read
[Faster evaluation with several Home Manager users](#faster-evaluation-with-several-home-manager-users).

## Faster evaluation with several Home Manager users

**Who this is for:** a NixOS configuration that runs Home Manager as a NixOS
module with `home-manager.useGlobalPkgs = true`, especially one with several
users, or a flake that configures many machines. Standalone Home Manager, and
`useGlobalPkgs = false`, gain nothing from it.

**What it costs today.** nixarchy builds its packages on top of your `pkgs`.
It does that once for the system, and once more for every Home Manager user,
and each time is a full evaluation of nixpkgs. On nixarchy's reference machine
with four Home Manager users, sharing one evaluation took the CPU time from
8.7 to 3.6 seconds and the thunks Nix allocated from 6.0 to 2.8 million
(`NIX_SHOW_STATS=1`, `--no-eval-cache`).

**The opt-in.** Add nixarchy's overlay to your own package set. In the flake
above, that is one more line in the inline module, where `nixarchy` is in
scope:

```nix
{
  programs.nixarchy.enable = true;
  nixpkgs.overlays = [ nixarchy.overlays.default ];
}
```

**What changes:** the system and every `useGlobalPkgs` user now share one
evaluation of nixarchy's packages. On nixarchy's reference machine the
packages are identical, so nothing is rebuilt; check your own machine as
below.

One case does change what is built: an overlay of yours, listed after
nixarchy's, that changes one of nixarchy's packages such as `omarchy`.
Without the opt-in, nixarchy applied its overlay again on top of yours and
your change was lost. With it, your change takes effect.

**What does not change:**

- If you set a Home Manager `pkgs` yourself, through
  `home-manager.extraSpecialArgs.pkgs` or a user's `_module.args.pkgs`, that
  user keeps it, and keeps its own evaluation.
- nixarchy's overlay replaces nothing nixpkgs already has; it only adds.

**Check that nothing changed.** Unless the case above applies to you, the
system's derivation is the same before and after, so this prints the same path
both times:

```sh
nix eval --raw .#nixosConfigurations.mymachine.config.system.build.toplevel.drvPath
```

nixarchy asserts the same on every pull request: `checks.overlay-opt-in`
evaluates its reference machine and a Home Manager user with and without the
overlay, and fails if either derivation differs, or if the overlay starts
replacing a nixpkgs package.

**Check that it helped.** Time the same command before and after:

```sh
time nix eval --no-eval-cache --raw .#nixosConfigurations.mymachine.config.system.build.toplevel.drvPath
```

**Why it is not automatic.** nixarchy cannot tell from inside a module that
your Home Manager `pkgs` really is the system's, because Home Manager lets you
replace it. So it does not assume so; adding the overlay is how you tell it.

## Shell functions

Omarchy's [shell functions](https://omarchy.org/manual/shell-functions/) —
`compress`, `dip`, `hdl`, `tdl`, `iso2sd`, the tmux and git-worktree helpers,
20 in all — come from a bash rc chain that also sets aliases and `EDITOR`. It
needs no patching here: every path in it resolves through `OMARCHY_PATH`.

It is on by default, and opinionated: it aliases `ls` to eza, `cd` to zoxide
and `g` to git. Turn it off if you bring your own shell config:

```nix
programs.nixarchy.bashIntegration = false;
```

Left on, it loads from `/etc/bashrc` — *before* `~/.bashrc` — so anything you
define yourself still wins. Nothing in the desktop depends on it: the menus
call the `omarchy-*` executables directly, not these functions.

## Plugins

[Omarchy's plugin system](https://omarchy.org/manual/shell-plugins/) works here
unchanged — the menu below is upstream's own, running on NixOS:

![Setup > Plugins, with Enable, Disable, Add, Clone and Remove](https://github.com/olafkfreund/nixarchy/raw/main/docs/screenshots/17-plugins-menu.jpg)

Two published third-party plugins, installed into that session and then turned
off again. The top bar is the same bar in both strips — the teleprompter glyph
beside the clock and the widget-toggle icon on the right are
[omteleprompt](https://github.com/seyhunak/omteleprompt) and
[omarchy-bar-toggle](https://github.com/r3mcos3/omarchy-bar-toggle):

![The same bar with two plugins enabled, then disabled](https://github.com/olafkfreund/nixarchy/raw/main/docs/screenshots/18-plugins-bar.jpg)

Both frames come out of `checks.plugin`, which installs those two plugins from
their real repositories on every push and fails if the shell does not load
them. Adding one is a command, not a rebuild:

```bash
omarchy plugin add https://github.com/seyhunak/omteleprompt.git --enable
```

![omarchy plugin add in a terminal — Cloning, then Added, then Enabled remco.bar-toggle — and the bar showing the plugin's toggle](../img/features/plugin.gif)

Or from the menu above, which is where most people will find it. Add opens a
floating terminal and asks for the URL. Those rows are upstream's own — nixarchy
adds none and, more to the point, takes none away: the menu you see is Omarchy's default with the
nixarchy extension merged over it by id, and that extension rewrites only the
`install.*` and `remove.*` rows. The check asserts it never names a
`setup.plugin.*` id, because an override that did would hide the row with no
error anywhere.

That clones into `~/.config/omarchy/plugins/` at runtime and the running shell
picks it up — no rebuild, no flake edit, nothing added to `apps.nix`. It is
upstream's design and nixarchy keeps it: a plugin is somebody's QML loaded into
your bar, and pinning that in a flake would make trying one a five-minute
round trip instead of a command.

Two things make it work on NixOS that would otherwise be quiet failures, and
both are covered by `nix build .#checks.x86_64-linux.plugin`, which installs two
real published plugins and then removes them again:

- **`~/.config/omarchy` is a real directory, not a store symlink.** Home Manager's
  usual answer for a config file is a read-only link into `/nix/store`. The seed
  uses `cp -rn` instead, so `plugin add` can write there at all.
- **A plugin gets whatever `pkgs/omarchy/default.nix` declares, and nothing else.**
  Plugins shell out to commands they assume are present — omteleprompt's voice
  mode runs `python3`, `parecord` and `arecord`. On Arch those are just there.
  Here they are on the list, and the check keeps them there. A plugin needing
  something that isn't will fail silently inside a QML `Process`, so if one
  misbehaves, that is the first thing to look at.

### Declaring plugins in your configuration

Plugins can also be pinned, so a machine rebuilt from your flake comes up with
them already there:

```nix
programs.nixarchy.plugins.omteleprompt.src = pkgs.fetchgit {
  url = "https://github.com/seyhunak/omteleprompt.git";
  rev = "9a35865220a0c9d65132329e446a84c466545110";
  hash = "sha256-KJM/AC1DnPwob40lo39Rlk9qkyKTI++bss1wPIcGsTs=";
};
```

`src` is any directory with a `manifest.json` at its root — a `fetchgit`, a
flake input, or a path in your own repo while you write one.

This works because upstream already separates the two halves: a plugin's *code*
lives in `~/.config/omarchy/plugins/<id>/`, while whether it is enabled and
where it sits in the bar are recorded in `~/.config/omarchy/shell.json` by the
running shell. So the code can come from the store — the directory is a symlink,
which upstream's scan follows and `omarchy plugin remove` has an explicit branch
for — without freezing anything the user changes at runtime.

Three consequences worth knowing, all of them deliberate:

- **It installs a plugin; it does not enable one.** Enable it once from
  Setup → Plugins and that choice sticks, because it is recorded in
  `shell.json` rather than in the plugin folder. Managing enablement from Nix
  would mean a plugin you turned off came back at the next rebuild.
- **The id comes from the plugin's own `manifest.json`**, not from the
  attribute name. It is what the shell, the menu and every `omarchy-plugin-*`
  command key on, so a folder named anything else would be a plugin you could
  not enable or remove by the name on screen.
- **A broken manifest fails the rebuild**, checked with upstream's own
  `omarchy-plugin-validate` rather than a copy of its rules — so it cannot
  drift at the next Omarchy bump. You find out at `nixos-rebuild` instead of
  after logging in to a plugin that installed and does nothing.
- **Validating the installed folder by hand refuses it, and that is
  expected.** A declared plugin is installed as a link into the store, and
  `omarchy-plugin-validate` refuses any symlink in a plugin folder, the folder
  itself included. The rebuild has already validated the plugin itself, the
  store path the link points to. To check it again, validate that:
  `omarchy plugin validate "$(readlink -f ~/.config/omarchy/plugins/<id>)"`.

`omarchy plugin add` still works alongside this, and the two do not collide: a
plugin you add by hand is a real directory this never touches, and adding one
whose id you already declare is refused rather than installed twice.

Plugins run unsandboxed inside your long-lived shell process. Upstream warns
about this at the prompt and refuses `ext::`-style URLs that would run a command
at clone time; both behaviours are intact here.

### nixarchy's own plugins

What each one does, what it solves, and screenshots: [nixarchy's plugins](plugins).

A few plugins are part of nixarchy itself, and those are the exception to "it
installs, it does not enable". **nixarchy.pkg**, the package manager panel, is
installed wherever nixarchy is, turned on at your first login, and opened from
**Install ▸ Packages** or, on a new install, **Super+Alt+N**. **nixarchy.podman**,
the Podman panel, follows podman rather than nixarchy: it comes with the Podman
service row or with boxes, opens from **Nixarchy ▸ Podman** or **Super+Alt+O**, and
is absent where podman is off (the key then says the panel is not installed).

The GitLab pipelines panel ([nixarchy-gltui](https://github.com/olafkfreund/nixarchy-gltui))
is the same: installed with `glab`, on at your first login, opened from
**Nixarchy ▸ GitLab Pipelines** or **Super+Alt+P** (its keys: **Super+Ctrl+Alt+P**).
It needs `glab auth login` once; until then it says so and stops polling.
If you ran the panel before nixarchy shipped it, its own `register` may have
written `apps.gitlab-pipelines` and `learn.gitlab-pipelines-keybindings` into
`~/.config/omarchy/extensions/omarchy-menu.jsonc`. Your file wins over
nixarchy's rows, so delete those two keys to get nixarchy's.
Since #1329 nixarchy's Dev environments, GitHub Actions, GitLab Pipelines,
Herdr and Podman rows are under Trigger, so an `apps.*` key of theirs in your
extension file, whether a panel's `register` wrote it or you pasted the panel's
own `share/omarchy-menu.jsonc` snippet, only adds a second row under Apps, and
on quattro that row cannot be browsed to.
The GitHub Actions panel ([nixarchy-ghtui](https://github.com/olafkfreund/nixarchy-ghtui))
is its GitHub twin: installed with `gh`, opened from **Nixarchy ▸ GitHub Actions**
or **Super+Alt+A** (its keys: **Super+Ctrl+Alt+A**), and it needs
`gh auth login` once. The same two keys apply, as `apps.github-actions` and
`learn.github-actions-keybindings`.
The herdr sessions widget ([nixarchy-herdr](https://github.com/olafkfreund/nixarchy-herdr))
sits in the bar's right section with `herdr` itself, on at your first login,
and opens from **Nixarchy ▸ Herdr** or **Super+Alt+H**. `herdr update` cannot
write to the Nix store: update herdr with nixpkgs, or put your own build ahead
of it on `PATH`.
The Gliff-Manager widget ([nixarchy-gliff-manager](https://github.com/olafkfreund/nixarchy-gliff-manager))
follows gliff rather than nixarchy: it comes wherever nixarchy installs gliff (`preinstalls`, unless gliff is in
`preinstallsExclude`), and
opens from the bar or **Setup ▸ Remote desktop ▸ Manage gliff machines**.

"Once" is the point. A marker in `~/.local/state/nixarchy/enabled-once/` records
that it was turned on, so if you turn it off in Setup → Plugins it stays off. To
stop nixarchy installing one at all:

```nix
programs.nixarchy.defaultPlugins.rebuild = false;
programs.nixarchy.defaultPlugins.pkg = false;
programs.nixarchy.defaultPlugins.flatsnap = false;
programs.nixarchy.defaultPlugins.menu = false;
programs.nixarchy.defaultPlugins.podman = false;
programs.nixarchy.defaultPlugins.gliff-manager = false;
programs.nixarchy.defaultPlugins.gitlab = false;
programs.nixarchy.defaultPlugins.github = false;
programs.nixarchy.defaultPlugins.hyprforge = false;
programs.nixarchy.defaultPlugins.herdr = false;
programs.nixarchy.defaultPlugins.distrobox = false;
programs.nixarchy.defaultPlugins.microvm = false;
programs.nixarchy.defaultPlugins.devenv = false;
programs.nixarchy.defaultPlugins.plugin-browser = false;
programs.nixarchy.defaultPlugins.omatheme = false;
programs.nixarchy.defaultPlugins.ai-mirror = false;
```

ai-mirror is already off on a machine where you run ai-mirror's own module
(`programs.ai-mirror.enable`), because yours wins.

That never edits your `shell.json`, so a plugin you already have on stays on
until you turn it off there. If you already declare it yourself through
`programs.nixarchy.plugins`, your `src` wins.

## RetroArch cores

`pkgs.retroarch` is `retroarch-with-cores` built with an **empty** core list,
so installing it plainly gives an emulator that can run nothing.
`programs.nixarchy.apps.retroarch` therefore ships its own build with 13 cores
— every core Omarchy's own picker offers that nixpkgs carries under a free
licence, with bsnes and blastem standing in for the unfree snes9x and
genesis-plus-gx.

`retroarch-full` would be the obvious alternative and is the wrong one: it
pulls unfree cores, and a single unfree package in the app list aborts the
whole rebuild rather than failing on its own. nixarchy allows unfree by
default, so widening the set is just the override:

```nix
programs.nixarchy.apps.retroarch = {
  enable = true;
  package = pkgs.retroarch.withCores (c: [ c.snes9x c.mame c.dolphin ]);
};
```

Whatever you pick shows up in the menu picker: upstream filtered the core
directory against 22 hardcoded names, which would have hidden anything you
added, so nixarchy lists what is actually installed and takes the labels from
`libretro-core-info`.

## Binary cache

Enabling nixarchy otherwise means compiling a compositor: it takes Hyprland
from hyprwm's own flake, tracking their branch rather than nixpkgs' packaging.
The module adds both caches for you:

```
https://nixarchy.cachix.org   the vendored tree and this flake's own packages
https://hyprland.cachix.org   hyprwm's own builds -- the compositor and its
                              portal, which is why nothing here compiles one
```

`programs.nixarchy.binaryCaches = false` if you would rather trust neither and
build from source. This is the one setting worth a deliberate decision:
substituters are a list, so they merge into whatever you already trust without
any conflict to warn you.

## Neovim, and the config you may already have

On Arch, Omarchy's Neovim setup arrives as an `omarchy-nvim` package. That
package has no published source — it is not in the basecamp org and the
repository serves binaries — but Omarchy carried the same files in-tree as
`config/nvim` until v3.0.2, and `pkgs/omarchy-nvim/` is that tree, byte for
byte, at the last revision anyone can read.

It is three files and under three kilobytes, because it is not a Neovim
distribution: it is **LazyVim**, plus what Omarchy changes about it. LazyVim
still resolves and locks its own plugins at runtime, exactly as on Arch.

Neovim itself is installed either way — it is one of the omarchy package's
runtime dependencies, as it is one of upstream's base packages. The only
question is `~/.config/nvim`, which is yours:

```nix
programs.nixarchy.neovim = "theme-only";   # the default
```

| | `theme-only` (default) | `adopt` | `off` |
|---|---|---|---|
| **no `~/.config/nvim`** — a fresh install | seed the config, link the theme | same | nothing |
| **you have one, no `theme.lua`** | add only the theme link | same | nothing |
| **you have a real `theme.lua`** | keep yours, say so | keep yours, and name what will collide | nothing |

**Nothing here ever overwrites a file you wrote,** and there is no setting that
does — an editor configuration is not this module's to replace. The seed fires
only into a directory that does not exist, because half-seeding is worse than
not seeding: LazyVim reads every `.lua` under `lua/plugins` as a plugin spec,
so dropping Omarchy's into someone else's config means their setup silently
loads two it never asked for.

The theming is one symlink:

```
~/.config/nvim/lua/plugins/theme.lua → ~/.local/state/omarchy/current/theme/neovim.lua
```

All 22 themes ship a `neovim.lua`, and that link is what reads it. It is set
only when the path is absent or already a symlink — the same rule upstream's
own migrations follow.

`adopt` adds nothing to what is written; it names the collisions instead. A
`lua/plugins/colorscheme.lua` beside the link is two LazyVim specs setting
`opts.colorscheme`, and a Home-Manager-owned `~/.config/nvim` is a tree the
link cannot be written into at all. Both work alone and disagree together,
which is the kind of thing worth being told once rather than debugging.

## Naming the user who runs the desktop

```nix
programs.nixarchy.user = "alice";
```

Optional, and worth setting. A NixOS machine has many users and the module
cannot guess which one logs into Omarchy, so the few things that need a name
are skipped rather than applied to someone arbitrary. Today that is the
**`input` group** — upstream's installer runs `usermod -aG input`, and without
it the dictation tools and game controllers Omarchy offers cannot read their
devices.

`browserThemeUser` is deliberately *not* defaulted from it: naming the desktop
user should not silently hand them the browsers' policy directories.

## Language

```nix
programs.nixarchy.language = "da";
```

Omarchy releases newer than v4.0.4 have **Setup ▸ Language**, which switches
the interface and the session's `LANG` together. On Arch it builds a missing
locale on the spot. NixOS cannot: the locales a machine has are fixed when
the system is built.

So the first time you pick a language whose locale is not built yet,
nixarchy records the choice instead. Then:

1. Apply it with `nixarchy-apply`, or **Install ▸ Apply changes**.
2. Pick the language again. This time it switches at once.

Picking a language you have already applied needs no rebuild.

The choice is one line in `~/.config/nixarchy/services.nix`, and
`nixarchy-language-select` is the command that writes it:

```sh
nixarchy-language-select da     # record Danish
nixarchy-language-select null   # back to the default set of locales
```

Set the fallback glyphs for Han text when an app omits CJK language information
or uses a language such as English for the whole page.

```nix
programs.nixarchy.fonts.cjkDefault = "zh-cn";
```

Choose `"zh-cn"` for Simplified Chinese, `"zh-tw"` for Traditional Chinese
(Taiwan), `"zh-hk"` for Traditional Chinese (Hong Kong), or `"ko"` for Korean.
The default `"ja"` keeps the Japanese fallback.

This is the machine default: the login screen and any user who has not chosen
use it. Each user can choose their own forms, and that choice wins for them
alone:

```sh
omarchy font cjk tc        # jp, kr, sc, tc or hk
omarchy font cjk default   # back to the machine default
```

The first CJK input method or language you pick under **Setup** makes the
same choice, if you have not made one yet.
Rules of your own in `~/.config/fontconfig/conf.d` also load after the machine
default. Omarchy's rules live in `/etc/fonts/conf.d/50-omarchy.conf`, where
upstream puts them. A `fonts.fontconfig.localConf` of your own loads after
them, rather than replacing them.

On your own flake, set the option directly, as above. It accepts the codes
in Omarchy's own language list. On v4.0.4, which has no list, only `null` is
accepted. It adds one locale through `i18n.extraLocales`, next to any you add
yourself, and leaves `i18n.defaultLocale` alone: `LANG` stays a per-user
setting, as it is upstream.

## Typing Japanese, Korean and Chinese

All five input-method engines Omarchy offers under **Setup ▸ Typing ▸ Input
Methods** are installed by default on `i18n.inputMethod.fcitx5.addons`:

| Choice in the menu | Engine | Package |
|---|---|---|
| Japanese (Mozc) | `mozc` | `pkgs.fcitx5-mozc` |
| Korean (Hangul) | `hangul` | `pkgs.fcitx5-hangul` |
| Simplified Chinese (Pinyin) | `pinyin` | `pkgs.qt6Packages.fcitx5-chinese-addons` |
| Taiwanese (Zhuyin / Chewing) | `chewing` | `pkgs.fcitx5-chewing` |
| Hong Kong (Cangjie 5) | `cangjie5` | `pkgs.fcitx5-table-extra` |

Pick one from **Setup ▸ Typing ▸ Input Methods**, from **Setup ▸ Language**
(which enables the matching engine for Japanese, Korean or Chinese when you
do not already have one), or from a terminal:

```sh
omarchy setup input mozc
```

No rebuild is needed. **Super+I** and the bar indicator cycle between your
keyboard layout and the active engine. When Fcitx5 starts with a stock US
profile on a non-US Latin keyboard layout, `omarchy-fcitx5` aligns the group's
default layout to Hyprland's once so position-based engines (`hangul`,
`chewing`, `cangjie5`) keep their expected keys.

On a fresh home, tapping **Shift** alone flips between the active engine and
Latin input. Existing machines keep their `~/.config/fcitx5/config` untouched;
to add the Shift toggle there, add these two lines to
`~/.config/fcitx5/config` and run `omarchy-restart-xcompose`:

```ini
[Hotkey/AltTriggerKeys]
0=Shift_L
```

`i18n.inputMethod.fcitx5.addons` is a normal merging list, so another addon in
your configuration (such as `pkgs.fcitx5-rime`) joins these five. Pinyin is
built with `-DENABLE_BROWSER=OFF` to keep `qtwebengine` out of every machine's
closure; that drops only the configuration tool's online dictionary browser
(importing a dictionary file still works). To shed the default engines, or to
use the stock `fcitx5-chinese-addons` and get that dialog back, replace the
list with `lib.mkForce`:

```nix
# Shed all five default engines:
i18n.inputMethod.fcitx5.addons = lib.mkForce [ ];

# Or keep only Mozc and the stock Pinyin (with the online dictionary dialog):
i18n.inputMethod.fcitx5.addons = lib.mkForce [
  pkgs.fcitx5-mozc
  pkgs.qt6Packages.fcitx5-chinese-addons
];
```

## The boot splash and the login screen

Two different screens, with two very different answers.

**The boot splash** is nixarchy's own: the NIXARCHY wordmark draws itself in
with a ttfx text effect -- the same engine the screensaver runs, over the same
ASCII banner -- and a progress bar fills underneath it. The animation is
rendered to stills when the package is built, because Plymouth has no terminal
for ttfx to draw in. The bar is a change from upstream, which shows it only
after a passphrase prompt, so a machine with no encrypted disk never saw it.

It yields to anything that names a theme of its own — stylix does, so a
stylix machine keeps the stylix splash. To take nixarchy's instead:

```nix
programs.nixarchy.bootSplash = "force";
```

`force` moves `boot.plymouth.theme` **and** `themePackages` together. Reaching
for `lib.mkForce` on the theme alone does not work: NixOS asserts the named
theme exists in the package list, and on a stylix machine stylix still owns
that list, so the build fails on a theme it cannot find. `"off"` leaves
`boot.plymouth` alone entirely.

### Display manager defaults

When nixarchy manages the login screen, stable defaults to SDDM. Edge defaults
to Omarchy’s graphical greetd login when the upstream source lacks the SDDM
theme. Edge pins that still ship that theme default to SDDM.

To select greetd explicitly, set `programs.nixarchy.user` to your existing
normal local desktop account. The installer sets the user for you.

```nix
programs.nixarchy.displayManagerBackend = "greetd";
programs.nixarchy.user = "alice"; # Your existing local desktop user.
```

The greetd screen accepts one password prompt for the account named by
`programs.nixarchy.user`. Select `"sddm"` if multiple users need graphical
login. When nixarchy manages SDDM, it uses the packaged Omarchy theme, including
the bundled fallback on pins without the upstream SDDM theme. Set
`programs.nixarchy.greeterThemeUser` to use that user’s theme colors on the
managed login screen and their wallpaper on SDDM.

Plymouth still handles boot and encrypted disk unlock. When installer autologin
is enabled, greetd tries
the automatic session once after boot and shows the password screen on
subsequent launches during that boot.

If graphical login fails, boot a previous working generation from the
systemd-boot menu if it is still available. You can also log in on a console with
**Ctrl+Alt+F2**, restore `displayManagerBackend = "sddm"` in your configuration,
and rebuild for the next boot.

To use a display manager you configure yourself, set
`programs.nixarchy.displayManager = false` and select the **Omarchy** session
from your own greeter.

## Apps you already have

The Install menu dims a row when the app is already there — whether it is in
your selection, or you installed it yourself and nixarchy knows nothing about
it. That second case is the one worth naming: an app in your own
`environment.systemPackages` or `home.packages` used to be offered as though
you had nothing, and taking the offer wrote a second declaration for something
you already run.

`nix run github:olafkfreund/nixarchy#doctor` reports the overlap before you
install anything:

```
Omarchy apps you already have
  15 of them, and nixarchy will not install a second copy:
    Alacritty
    Chrome
    Firefox
    ...
```

Both the report and the menu look for the same thing — the app's command on
PATH — so what the doctor lists and what the menu dims agree. The command comes
from nixpkgs' own `meta.mainProgram`, read at evaluation time without building
anything, because the attribute name is wrong often enough to matter: `vscode`
puts `code` on PATH and `obs-studio` puts `obs`.

**Curated Remove rows stay bound to the selection.** Deselecting affects software
chosen through the curated menu. Your own NixOS and Home Manager declarations
continue to control the apps they install.

Use **Remove > Web App**, **Remove App** in Quick Launcher, or
`omarchy webapp remove "YouTube"` to remove a web launcher. Removing a
bundled web app takes effect immediately for your account and persists across
rebuilds. Its launcher, dock entry and associated URL handling disappear for
your account. The browser profile and data stay in place. If removing a
user-created launcher reveals a bundled entry with the same ID, remove that
entry as well.

## The selection has to be imported

`nixarchy-apply` copies `~/.config/nixarchy/apps.nix` to your flake root as
`nixarchy-apps.nix`. A flake cannot read a file outside its own tree, so the
copy is unavoidable — but **importing it is yours to do**:

```nix
imports = [ ./nixarchy-apps.nix ];   # path relative to the file you add it to
```

Without that line the menu marks apps enabled, apply reports a copy, the
rebuild runs to completion, and **nothing is ever installed**. `apply` now says
so loudly rather than leaving you to work it out from an app that never
appears.

The same generated `nixarchy-apps.nix` names the one user whose
`nixarchy/home.nix` is imported on this host. `programs.nixarchy.user` does not
change that owner. When nobody owns it, applying an edited
`~/.config/nixarchy/home.nix` claims it for the caller; the untouched seed does
not. The owner can apply their file again, including the empty seeded module
to remove their Home Manager package selections while keeping ownership.
Another user's absent or untouched file leaves the owner's selection in place.
An edited file from another user is refused before anything is copied:

    nixarchy-apply: home.nix belongs to alice; bob has edited theirs. Ask alice to apply, or run nixarchy-apply --release-home to give the host up.

The owner can run `nixarchy-apply --release-home` to remove the import and the
flake copy, so a later edited apply can claim the host. Anyone can release it
once the owner's account is confirmed gone; an account lookup failure does not
count as absence. A non-owner can release only when the system reports the
account does not exist; with a network directory (LDAP, sssd) that is offline,
the lookup can report that wrongly, so release as the owner or as root. Release ignores the caller's `home.nix` for that run and
cannot be combined with `--detach`, `--status` or `--log`. A zero-byte
`home.nix` counts as edited: applying it as the owner copies it and the build
fails, rather than treating it as an empty module.

### See what apply would do with your home file

`nixarchy-apply --home-plan [--json]` reports the current home owner, caller,
whether your `home.nix` is the untouched seed, edited or absent, and whether
apply would claim, copy, keep or refuse it. It takes no lock and changes
nothing: it writes only to a private temporary directory, not to your flake
or Nixarchy state. The answer is advisory; apply checks again under its own
lock when you run it.

With `--json`, the one-line contract is
`{"version":1,"owner":null,"caller":"bob","state":"edited","action":"claim","renderUser":"bob","message":null}`.
All seven keys are always present. `owner` is `null` when there is no owner;
`state` is `seed`, `edited` or `absent`; `action` is `claim`, `copy`, `keep` or
`refuse`. `renderUser` is the caller for `claim` or `copy`, the owner for
`keep` (or `null` if there is none), and `null` for `refuse`. `message` is
`null` except on `refuse`, when it is exactly apply's refusal text, including
the `nixarchy-apply: ` prefix. Every decision, including `refuse`, exits 0.
Errors exit 1 and, with `--json`, print `{"version":1,"error":"<text>"}`
on stdout and the same text on stderr; without it, errors print only on
stderr. Any other flag combined with `--home-plan` exits 2 with usage text.
The plain line without `--json` is for people, not a stable contract.

Apply now refuses a caller whose user name fails its Unix-name check
(lower-case letters, digits, `_` and `-`), even when it would only keep the
owner's selection; `--release-home` remains exempt. A damaged or unreadable
`nixarchy-apps.nix` is reported as unreadable, and a seed that cannot be
compared is an error rather than an edited file.

## A change that goes back by itself

Over ssh, a change to the firewall, the network or the login can lock you out. Give it a time limit:

```bash
nixarchy-apply --yes --confirm-within 5m
```

Nixarchy builds first, which does not use up the time. Then it switches, and waits for you. To keep the change, open a **new** ssh login and run:

```bash
nixarchy-apply --confirm
```

A confirmation from the login that started the change is refused. That connection can stay open when every new one is blocked, so it proves nothing.

Without a confirmation in time, the machine goes back to the system it ran before. It does so too when a service fails that did not fail before, when you close the
terminal, and when the machine restarts: until you confirm, the old system is the one that boots. If it cannot go back while it runs, it restarts into the old system.
`nixarchy-apply --undo` goes back at once. The limit can be from 30 seconds to 24 hours, as `30s`, `5m` or `2h`.

While a change waits, every other apply, update or rollback is refused.

`nixarchy-apply --status --json` has the state under `confirm`:
`{"id":"…","state":"waiting","secondsLeft":212,"old":"/nix/store/…","new":"/nix/store/…","running":"/nix/store/…","profile":"/nix/store/…","reason":null,"notRestored":[]}`.
`running` is the system that runs now, and `profile` the one the system profile names.

| `state` | meaning |
|---|---|
| `none` | no change was ever started this way |
| `preparing`, `activating`, `confirming`, `undoing` | it works on it |
| `waiting` | the new system runs; `secondsLeft` until it goes back |
| `confirmed` | the new system stays, and boots |
| `undone` | the old system is back; `notRestored` lists services that did not start again |
| `refused` | nothing was changed; `reason` says why |
| `superseded` | somebody switched to a third system, which was left alone |
| `interrupted` | the work was cut off; `--confirm` or `--undo` finishes it |

What it does not do:

- It does not change your selection or your flake. After an undo, the next apply tries the same change again, and says so.
- It does not take back what a service did to its own data while the new system ran.
- It does not prove that a new kernel boots. A kernel only changes at a restart.
- It starts only from the system that boots by default. After a rollback from the boot menu, or a switch made with `test`, it is refused and says what to do.
- It is refused when somebody set a default with `bootctl set-default`, or when `boot.loader.grub.default` is not the first entry, because another system would boot, not the old one.
- A one-time boot entry that you set by hand for the next start is not touched, and wins over the old system.
- On an encrypted disk that asks for a password at the start, a restart waits for somebody at the keyboard.

Over ssh, the change needs the same right as any switch. With sudo, put `NH_ELEVATION_STRATEGY=auto` before the command.

## Rebuilding refuses a branch you did not choose to deploy

Installing an app from the menu, the bar's rebuild button, `omarchy update`
and the nightly `autoUpdate` all build your flake **as it is checked out**.
If that checkout is on a feature branch (yours, or one a coding agent left
behind), rebuilding deploys that branch to this machine. So all four refuse
when the checkout is on anything other than its default branch, and say so:

    nixarchy: refusing to rebuild from 'feature/x' (a1b2c3d), not main.
      switch back:      git -C /etc/nixos switch main
      build it anyway:  ALLOW_BRANCH_DEPLOY=1 <the command you ran>

The default branch is whatever `origin/HEAD` names, or `main` if that isn't
set. A checkout detached exactly at `origin/main` counts as `main`. A
checkout with no remote, or a flake that isn't a git checkout at all, is
never refused. If your default branch isn't `main` and the message guesses
wrong, `git remote set-head origin -a` teaches it once.

From the bar, a refusal shows as a failed rebuild, with the message in its
log.

## Use another file manager

Install the file manager's binary and desktop entry, and register its portal
backend in your configuration. These options point at those installed pieces;
they do not install them. The change takes effect at your next login.

```nix
environment.systemPackages = [ pkgs.nautilus ];
xdg.portal.extraPortals = [ pkgs.xdg-desktop-portal-gtk ];

programs.nixarchy.fileManager = {
  desktop = "org.gnome.Nautilus.desktop";
  command = "nautilus";
  service = pkgs.nautilus;
  chooserPortal = "gtk";
};
```

`desktop` is the real desktop file ID. A user-level
`~/.config/mimeapps.list` association takes priority over the system default.
`command` is used by the Omarchy menu and both file-manager keybindings; it
must accept a directory argument for the `-cwd` keybinding. `service` may be
any package whose `share/dbus-1/services` contains exactly one `.service` file
with `Name=org.freedesktop.FileManager1`; Nixarchy installs it under the
standard filename.

`chooserPortal` selects the portal backend, with GTK as fallback: `"gtk"`
writes `gtk`, while any other name writes `<name>;gtk`. Nixarchy sets this at
Home Manager activation only while the line still has its shipped or
Nixarchy-recorded value. It leaves a user-edited value and a symlinked file
alone. Returning `chooserPortal` to `null` restores Folio's chooser.

The Dropbox panel remains upstream's and still opens Folio
([upstream issue #10478](https://github.com/omacom/omarchy/issues/10478)).
The dock pin also remains Folio; change it with one click.

## Why it isn't a package list

Several of these are **not packages** on NixOS, and a flat `systemPackages`
list would have been quietly wrong:

| app | what it actually needs |
|---|---|
| Steam | `programs.steam` — an FHS wrapper, or it will not run |
| 1Password | `programs._1password-gui` — a setuid helper, or it cannot unlock |
| Xbox controllers | `hardware.xpadneo` — a kernel driver |
| Firefox | `programs.firefox` — so policies and extensions stay declarative |

`data/apps.nix` records which is which, and per-app `settings` merge at that
app's own option path:

```nix
programs.nixarchy.apps._1password = {
  enable = true;
  settings.polkitPolicyOwners = [ "you" ];   # → programs._1password-gui.polkitPolicyOwners
};
```

Services — Tailscale, Syncthing, OpenSSH — are the companion
catalogue in `data/services.nix` and a file of their own. A service nixarchy
only relays gets upstream's own line, `services.flatpak.enable = true;`; one it
integrates gets an option, `programs.nixarchy.services.tailscale.enable`. There
is no `settings` passthrough on those, because upstream's options are still
upstream's and are written beside ours:

```nix
programs.nixarchy.services.tailscale.enable = true;   # + trusts the interface
services.tailscale.useRoutingFeatures = "client";     # upstream's option, untouched
```

A Tailscale bridge (`omarchy tailscale bridge add`) adds a line to
`~/.ssh/config`. If Home Manager manages that file, add the line there instead:

```nix
programs.ssh.includes = [ "~/.config/omarchy/ssh/tailscale-bridges.conf" ];
```

A browser flags file that Home Manager manages, such as
`~/.config/chromium-flags.conf`, is left alone. That browser then does not open
the bridge's websites; ssh still works.

All eleven entries of `data/services.nix`:

| Service | Category | What you write |
|---|---|---|
| Local AI agent models (Omarchy) | Development | `programs.nixarchy.services.agent-local.enable = true;` |
| devenv | Development | `programs.nixarchy.services.devenv.enable = true;` |
| Flatpak | Desktop | `services.flatpak.enable = true;` |
| 32-bit graphics | Hardware | `hardware.graphics.enable32Bit = true;` |
| Sandboxes (MicroVMs) | Development | `programs.nixarchy.services.microvm.enable = true;` |
| Open WebUI (local chat) | Desktop | `programs.nixarchy.services.open-webui.enable = true;` |
| OpenSSH server | Network | `programs.nixarchy.services.openssh.enable = true;` |
| Podman | Development | `virtualisation.podman.enable = true;` |
| Syncthing | Desktop | `programs.nixarchy.services.syncthing.enable = true;` |
| Tailscale | Network | `programs.nixarchy.services.tailscale.enable = true;` |
| Waydroid (Android apps) | Development | `virtualisation.waydroid.enable = true;` |

## On a machine you already run

`nix run github:olafkfreund/nixarchy#doctor` reads the running system and
prints the configuration that machine needs, before nixarchy is an input
anywhere. The steps are in the README's
[Install](https://github.com/olafkfreund/nixarchy#on-nixos-you-already-run);
this is what the doctor's findings mean, and what the module leaves alone.

Three of the things it reports are worth knowing about in advance, because
each fails *silently*, or misleadingly, rather than loudly:

**Your session may be running an older build than the one installed.**
`OMARCHY_PATH` and `PATH` are set at login and keep pointing at whichever store
path was current then. A `nixos-rebuild switch` installs a new package at a new
path and cannot change the environment of a session already running, so every
`omarchy-*` command the desktop executes -- every keybinding, every menu row --
comes from the old build until you log out and back in. The doctor compares the
two and says so. On Arch this cannot happen: the tree lives at a fixed
`/usr/share/omarchy` overwritten in place, and a running session picks up a new
version at once. Here the path itself changes.

**`Setup > Default browser` may report success and change nothing.** If
`mimeapps.list` is a store symlink -- which is what `xdg.mimeApps` in Home
Manager produces, and the right way to declare it -- `xdg-settings` fails on the
read-only file and *still exits 0*. `omarchy-default-browser`'s `|| exit 1` never
fires. Nothing is broken and nothing says so, which is the only reason it is
worth a section: the fix lives in a file the menu cannot reach.

**A tmpfs `/tmp` smaller than 64 GiB will fail a rebuild as a full disk.** Nix
builds in `$TMPDIR`. When that is a tmpfs it is RAM, not the filesystem `df`
reports on, and a desktop rebuild unpacking several large sources at once
(`cef-binary` alone is ~1.9 GiB unpacked) can exhaust it. What you get is `No
space left on device` and nix's own hint to check free disk space -- on a
machine with hundreds of gigabytes free. Nothing in the error names tmpfs, RAM
or `$TMPDIR`. The doctor names the size and both remedies, and sets neither:
`boot.tmp.*` is your machine's memory policy.

## After it is installed

```sh
nix run github:olafkfreund/nixarchy#verify
```

From inside a running Omarchy session. Everything this repo checks in CI runs
in a machine with no GPU, no Bluetooth radio, no network and no sound -- which
catches a great deal and cannot answer whether the compositor got hardware
acceleration, whether bluetoothd sees an adapter, or whether the RetroArch
cores landed where RetroArch looks. This asks those, and prints what it found
rather than a verdict: `llvmpipe` and `AMD Radeon` are both a pass to a script
and mean opposite things to a person.

On a laptop with hybrid graphics it reads:

```
Session    ✓ Omarchy shell running        pid 2019165
Graphics   ✓ hardware rendering
             Mesa Intel(R) UHD Graphics (CML GT2)
             Intel CometLake-H GT2 [UHD Graphics]
             NVIDIA GA104M [GeForce RTX 3080 Mobile / Max-Q 8GB/16GB]
Bluetooth  ✓ bluetoothd sees 1 adapter(s)
Theme      ✓ portal reports dark          ✓ cursor follows the theme
Shell      ✓ functions wired in           ✓ compose sequences resolve

16 passed, 0 failed, 3 worth a look
```

It distinguishes **absent from broken**: on a machine that has never installed
Omarchy the checks that need it report as notes, not failures, and the header
names the desktop that *is* running.

## If you already have a `~/.config/hypr/hyprland.lua`

Nothing is overwritten, and you keep both desktops. The seed never replaces a
file you own, so Omarchy's own `hyprland.lua` is not installed — and it does not
need to be. The **Omarchy** session entry runs Hyprland with `--config` against
Omarchy's copy in the store, so your Hyprland session stays exactly yours and
Omarchy's is Omarchy's. Pick whichever at the greeter.

You will see one line on rebuild saying so. The only case that warns is
`programs.nixarchy.session = false` *and* a Home Manager-owned `hypr/` — with
no session entry and no installed config, that configuration has Omarchy's
applications and menus but no way to reach its desktop.


Nixarchy never overwrites a file you own, so Omarchy's own `hyprland.lua` is
not installed and nothing in `~/.config/hypr` starts its bar or binds its keys.

The **Omarchy** session is the answer, and it is registered by default. It runs
Hyprland against Omarchy's own config with `--config`, so it needs no file of
yours: your session stays yours, and Omarchy's is Omarchy's. `nix build
.#checks.x86_64-linux.coexist` boots exactly that arrangement -- a foreign
`hyprland.lua` in place, the Omarchy session launched from its own `.desktop`,
and the desktop asserted to render.

The two sessions share
`~/.config/hypr/{monitors,input,bindings,looknfeel,autostart}.lua`, because
Omarchy's bootstrap builds Hyprland's Lua module path from `$HOME/.config` and
nothing else. Only the entry point differs, so editing those changes both.

`~/.config/hypr/layouts.lua` is optional and never seeded. The Omarchy session
loads it automatically after `looknfeel`. Your own session loads it only if
your own `hyprland.lua` requires it. Load order: `looknfeel`, `layouts`,
Hyprforge, then the toggles.

## What defers to you automatically

Every system service the module turns on is `mkDefault`, so your own settings
win rather than colliding. If you already run Docker your way, or
systemd-networkd instead of NetworkManager, or Plymouth off, nothing here
argues with you.

Two cases are handled rather than merely deferred:

| Your machine | What happens |
| --- | --- |
| TLP for power management | set `services.tlp.enable = true` and power-profiles-daemon is left off; NixOS forbids both. `omarchy powerprofiles` stops working, nothing else does. A nixos-hardware laptop profile's TLP *default* does not count as your choice, so power-profiles-daemon stays on there; write `true`, not `lib.mkDefault true`, which conflicts with the profile's own default. Without a laptop profile, `lib.mkDefault true` no longer turns power-profiles-daemon off either, so NixOS's assertion fails the build; `true` fixes it (#2253) |
| A display manager you configure yourself | set `displayManager = false` and select **Omarchy** in your greeter |
| Hyprland already configured | log in through the **Omarchy** session. It runs Hyprland against Omarchy's own `hyprland.lua` via `--config`, so it never needs `~/.config/hypr/hyprland.lua` and your session keeps working |

Two are not, because they are not nixarchy's to resolve:

- **PulseAudio.** NixOS enables PipeWire for any graphical session and asserts
  the two cannot coexist. A plain `programs.hyprland.enable = true` with
  PulseAudio fails the same way, with no nixarchy in sight.
- **Hyprland itself.** `programs.hyprland.enable`, its package and `withUWSM`
  are set outright, not with `mkDefault`. Omarchy is written against Hyprland's
  Lua API; replacing the compositor means `lib.mkForce`, which is the right
  amount of friction for that. If you already pin your own Hyprland, `mkForce`
  it -- anything from 0.55 satisfies the assertion.

The two sessions do share `~/.config/hypr/{monitors,input,bindings,looknfeel,
autostart}.lua`, because Omarchy's bootstrap builds Hyprland's Lua module path
from `$HOME/.config` and nothing else. Only the entry point differs.

### Icon themes and default editors on edge

On edge, a theme change sets the Adwaita icons only when the current icon theme
is Yaru (Omarchy's old default), Adwaita, hicolor or unset. An icon theme you
picked yourself (Papirus, say) stays. A Yaru variant you picked yourself cannot
be told apart from Omarchy's, so it moves to Adwaita once.

Text files on edge open in the editor chosen under **Setup ▸ Default ▸ Editor**,
from every app. An app you picked for a type yourself in
`~/.config/mimeapps.list`, or a NixOS `xdg.mime.defaultApplications` entry, is
kept; a Home Manager `xdg.mimeApps` list is left as Home Manager writes it. One
limit, as upstream wrote it: `nvim.desktop` and `plain.desktop` count as
Omarchy's own past defaults, so a type you set to `plain.desktop` by hand while
Neovim is the default editor opens in Neovim.
