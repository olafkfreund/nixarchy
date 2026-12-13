---
title: Making your own theme
---

# Making your own theme

The theme format is Omarchy's and nothing about it changes here: `colors.toml`
drives the generated configs for the terminals, btop, Chromium, Hyprland,
Neovim, Helix, VSCode, Obsidian and the whole Omarchy shell; `mode = "light"`
pairs a theme with light mode; `icons.theme` names a Yaru icon set;
`unlock.png` and `preview-unlock.png` put a theme under _Style > Unlock_;
`~/.config/omarchy/themed/*.tpl` templates teach Omarchy to theme an app it
does not cover; and a theme installed from a repo has its `.lua`, terminal
configs and `vscode.json` dropped for the reasons upstream gives. Read
[the upstream page](https://omarchy.org/manual/making-your-own-theme/) for all
of that. This page covers only what is different.

What one `colors.toml` drives — the bar, the terminal, the borders and the
wallpaper all restyle together when a theme is applied:

![Three full desktop restyles in a row: applying a theme recolours the bar, the terminal, the window borders and the wallpaper in one step](../img/features/themes.gif)

## Theme activation in Omarchy 4.6

Omarchy applies Qt colors. The theme engine's Qt/KDE target now defaults to
false. Thunderbird and Vesktop themes are opt-in through
`programs.nixarchyThemeEngine.targets.thunderbird` and
`programs.nixarchyThemeEngine.targets.vesktop`.

Home Manager installs the Neovim theme bridge under `$XDG_DATA_HOME/nvim/site`.
An explicit Neovim colorscheme takes precedence at startup. Disable
`programs.nixarchyThemeEngine.targets.neovim` if you manage the bridge yourself.
Disable the Starship target to keep your shell's `STARSHIP_CONFIG`.

## Video backgrounds

A theme's `backgrounds/` directory, and the picker that reads it, accept a
video or an animated GIF alongside the usual images: `mp4`, `m4v`, `mov`,
`webm`, `mkv`, `avi`, or `gif`. Drop one in next to your stills --
`~/.config/omarchy/backgrounds/<theme>/` for your own themes, or a theme's
own `backgrounds/` if you are building one -- and it shows up in the
picker and in `omarchy theme bg next` exactly like a picture does.

This plays through [owe](https://github.com/omacom/owe), backported here a
release ahead of upstream carrying it. As upstream describes it, a video
background plays its sound through the default audio output -- there is no
silent-by-default setting. Decoding and rendering a video costs more than a
still, continuously, for as long as it is on screen; on battery that is a
real cost, and owe can be configured to pause while unplugged (see its own
`config.toml.example`, installed beside the package).

`owe status` reports what is currently playing and why; `owe pause` and
`owe resume` override the policy manually, for as long as the session lasts.

Turning the whole feature off is `programs.nixarchy.owe.enable = false;`.
Video and GIF files stay listed and selectable -- nothing here stops you
picking one -- but with the option off nothing is running to play it, so
the desktop draws an empty background and the lock screen shows a still
frame of the video instead. It is on by default everywhere nixarchy
manages the whole machine.

## Where the stock themes live, and why you cannot copy-edit them in place

Upstream says: copy one of the existing themes from `/usr/share/omarchy/themes`
as a base. Here the stock themes live under

```
$OMARCHY_PATH/themes/
```

That is a `/nix/store` path. It is not merely inadvisable to edit; the store
is mounted read-only and the write fails. It also moves on every Omarchy or
nixpkgs bump, so never write the resolved path into anything — always go
through `$OMARCHY_PATH`.

The stock themes' background pictures are not in that folder. Since Omarchy
4.6 they ship separately, as the `omarchy-themes-backgrounds` package, and
applying a stock theme copies them in from there (#2246). So a fork, below,
starts with no pictures and gets one drawn from its colours. To keep the
stock pictures, apply the stock theme, make the fork, then copy them in from
the theme that is applied:

```sh
cp -r --no-preserve=mode ~/.local/state/omarchy/current/theme/backgrounds \
   ~/.config/omarchy/themes/catppuccin-custom/
```

To add your own picture to any theme, stock or not, put it in
`~/.config/omarchy/backgrounds/<theme>/`.

Your own themes go where they always did, `~/.config/omarchy/themes/`, and
anything in that folder shows up in the theme picker. Two workflows, both
starting from the store copy:

**Overlay.** Create a directory with the *same slug* as a stock theme and put
only the files you want to change in it. When the theme is applied, the stock
theme is copied first and your files win on top.

```sh
mkdir -p ~/.config/omarchy/themes/catppuccin
cp --no-preserve=mode "$OMARCHY_PATH"/themes/catppuccin/colors.toml \
   ~/.config/omarchy/themes/catppuccin/
# edit colors.toml, then re-apply the theme
```

**Fork.** Copy the whole theme under a new slug and treat it as yours.

```sh
cp -r --no-preserve=mode "$OMARCHY_PATH"/themes/catppuccin \
   ~/.config/omarchy/themes/catppuccin-custom
```

`--no-preserve=mode` matters in both. Files in the store are read-only, and
`cp` preserves that by default; without the flag your copy starts life
unwritable and the first edit fails with a permissions error that looks like
the store's, one directory over from where the store is.

The overlay is the better default for small tweaks: the stock theme keeps
tracking upstream when `omarchy update` moves the `nixarchy` input, and only
your `colors.toml` stays pinned. A fork freezes everything at the version you
copied.

## Installing and distributing

`omarchy theme install <url>` works unchanged. It clones at runtime into
`~/.config/omarchy/themes/`, which is yours, so nothing about the store gets in
its way — and the same `omarchy-[themename]-theme` naming convention and the
submission route to [omarchy.org/themes](https://omarchy.org/themes/) apply.

## Aether

Upstream points you at Aether, its GUI theme builder, for playing with colours
and searching for backgrounds. It is one of Omarchy's own applications rather
than a nixpkgs package, so nixarchy does not preinstall it as upstream does.
Editing `colors.toml` by hand, as the overlay above does, is the route here.
