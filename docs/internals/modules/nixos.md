# modules/nixos.nix: the reasoning

Moved verbatim from `modules/AGENTS.md` (#2302); the rules are in that register.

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

<a id="nothing-may-take-over-the-sessions-unit"></a>

### Nothing may take over the session's unit

omarchy-hyprland.service is Type=notify with NotifyAccess=all, and what the
desktop starts inherits NOTIFY_SOCKET. podman uses it to make conmon the
unit's main process, so stopping a container started from the bar ended the
session (#2474). The drop-in's ExecStartPost runs after READY=1 and sends
NOTIFYACCESS=exec, which lasts until the unit stops; uwsm sent the same. NotifyAccess=main would
time the login out: READY=1 comes from Hyprland, a child of start-hyprland.
It does not cover a container that an exec-once line starts before the
compositor is ready: that claim lands first, and nothing gives the unit back.
Drop the line when a pin carries omacom/omarchy#23492, which adds it to
Omarchy's own unit.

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
and per-user package sets. Global `nixpkgs.overlays` remains consumer-owned,
with one exception: gnome-keyring (below).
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

<a id="the-one-global-overlay-gnome-keyring-2319"></a>

### The one global overlay: gnome-keyring (#2319)

gnome-keyring 50.0 aborts when a caller it has no client entry for reads a
property: `gkd_secret_service_get_pkcs11_session` returns NULL with no error,
and GIO asserts. The daemon makes the entry from an idle its D-Bus filter
schedules, and drops it on any `NameOwnerChanged` signal saying the caller
left the bus (an empty new owner), from any sender. So a client that
broadcasts its own departure and then reads `Locked` kills the user's keyring,
and `checks.greetd` hit the same assertion in CI (#2171, #2319).
`pkgs/gnome-keyring-property-race.patch` registers the caller on the spot.

nixpkgs' `services.gnome.gnome-keyring` has no `package` option: it names
`pkgs.gnome-keyring` directly, the D-Bus packages among them. So the
patch reaches it only through `nixpkgs.overlays`, which the owner chose over
re-wiring the module, where two units could claim `org.freedesktop.secrets`
(§14). The flake exports the patch as `overlays.gnome-keyring`; the module
applies it inside `programs.nixarchy.enable` and replaces nothing else. It
patches in `postPatch`, so a user's own patches keep their `patchFlags`
(`checks.coexistence`, `keyring-own-patch`). nixpkgs' `readOnlyPkgs` refuses
any `nixpkgs.overlays` definition, so there the module adds none and warns
unless the given `pkgs` already carries the patch; applying
`overlays.gnome-keyring` to that `pkgs` silences it. NixOS test nodes take
their `pkgs` read-only too, so `pkgsFor` applies the overlay and every VM
check boots the patched daemon. `checks.gnome-keyring-race` runs the reference
system's daemon against clients that announce their own departure and then
read `Locked`. Drop the overlay, the patch and this section when nixpkgs'
gnome-keyring carries the fix.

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

Quattro's Tailscale bridge templates (`omarchy-tailscale-bridge@` and
`omarchy-tailscale-bridge-receive@`) are the exception, and the package
installs them, not this module. A bridge is a second, userspace tailscaled
for another tailnet, so services.tailscale cannot stand in for it. They ship
with the native session's units in `lib/systemd/user`, rewritten to
/run/current-system/sw/bin, and keep upstream's `[Install]`:
`omarchy-tailscale-bridge` enables named instances. A NixOS `wantedBy` would
instead link the bare template into `default.target.wants` (#2350).

The package changes how the command enables them. `/etc/systemd/user/<unit>` is
a symlink into the store, and `systemctl --user enable` saves the resolved path
in `~/.config/systemd/user`, both as a link for the instance and in `.wants`.
The unit then loads from that build, and once the build is collected systemd
says `Unit ... not found`. `enable_units` writes only the `.wants` links, to
`/etc/systemd/user/<template>`, and `systemctl --user disable` still removes
them. `add-wants` writes the same store links as `enable` (#2350).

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

<a id="keeping-the-desktop-in-memory"></a>

### Keeping the desktop in memory (#2462)

```nix
user.slices.session.sliceConfig = {
```

When memory runs out, the kernel used to swap out the desktop itself, and it stood still for seconds. Omarchy's
settings for `session.slice` prevent that: it is never swapped out, keeps a part of the memory, and gets more CPU time.

- **`OOMPolicy=continue` belongs to it.** The shell runs in Hyprland's service, and by default systemd stops a service
  when the kernel kills one of its processes. The settings make a kill of the shell more likely, so without this they
  can end the session. Do not take one without the other.
- **12.5% and 1G together.** A group is protected only as far as the groups above it, so the desktop gets the smaller
  of the two: 512 MB on 4 GB, 1 GB on 8 GB and more. Upstream writes 1G everywhere, and its installer lowers it on
  small machines.
- **What the desktop does not claim goes to the user's other programs too**: the kernel shares out the rest of the upper
  1 GB (`memory_recursiveprot`). On 4 GB, up to 1 GB in total is so kept from the kernel. Measured there with 1G on every
  level, the stricter case: waits of at most 0.14 s, and as many programs killed as without any protection.
- **It protects only against a shortage on the whole machine**, not against a limit on `session.slice` itself.

Measured in VMs with 16 GB, memory and zram full, five rounds each:

| | without | upstream's settings | with `OOMPolicy=continue` |
|---|---|---|---|
| Longest wait, shell alive | 0.9 to 4.1 s | 0.1 to 1.0 s | 0.1 to 1.4 s |
| Desktop memory swapped out | 426 to 503 MiB | 0 | 0 |
| Kernel killed the shell | 0 of 5 | 1 of 5 | 2 of 5 |
| Session ended | 0 of 5 | 1 of 5 | 0 of 5 |

After a kill of the shell, Hyprland's longest wait was 2.5 and 15.6 s. No real machine was measured.

Upstream's oomd.conf.d also sets the global thresholds, 60% held for 10s.
`systemd.oomd.settings.OOM` carries both, and `checks.etc-sysctl` compares them
with upstream's file: they sat at upstream's older 50% over 20s until #2460.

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
