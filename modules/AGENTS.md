# modules/

The NixOS and Home Manager modules. What an existing NixOS machine imports
when it adds `nixarchy.nixosModules.nixarchy`, and what the installer's own
host configuration builds on.

## Intent

One option namespace, `programs.nixarchy`, and two modes that must both keep
working:

- **Mode A** — somebody imports this into a configuration they already run.
  Everything opt-in must leave them untouched. This is the mode a refactor
  breaks quietly, because the off state is the one nobody looks at.
- **Mode B** — the installer wrote the machine, so `programs.nixarchy` is the
  whole desktop and `installerManaged` is set.

| file | what it owns |
| --- | --- |
| `nixos.nix` | the system: session, greeter, graphics, services, the option surface |
| `home.nix` | the Home Manager side: the seed, plugins, per-user state |
| `apps.nix` | the app catalogue and the selection model (`nixarchy-apply`) |
| `flatpaks.nix` | the software nixpkgs genuinely does not carry |
| `preview.nix` | the `virtualisation.vmVariant` defaults that make a previewed desktop render |
| `fleet.nix` | pull-based `system.autoUpgrade` from a remote flake, opt-in |

## Tests

| check | covers |
| --- | --- |
| `checks.options` | every option asserted in BOTH states — this is what protects Mode A |
| `checks.session` | a booted desktop; does not run locally, CI only |
| `checks.reference-toplevel` | the machine the installer writes, built |
| `checks.vm-toplevel` | the smoke-test guest, built |
| `checks.coexist` | an existing Hyprland configuration alongside this |

## Working here

The theme engine's GTK 3 overrides need `adw-gtk3`; install it only while
the engine and GTK target are enabled. `pkgs/theme-engine.nix` adapts the
pinned engine's `/usr/share/{icons,themes}` lookups to the NixOS system
profile, using the consumer's pkgs. The module default stays overridable,
and the Omarchroma plugin receives that same selected engine rather than
silently invoking the input's unmodified package. `checks.theme-gnome-gtk`
checks the target's on/off states, a custom package, and actual theme lookup.

- An option added without a `checks.options` assertion in both states is not
  finished.
- `writeShellApplication` prepends `runtimeInputs` to the caller's PATH. A
  declared command beats a PATH stub; an undeclared one depends on the caller's
  installed tools, and a build does not catch its absence.
- **`lib.mkIf false` does not hide a definition from the option tree.** Setting
  an option nixpkgs-unstable has and nixos-26.05 does not — `services.ollama
  .modelsDir`, renamed from `models` — fails `checks.stable-eval` with "The
  option ... does not exist", *with the condition printed as `false`*. The
  module system attaches the definition to the path before any condition is
  evaluated, so the guard has to be on the NAME: pick it off the `options`
  argument (`if options.services.ollama ? modelsDir then … else …`) the way
  `modules/nixos.nix` guards `hyprland-preview-share-picker` on `pkgs ?`. And
  do not "fix" it by writing the old name on unstable — a rename shim accepts
  the definition and warns, which `checks.config-warnings` fails on.
- The rest of this file is the reasoning that used to sit in the code, moved
  here so the modules read as code. Each one is reachable from a `# Why:`
  pointer at the line it explains — follow the anchor, and if you change the
  decision, change the entry with it.

---

## `modules/nixos.nix`

<a id="omarchys-session-launched-from-its-own-hyprland-lu"></a>

### Omarchy's session, launched from its own hyprland.lua in the store…

```nix
omarchySessionLauncher = pkgs.writeShellScript "omarchy-session" ''
```

Omarchy's session, launched from its own hyprland.lua in the store rather
than from ~/.config/hypr/hyprland.lua. Hyprland's --config takes the entry
point; the modules it requires still resolve through $HOME/.config, which
is where the Home Manager seed puts them.

Through start-hyprland rather than the Hyprland binary. Booting this on a
real laptop logged

  WARNING: Hyprland is being launched without start-hyprland.
  This is highly advised against.

start-hyprland is the watchdog Hyprland 0.56 wants supervising it, and it
is what nixpkgs' own hyprland.desktop execs. Everything after its `--` is
passed through to Hyprland, so --config still arrives where it was going.
The VM never complained because a warning is not a failure -- it took
somebody reading the journal on a machine that had actually logged in.

Quattro replaced uwsm with its own systemd user session (#2258):
omarchy-system-session imports the session environment and starts
omarchy-hyprland.service, and apps launch through omarchy-launch-app into
app-graphical.slice. When the pinned tree ships that helper (`nativeSession`,
never `isEdge`, which main's 4.6.x tag satisfies too), the launcher execs it,
the package's manifest of session units reaches the user manager through
systemd.packages, and a drop-in resets the unit's ExecStart to the same
start-hyprland --config line as above. enableDefaultPath stays off there for
the reason the wayland-wm@ override gives. uwsm, withUWSM and that override
stay for a pin without the helper.

<a id="nixarchy-wrote-this-machine-as-a-property-of-the-c"></a>

### "Nixarchy wrote this machine", as a property of the configuration rather

```nix
installerManaged = lib.mkOption {
```

"Nixarchy wrote this machine", as a property of the configuration rather
than of the install event.

Set in exactly one place -- installer/host.nix, which is imported only by
a hosts/<name>/default.nix the installer generated. That is what makes a
machine nixarchy-shaped: snapper, nh, the registry pin, the seeded user.
So the question "did nixarchy build this?" is answered by whether that
module is in the evaluation, and re-answered at every rebuild.

Not /etc/nixos/.nixarchy-url, which used to look like the same signal and
is not one any more. `git add -A` tracks it, so it is committed, pushed,
and cloned onto every machine enrolled with `nixarchy install --from` --
including a machine the installer never touched. And an admin-authored
repo of the shape `--from` accepts carries no such file while being a
perfectly good nixarchy install. Presence stopped meaning "here", absence
stopped meaning "hands off". It survives as provenance of the *repo*.

Not a heuristic either. Sniffing flake.lock's root inputs or testing for
hosts/$(hostname) reads state the user is invited to edit, and would one
day refuse a machine to its own owner.

<a id="built-from-your-nixpkgs-through-this-flakes-overla"></a>

### Built from *your* nixpkgs through this flake's overlay, not from

```nix
nixarchyPkgs = inputs.self.lib.overlayPkgs pkgs;
default = nixarchyPkgs.omarchy;
```

Built from *your* nixpkgs through this flake's overlay, not from
inputs.self.packages -- which is built from nixarchy's own nixpkgs.

Those look identical and are not: every one of the ~80 runtime
dependencies would come from a different nixpkgs instance than the
rest of your system, and the first one you also install yourself makes
buildEnv refuse the profile --

  two given paths contain a conflicting subpath:
    .../tesseract-5.5.3/bin/tesseract and .../tesseract-5.5.3/bin/tesseract

-- two builds of the same version, which reads like a bug in nix until
you notice the hashes differ. Found by building a real config that had
tesseract of its own.

`inputs.self.lib.overlayPkgs pkgs` calls the consumer's `pkgs.extend` so
dependencies on `final`, custom `callPackage` wrappers, and `newScope` see
the extended package set. Each call recomputes the Nixpkgs fixpoint.
`nixos.nix` defines one lazy `_module.args.nixarchyPkgs` outside its feature
gates, shared by the NixOS module, apps, and the local-agent service. Home
Manager extends its own `pkgs` once per configuration, including standalone
and per-user package sets. Global `nixpkgs.overlays` remains consumer-owned.
`options-system`, `options-home`, and `stable-eval` check consumer overlay
behavior against `pkgs.extend`.

`lib.overlayPkgs` is idempotent for its own revision (#2252). `overlays.default`
adds `nixarchyOverlay = self.outPath`, and a set whose marker equals this
revision's `self.outPath` is returned as it is. That keeps a consumer overlay
listed after ours, and it saves a second nixpkgs fixpoint. A set marked by
another nixarchy revision is extended again, so it gets this revision's recipes
and its pinned Omarchy; a boolean marker would have kept the other revision's.

Sharing the system's set with Home Manager users is opt-in (the consumer adds
the overlay to `nixpkgs.overlays`) rather than automatic. Under
`useGlobalPkgs = true`, Home Manager only *defaults* a user's `pkgs` to the
system's: `extraSpecialArgs.pkgs` or a per-user `_module.args.pkgs` replaces it,
and nothing inside a module can tell the two apart, short of reading Home
Manager's internal definitions. Automatic sharing would have handed those users
the system's packages anyway (Codex plan review on #2252, F1).
`checks.overlay-opt-in` holds the opt-in to its promise: identical `toplevel`
and activation-package derivations, and an overlay that replaces nothing
nixpkgs has. The cargo carry in `overlays.default` is the one part that could
replace a nixpkgs package on some pin, and that check names it if it does.

<a id="most-of-what-the-install-menu-offers-is-unfree"></a>

### Most of what the Install menu offers is unfree

```nix
nixpkgs.config = lib.mkIf cfg.allowUnfree (lib.mkDefault { allowUnfree = true; });
```

Most of what the Install menu offers is unfree: the browsers, the editors,
Steam, the AI clients, several of the fonts. Leaving licence policy to the
consumer sounded principled and in practice meant a new user picked an app,
ran nixarchy-apply, and watched a rebuild die on a licence error partway
through -- with nothing on screen explaining that the fix was a line in a
file they had never opened.

Behind an option rather than mkDefault, because mkDefault does not work
here: nixpkgs.config is a free-form attribute set, so `mkDefault true` on
one of its keys is stored as the override attrset itself and nixpkgs is
handed { _type = "override"; ... } where it expects a bool. mkDefault on
the whole set does resolve, but then any other nixpkgs.config key a user
sets replaces our definition wholesale and unfree silently goes away.

mkIf so that turning the option off removes the definition entirely rather
than asserting false, and mkDefault so that ours is the one that yields
wherever something else already owns nixpkgs.config. That is not
hypothetical: a NixOS VM test takes its pkgs from outside and imports
misc/nixpkgs/read-only.nix, which defines nixpkgs.config as a unique
option -- so any definition of ours, at any priority above default, makes
every runNixOSTest node fail to evaluate.

The cost is that priorities filter before merging: a user who sets any
other nixpkgs.config key, say permittedInsecurePackages, outranks this
default and drops it, and unfree goes off again. That case is not silent,
which is the only reason it is acceptable -- modules/apps.nix warns at
evaluation time when an enabled app is unfree and allowUnfree is off, and
names the fix.

<a id="etc-nixos-belongs-to-the-installed-user-installer-"></a>

### /etc/nixos belongs to the installed user (installer/install.sh

```nix
git = {
```

/etc/nixos belongs to the installed user (installer/install.sh
chown_flake_dir), and git refuses to open a repository owned by
somebody else. So does nix: its flake fetcher goes through libgit2,
which runs the same ownership check and fails the whole evaluation
with

  error: opening Git repository "/etc/nixos": repository path
  '/etc/nixos' is not owned by current user (libgit2 error code = 7)
  error: could not find a flake.nix file

-- the second line being the one people actually read, which is why
this was diagnosed three times before it was understood.

NOT every root command needs this. git and libgit2 both exempt root
when SUDO_UID names the repository's owner, so `sudo nixos-rebuild
--flake /etc/nixos#...` -- the thing a user actually types -- was
never broken by the chown. What needs the entry is root WITHOUT
SUDO_UID: root systemd units, a root login shell, `nixos-install`
from a live ISO during a rescue reinstall, and the VM test drivers,
which are root by construction and never sudo.

It has to be a real config file. Passing `-c safe.directory=...` on a
git command line fixes that one git invocation and does not reach nix
at all, and the environment variables are no use either: nix opens
repositories with git_repository_open() rather than the _FROM_ENV
variant, so libgit2 leaves use_env false and ignores
GIT_CONFIG_SYSTEM and GIT_CONFIG_NOSYSTEM. libgit2 does read
/etc/gitconfig -- verified by strace of a root `nix eval`, which
opens exactly that one system path -- and that is what this writes.

Via programs.git rather than environment.etc."gitconfig" because
programs.git.config merges with a user's own git settings, where two
environment.etc definitions of the same file collide.

One limit worth knowing: the check runs against the RESOLVED path, so
an adopter who points programs.nixarchy.flake at a symlink is not
covered by this entry. Name the real directory instead. Machines this
installer writes have a real /etc/nixos, so the default is fine.

<a id="the-literal-path-above-is-not-always-enough-becaus"></a>

### The literal path above is not always enough, because the ownership

```nix
include.path = safeDirInclude;
```

The literal path above is not always enough, because the ownership
check runs against the RESOLVED directory: point
programs.nixarchy.flake at a symlink -- /etc/nixos -> a repository
in $HOME, which is how plenty of people arrange this -- and the
entry never matches what libgit2 actually opened. Measured, not
assumed: safe.directory naming the symlink is refused, naming the
real directory is accepted.

Resolving it needs the filesystem of the machine being configured,
which evaluation cannot see (and reading it at eval time would mean
IFD). So the resolved form is written at activation, and included
from here. libgit2 does follow include.path when it collects
safe.directory -- also measured -- and a missing include target is
silently ignored, which is what makes the file safe to reference
before the first activation has written it.

<a id="nix-ld-stays-for-downloaded-binaries"></a>

### nix-ld stays for downloaded binaries

```nix
nix-ld.enable = lib.mkDefault true;
```

Originally enabled because Omarchy's base packages and dev-env installers leaned
on mise, whose prebuilt runtimes needed a loader on NixOS. mise is gone (#1625),
and `programs.nix-ld` stays on for its own users: loose prebuilt binaries and pip
wheels (`docs/manual/boxes.md`, `docs/manual/troubleshooting.md`, the
`nixos-binaries` skill, and the curated `libraries` list in `modules/nixos.nix`).

<a id="minus-hyprland-itself"></a>

### Minus Hyprland itself

```nix
++ builtins.filter (
  d: !(lib.hasPrefix "hyprland-" (d.name or "") || (d.pname or "") == "systemd")
) cfg.package.passthru.runtimeDeps
```

Minus Hyprland itself, and minus systemd.

The package carries the compositor its Lua config is written against as
a runtime dependency, and putting that in systemPackages made it the
Hyprland on PATH -- so on a machine that already ran Hyprland, enabling
nixarchy silently swapped the compositor behind the user's *existing*
sessions. Its share/wayland-sessions/hyprland.desktop won the buildEnv
collision too, so `hyprland.desktop` pointed at nixarchy's build rather
than theirs. Found by building this against a real configuration; the
doctor tells people to keep their own Hyprland, and this quietly did
the opposite.

programs.hyprland already puts the right one on PATH -- ours when
nixarchy sets the option, theirs when they mkForce it -- so dropping it
here changes nothing on a clean machine and stops overriding anyone
else's. omarchy-session still runs the Lua config through
config.programs.hyprland.package, which is the same binary either way.

systemd goes for the same reason (#1937). NixOS always installs its own
`config.systemd.package`, and nixpkgs now patches that through the option's
`apply`, so it is no longer `pkgs.systemd`. The package's stock copy then
put a second systemd 262 in the profile, and its `-man` output collided with
the real one file by file: hundreds of buildEnv warnings on every switch.
bin/ is a symlink farm, so the scripts take `systemctl` from the profile
either way, and now that is the systemd that is actually running.

<a id="hyprlands-mesa-follows-its-own-nixpkgs-1"></a>

### hardware.graphics.package and package32, from Hyprland's own nixpkgs

```nix
hardware.graphics.package = lib.mkOverride 900 hyprPkgs.mesa;
```

hardware.graphics.package and package32, from Hyprland's own nixpkgs.

Hyprland loads its GPU drivers into its own process, so they have to share
its glibc, not this flake's -- see
docs/internals/flake.md#hyprlands-mesa-follows-its-own-nixpkgs for the #1154
failure and why `lib.mkOverride 900`, not `lib.mkDefault`, is the priority:
nixpkgs' own module sets both options at `mkDefault` itself, so a second
`mkDefault` here ties with it and evaluation refuses. 900 beats that default
and still loses to a machine's own plain assignment.
`checks.graphics-glibc` holds the pairing at evaluation time. A *different*
Mesa in `extraPackages`/`extraPackages32` while this module's is in effect
collides with it in `buildEnv` (#1163); an assertion refuses it, naming both
store paths, and `checks.graphics-mesa-clash` holds that pairing.

<a id="config-hypr-xdph-conf-which-the-package-seeds-into"></a>

### config/hypr/xdph.conf, which the package seeds into

```nix
hyprland-preview-share-picker
```

config/hypr/xdph.conf, which the package seeds into
~/.config/hypr, sets
`custom_picker_binary = hyprland-preview-share-picker`.
xdg-desktop-portal-hyprland execs that name for every ScreenCast
request, so with nothing providing it the exec fails, the backend
reads selection -1 and destroys the session -- screen sharing dies
in every application, with no dialog and no error anywhere a user
looks. Upstream declares it in install/omarchy-base.packages, which
pacman honours and nothing on NixOS reads. (#202)

From nixpkgs rather than the hyprland input that supplies the portal
at programs.hyprland.portalPackage: that flake publishes only
hyprland and xdg-desktop-portal-hyprland, so there is no picker
there to match. Nothing is mismatched by taking it from nixpkgs
either -- the picker links no Hyprland library (gtk4,
gtk4-layer-shell, cairo, pango and nothing else), and the portal
reaches it by exec plus a selection line on stdout, not an ABI.

Editing the seeded xdph.conf was the other option and is the wrong
one: the file is upstream's, so the edit is undone by the next
Omarchy bump.

<a id="passed-straight-through"></a>

### Passed straight through

```nix
flatpak.uninstallUnmanaged = lib.mkDefault cfg.flatpaks.uninstallUnmanaged;
```

Passed straight through: nix-flatpak's own option carries the
behaviour, ours carries the decision and its reasoning. mkDefault so a
user who sets services.flatpak.uninstallUnmanaged directly keeps their
value -- this is a convenience over an upstream option, not a
replacement for it.

In this block rather than as its own `services.flatpak...` line
because statix rejects a second `services` key in the same attribute
set, and it is right to: two places setting services is two places to
look.

<a id="cups-avahi-and-nss-mdns-are-all-in-base-packages"></a>

### cups, avahi and nss-mdns are all in base.packages

```nix
printing.enable = lib.mkDefault true;
```

cups, avahi and nss-mdns are all in base.packages. cups-browsed was
too until 4.0.2 dropped it -- "Harden CUPS printer discovery and
administration" -- along with the unit that started it, leaving only a
hardened drop-in for machines that already had it. cups-pk-helper
replaced it for the administration half, and NixOS' own cupsd module
adds that wherever polkit is on, so nothing here has to name it.

Turning it off is not just comment maintenance: NixOS defaults
services.printing.browsed.enable to services.avahi.enable, which the
lines below set, so `printing.enable` alone did leave cups-browsed
running -- as root, with none of the User=/ProtectSystem= hardening
upstream's drop-in adds, listening for mDNS printer announcements and
creating queues from them. That is the daemon upstream deliberately
removed, so it does not stay on here by inheritance.

Only browsed goes: avahi stays on for driverless IPP discovery, which
is how modern printers are found and is what cupsd does by itself.

<a id="two-files-from-upstreams-etc-overlay-installed-as-themselves"></a>

### Two files from upstream's /etc overlay, installed as themselves

```nix
// lib.genAttrs installedEtc (name: {
```

Omarchy's Arch package copies `etc/` into `/etc`. This port carries the same
tree in `$out/share/omarchy/etc` and, until #649, installed none of it —
`modules/home.nix` seeds `config/` and `default/`, never `etc/`. Two of the
files were user-visible by their absence: the seeded
`~/.config/kitty/kitty.conf` is a stub whose own comment sends the reader to
`/etc/xdg/kitty/kitty.conf`; and `omarchy-launch-about` rendered fastfetch's
stock layout instead of the About screen, while the one patch this repository
applies to the etc tree (the "Nixarchy" OS line) was applied to a file
nothing read.

Mechanism, and why this one:

- **`environment.etc.<path>.source` pointing into `cfg.package`**, the shape
  `omarchy/xcompose` already uses. The shipped file is the single source of
  truth: a source bump carries upstream's edits and `--replace-fail` patches
  still apply once. Copying the content into a Nix string would have been a
  fork of three files that an Omarchy release would silently drift from.
- **Driven by `data/etc-overlay.nix`, not by a second list.** The manifest's
  `installed` class is what installs a row, so the manifest cannot say
  `installed` about a file that is not, and reclassifying a row later is one
  edit. A list in the module beside a list in
  the manifest is the §4 shape — two hand-maintained lists that fail open.
- **No new option.** Mode A is the module imported with `enable = false`, and
  this sits inside the same `mkIf cfg.enable` as everything else — that
  machine gains nothing in `/etc`. `enable = true` is already the request for
  the Omarchy desktop, whose `/etc` these three are part of on Arch, and it
  already writes `omarchy/xcompose` the same way. `tests/options.nix` asserts
  each of the three by name in both states, so a fourth row classed
  `installed` is not covered until it is named there too — deliberately: the
  module reads the class, the check reads the promise.

Not `environment.etc` for the other fourteen. Those are behaviour changes
(sysctls, sudoers, oomd thresholds) rather than files a program looks up by
path; the next section is what #649 decided for each.

<a id="the-rest-of-upstreams-etc-overlay-as-nixos-options"></a>

### The rest of upstream's /etc overlay, as NixOS options

Eleven of #642's fourteen `divergent` rows are now `native`: `modules/nixos.nix`
sets the same value through the NixOS option that owns it, inside
`mkIf cfg.enable`, so Mode A gains none of them.

- **Options, not the files.** Installing `sysctl.d/99-omarchy-sysctl.conf`
  through `environment.etc` would also work -- and would override a machine's
  own `boot.kernel.sysctl`, since a `99-` file sorts after NixOS's `60-nixos`.
  Through the option, the machine's value wins. The cost is that an Omarchy release changing
  a value is no longer carried automatically. checks.etc-sysctl makes a sysctl edit fail, and
  tests/etc-overlay.nix forces a decision when any file is added or dropped. An edit to any
  other native row's file is still silent.
- **mkDefault on every scalar except the sysctls; plain assignment on the two merging types**
  (`boot.extraModprobeConfig`, `security.sudo.extraConfig` are lines), per the
  rule in `modules/services/default.nix`. Opting out of the USB autosuspend
  line therefore means overriding the lines, not unsetting a default.
- **The sysctls are at mkOverride 1250, which departs from that rule.**
  boot.kernel.sysctl merges through mergeOneOption (nixpkgs nixos/modules/config/sysctl.nix),
  so two definitions at one priority are an evaluation error even with equal values, and a
  user's own mkDefault sits at 1000 like ours. Measured: the owner's razer sets the BBR keys
  that way and would stop evaluating. 1250 is the priority this file already documents for
  i18n.inputMethod; mkOptionDefault would tie with a user's mkOptionDefault.
- **Verified by evaluation, not by the diff.** One of upstream's values was
  already on every NixOS machine: nixpkgs' `nixos/modules/config/sysctl.nix`
  sets `fs.inotify.max_user_watches = 524288` by default, and a second
  `mkDefault` of the same value is a conflicting definition. That row is
  `covered`. The locate drop-in targets `plocate-updatedb`, which NixOS calls
  `update-locatedb`.
- **Both channels.** `systemd.user.settings` exists on unstable only;
  nixos-26.05 has `systemd.user.extraConfig`, which unstable hides behind a
  rename. #691's first push used `settings` flat and `checks.stable-eval`
  failed on it, after `options`, `config-warnings` and every local evaluation
  -- all against unstable -- had passed. The module picks the option by
  `options.systemd.user ? settings`, the shape `modules/local-ai.nix` already
  uses for `services.ollama`. An option new enough to be worth adopting from
  upstream is new enough to be missing on stable: evaluate
  `checks.stable-eval` before pushing.
- **Two stay `divergent`: the passwordless sudoers rules** (`omarchy-dns`,
  `omarchy-tzupdate`). Both name `/usr/bin/...`, and `/usr/bin` here is envfs,
  which resolves a name through the calling process's PATH -- a NOPASSWD rule
  on that path would run whatever the user's PATH puts first as root. And what
  they unlock does not stick: `omarchy-dns` writes a `resolved.conf` that
  `services.resolved` regenerates, and `timedatectl set-timezone` cannot change
  a timezone that `time.timeZone` owns, which every installed machine sets.
  Adopting them would need a rule on a store path *and* a mechanism that
  survives a rebuild, which is a feature, not a port.

`tests/options.nix` names each adopted value in both states (`etcNative*`),
by value rather than by reading the manifest, for the reason the `installed`
cases do.
- **The clock resync dispatcher is gated twice (#2150).** Quattro's
  `90-omarchy-resync-time` restarts timesyncd when a connection with a gateway
  comes up, because timesyncd hears network events only from networkd. It goes
  through `networking.networkmanager.dispatcherScripts`, which installs a root-owned
  0544 copy. It is installed only when `services.timesyncd.enable` holds (a chrony
  machine has nothing to restart), and only when the selected package's `src` ships the file.
  `is-quattro.nix` cannot answer that second question, because it is also true for
  the 4.6.0 tag, which lacks the file. The shebang is already patched, and the
  dispatcher unit's PATH carries systemd and coreutils, measured on p620.

<a id="the-ownership-marker-for-the-shell-tools-that-cann"></a>

### The ownership marker, for the shell tools that cannot ask the module

```nix
environment.etc."nixarchy/managed" = lib.mkIf cfg.installerManaged {
```

The ownership marker, for the shell tools that cannot ask the module
system anything.

Declarative on purpose: it is in the closure, it is rewritten by every
rebuild, and a machine that stops descending from installer/host.nix
loses it in the same switch that made that true. A file the installer
wrote once could not say that -- it would survive being wrong, and a
`--from` rebuild that never created it would leave the machine looking
unmanaged for the rest of its life.

The contents are for the person who finds the file and wonders. Nothing
reads them, and nothing should start: the predicate is the file's
existence, which is the only part that is cheap to get right in every
shell script that needs it.

<a id="the-other-half-of-that-script-which-this-module-le"></a>

### The other half of that script, which this module left behind

```nix
allowedTCPPorts = [ 53317 ];
```

The other half of that script, which this module left behind.
Upstream's is not merely "turn the firewall on":

    ufw default deny incoming
    ufw allow 53317/udp
    ufw allow 53317/tcp   # "Allow ports for LocalSend."

Porting only the deny half enables a firewall that blocks the one
service Omarchy's manual promises works out of the box: "Omarchy's
firewall is closed by default except for LocalSend's port, so this
works out of the box on a fresh install." On a machine taking this
module's firewall default it did not -- Share > Receive listened on
53317 and nothing on the network could reach it.

Discovery was never the missing part: services.avahi above already
opens 5353. Only LocalSend's own transfer port was closed.

Not mkDefault: these are list options, so they merge with whatever
the user opens rather than replacing it. A mkDefault list would be
dropped whole the moment they opened a port of their own.

<a id="install-config-lockscreen-pam-sh-whose-one-line-is"></a>

### install/config/lockscreen-pam.sh, whose one line is `omarchy-apply-lock`

```nix
security.pam.services = {
```

install/config/lockscreen-pam.sh, whose one line is `omarchy-apply-lock`
-- and that writes /etc/pam.d/omarchy-lock-password. Omarchy 4's lock
screen is the Quickshell one, which names that stack itself
(shell/plugins/lock/Service.qml: `config: "omarchy-lock-password"`), and
watches the file's existence to decide whether locking is possible at
all. hyprlock appears nowhere in the tree except omarchy-upgrade-to-
quattro, which *removes* it -- so what was declared here was PAM for a
program the desktop no longer runs. On a live session:

  /etc/pam.d/omarchy-lock-password  ->  No such file or directory
  omarchy-shell lock lock           ->  missing-pam, screen stayed up

Five paths reach that no-op: SUPER + CTRL + L, Menu > System > Lock, the
idle timeout, lid close, and suspend.

An empty attrset is the whole fix. NixOS' generated stack is pam_unix
auth plus an account section, which is upstream's file with faillock and
pam_systemd_home taken out. faillock is deliberately not reproduced:
NixOS' only handle on it is `logFailures`, which emits pam_faillock with
no preauth/authfail/authsucc arguments, so nothing ever resets the
counter -- three bad unlocks would lock a user out of their own screen
for good. Upstream's deny=10 needs the raw `rules` interface, and a
lockout is a worse failure than the logging it would buy.

With `services.fprintd.enable`, the module also restarts fprintd on resume
(`powerManagement.resumeCommands`, fprintd#173: the reader handle goes stale
across suspend) and caps its stop at 3s (`mkDefault`; a stale handle can make
it ignore SIGTERM). Both are gated on fprintd being on, and nixarchy never
turns it on (#1285).

<a id="omarchy-path-default-systemd-user-which-upstream-i"></a>

### $OMARCHY_PATH/default/systemd/user/, which upstream installs into

```nix
user.services = {
```

$OMARCHY_PATH/default/systemd/user/, which upstream installs into
/usr/lib/systemd/user and nothing here installed anywhere -- that
directory is not a systemd search path. `systemctl --user status
bt-agent.service` once answered "could not be found" on a live session, and
with it went the pairing agent, the crash watcher, the input method, the
internal-monitor recovery, and -- the one that matters -- the sleep lock,
so suspend did not lock even once the PAM stack above exists.

Declared here rather than linked out of the package, because every
shipped ExecStart is a /usr/bin path that resolves to nothing on NixOS
and the package is not this module's to patch. The bodies are upstream's:
same conditions, same ordering, same restart policy, binaries named by
store path.

`bt-agent` is now deliberately absent from the permanent user units. BlueZ
turns the adapter bondable when a default agent registers, so a session-wide
`NoInputNoOutput` agent leaves an unattended pairing window open. The
`omarchy-bluetooth-device pair` command starts it only for the user's outgoing
pair and stops that process afterward. BlueZ's last-agent cleanup should
return the adapter to non-bondable; that is confirmed in BlueZ's source
(`agent.c:156-171`), and on hardware it is masked whenever the user runs
their own agent (blueman, bluedevil, GNOME), which `nixarchy-verify` reports
as a note rather than a failure.

omarchy-migrate-notify and omarchy-tailscale-receive are deliberately
absent. Their conditions (ConditionPathIsDirectory=/usr/share/omarchy/
migrations, ConditionPathExists=/usr/bin/tailscale) can never hold here,
and both jobs belong elsewhere on NixOS: migrations arrive with a
rebuild, and Taildrop with services.tailscale.

Each omarchy-*unit gets /run/current-system/sw on its PATH. NixOS gives
every unit a stub PATH of coreutils, findutils, grep, sed and systemd,
and unlike the copies upstream drops in ~/.config/systemd/user that stub
*overrides* the session PATH uwsm imported -- omarchy-system-sleep-
monitor would not find dbus-monitor, and none of them would find the
other omarchy-* commands they call. The system profile is where the
package's runtimeDeps already live, by the package's own design: bin/ is
a symlink farm rather than wrapped programs, so the CLI can still read
the `# omarchy:summary=` metadata out of each script.

omarchy-speaker-tuning is absent for a different reason: omarchy-audio-
tuning installs it itself, by copying the unit into
~/.config/systemd/user and running `systemctl --user enable`. Declaring
it would not race that copy -- the user directory outranks /etc -- but
`omarchy audio tuning off` disables and deletes it, and `disable` cannot
remove an [Install] symlink that lives in a read-only /etc, so the
tuning would come back at the next login with the config it needs gone.

<a id="default-systemd-user-app-slice-d-10-oomd-conf"></a>

### default/systemd/user/app.slice.d/10-oomd.conf

```nix
user.units."app.slice" = {
```

default/systemd/user/app.slice.d/10-oomd.conf. systemd-oomd is on by
default in NixOS, and with no slice marked as a candidate it has nothing
it is allowed to kill. Marking app.slice -- where uwsm-app puts every
launched application -- leaves the compositor structurally ineligible:
Hyprland runs in session.slice, so oomd takes the browser or terminal
that caused the pressure and the session survives to report it.

Deliberately not systemd.oomd.enableUserSlices, which is the obvious
switch and the wrong one: it sets the same properties on user.slice and
on the user manager's own root slice, which puts the compositor back in
the candidate pool. asDropin rather than a systemd.user.slices entry so
systemd's own app.slice definition is extended, not replaced.

Upstream's oomd.conf.d also lowers the global thresholds to 50% over 20s
from systemd's 60% over 30s. Not carried over: those are a tuning
preference, and the defaults still fire.

<a id="bluez-bluez-tools-and-bluez-utils-are-all-in"></a>

### bluez, bluez-tools and bluez-utils are all in

```nix
hardware.bluetooth.enable = lib.mkDefault true;
```

bluez, bluez-tools and bluez-utils are all in
install/omarchy-base.packages, the bar has a Bluetooth widget, and
omarchy-bluetooth-device and omarchy-bluetooth-power are two of the
commands the menu offers -- but none of it works without the service,
and nothing here was starting it. Every session logged

  quickshell.dbus.objectmanager: Failed to create
  DBusObjectManagerInterface for "org.bluez" "/"

which was written off as a VM artefact for as long as this was in the
README's known gaps. It is the same shape as UPower: the tools were
installed, the daemon was not.

<a id="our-own-splash-in-the-theme-directory-upstreams-oc"></a>

### Our own splash, in the theme directory upstream's occupies -- upstream

```nix
users.users = lib.optionalAttrs (cfg.user != null) {
```

Our own splash, in the theme directory upstream's occupies -- upstream
installs it by copying into /usr/share/plymouth/themes from
omarchy-refresh-plymouth. Nothing was doing that here, so plymouth came
up with NixOS' default theme -- the one screen every boot shows,
unbranded. The artwork in it is nixarchy's; see the option's description
and pkgs/omarchy/default.nix.

Theme and themePackages always move together, at whatever priority
bootSplash asks for. NixOS asserts the named theme exists in the package
list, so setting one without the other fails the build -- which is what
anyone reaching for `lib.mkForce boot.plymouth.theme = "omarchy"` on a
stylix machine hits, because stylix sets themePackages at normal priority
and wins it.
The one thing upstream's installer does that needs a name.

install/hardware/input-group.sh runs `usermod -aG input`, and without it
the dictation tools and controllers Omarchy offers cannot read their
devices. Skipped entirely when programs.nixarchy.user is unset, because
the alternative is guessing which of a machine's users logs into the
desktop.

<a id="docker-is-enabled-above-at-mkdefault-for-every-mac"></a>

### Docker runs rootless, and that is why there is no group

```nix
virtualisation.docker.rootless.enable = lib.mkDefault (!config.virtualisation.docker.enable);
```

The rooted daemon's socket is owned by root, so the only way `docker ps`
works without sudo is the `docker` group -- and that group is
passwordless root for anything running as the user, which on a desktop
means a browser, a postinstall script, any dependency in any shell.
`docker run -v /:/host` is the whole exploit. It grants no capability
the user lacks (they are in `wheel`); what it removes is the prompt.

This was the arrangement here until #617/#618. The group was added
conditionally in this file *and* listed outright in
`installer/host.nix` -- so the conditional, whose entire purpose was
that "turning Docker off does not leave a group behind that grants root
to whatever installs a socket there later", was defeated on every
machine the installer built. Both halves are fixed together: the
default is rootless, and `host.nix` no longer names the group.

Rootless is gated on the rooted daemon being off rather than set flat.
Somebody who turns Docker back on -- devcontainers, a port below 1024 --
gets the classic arrangement and the group with it, because Docker
enabled and unusable reads as a broken install. They must not get both:
`setSocketVariable` would otherwise point their `DOCKER_HOST` at a
second daemon they never asked for.

`tests/options.nix` asserts both states. The check that lived here
previously asserted the user *was* in the group; it was correct for the
old default and was retargeted rather than satisfied, which is the
distinction CLAUDE.md §1 draws.

<a id="rootless-docker-and-the-display-manager"></a>

#### Rootless Docker and the display manager

```nix
docker.unitConfig.ConditionUser = lib.mkIf config.virtualisation.docker.rootless.enable (
  lib.mkForce "!@system"
);
```

nixpkgs guards the rootless Docker user unit with `ConditionUser = "!root"`,
and root is not the problem. The unit is `wantedBy = default.target`, so
systemd starts it for **every** user session that has one -- including the
display manager's. `sddm` is uid 175, is not root, has no subuid range, and
rootlesskit cannot build a uid map without one:

```
dockerd-rootless: failed to setup UID/GID map: failed to compute
uid/gid map: No subuid ranges found for user 175 ("sddm")
```

So every machine with a display manager gained a failing unit the moment
rootless became the default (#619), and #644 fixed it. Nothing a user runs
depends on sddm having a Docker daemon, which is exactly why it would have
sat there red forever.

`!@system` is the condition that was meant: not root, and not any other
account that exists to run a service rather than to be sat in front of.
`mkForce` because nixpkgs sets the narrower value at ordinary priority --
this corrects upstream's literal, not a user's choice, which is one of the
two exceptions `modules/services/default.nix` names.

<a id="default-fontconfig-conf-avail-50-omarchy-conf-whic"></a>

### default/fontconfig/conf.avail/50-omarchy.conf, which upstream symlinks

```nix
omarchyFontconfig = pkgs.writeTextDir "etc/fonts/conf.d/50-omarchy.conf" (
```

default/fontconfig/conf.avail/50-omarchy.conf, which upstream symlinks
into /etc/fonts/conf.d. Without it `fc-match monospace` on a live
session answered Adwaita Mono, so every application asking for the
generic family got a font Omarchy never chose -- and half the file's
rules had nothing to resolve to anyway, because Liberation was not
installed (see fonts.packages below).

The whole file rather than fonts.fontconfig.defaultFonts, which covers
the three generic families and nothing else: this also carries the
system-ui / -apple-system / BlinkMacSystemFont aliases that Electron and
web apps ask for by name, the emoji and Nerd Font fallback chains, and
the Arabic script rules.

A package in fontconfig's conf.d, at upstream's own name, not
localConf. It once lived in localConf (51-local.conf), and that loads after
50-user.conf, so every per-user rule ran first and lost: `omarchy font cjk`,
which writes `~/.config/fontconfig/conf.d/50-omarchy-input-method.conf`,
never took effect, and a user could override the Han fallback only with a
`prepend` that also drew Latin text in the CJK face (#2144). Re-including the
user's file from localConf does not work either, because fontconfig skips a
file it has already loaded. At 50-omarchy.conf, the only file that moves
relative to these rules is 50-user.conf. A user's own localConf now layers on
top rather than replacing them. nixpkgs' AppArmor fonts abstraction lists
only its own files, so the module grants this one as well.

Read from the flake input rather than from cfg.package, because
readFile on a derivation output is import-from-derivation and would
make this module unevaluatable without building Omarchy first.

`programs.nixarchy.fonts.cjkDefault` selects the fallback for Han glyphs
when the application supplies no usable CJK language, for the whole machine;
each user's `omarchy font cjk` overrides it. Its default keeps upstream's
Japanese forms. Other settings change the fallback family tags. Noto CJK
Serif is always installed, because any user may choose a serif face. The
language-specific rules use separate Fontconfig string tags.

<a id="default-environment-d-10-omarchy-fcitx-conf-plus-t"></a>

### default/environment.d/10-omarchy-fcitx.conf, plus the daemon that reads

```nix
i18n.inputMethod = {
```

default/environment.d/10-omarchy-fcitx.conf, plus the daemon that reads
it -- fcitx5 was not installed at all. i18n.inputMethod rather than
dropping fcitx5 into systemPackages: it builds fcitx5 with the addons in
i18n.inputMethod.fcitx5.addons (enable alone installs none), writes the Qt
plugin path, and sets XMODIFIERS and the GTK/Qt IM modules. The unit that
starts it is above.

Priority 1250, which is neither of the two names lib gives you, because
this option is squeezed between them. GNOME's desktop-manager module sets
type to "ibus" at mkDefault (1000) and two mkDefaults tie rather than
yield, so a host running GNOME beside this session failed to evaluate at
all -- not the wrong input method, no evaluation. One step lower is not
available either: nixpkgs' own module defines type as null at
mkOptionDefault (1500) to carry the deprecated `enabled` across, and
nullOr refuses to merge null with a value, so matching that ties in the
other direction. Sitting between the two loses to anyone with a real
opinion and still beats nixpkgs' placeholder, which is exactly the rule
this module follows everywhere else: arrive beside what is installed.

Pinyin (`qt6Packages.fcitx5-chinese-addons`) is overridden with
`-DENABLE_BROWSER=OFF` and `qtwebengine` removed from `buildInputs`, saving
422 MiB on every machine. This costs the online dictionary dialog in the
configuration tool (importing a dictionary file still works) and one store
path not on cache.nixos.org. `checks.input-methods` guards that `qtwebengine`
stays out of the wrapper's closure (#1614).

<a id="fcitx5-says-this-itself-in-a-notification-on-every"></a>

### fcitx5 says this itself, in a notification on every login

```nix
i18n.inputMethod.fcitx5.waylandFrontend = lib.mkIf usingFcitx5 (lib.mkDefault true);
```

fcitx5 says this itself, in a notification on every login:

  Wayland Diagnose -- Detect GTK_IM_MODULE being set and Wayland Input
  method frontend is working. It is recommended to unset GTK_IM_MODULE.

nixpkgs sets GTK_IM_MODULE and QT_IM_MODULE only when waylandFrontend is
off, which is its default (i18n/input-method/fcitx5.nix). Those two are
the X11-era route: with them set, GTK sends input through the legacy
module instead of the Wayland input-method protocol, which is both worse
and, in GTK4 and Electron apps, sometimes nothing at all.

Nixarchy is Wayland-only -- there is no session here where the X11
default is the right one -- so this is set rather than left to the user.

<a id="the-catalogue-for-1166-built-here-rather-than-in-f"></a>

### The catalogue for #1166, built here rather than in flake.nix

```nix
nixarchyOptions =
```

Built here rather than in flake.nix calling back into this module, so
there is one builder and one file, on the machine
(`/etc/nixarchy/options.json`) and in the release
(`packages.<system>.nixarchy-options` re-exports
`system.build.nixarchyOptions`).

`transformOptions` follows the same idiom nixpkgs' own manual uses for
its declarations (`nixos/doc/manual/default.nix`): a declaration under
`src` becomes a github blob URL at `rev`; anything else (nixpkgs,
home-manager, another flake input's module) is left as the store path it
already is. `tests/nixarchy-options.nix` exempts declarations inside
`inputs.nixarchy-flatsnap`'s source from the "every option gets a URL" rule
for exactly that last reason -- that flake's own module declares
`programs.nixarchy.flatsnap.*`. It is exempt by path, not by key, so an
option of ours declared under that prefix is still caught.

**`_file` is set inside the module, never as an imports wrap in
`flake.nix`.** Without it every option declared directly in `nixos.nix` or
`home.nix` is "declared in" whichever file called the evaluation (nixpkgs'
`flake.nix`, home-manager's `common.nix`). The first fix wrapped the exports
as `{ _file = …; imports = [ (import … inputs) ]; }`, and that broke
`checks.free-space` (#1176): `lib.modules` merges list definitions in
import-depth order, the wrap moved this module one level deeper, and
`environment.systemPackages` came out in a different order wherever another
module sat at a different depth. In the free-space VM,
`test-instrumentation.nix` is imported three levels down, while the test's
seed appends it at the top; `xwininfo` moved from entry 21 to entry 0,
`system-path` stopped matching the seeded one, and rebuilding it offline
needed `texinfo` (documentation's `install-info`). **Changing a module's
import depth is a change to list order, and so to `system-path`**, even with
the same set of packages.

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

## `modules/apps.nix`

`nixarchy-apply` reads the single Home Manager owner from the generated
`nixarchy-apps.nix`: an edited `home.nix` claims an unowned host, the owner's
file replaces their copy, and another user's edited file is refused.
`programs.nixarchy.user` is not read for ownership because it is baked into
the system being rebuilt; making it the owner would deadlock a handoff and
race with the flake's current selection. In the apply script, functions must
propagate every fallible command with `|| return 1` or explicit cleanup:
calling a function in `if`, `&&`, `||` or `$(...)` disables `errexit` inside it,
so `x=$(f) || exit 1` alone cannot catch an earlier failure in `f`.

User names follow NixOS's own rule (#2219), so a name can be all digits, and
`getent passwd 12345` looks up UID 12345, not the login `12345`. glibc's
`getent` treats any all-digit key that way, with no switch to stop it, so a
missing UID reads as a missing account. `release_allowed` therefore refuses to
release an all-digit owner for anyone else (Codex on #2220). Any new
name-to-account lookup needs the same guard, or a name-only lookup.

`nixarchy-apply --home-plan [--json]` shares `home_decision` and
`home_refusal_text` with apply: their definitions live above the lock, but
apply's calls stay under it. The plan takes no lock and writes nothing beyond
its private temporary directory. Its JSON is the contract consumed by
`nixarchy-pkg` (olafkfreund/nixarchy-pkg#103); the answer is advisory because
apply decides again under its lock. Do not treat every non-zero `cmp` as
"edited": an unreadable seed must be an error.

<a id="the-command-each-app-puts-on-path-so-the-menu-can-"></a>

### The command each app puts on PATH, so the menu can tell "you already…

```nix
appBinary =
```

The command each app puts on PATH, so the menu can tell "you already have
this" from "you have not installed it".

meta.mainProgram rather than the attribute name: it is right where the two
differ, and they differ often -- obs-studio puts `obs` on PATH, not
`obs-studio`. It is metadata, so this reads it without building anything.

tryEval because an unfree package throws at *evaluation* when allowUnfree
is off, and spotify and obsidian are both unfree. Without it, adding this
would have broken evaluation for everyone who has not opted into unfree --
a far worse outcome than the dim row it is here to draw. Falling back to
the app's own name is the same guess omarchy-pkg-present already makes.

`ours` apps are answered by cfg.apps.<name>.package -- the very derivation
the row would install, including any override the user put on it -- and
NOT by a lookup in `pkgs`, which cannot see them: this module's pkgs
carries no nixarchy overlay (modules/services/default.nix says why), so
the lookup returned null for every app this repo packages and the
fallback answered with the app id. That was `command -v zen` for a
package whose only binary is zen-beta, so the row never dimmed on a
machine that HAS Zen. nixarchy-doctor hit the same trap and fixed its
copy first, by probing final.nixarchy-apps (flake.nix); this is the
menu's half, asserted by tests/coverage.py against the flake's packages.

<a id="the-curated-list-as-search-rows"></a>

### The curated list as search rows

```nix
optionsJsonPath =
```

The curated list as search rows: id, label, category, note. Notes are
flattened because the index this feeds is tab-separated and a note with a
newline in it would silently become three broken rows -- the same reason
templateRow collapses them.
The NixOS option index, or "" when this system has no manual to take it
from. `system.build.manual` is defined under documentation.nixos.enable,
which is on by default but off in every NixOS test node -- so a hard
reference here evaluates fine on a real machine and fails the session
check, which is exactly how it got through review.

Built rather than fetched, but built by nixpkgs: it substitutes from
cache.nixos.org, so it costs a 2.6 MiB download rather than an evaluation
of every option on the machine.

<a id="flatpaks-go-in-services-nix-rather-than-a-fourth-f"></a>

### Flatpaks go in services.nix rather than a fourth file

```nix
flatpakIndexRows = pkgs.writeText "nixarchy-flatpak-rows.tsv" (
```

Flatpaks go in services.nix rather than a fourth file.

They are applications, so apps.nix is the tempting home -- and the wrong
one: that file's header promises "Applications available through the
Omarchy menu, as NixOS configuration", meaning software from nixpkgs with
everything that implies. A flatpak is a different tier with weaker
promises, and mixing the two would make the file quietly dishonest.

services.nix already holds things that are decisions about the machine
rather than packages, which is what enabling a flatpak is: it turns on a
daemon, adds a remote, and installs software the store does not hold.
Curated flatpaks as picker rows, plus the one row that reaches the rest of
Flathub. Written whole in Nix rather than transformed by awk at index time
like the app rows: there are a handful of these and the preview text is
prose, so a template is clearer than a transformation.

Six tab-separated fields, matching every other source: kind, name,
summary, option type (unused here), preview, version (empty here).

<a id="services-and-system-settings-as-nixos-configuratio"></a>

### Services and system settings, as NixOS configuration

```nix
{ ... }:
```

Services and system settings, as NixOS configuration.

The companion to apps.nix. An app is a package; a service is a decision
about the machine. Uncomment what you want -- or pick it from the menu --
then run

    nixarchy-apply

Two kinds of line appear below and the difference is deliberate:

  programs.nixarchy.services.X   nixarchy bundles several options here,
                                 because turning the thing on usefully
                                 takes more than one.

  services.X.enable              the real NixOS option, because there was
                                 nothing for nixarchy to add. This is the
                                 line every wiki page will show you, and
                                 it is the same line here.

This file is a NixOS module and nothing stops you writing any option in
it. Upstream's own settings work alongside ours -- if you enable
syncthing below, `services.syncthing.settings.folders` still does what
its documentation says.

This file is yours. Nothing regenerates or overwrites it once created;
the current full list is always at /etc/nixarchy/services-template.nix.

<a id="openssh-from-the-menu"></a>

### OpenSSH from the menu

The OpenSSH row is bundled because nixpkgs defaults both
`PasswordAuthentication` and `KbdInteractiveAuthentication` to `true` (measured).
The menu writes `programs.nixarchy.services.openssh.enable`, while declaring
`services.openssh.enable` yourself keeps the upstream option: a rebuild cannot
tell two identical lines apart, and nothing regenerates `services.nix`. The
gate first refuses when sshd is already on from the machine's own config,
because turning passwords off could lock out other accounts. It then checks
other authorized-key sources, the user's declared keys, and a usable home key;
if sshd will not read home keys, it refuses before asking for a GitHub or pasted
key. One old-file case is not guarded: a
commented OpenSSH row keeps its false note until the menu rewrites that row,
because nixarchy promises not to edit the user's `services.nix` on its own.

<a id="anything-at-all"></a>

### Anything at all

```nix
{ ... }:
```

Anything at all.

apps.nix is a list nixarchy generated and services.nix is a catalogue it
curated. This file has neither, because at some point the answer to "how
do I do X on NixOS" is a NixOS option nobody put on a list, and a curated
desktop that has no room for that is a cage.

It is an ordinary NixOS module. Every option in nixpkgs is available:

  services.openssh.settings.PermitRootLogin = "no";
  boot.kernelParams = [ "quiet" ];
  users.users.you.extraGroups = [ "dialout" ];

`nixarchy-search` writes here when you pick an option from it. Nothing
else touches this file.

If you find yourself writing the same thing here on every machine, that
is worth an issue -- it probably belongs in the catalogue.

<a id="applications-available-through-the-omarchy-menu-as"></a>

### Applications available through the Omarchy menu, as NixOS configuration

```nix
{ ... }:
```

Applications available through the Omarchy menu, as NixOS configuration.

Every app is listed and every line is commented out. A default-on row reads

    # id.enable = false;  #@ id  # on by default

Commenting it does not turn the app off, and a live `false` is not a selection.
Anything reading live rows must say what it does with a `false`. Uncomment what
you want -- or pick it from the menu, which uncomments it for you -- then run

    nixarchy-apply

to copy this into your flake and `nixos-rebuild switch`. Enable as many as
you like before applying; nothing is built until you do.

This file is yours. Nothing regenerates or overwrites it once created;
the current full list is always at /etc/nixarchy/apps-template.nix.

The `#@ name` markers are how the menu finds a line to uncomment. Keep
them and you can reformat, reorder and annotate this file freely.

<a id="the-menu-defaults"></a>

### ── The menu defaults ───────────────────────────────────────────────────

```nix
overrideSpec = pkgs.writeText "nixarchy-menu-overrides.json" (
```

── The menu defaults ───────────────────────────────────────────────────
Rewrites Omarchy's Install menu, in the DEFAULTS rather than in the user's
extension. Menu.qml reads two files and merges the second over the first:

  defaults   $OMARCHY_PATH/default/omarchy/omarchy-menu.jsonc
  user       ~/.config/omarchy/extensions/omarchy-menu.jsonc

Nixarchy used to generate the second one and symlink it into /etc, which
put the port in the slot upstream documents as the user's -- and which
shell/plugins/README.md tells third-party plugins to write. A plugin's row,
or a row somebody typed, could not survive there, and nothing said so.

But we build the package OMARCHY_PATH points at, so the defaults are ours
to write: `omarchyTree` below is that tree with this one file replaced.
Then the user's file is free, upstream's merge does the rest in the
direction it was designed for, and there is nothing to arbitrate. See #210.

A failing `when:` hides a row outright (MenuModel.js isVisible); a
succeeding `disabled:` leaves it listed but dim and unselectable, which
upstream uses for "you have this installed" since
omacom/omarchy#6955. Omarchy 4.5 ships it; until #1405 moved stable to 4.5,
nixarchy carried it as `pkgs/omarchy/1301-menu-disabled.patch` (#1301).
The override rows, as data. Deliberately WITHOUT label or icon: those are
copied from upstream's own menu at build time by the script below, so a
rename upstream follows through instead of being frozen into this repo.

<a id="backup-and-recovery-one-menu-542"></a>

### Backup and recovery, one menu (#542)

```nix
"system.recovery" = {
```

"How do I get back?" used to be answered in two menus: Roll back and
Back up configuration under System, the other five -- the two
snapshot rows, the two home-backup rows, and the reinstall image --
under Trigger, the catch-all upstream uses for one-off actions and a
poor fit for "my disk died". The moment somebody needs one of these
seven is the moment they are least willing to hunt through two menus
for it, so all seven now live under one parent, `system.recovery`,
Backup and recovery.

A new parent under an existing top-level menu is precedented:
trigger.box (#226) and trigger.vm both nest a group under Trigger the
same way this nests one under System -- see "The Sandboxes group"
below for the shape.

Restores come before backups: the proposal in #542 puts Roll back,
Restore from snapshot and Restore desktop config first, then Snapshot
home, Back up desktop config, Back up configuration and Build
reinstall image, on the reasoning that somebody opening this menu in
an emergency wants the first half and somebody doing housekeeping can
scroll. Menu.qml lists a parent's children in the order this file
declares their ids, so getting that order right is a matter of
writing the seven rows in that order and nothing else.

No `when` on the parent. Rollback and the two snapshot rows carry no
gate at all -- they work on every nixarchy machine -- and the other
four keep the gates they had (`test -e /etc/nixarchy/managed` for
Back up configuration, `nixarchy-home-backup --check` for the
home-backup pair, `nixarchy-reinstall-iso --check` for the image).
Gating the parent as well would hide the whole group, including the
three rows that always work, on a machine where only one of the four
gated rows fails its check. "Hidden children are hidden individually"
below is the general form of the same rule.

Two of the seven -- Restore from snapshot and Restore desktop
config -- need an explicit `parent = "system.recovery";`.
MenuModel.js's default parent for an id is that id with its last
dot-segment dropped, which for `system.recovery.snapshot.restore` is
`system.recovery.snapshot` -- the sibling "Snapshot home" row, not
this menu. Left to the default, both restore rows would render one
level too deep: invisible when browsing System > Backup and recovery
(a screen only lists a child whose `parent` field equals the screen's
own id), reachable only by typing into search. That was already true
of `trigger.snapshot.restore` under Trigger before this change, and
is the reason the fragmentation in #542 was worth fixing rather than
just relabelling.

Ids renamed, not aliased. All seven were already ids nixarchy
invented -- `system.rollback`, `system.backup`,
`trigger.snapshot(.restore)`, `trigger.home-backup(.restore)`,
`trigger.reinstall-iso` -- not ids upstream ships, so nothing outside
this repo has a contract with their spelling: no upstream row
references them, and `programs.nixarchy.menu.extraEntries` (the one
place a user's own configuration could name one) is new enough that
nothing in this repo's history uses the old spellings. Keeping the
old ids alive as silent redirects would be permanent complexity
bought for hypothetical muscle memory, on a project with no released
version and no stated compatibility promise for menu ids.
`omarchy menu summon trigger.snapshot` after this change returns
nothing, the same as summoning any id that was never real -- not a
crash, not a stale row, just not found. If that turns out to matter
in practice, `menu.extraEntries."trigger.snapshot".target =
"system.recovery.snapshot"` is the same one-line fix a user reaching
for the old name would need.

<a id="beside-roll-back-because-they-are-the-two-halves-o"></a>

### Beside Roll back, because they are the two halves of the same

```nix
"system.recovery.backup" = {
```

Beside Roll back, because they are the two halves of the same
question: a generation brings this machine back on this disk, and a
pushed configuration brings it back on any other one. Both now live
under `system.recovery` -- see "Backup and recovery, one menu"
above -- but the pairing this paragraph describes is unchanged.

Reachable deliberately rather than only by notification. The command
existed for a while with no way to reach it except a nudge on a boot
you happened to act on, or knowing its name -- which meant the answer
to "I changed things, is that backed up?" was to remember a command.

`when` rather than letting the row refuse when clicked: on a machine
nixarchy did not write, nixarchy-config-repo declines and explains
why, and a menu row whose only possible outcome is that explanation
is not worth drawing. /etc/nixarchy/managed is the same predicate the
command itself gates on -- see modules/nixos.nix.

<a id="the-off-disk-half-beside-the-on-disk-one"></a>

### The off-disk half, beside the on-disk one

```nix
"system.recovery.home-backup.restore" = {
```

The off-disk half, beside the on-disk one.

A snapshot and a backup read as the same thing to someone who has
not lost a disk yet, so the two pairs sit together deliberately:
snapshots are instant and local, these two survive the hardware.
The descriptions are where that difference is actually said. Both
pairs now live under `system.recovery` -- see "Backup and recovery,
one menu" above -- alongside Roll back and the reinstall image.

`when` hides both rows on a machine nixarchy did not install --
the same gate the script itself enforces, so an imported
nixosModules.nixarchy is not offered a thing that will refuse.
A row that exists to say no is worse than no row.

<a id="the-sandboxes-group-226"></a>

### The Sandboxes group (#226)

```nix
"trigger.vm" = {
```

The Sandboxes group (#226). A nested `trigger.vm`, not a new root
section -- `trigger.ask` above is the same shape, a new parent
under an upstream root, and there is no precedent here for a root
of our own. `full = dict(upstream); full.update(out)` in
menuDefaults above means a totally new id like this one is
APPENDED, so it lands after System and About at the end of the
list -- the ordering #226 documents, not something coded here.

Two gates, both needed. This `lib.optionalAttrs cfg.enable` is the
Nix-level one: belt-and-braces, since every row in this file
already lives inside `config = lib.mkIf cfg.enable (...)` above --
stated explicitly so a reader does not have to trace that back.
The runtime one is the parent's own `when` below: whether *this
login* can open /dev/kvm is only knowable now, not at rebuild
time -- `nixarchy-vm --check` (pkgs/microvm.nix) always exits 0,
so nothing here is actually gated on hardware; the fallback to a
software CPU is what makes that true on every nixarchy machine.

`nixarchy-vm` itself is installed unconditionally (this file,
below -- same as `nixarchy dev init`), so there is no
`programs.nixarchy.services.microvm.enable` to gate this on:
# 221 designed the disposable half to need no root and no rebuild,
so nothing about it is opt-in.

**Since #766 PR E the group is the MicroVMs panel.** `trigger.vm` opens
`nixarchy.microvm`, and its five child rows are gone. Each one called a verb
with no name (`nixarchy-vm create`, `run`...), so none could ever succeed
(#781). `checks.menu-verbs` never saw that: it checks that a verb exists, not
that the call can work. While the plugin is off, `trigger.vm-list` stands in
and opens `nixarchy vm list` in a terminal. The CLI stays, for the terminal
and for the panel itself.

**#1412 is the precedent for a root of our own, and it makes the "no
precedent" above stale.** #1329 moved the panels from Apps to Trigger, so
they read as Omarchy's. #1412 gave them a folder: a `nixarchy` root, emitted
right after `trigger`, with `parent = "nixarchy"` on `trigger.devenv`,
`trigger.podman`, `trigger.box`, `trigger.vm`, `trigger.vm-list`,
`trigger.herdr`, `trigger.github-actions`, `trigger.gitlab-pipelines` and
`help` (Nixi). The ids did not change, because `help` must keep its id (nixi's
installer writes a row under it) and the rest would break every user override.
The parent is set, not derived from the id. Two traps. The append-at-the-end
behaviour above would put the root after About, so the generator rebuilds
`full` to place it after `trigger`, and exits if upstream has no `trigger`.
And a row that loses `parent` falls back to Trigger and stays reachable, so
only `menu-tree.py`'s folder assertions see it. `trigger.hardware.hybrid-gpu`
stays under Trigger: it is upstream's menu, not a nixarchy panel.

<a id="dim-when-the-app-is-in-the-selection-or-already-on"></a>

### Dim when the app is in the selection *or* already on PATH

```nix
disabled =
```

Dim when the app is in the selection *or* already on PATH.

The second half is the case nixarchy could not see before: an
app the user installed themselves, in their own
systemPackages or home.packages, which the selection knows
nothing about. The row offered to install something they
already had, and taking it would have written a second
declaration for it.

Remove rows deliberately do NOT gain this. They stay bound to
the selection, because deselecting is the only removal
nixarchy is allowed to perform -- an app that arrived from
the user's own configuration is not this menu's to take away.

### Why agent-local is a service and not under `localAi`

`programs.nixarchy.services.agent-local` (#1577) is the container route for
Omarchy's `omarchy-local-ai`; `localAi` is Ollama and the agents' provider
files. They share nothing -- different runtime, different catalog (38 GiB GPU
memory at the smallest, against Ollama's 8 GB cards), and an option under
`localAi` would read as a flavour of Ollama and switch on the wrong half.

<a id="the-services-catalogue-as-menu-rows"></a>

### The services catalogue, as menu rows

```nix
// lib.listToAttrs (
```

The services catalogue, as menu rows.

Most of these are ids upstream does not ship -- Omarchy's menu has no
"turn on SSH" row because on Arch that is not a menu's business. The
generator takes a new id as long as the override names the row itself,
which is why label and icon are here; install.search arrived the same
way. Where upstream DOES have a row, the catalogue entry carries its
menuId and this overrides it in place -- tailscale is that case, and
carrying the id across is what keeps the generator from failing on a
row nothing maps.

<a id="the-tree-omarchy-path-points-at"></a>

### The tree OMARCHY_PATH points at

```nix
omarchyTree = pkgs.runCommand "nixarchy-omarchy-tree" { } ''
```

The tree OMARCHY_PATH points at: the package's own share/omarchy, with
the menu file replaced, and each locale's menu catalog merged with ours
(below).

Built here rather than in pkgs/omarchy because the rewrites depend on the
machine's app selection, which is per-configuration, not per-package. The
idiom is flake.nix's nixarchy-plymouth: mirror a subtree out of the omarchy
package rather than rebuild the package for one file.

Symlinks at the shallowest level that works, and real files in the one
directory being changed. That matters for more than size: upstream's own
scripts copy out of $OMARCHY_PATH at runtime (omarchy refresh, the
migrations, omarchy-plugin-clone), and a symlink FARM would hand them
links into a read-only store path where they expect files. Symlinking whole
directories instead keeps everything inside them a real file, which is what
`cp -r $OMARCHY_PATH/config/.` copies.

<a id="menu-translations-are-merged-into-the-tree"></a>
### Menu translations are merged into the tree (#2260)

Upstream translates its menu by row id at runtime: `Menu.qml` reads
`default/i18n/<code>/menu.json` and `applyTranslations` replaces a default
row's `label`, `title` or `description` with the catalog's, before the user's
extension file merges on top. Every row nixarchy generates is a default row,
so each one is translated or left in English purely by whether the catalog
holds its id.

That produced two bugs. nixarchy's own rows had no entries, so they read in
English in every language. Rows where nixarchy changes an upstream label got
upstream's catalog entry back: `update.omarchy` read "Omarchy" in Chinese, and
in English too once a user had picked English, because `en/menu.json` has the
same entries.

So `pkgs/omarchy/i18n/<code>.json` holds our entries, and `omarchyTree`
writes each locale's `menu.json` as upstream's with ours merged over it
(`jq '.[0] * .[1]'`). The other catalog files stay links. Ids the user
retitles through `programs.nixarchy.menu.extraEntries` are then deleted from
every merged catalog. Those rows are generated into the default file too, so
without the deletion a translation would replace the user's own words. The
extension file needs nothing: it merges after translation.

`checks.menu-translations` holds all of this; see
tests/AGENTS.md#menu-translations.

<a id="the-doctor-and-verify-which-until-now-were-flake-a"></a>

### The doctor and verify, which until now were flake apps only

```nix
nixarchyPkgs.nixarchy-doctor
```

The doctor and verify, which until now were flake apps only.

`nixarchy doctor` has always been an advertised subcommand, and on
every machine where you can type `nixarchy` it answered "The doctor
is not installed". The dispatcher below already has
`if command -v nixarchy-doctor` and routes to it -- a branch nothing
could take, because nothing installed it.

Running from the flake is unchanged: that entry point exists so the
doctor can be run BEFORE nixarchy is an input anywhere, and
installing it does not take that away.

Through the overlay on the user's own pkgs, never
inputs.self.packages -- see the note on programs.nixarchy.package in
modules/nixos.nix for what mixing nixpkgs instances does to buildEnv.

<a id="uncomments-one-app-in-config-nixarchy-apps-nix"></a>

### Uncomments one app in ~/.config/nixarchy/apps.nix

```nix
(pkgs.writeShellApplication {
```

Uncomments one app in ~/.config/nixarchy/apps.nix. Matching is on
the `#@ <id>` marker, not a line number or a label, so the file
survives being reformatted, reordered or annotated by hand.
What the catalogue offers that your file has never heard of.

The seeded files are written once and never touched again, which is
correct -- they are the user's, and overwriting one would silently
undo a selection. The consequence is that an entry added after a
machine was installed never appears on it: no `#@` marker, so
nixarchy-app-enable answers "no app 'x' in $file" and the menu row
is dead. Until now the only way to find that out was to diff
against /etc/nixarchy/apps-template.nix by hand, and nothing said
so.

<a id="the-answer-to-i-want-a-package-the-menu-does-not-o"></a>

### The answer to "I want a package the menu does not offer"

```nix
(pkgs.writeShellApplication {
```

The answer to "I want a package the menu does not offer". Upstream's
`omarchy pkg add` runs pacman; there is no imperative equivalent
here, so this does the declarative thing instead -- appends the
attribute to a list in the same file the menu already edits, so
one `nixarchy-apply` builds curated apps and extras together.

It deliberately does NOT touch the user's own NixOS configuration,
which nixarchy does not own. ~/.config/nixarchy/apps.nix is already
a full NixOS module, so a systemPackages list can sit beside the
app selection with no new file and no new option.

A name that does not resolve opens the picker on the query instead
of printing a search URL (#492): a miss is a typo more often than a
missing package, and the fuzzy index exists for typos. Two guards
keep that sane. NIXARCHY_IN_PICKER stops the fallback when the
caller IS the picker's own writer -- an index row that misses is an
index bug, and recursing into a second picker would loop. And the
picker is exec'd only after everything that DID resolve is
committed and validated, because exec does not come back.

When the chosen package is unfree and this generation sets
allowUnfree = false, the script offers the narrow grant (#497): a
commented nixpkgs.config.allowUnfreePredicate naming just that
package's pname, in the user's own file, marked `#@unfree-allow`.
Marked, because nixpkgs.config is a plain attrset whose keys do not
merge -- a second add must grow the one list, never scaffold a
second predicate. The policy itself is baked into the script as a
constant at build time: script and system are the same generation,
so the constant cannot go stale without the script being replaced.

<a id="search-everything-this-machine-could-install-and-r"></a>

### Search everything this machine could install, and route the choice

```nix
(pkgs.writeShellApplication {
```

Search everything this machine could install, and route the choice
to whichever writer is right for it.

The three kinds are not interchangeable and the whole point of one
picker over them is that you do not have to know which is which:
an app becomes programs.<name>, a package becomes a systemPackages
entry, an option becomes a line of its own. Picking Firefox from
the app rows and picking `firefox` from the package rows are
genuinely different configurations, and the rows say so.

The index is built from this system's own nixpkgs and its own
options, not from search.nixos.org. It is slower to build and it
cannot go stale against the machine, which is the trade that
matters: an index that offers a package nixarchy-pkg-add will then
refuse is worse than no index.

The package rows come from our own walk (modules/pkg-index.nix),
not `nix search`. That is not taste: `nix search --json` emits only
pname, version and description -- verified on Nix 2.34, not read --
so homepage, licence, unfree and broken (#493), plus insecure (#1814),
come from an eval of our own. The walk follows the same recurseForDerivations
rule nix search does and was verified to produce the identical row
set (112,755 attrs, both ways) at the same ~30s cost, once per
generation.
The index appends `version` as its sixth column; fields 1-5 keep their
positions.

Status -- [enabled], [queued], nothing -- is stamped at picker
START, not into the cached index: the selection changes with every
pick, the index once per generation. It is one sed over the user's
apps.nix/services.nix (live `#@` marker lines only), one over the
copies nixarchy-apply made into the flake, and one awk join over
the index. No evaluation, and nothing per keystroke. "enabled"
means the flake copy has the line too -- nixarchy-apply copies
before rebuilding, so a selection absent there has not been built;
an unreadable flake directory therefore reads as "queued", which is
the honest claim for a machine that has never applied.

<a id="ask-flathub-org-directly"></a>

### Ask flathub.org directly

```nix
flathub_search() {
```

Ask flathub.org directly.

NOT `flatpak search`, which is columnar with no JSON output and
needs both a configured remote and a downloaded appstream cache
-- so it answers nothing on a machine that has not set flatpak
up yet, which is exactly the machine asking.

This is the one thing in the picker that needs a network. The
index itself is still built entirely from local sources, so the
other three kinds keep working on a machine with none; only
this row fails, and it says so.

<a id="one-name-for-the-commands-this-repo-adds-and-a-way"></a>

### One name for the commands this repo adds, and a way through to

```nix
(pkgs.writeShellApplication {
```

One name for the commands this repo adds, and a way through to
the 431 it vendors.

Not a rename of Omarchy. Upstream's commands keep upstream's name,
because they are upstream's -- `omarchy theme set` is the same
script here as on Arch, and a bug in it is a bug to report there.
What this names is the other half: the commands nixarchy wrote,
which until now were binaries on PATH with nothing tying them
together and no way to discover them.

Anything this does not own falls through to omarchy unchanged, so
`nixarchy theme set catppuccin` works and does exactly what
`omarchy theme set catppuccin` does. The fallthrough is the point:
you should not have to know which half of the desktop you are
talking to before you can type a command.

<a id="where-the-selection-lands"></a>

### Where the selection lands

```nix
base="$flake"
```

Where the selection lands: this machine's directory when the
flake has one, the flake root when it does not.

That second case is every machine installed before the hosts/
layout existed. Their flake is their own -- the README calls it
"a flake you own" -- so nothing migrates it, and this one
conditional is the entire cost of leaving them alone.

Keyed on the directory existing rather than on the hostname
matching anything: a repo that has hosts/ but not one for THIS
machine is a repo being edited from somewhere else, and writing
a stray directory into it would be worse than writing the file
where it has always gone.

<a id="a-flake-cannot-read-a-file-outside-its-own-tree-so"></a>

### A flake cannot read a file outside its own tree, so the

```nix
srcdir="''${XDG_CONFIG_HOME:-$HOME/.config}/nixarchy"
```

A flake cannot read a file outside its own tree, so the
selection is copied in rather than imported from $HOME.

Three files now, into $flake/nixarchy/, with nixarchy-apps.nix
left as a module that imports them. That last part is the whole
reason for the indirection: the README has been telling people
to add `imports = [ ./nixarchy-apps.nix ];` since the beginning,
and on a machine nixarchy does not own, asking them to add two
more lines is not a thing this project gets to do. The name they
already wrote keeps working and gains two files behind it.

Safe to overwrite because nixarchy-apps.nix has always been a
copy this script regenerates, never something the user wrote --
and the copy it used to hold is written to nixarchy/apps.nix in
the same run, before the stub replaces it.

<a id="stage-what-was-written-or-a-flake-in-a-git-worktre"></a>

### Stage what was written, or a flake in a git worktree cannot see

```nix
if [ -e "$flake/.git" ]; then
```

Stage what was written, or a flake in a git worktree cannot see
it. This is not a nicety: git makes untracked files invisible to
the evaluator, so a fresh nixarchy/services.nix fails with "path
does not exist" -- the trap installer/mkFlake.nix documents and
the installer works around by staging at install time.

Stage where the files were WRITTEN, not at the flake root. The
destination is chosen at runtime -- hosts/<hostname>/ when that
directory exists, the root otherwise -- so `git -C "$flake"` staged
nothing on a per-host layout, and staged the wrong files where root
copies happened to exist. Nobody saw it: the staging line ends in
`2>/dev/null ||` and prints a note. A user reported it against
v4.0.3-1 (#720); `checks.apply-staging` now runs apply against both
layouts. Any second spelling of the destination is this bug again.

Guarded, and still guarded after #356 chowned /etc/nixos to the
installed user. This no longer fires on a machine this
installer wrote -- staging succeeds there now -- but it is not
dead code: an own-flake adopter keeps whatever ownership their
configuration already has, and `--from-repo` installs onto a
tree somebody else created. A failure to stage should still
print the fix rather than abort an apply that has already
copied everything correctly.

<a id="whether-anything-in-the-flake-actually-imports-it"></a>

### Whether anything in the flake actually imports it

```nix
importers=$(grep -rl 'nixarchy-apps\.nix' "$flake" \
```

Whether anything in the flake actually imports it.

Copying the selection in is only half the job: a flake cannot
read a file outside its own tree, so the copy is necessary, and
importing it is the user's. Nothing checked that, so a machine
that never added the import got the full ceremony -- the menu
marking apps enabled, this script reporting a copy, a rebuild
running to completion -- and installed nothing, every time. It
took someone asking why `dictation.enable = true` never
installed anything to notice.

Excludes the copy itself, which of course contains its own name
nowhere but is matched by the filename glob.

## The rebuild asks through polkit

`nixarchy-apply` and `omarchy-update` export
`NH_ELEVATION_STRATEGY=/run/wrappers/bin/pkexec` (unless the caller already
set one) before running the switch, so the password is asked by the Omarchy
shell's polkit agent (`shell/plugins/polkit`), not by sudo in the terminal
(#765). nh's own `auto` finds sudo before pkexec, which is why nothing
changed until it was told.

- **pkexec, not an askpass helper.** The polkit agent is already running on
  every nixarchy desktop; an askpass helper would be a second dialog and a
  second password path to secure.
- **The script, not the session.** Only the rebuild changes. Every other sudo,
  SSH and the console included, keeps its own prompt. A user's own
  `NH_ELEVATION_STRATEGY` wins, and `auto` gives sudo back for one run.
- **The setuid wrapper** is opt-in on unstable
  (`security.polkit.enablePkexecWrapper`) and unconditional on stable, which
  has no such option -- hence the `options ? ...` guard. A path makes nh
  *prefer* pkexec: if the wrapper is missing it warns and falls back to sudo.
  It also gives gpu-screen-recorder the pkexec fallback it never had; its own
  setcap wrapper stays the no-prompt path. And five upstream scripts that call
  pkexec -- `omarchy-dns`, `omarchy-update-stay-awake`,
  `omarchy-theme-set-browser-policy`, `omarchy-windows-vm`,
  `omarchy-launch-docker-tui` -- had no setuid pkexec on unstable and failed;
  they now ask through the same dialog. `omarchy-launch-docker-tui` elevates
  as `pkexec /usr/bin/env ...`, so the keep-rule below covers it too.
- **`AUTH_ADMIN_KEEP`, never `YES`.** One switch elevates three times
  (activate, profile, bootloader), each as `pkexec env ...`. Without keeping,
  that is three dialogs. The rule matches `org.freedesktop.policykit.exec` for
  a local, active wheel subject whose program's basename is `env` -- the
  basename because `env`'s path depends on the caller's PATH. It is still one
  password; a passwordless switch would be passwordless root, since activation
  runs code from a configuration the user controls. The price: for polkit's
  retention window, any `pkexec env ...` from that session passes without a
  second prompt -- the same shape as sudo's timestamp.
- **Without a graphical session** (SSH, a text console) pkexec's own text
  agent prompts, as sudo did. With no agent and no tty it fails, as sudo does.
- **`--detach` runs it as the user unit `nixarchy-rebuild`** (#765 PR 3), so
  a closed window or a restarted shell can't kill a rebuild halfway. The PR's
  first check proved pkexec from a user unit still reaches this agent.
  - **No `--collect`:** it unloads a *failed* unit at once, which then reads
    `Result=success`.
  - **Rate limiting off:** a build log is bursty, and dropped lines are the
    ones a failure needs.
  - **No cancel verb:** SIGTERM to nh can land mid-activation. Don't stop the
    unit by hand once its log says "Activating". PR 5 decided the panel does
    not offer one either, for the same reason: a button is one keypress.
- **The panel reads the unit and keeps nothing** (#765 PR 5,
  `pkgs/rebuild-panel/`). `nixarchy.rebuild` is the only default plugin whose
  source is in this repository rather than a flake input, because it and
  `nixarchy-apply --detach` are two halves of one contract and must not drift.
  - **The state mapping is a command, not QML.** `nixarchy-rebuild-state`
    turns `SubState`/`Result`/`ExecMainStatus` into
    idle/running/succeeded/failed, so `checks.apply-staging` can test it
    against a stubbed systemctl. Nothing in the suite drives QML, so logic
    left in the panel would ship untested.
  - **It asks before it switches.** Install > Apply used to open a terminal
    that offered a preview and asked. A panel that rebuilt on the click would
    have quietly turned that into a one-click irreversible switch, so the row
    only opens the panel and the button is the only thing that starts a
    rebuild.
  - **The widget hides itself.** It has to be *in* the bar -- `summonBarWidget`
    resolves an id against the instantiated widgets (`Bar.qml`), so a plugin
    that is not there cannot be summoned -- but it draws nothing unless a
    rebuild is running or has failed. `nixarchy.distrobox`'s `hideWhenEmpty`
    is the same trick. `SystemSwitch.qml`, the indicator #873 taught to open
    the rebuild's log, is untouched; merging the two is a follow-up.

## Declaring an upstream user unit gives it a PATH

Setting one attribute on a unit that a package ships, such as
`systemd.user.services."wayland-wm@".serviceConfig.KillMode`, makes NixOS write
a drop-in for it, and that drop-in carries the module system's default
`Environment="PATH=coreutils:findutils:grep:sed:systemd"`. It replaces the PATH
the user manager holds. For `wayland-wm@` that hid `Hyprland` from
`start-hyprland`, and the session died at login on nixos-26.05 with
`fork(): execvp failed: No such file or directory`. Unstable's uwsm module
already sets `enableDefaultPath = false` on the unit, which is why the unstable
session never saw it. The weekly stable boot found it on 2026-11-02, the first
week its driver could run. When you add a setting to a unit you do not own, set
`enableDefaultPath = false` with it, unless the unit really needs that PATH.

## Two tmpfiles.d files naming one path: the first file wins

When two `systemd.tmpfiles.settings` keys declare the same path, systemd-tmpfiles
applies the entry from the file whose name sorts first and logs the rest as
conflicts. A key we pick by habit, `10-nixarchy-…`, sorts after an upstream
`10-microvm`, so ours silently loses. That is how #1549 happened: microvm.nix
`c60daaef` began declaring our relative `share` path at `0775`, and the
nightly found `share/` group-writable. Upstream's `0775` on the VM directory
itself had been beating our `0750` all along, with nothing to notice it. Our
key is now `09-nixarchy-microvm`, and `checks.microvm-tmpfiles-order` fails if
any earlier key declares one of its paths. A nixarchy tmpfiles entry that has
to beat upstream's sorts first, and it needs a check, because the loss is silent.


<a id="dock-pins-2068"></a>

## The dock repair is checked against the running shell (#2068)

`dock-pins` (`modules/dock-pins.sh`, run as a post-boot hook) rewrites a dock
pin from before #1777 to the name nixarchy installs. It writes with
`omarchy-dock pinned`, a file write beneath a running shell. The shell keeps
`shell.json` in memory and rewrites the whole file whenever it persists a
change. Plugin enables and plugin loading cause such persists. So the
outgoing shell can put the old pin back before it exits, and a replacement
that loaded before the write keeps the old pin in memory. Edge run
47010664871 failed `checks.plugin` on exactly that, after the shell had
restarted.

So the hook writes, restarts the shell, and then checks two things: the file
needs no further repair, and the running shell's own copy
(`shell listShellConfig`) matches it. It tries at most three times. Each
retry re-reads the pins and repairs only what is still stale, so a pin the
user changed meanwhile is kept. A refused restart (a locked session, or a
shell that is not ready) is logged with the restart's own reason, then the
hook waits for the shell and retries. After the third attempt, it says so in
the journal as `nixarchy-dock-pins` and lets post-boot carry on.

The refused-restart retry exists because the first CI run of this fix
failed that way on a hosted runner. The PR's own `checks.plugin` logged
`the shell did not restart`, then the stale pin came back, while the same
derivation passed on p620.

`checks.dock-pins` runs the same file against stub shells, in eleven cases:
- a shell that clobbers once, one that clobbers always, and one that clobbers
  during the verify read;
- one that loads stale, one that refuses to restart once, and one that
  always refuses;
- a writer that fails;
- a duplicate pin, a `shell.json` that names no pins, and a home with nothing
  to repair.

It also points `XDG_CONFIG_HOME` elsewhere, because `omarchy-dock` writes
`~/.config/omarchy/shell.json` and the shell loads it from there, whatever
that variable says. A one-attempt version of the hook fails four cases.

No new attempt starts once two minutes have passed: a restart can take
minutes on a slow machine, and post-boot waits for this hook (the plugin
check gives the hooks 360 s).

<a id="superwhisper-off"></a>

## Turning Superwhisper off retires its Hyprland integration (#2182)

Upstream's `default/hypr/dictation-backend.lua` runs
`~/.config/superwhisper/shortcuts.lua` on every Hyprland reload when the first line of
`omarchy/defaults/dictation` says `superwhisper`. The only test is that the wrapper
`omarchy-dictation-superwhisper` exists, and it always ships. That file starts the bridge
by its store path. #2180 repaired the path, but only while the app was on. So a machine
that turned `apps.superwhisper` off kept a file that starts the old, unpatched bridge.
That bridge is Hyprland's `popen` child, and the reload waited on it for good (p620,
2026-12-08).

`retire-dictation-bridge.sh` runs before `writeBoundary` on a nixarchy machine whose Superwhisper
is off and that has no `superwhisper` of its own. Its own means on PATH, in a session
profile, or on `home.sessionPath`: activation's PATH carries none of those, so the script
looks there itself. The script:

- moves `shortcuts.lua` to `shortcuts.lua.nixarchy-off` if the loader would run it, that
  is, when it is a regular file and the selection says `superwhisper` or is missing;
- ends a bridge whose parent is Hyprland, by #2180's identity rule.

The loader skips a missing integration file, so that is the whole fix.

**The selection is deliberately left alone.** A `superwhisper` selection while the app is
not installed is #1613's "ready to choose". The first-run notice and the Setup menu rely
on it, and `checks.coexistence` asserts that nixarchy does not rewrite it on a default
machine. An earlier draft of this fix emptied the selection, which is upstream's "no
backend". It passed its own check, and `coexistence` caught it in CI.
`nixarchyDictationSelection` (unfree off -> `voxtype`) is unchanged.

The loader itself is not patched. A patch would have to be carried at every Omarchy bump,
and it could not free a bridge Hyprland is already waiting on.

A symlinked `shortcuts.lua` belongs to the user and is never moved. A reload with
`superwhisper` selected can still start the bridge it names, and that setup is the user's
to change. Standalone Home Manager has no app selection and gets no activation.
The script's name must not contain `superwhisper`. `cache-budget.sh` refuses any closure
path matching `-superwhisper(-|$)`, which is how the public cache stays free of the
proprietary app, and `superwhisper-off.sh` tripped it.

`checks.superwhisper-off` runs the script against a copy of bash named `Hyprland` that
waits on a fake bridge. The `superwhisperOff` options case holds the gate and the DAG edge.

## file-chooser-2205

Set the chooser during Home Manager activation, immediately after seeding.
By the time post-boot hooks run, `autostart.lua` has started the shell and
the portal may already have read its preferences. The state file records the
last value activation wrote so a later switch can change or restore it.
A different user value or a symlink belongs to its owner. Leave both alone.
Screen sharing reads `default=hyprland;gtk` from the same file, so replace
only the exact `org.freedesktop.impl.portal.FileChooser` entry.

<a id="a-laptop-profiles-tlp-default-does-not-turn-off-po"></a>

## A laptop profile's TLP default does not turn off power-profiles-daemon (#2253)

`services.power-profiles-daemon.enable` defaults to the opposite of
`services.tlp.enable`, because NixOS asserts the two are never both on. The
nixos-hardware laptop profile (`common/pc/laptop`) defaults TLP to the opposite
of ppd, at the same `mkDefault`. Each default read the other's value, so a
laptop importing both failed with `infinite recursion encountered` (#2253).

nixarchy now reads TLP's value only when `options.services.tlp.enable.highestPrio`
is below 1000, meaning somebody set it above `mkDefault`. The priority comes from
the definitions alone, so the profile's expression is never forced, and the
cycle cannot form. With the profile alone, ppd stays on and TLP comes out off:
Omarchy's power menu drives ppd, so a profile default should not switch it off
unasked. With `services.tlp.enable = true`, ppd is off and TLP on.

| configuration | before | after |
|---|---|---|
| reference + `common-pc-laptop` | `infinite recursion encountered` | ppd on, TLP off |
| plus `services.tlp.enable = true` | ppd off, TLP on | ppd off, TLP on |
| plus `services.power-profiles-daemon.enable = false` | ppd off, TLP on | ppd off, TLP on |
| no laptop profile, `services.tlp.enable = lib.mkDefault true` | ppd off, TLP on | ppd on, TLP on: NixOS's conflict assertion fails |

Either explicit override already broke the cycle before the change. The last
row is the trade-off, accepted by the owner on 2026-12-14: a `mkDefault` is no
longer read as the user's choice of TLP, because the profile's own `mkDefault`
cannot be told apart from it without the recursion. No nixos-hardware profile
writes `mkDefault true` itself, so this reaches a user's own configuration or a
third-party module. The fix is plain `services.tlp.enable = true`.

Beside the profile, a user's `lib.mkDefault true` is a `conflicting definition
values` error between the two `mkDefault`s. That comes from nixarchy's preference
for ppd: without nixarchy, ppd is off, the profile computes `true` and the two
merge. Write `true` there too. `checks.coexistence` (three `nixos-hardware-laptop*`
fixtures and `tlp-mkdefault`) and `checks.stable-eval` hold this.
