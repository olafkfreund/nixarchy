# modules/home.nix: the reasoning

Moved verbatim from `modules/AGENTS.md` (#2302); the rules are in that register.

## `modules/home.nix`

<a id="what-omarchy-path-points-at-and-the-source-of-ever"></a>

### What OMARCHY_PATH points at, and the source of every file seeded below

```nix
omarchyPath = osConfig.programs.nixarchy.tree or "${cfg.package}/share/omarchy";
```

What OMARCHY_PATH points at, and the source of every file seeded below.

Read across from the NixOS module when there is one, the same way localAi
is: it is the package's own tree with the files nixarchy generates for THIS
machine in it, and the app selection those are built from is only visible
over there. The menu's defaults file is the one that matters -- it carries
the Install-row rewrites, which is how the Install menu stays off pacman
without nixarchy taking ~/.config/omarchy/extensions/omarchy-menu.jsonc,
the file upstream documents as the user's and points plugins at (#210).

A standalone home-manager configuration has no NixOS module and therefore
no selection, so it falls back to the package's tree -- the same menu
Omarchy ships, which is the honest answer when there is no selection for
the Install rows to reach.

<a id="each-declared-plugin-checked-at-build-time-against"></a>

### Each declared plugin, checked at build time against the schema the shell

```nix
validatedPlugins = lib.mapAttrs (
```

Each declared plugin, checked at build time against the schema the shell
enforces, and carrying the id its own manifest claims.

Validated with upstream's own omarchy-plugin-validate rather than a
reimplementation of it here: that script exists precisely to refuse what
the running shell would silently reject, and a second copy of those rules
in Nix would drift from it at the first upstream bump. A plugin that would
not load now fails the rebuild, with the reason, instead of being installed
and doing nothing.

The check runs on `plugin.src`, the store path. What gets installed is a
link to it, and upstream's validator refuses any symlink in a plugin
folder, the folder itself included. So validating the INSTALLED folder by
hand fails, and that is the expected consequence of the two, not a gap in
this check: the plugin itself passed here. Copying plugins instead of
linking them, or patching upstream's symlink rule, would change the
message and not fix anything (#853).

The id comes out of manifest.json rather than the attribute name. It is
what the shell, the menu and every omarchy-plugin-* command key on, and a
directory named anything else would be a plugin the user cannot enable,
disable or remove by the name they see on screen.

<a id="a-plugin-that-shells-out-to-pacman-fails-the-rebui"></a>

### A plugin that shells out to pacman fails the REBUILD, not the click

```nix
hits=$(
```

A plugin that shells out to pacman fails the REBUILD, not the click.

omarchy-plugin-validate above checks the manifest and the shape the
shell requires. It does not read what the plugin RUNS, and the
marketplace is written for Arch: a widget whose QML calls
`pacman -S` or `yay -S` installs cleanly here, appears in the bar,
and fails the first time somebody presses it -- on a machine where
pacman does not exist and could not be allowed to.

This is build.yml's "no bin touches pacman outside the allowlist"
applied one layer out. That scan walks Omarchy's own bins in this
repository; nothing looked at code a USER brings in.

No allowlist here, deliberately. build.yml has one because upstream's
own Arch-only plumbing legitimately calls pacman and has to keep
working on Arch. A third-party plugin installed on a NixOS machine
has no such case: there is nothing for it to be right about.

COMMENT STRIPPING, and why it is not the shell scanner's `s/#.*//`:
QML comments with // and stripping that naively eats `https://...`,
which would hide anything after a URL on the same line. So only
WHOLE-LINE comments are removed -- `//` or `#` at the start of a
line, after optional whitespace. A trailing `// mentions pacman`
after real code still trips this, which is the safe direction for a
check about what a machine will execute.

<a id="declares-which-plugins-are-present-and-deliberatel"></a>

### Declares which plugins are *present*, and deliberately not which are on

```nix
plugins = lib.mkOption {
```

Declares which plugins are *present*, and deliberately not which are on.

Upstream already splits the two: a plugin's code lives in
~/.config/omarchy/plugins/<id>/, while whether it is enabled, and where
it sits in the bar, is recorded separately in ~/.config/omarchy/shell.json
by the running shell. Content and state are already different files, so
the content can come from the store without freezing the state.

Enablement is therefore left alone on purpose. Managing shell.json here
would mean a plugin you turned off in Setup > Plugins came back at the
next rebuild, which is the sort of thing that makes people stop using the
menu. Declare the plugin, enable it once, and your choice persists.

That still holds for every plugin you declare. nixarchy's own defaults are
the one exception, next.

<a id="the-default-plugins-are-on-from-the-first-login"></a>

### The default plugins are on from the first login, once

```nix
defaultPlugins = lib.mkOption {
```

**The owner's decision (2026-09-18, #766).** nixarchy-pkg, -podman,
-distrobox and -microvm are part of the desktop, not optional extras, so they
are installed *and turned on* on every nixarchy machine, both fresh installs
and existing ones at their next update, with no prompt. This reverses the
rule above for exactly these plugins. The reasoning above still applies to
it: a plugin turned off must stay off. So each default is turned on **once**,
and after that the user decides.

A gated default follows its feature rather than the desktop: -podman where
podman is, -distrobox where Boxes are, and -devenv where
`services.devenv.enable` is (#802). A panel with nothing behind it is a panel
that fails, so the gate is part of the decision rather than an exception to it.

How, and why this way:

- **Through the running shell, never by writing shell.json.** The shell
  rewrites the whole of shell.json from memory and watches it
  (`shell/shell.qml`, `setText` plus `watchChanges`). A second writer loses
  updates in both directions. So a post-boot hook
  (`~/.config/omarchy/hooks/post-boot.d/default-plugins`, run by upstream's
  `omarchy-hook post-boot`) waits for `omarchy-shell shell ping` and then
  calls `omarchy plugin enable <id> right`, the shell's own IPC writer. This
  is also why there is no vendored-default shell.json: a user's shell.json
  replaces the defaults rather than merging with them, so a defaults layer
  would reach fresh installs only, and the hook reaches both.
- **The marker is the "once".** `~/.local/state/nixarchy/enabled-once/<id>`
  is written only after the enable succeeded, or when the plugin is already
  on. A failure is logged (`journalctl -t nixarchy-default-plugins`) and
  retried at the next login. With the marker present the hook never touches
  that id again, so Setup > Plugins' "off" sticks.
- **Opting out is `defaultPlugins.<name> = false`.** That stops nixarchy
  installing and enabling the plugin. It does not reach into shell.json, for
  the same reason as above. A name left out of the attrset counts as on, so
  setting one name does not silently drop the other three.
- **Mode A.** Everything resolves through
  `osConfig.programs.nixarchy.enable`, so standalone Home Manager and a
  machine with nixarchy off get nothing. tests/options.nix asserts both,
  because `modeAInert` compares NixOS closures and cannot see a Home Manager
  default.
- **The menu is the one default installed but left off (#1283).** Omarchy's
  own menu is the first-login default; `menu.default = "nixarchy"` turns
  nixarchy-menu on. Only the hook's enable-once list (`enableOnceIds`) drops
  it: `declared`, the gone-clone restore and `placement` keep `defaultIds`, so
  a user who switches to it through Setup > Defaults > Menu is still placed
  and restored correctly. The hook never disables, so existing machines keep
  their choice.
- **The id is asserted for defaults only.** Menu rows and binds name a
  default by id, so the build fails if a pin's manifest id stops matching.
  Plugins you declare keep free attribute names (the option installs under
  the manifest's id).
- **A default brings its own tools (#770).** `defaultPluginSet.<name>.packages`
  goes into `home.packages` from `resolvedDefaults`, so it follows the
  plugin's gate exactly and Mode A installs nothing. It is for the CLIs a
  plugin shells out to (`glab` for the GitLab panel). Services, credentials
  and MCP registration are not fields here; they get their own options.
- **Those tools lose every collision with the user's own (#809).** They are
  added at `lib.lowPrio`, once, where `resolvedDefaults` is concatenated into
  `home.packages`. The reason is that nobody asked for them: the defaults are
  on from the first login, and the tools are ordinary things a person may
  already keep. Two panels each carrying a bare `pkgs.python3` beside a user's
  own `python3.withPackages` is two interpreters in one profile, and `buildEnv`
  refuses -- `home-manager-path` fails, the whole system closure fails with it,
  and the error names `bin/idle3` and nothing of ours. The machine cannot leave
  its old generation, so it is not a cosmetic collision.

  The same paragraph is already in `modules/home.nix` above `packages`, written
  for `omarchy-nvim-config` and again for an overridden `tesseract`. #809 is the
  third time, which is why the priority now sits at the concatenation rather
  than on the entry somebody last remembered. **Anything nixarchy puts in
  somebody's profile loses to what they installed themselves**; a user who wants
  ours to win can `lib.hiPrio` it in their own file. `checks.options` carries the
  rule (`defaultRuntimeToolsLowPriority`) and `checks.home-profile` builds a
  profile holding both interpreters, because the collision only exists once
  something calls `buildEnv`.
- **A panel needs no placement.** The hook always passes `right`, and
  upstream's `setEnabled` (`PluginRegistry.qml:486-489`) reads it only for
  `bar-widget` kinds, so a `panel` lands in `plugins[]`. checks.plugin's
  panel fixture holds that.
- **Rows and binds call `nixarchy-plugin <id>`, not `omarchy-shell shell
  toggle`.** A toggle for an installed but disabled plugin exits 0 and does
  nothing. The helper checks shell.json first and names where to turn the
  plugin on.
- **A gate follows the feature, not nixarchy (#766 PR C).** nixarchy.podman's
  gate is `osConfig.virtualisation.podman.enable`, the upstream option, rather
  than a nixarchy option: podman is a *plain* services row, so its only switch
  is the line the user wrote -- or the one boxes sets at `mkDefault`. Reading
  `services.boxes.enable` instead would put a podman panel on a machine where
  boxes are on and podman was forced back off; tests/options.nix
  (`podmanViaBoxes`) holds that line. The Nixarchy ▸ Podman row uses the same gate
  at the Nix level (`podmanEnabled`), so it does not exist without podman.
- **A seeded bind can outlive its plugin.** Seed binds reach every new home,
  gated defaults do not. So the helper checks the plugin's directory before
  anything else and says "not installed on this machine" -- pointing such a
  user at `omarchy plugin enable` would send them to a command that fails.
- **A user's menu extension overrides these rows, key by key.** Upstream
  merges `~/.config/omarchy/extensions/omarchy-menu.jsonc` over the defaults
  (`Menu.qml:243-247`), so a row a plugin once wrote there under the same key
  (gltui's own `register` did) keeps its `action` over nixarchy's. Nix cannot
  see that file, so no check can either; the manual tells users to delete the
  stale keys.
- **nixarchy-menu's bar button is patched to wear the snowflake (#1053).**
  It brings its own `BarWidget.qml`, which draws the Omarchy glyph, so the
  stock button's replacement (`pkgs/omarchy/menu-bar-widget.qml`) never
  reaches it. The `menu` entry's `src` inserts the same `labelVisible: false`
  and PNG `Image` after its one `fontFamily: "omarchy"` line, with
  `--replace-fail` so a nixarchy-menu bump that rewords the line fails the
  build. tests/qml.nix lints the result; tests/options.nix asserts it.

Nixi's own turn-on is separate and stays nixi's: its module does it, with its
own marker (#709).

<a id="at-login-means-post-boot-d-not-a-user-unit-1342"></a>

### "At login" means post-boot.d, not a user unit (#1342)

Home Manager's `systemd.user.startServices` defaults to `true`, and at a
switch it starts any *new* unit that an active target wants. So a oneshot
with `WantedBy = [ "graphical-session.target" ]`, written to run "at the next
login", runs at the switch instead, inside the session that is already logged
in. #1342's seed would have recreated the bug it existed to prevent that way;
the plan review caught it. Work that must wait for a fresh session goes in
`~/.config/omarchy/hooks/post-boot.d/`, which Hyprland runs once per session
start and a switch never runs (`seed-mimeapps`, and `default-plugins` above).

<a id="omarchys-desktop-is-its-hyprland-config"></a>

### Omarchy's desktop is its Hyprland config

```nix
warnings =
```

Omarchy's desktop is its Hyprland config: hyprland.lua requires
autostart.lua, which is what starts the bar, and bindings.lua, which is
every keybinding the manual documents. The seed below is --no-clobber, so
a hyprland.lua that Home Manager already owns is kept and the other seven
files land beside it, loaded by nothing.

That failure is silent and total: every Omarchy binary, menu and theme
installs, `nixarchy` looks like it worked, and the session that comes up
is the user's own with no bar and none of the keybindings. Worth a
warning rather than leaving someone to work it out from an empty bar.

<a id="whether-there-is-an-omarchy-session-entry-to-log-i"></a>

### Whether there is an Omarchy session entry to log into

```nix
hasOmarchySession =
```

Whether there is an Omarchy session entry to log into.

When there is, a home-manager-owned ~/.config/hypr is not a problem:
it is the arrangement this module is built for, and the session runs
Omarchy's config with --config regardless. Warning anyway meant every
rebuild on a machine already doing the right thing printed twelve
lines telling it to do the right thing.

Only the case that actually loses the desktop is worth a warning: no
session entry, and a hypr directory that will never load Omarchy. The
informational half is one line from the seed instead, and the doctor
says it before anyone installs at all.

`or true` is the option's default; `or false` on enable because a
standalone home-manager install has no NixOS module registering
sessions at all.

<a id="the-hyprland-toggles-tree-and-deliberately-only-fl"></a>

### The Hyprland toggles tree, and deliberately only flags.lua out of it

```nix
seed_file "${omarchyPath}/default/hypr/toggles/flags.lua" \
```

The Hyprland toggles tree, and deliberately only flags.lua out of it.

These flags are state, not config: a flag is *on* because its file is
there, so copying all of default/hypr/toggles would bring the session
up with no window gaps and every single window forced square.
omarchy-hyprland-toggle copies the other two out of $OMARCHY_PATH the
moment you ask for one, so nothing is lost by leaving them there --
upstream's own omarchy-refresh-hyprland seeds exactly this one file.

flags.lua is what makes the directory exist, and it has to exist
before the shell starts rather than before the first toggle: the bar
watches ~/.local/state/omarchy/toggles with a FileView to notice
bar-off appearing, and a watch on a directory that is not there never
fires. Hiding the bar wrote the flag and changed nothing on screen
until the shell was restarted.

<a id="and-the-two-files-that-belong-in-it-which-upstream"></a>

### And the two files that belong in it, which upstream seeds from

```nix
seed_file "${omarchyPath}/icon.txt" \
```

And the two files that belong in it, which upstream seeds from
/etc/skel. Without them the About window opens with an empty logo
column -- fastfetch's config sources about.txt as its logo -- and the
screensaver dies on the spot, because omarchy-screensaver hands
screensaver.txt to ttfx as the art to animate.

The same two sources `omarchy branding <about|screensaver> reset`
copies back, so a reset returns to exactly what was seeded. logo.txt
is this repo's NIXARCHY banner rather than upstream's, by the same
reasoning as the menu's snowflake.

<a id="the-extensions-directory-and-one-thing-to-undo-in-"></a>

### The extensions directory, and one thing to undo in it

```nix
run mkdir -p "${config.xdg.configHome}/omarchy/extensions"
```

The extensions directory, and one thing to undo in it.

This file is the user's: upstream documents it as theirs, and
shell/plugins/README.md tells third-party plugins to write it.
Nixarchy's rows are in the DEFAULTS this session reads (see
omarchyPath), so nothing here writes it and nothing arbitrates.

Except on a machine an older nixarchy already took it on, where
it is a symlink into /etc and therefore into a read-only store
path. Leaving that behind would keep the file unwritable forever
on exactly the machines this is meant to fix, and nothing would
ever say so -- which is the bug, not the symlink. So it is
removed, once, and Omarchy's own commented example seeded in its
place. Only a link into /etc/nixarchy is touched: a file, or a
link somebody else made, is theirs. #210.

<a id="agent-skills-relinked-on-every-activation"></a>

### Agent skills, relinked on every activation

```nix
${
```

Agent skills, relinked on every activation.

Upstream does this in omarchy-provision-user, which is guarded by a
`finalize-user` marker and therefore runs exactly once, ever. That is
fine on Arch, where the skill directory is a fixed path that gets
overwritten in place. Here every bump moves the package to a new store
path, so a once-only link points at the previous one -- still resolving
until it is garbage-collected, then dangling. Renaming the `omarchy`
skill to `nixarchy` made it worse than stale: the machine kept serving
the old Arch skill from a path nothing would update again.

provision-user's own --force would fix the links and also replay
/etc/skel over $HOME, which is not a thing to do for four symlinks.
So: the same loop, declaratively, on every rebuild.

Only symlinks whose target is itself a skills directory in the store
are removed. That is what distinguishes a link this module or
provision-user planted from a skill the user wrote by hand, which is a
real directory and is never touched.

Three directories, not upstream's four: `~/.codex/skills` is left out,
deliberately. Codex's documented user location is `~/.agents/skills`, and
the binary reads both (checked on 0.151.0 and 0.155.1, which nixarchy
ships). Its docs say that when two skills share a name "Codex doesn't merge
them; both can appear in skill selectors", so linking both directories
listed every nixarchy skill twice. `.codex` is still in the clean-up loop,
because dropping it only from the link loop would leave the links earlier
generations planted there for good. provision-user is patched to match
(`pkgs/omarchy`), so a fresh machine does not get the duplicates at first
login. The accepted cost: a Codex old enough to read only `~/.codex/skills`
would not see these skills. Upstream's `~/.hermes/skills` is not linked
either, as before this change.

<a id="declared-plugins-linked-in-by-the-id-their-manifes"></a>

### Declared plugins, linked in by the id their manifest claims

```nix
run mkdir -p "${config.xdg.configHome}/omarchy/plugins"
```

Declared plugins, linked in by the id their manifest claims.

A symlink rather than a copy, and that is a supported shape rather
than a trick: upstream's scan globs "$dir"/*/ , which matches a
symlink to a directory, and omarchy-plugin-remove has an explicit
branch for one -- it offers to "Unlink" and prints where it pointed.
Its picker globs -type d -o -type l for the same reason.

Only links this module planted are cleaned up, tracked in a
.nixarchy-managed file beside them. A plugin you added yourself with
`omarchy plugin add` is a real directory that this never touches, so
the two ways of installing one live side by side.

Activation **reconciles**; it does not relink. The shell watches this
directory and reloads EVERY plugin on any event in it, so the earlier
remove-all-then-relink cost a full reload on every rebuild, whether or
not a plugin had changed (#710). A link whose target is already right
is left alone, only a retired id is removed, and the manifest is staged
in `~/.config/omarchy/` rather than in the watched directory -- a
create and a delete there are events even though the name is hidden.

`checks.plugin` proves it with `inotifywait`: a repeat activation must
produce no event at all. The first version of that check compared the
link's inode and passed with the bug fully present, because
unlink-then-symlink in the same directory gets the freed inode straight
back. Assert on what the watcher reacts to, not on what looks equivalent.

**What that reload actually is, measured (#919).** The issue was filed
saying an apply "reloads Hyprland and closes the panel before it can say
applied", and the closing is real -- but the mechanism is narrower than
the framing, and the difference decides whether there is anything here
worth changing.

Five activations on one machine in one day, read out of the journal
rather than reproduced:

    12:51  generation 2941   plugin links changed   reload logged
    12:59  generation 2942   no plugin change       nothing
    14:05  generation 2943   no plugin change       nothing
    16:31  generation 2944   no plugin change       nothing
    20:19  generation 2945   plugin links changed   reload logged

Two things follow. **A rebuild that changes no plugin does not reload
anything** -- which is #710's fix still holding, a year of rebuilds later,
and it is what makes the reconcile-don't-relink rule above load-bearing
rather than a nicety. And the reload, when it happens, is **per plugin
and not a restart of the shell**: `NRestarts=0` across all five, and what
the shell logs is

    DEBUG qml: Local plugin changed, reloading: io.github.olafkfreund.nixi
    DEBUG qml: Local plugin changed, reloading: nixarchy.flatsnap

naming each id. So "the apply reloads the shell" is not what happens.
The shell keeps running; the plugins whose links moved are re-read.

This is why suppressing the reload was rejected rather than implemented.
It fires only when plugin code genuinely changed, and a rebuild that
changes plugin code *should* re-read it -- suppressing that means not
reconciling during activation, which is the bug #710 fixed from the other
side. The fix for #919 was therefore to make the result survive the
reload, not to prevent it.

**And a plugin can reach the watched directory without being one of
ours.** `io.github.olafkfreund.nixi` and `nixi-button` are linked in from
nixi's own home-manager module, not from `defaultPluginSet` -- so
anything that reasons about "the plugins nixarchy ships" by reading that
set will not see them. That is a real blind spot rather than a
hypothetical: `tests/demo/screencast/shot-coverage.sh` asserts the promo
video shows every shipped plugin, was green, and the video did not
mention nixi at all (#930).

<a id="the-first-run-theme-above-is-applied-headless-whic"></a>

### The first-run theme above is applied headless, which by design skips…

```nix
systemd.user.services.omarchy-theme-gnome = {
```

The first-run theme above is applied headless, which by design skips every
post-theme command -- including omarchy-theme-set-gnome, the one that
tells GTK and the settings portal whether this theme is light or dark.
Upstream never notices: on Arch that command runs during install with a
live session, and dconf keeps the answer forever after. Here the first
session would come up dark-themed with light GTK apps until the user
switched themes by hand.

Unlike the shell below, this needs only the session bus, not a running
compositor, so a graphical-session unit is the right shape for it. It is
a no-op on every later login, because it writes what dconf already holds.

<a id="provider-files-for-the-local-model-when-the-system"></a>

### Provider files for the local model, when the system module turned it on

```nix
home.activation.nixarchyOpencodeProvider =
```

Provider files for the local model, when the system module turned it on.

Written here rather than in modules/local-ai.nix because only the home
module knows where a user's home is, and read back out of osConfig so the
address the server binds and the address the agents dial cannot drift.
Guarded by `or null` throughout: home.nix is usable on its own, without
the NixOS module, and then there is no osConfig to read.

Both agents get a file whether or not either is the current default. They
are a few hundred bytes, and the alternative is that switching agent in
the menu silently produces one that cannot reach the model.
opencode's provider, merged into the file rather than owning it.

~/.config/opencode/opencode.json already exists on every Omarchy machine
-- it is seeded with the theme and an autoupdate setting -- so declaring
it as an xdg.configFile fails activation outright:

  Existing file '~/.config/opencode/opencode.json' would be clobbered

and takes the whole home-manager generation down with it, not just this
file. `force = true` is worse: it would throw away the user's own opencode
settings and Omarchy's theme wiring to install a provider block.

So the provider is merged in with jq, on every activation, leaving every
other key alone. Same reasoning as the pi settings below, arrived at the
same way: both files already have an owner.

<a id="pi-keeps-its-configuration-in-pi-agent-not-under-x"></a>

### pi keeps its configuration in ~/.pi/agent, not under XDG

```nix
home.activation.nixarchyPiProvider =
```

pi keeps its configuration in ~/.pi/agent, not under XDG.

supportsDeveloperRole is the field that has to be right. pi sends system
instructions in the `developer` role to reasoning-capable models, and
Ollama -- like vLLM and SGLang -- rejects a role it does not know. Every
request then fails with an error that does not name the cause.
pi's provider. Merged for the same reason, though less urgently: nothing
in Omarchy writes models.json today. Doing it the same way means a future
version that does cannot break activation, and means a user's own extra
providers survive.

<a id="neovim-specs-written-once-and-gated-on-what-was-se"></a>

### Neovim specs, written once and gated on what was selected

```nix
nvimSpecScript =
```

Every Neovim feature this module adds (#630, #656–#659) is one file under
`~/.config/nvim/lua/plugins/`, produced by `nvimSpec`. The shape is fixed and
each part of it was paid for:

- **Written only when the file is absent, never rewritten.** LazyVim reads
  every `.lua` under `lua/plugins` as a spec, and the tree is seeded once and
  then the user's. The header says `Delete this file to be rid of it; nothing
  here rewrites it`, and that sentence is a contract: the "off" state of every
  option here is *the file is not written*, not *the file is removed*.
- **One file per feature, and per agent.** A single `nixarchy.lua` would be
  written once with whatever was selected that day; a machine that already has
  `nixd.lua` from #630 would never gain the grammar, and an agent installed
  later would never gain its key. Per-file, a new selection gets a new file
  and nothing else changes.
- **Gated on the thing, not on the editor.** nixd and the formatter on
  `languageServer`; nvim-sops on `sops.secrets != {}` (sops-nix's own
  predicate); each AI spec on `appEnabled <agent>`; `<leader>o` on pi being
  among `localAi.agents`. `tests/options.nix` asserts each in both states, and
  the AI "off" halves select a *different* agent rather than none, because a
  spec for an agent the user did not install is the failure that matters.

Three findings from #656–#659 that the issues did not have:

- **The nixd settings quoted in #656 do not exist.** `diagnostics.excluded`,
  `path.exclude`, `lsp.failureHandling`, `eval.workers` are read by nothing:
  nixd 2.x's `Configuration.cpp` maps `nixpkgs`, `formatting`, `options` and
  `diagnostic.suppress`, full stop. They sat in a working config because nixd
  ignores unknown keys, which is the §2 shape — a config naming something that
  is not there — without even a failure to notice. Formatting through the LSP
  was already in `nixdSettings`. The grammar was the real gap.
- **LazyVim could compile no parser on a default machine.** Upstream ships
  `clang` and `tree-sitter-cli` in omarchy-base.packages; the vendored runtime
  list had neither, so `ensure_installed` failed for every language, not just
  `nix`, with a notification that scrolls past. Both now ride on
  `languageServer` in modules/nixos.nix, gcc rather than clang because it is
  stdenv's and already in every store.
- **No `lazyvim.json` edit and no third-party pin.** LazyVim's `ai.sidekick`
  extra drives claude, codex, gemini, opencode and pi from one maintained
  spec, and `{ import = "lazyvim.plugins.extras.ai.sidekick" }` works from
  inside a plugin file — lazy.nvim's `Spec:import` dedups by module name, so
  five files importing it load it once. That is what let the vendored
  `lazyvim.json` stay byte-identical to v3.0.2, and why the local model is pi
  through the same extra rather than a plugin nixarchy would have to re-pin
  at every bump. `nes.enabled = false` in every spec, because next-edit
  suggestions need `copilot-language-server` and the LazyVim extra registers
  it with lspconfig unless told not to.

The formatter check (#657) runs the editor's tool and the flake's on one file
and diffs, rather than comparing names. `nixFormatter` is read off
`nixdSettings.formatting.command`, so conform, nixd and the check all start
from one string in modules/nixos.nix.

<a id="same-extension-point-on-the-other-hook-omarchy-alr"></a>

### Same extension point, on the other hook Omarchy already runs

```nix
xdg.configFile."omarchy/hooks/post-boot.d/config-repo" = {
```

Same extension point, on the other hook Omarchy already runs:
default/hypr/autostart.lua ends its startup with `omarchy-hook post-boot`.

A notification rather than a window. On a machine the installer built,
/etc/nixos is a repository with one staged, never-committed tree -- so
there is something real to say -- but a terminal that seizes the screen on
a first-ever boot arrives before the user has signed in to anything, which
makes the one answer they can give "dismiss". The nudge is a notification
they can act on when they are ready, and the script's own --check decides
whether there is any point showing it: already committed and pushed, no
agent chosen yet, or already answered once, and it stays quiet.

It stays quiet for one more reason now, and it is the important one. This
module reaches every machine that imports it, including one where somebody
added nixarchy to a configuration of their own -- and on that machine
/etc/nixos is theirs. --check asks /etc/nixarchy/managed before anything
else and answers "no nudge", so the hook exits 0 having said nothing.

Two conditions, two messages. The first push is a different thing to say
than the fortnight of changes that piled up after it, and a notification
whose text does not match what clicking it will do is worse than none.

<a id="left-at-home-managers-own-default-everywhere-else-"></a>

### Left at Home Manager's own default everywhere else, which is

```nix
enableSystemdUnit = lib.mkDefault false;
```

Left at Home Manager's own default everywhere else, which is
`cfg.containers != { } && cfg.package != null` -- true the instant
`machines` is non-empty, so leaving this unset would turn it on.
Refused outright: its ExecStart is
`${cfg.package}/bin/distrobox-assemble create --file ...`, a literal
/nix/store/... path baked straight into the unit file -- the exact
GC-survival hazard (nixpkgs#478154) modules/services/boxes.nix's own
comment documents distrobox itself must never be reached through.
`nix-collect-garbage` can delete that path out from under this unit
the same way it can out from under a running box. It also hardcodes
uid 1000 in the cleanup it runs first
(`rm -rf /tmp/storage-run-1000/...`), a second, independent reason to
leave it off. `nixarchy box` (a later issue) is how a machine picks
up a declared container -- by calling `distrobox-assemble` itself,
by bare name, the way the module comment already requires.

<a id="nixi-the-one-plugin-turned-on-for-you"></a>

### nixi: the one plugin turned on for you, and two traps behind it

```nix
services.nixi.enable = lib.mkDefault true;   # autoEnable left at nixi's true
```

Everything else this module installs is *installed, not enabled*. nixi's card
is the approved exception (#709), and both reasons it had to be are traps that
will bite the next plugin too:

- **A toggle for a plugin that is not enabled is a silent success.**
  `omarchy-shell shell toggle <id>` exits 0 and prints nothing when `<id>` is
  installed but off, or not installed at all. So a keybinding or menu row that
  summons an installed-but-off plugin does nothing, and nothing anywhere says
  why. Enabled means the id is referenced in `shell.json` (`plugins[]` for an
  overlay, `bar.layout.*` for a bar widget; `PluginRegistry.qml`
  `isEnabled`). Check with `omarchy-shell shell listPlugins`, whose JSON has
  `"enabled"`.
- **A user `shell.json` replaces the defaults; it is not merged.** `shell.qml`
  `applyShellConfig` uses a valid user file *instead of* the defaults. Writing
  a file that holds only `plugins` takes the whole bar away. Extend an existing
  file, or create one from `$OMARCHY_PATH/config/omarchy/shell.json`, as the
  shell does.
- **Do not write `shell.json` while the shell is running. It breaks the
  shell** (#847). This paragraph used to end by saying the shell watches the
  file, so an atomic replace is picked up live with no IPC needed — which read
  as reassurance and was an instruction to do the thing that breaks. That
  sentence is paraphrased rather than quoted here on purpose: a verbatim copy
  would be found by anyone grepping for the advice, and by any check written to
  assert it is gone. Same trap as a skip-CI marker quoted in a commit message
  (§8 of the root `AGENTS.md`). Measured
  on razer: writing the file back **byte for byte identical**, with the running
  shell and the login environment verified on the same tree first, left
  `omarchy.clock` and `omarchy.network` answering `Target not found`, threw
  `Property 'pluginBarApiFor' … is not a function` from `Bar.qml`, and produced
  61 `invalid context` errors in the following minute. Only
  `omarchy-restart-shell` recovers it.

  Identical bytes are enough because nothing about the *content* is involved:
  the watcher fires on the write, and Quickshell's
  `IpcHandlerRegistry::registerHandler` does not replace an incumbent handler
  for a target — it appends and leaves the newcomer inert. Whichever handler
  claimed the target first keeps it, and after a reload that can be one
  belonging to a generation being torn down. It is not conditional on an
  `OMARCHY_PATH` mismatch; that was tested and ruled out.

  So: **change it through the running shell's own writer or its IPC, never by
  editing the file.** `modules/home.nix:1749` gives the same rule for an
  independent reason — the shell rewrites that whole file from memory, so a
  second writer loses updates — and `tests/demo/screencast/` restores a
  borrowed desktop that way. If you must edit it by hand, stop the shell
  first.
- **A Home Manager module that moves from per-file links to a
  whole-directory link breaks every upgraded home.** nixi 0.9 linked its
  plugin file by file, leaving a real directory; 0.10 links the directory.
  `checkLinkTargets` refuses to replace a real directory -- even one holding
  only Home Manager's own links -- and `home-manager-<user>.service` fails.
  nixi removes that directory in an activation step before `checkLinkTargets`,
  only when every entry is a link into `home-manager-files`. Any module here
  making the same move needs the same step.
