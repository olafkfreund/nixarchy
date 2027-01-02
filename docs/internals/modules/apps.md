# modules/apps.nix: the reasoning

Moved verbatim from `modules/AGENTS.md` (#2302); the rules are in that register.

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

  programs.nixarchy.services.<name>   nixarchy bundles several options here,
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
files. They share nothing -- different runtime, different catalog (coding
models from a 12 GB card up, against Ollama's 8 GB cards), and an option under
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
docs/internals/tests/menu.md#menu-translations.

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

<a id="an-apply-that-undoes-itself-2513"></a>

### An apply that undoes itself (#2513)

`pkgs/nixarchy-confirm.sh`, `modules/confirm.nix`. What is easy to break:

- **One writer.** Only `nixarchy-confirm.service` writes the state and changes the system. The commands leave a request and wait. Two writers can disagree
  after a crash, and nobody owns what is between them.
- **`test`, not `switch`.** The boot entry and the profile stay on the old system until the confirmation, so a power cut needs no code to go back.
  `preparing` writes the old entry first, as the newest generation: the profile does not prove what boots, and the loader keeps entries
  for the newest generations only.
- **Each `switch-to-configuration` is a unit of its own.** A hang ends with its children, and with the lock on
  `/run/nixos/switch-to-configuration.lock`, which the next one does not wait for.
- **`ExecStopPost` has the stop limit of its unit.** This repository sets 5 seconds for all, which cuts an undo off. Hence `TimeoutStopSec=2h`.
- **Status 4 of a switch is not news by itself.** A switch starts a unit that had failed before again, and counts it when it fails again. Only units that fail now and
  did not before undo a change.
- **The service has no default dependencies.** systemd puts a stop before a start of what the unit is ordered after. So while the service stops, `basic.target`
  cannot start, and the switch in its `ExecStopPost` starts every active target and waits. That hung until its limit.
- **The link proves little.** Units stop before `/run/current-system` moves, and PID 1 goes on with a stop after the one who asked is dead. So an undo runs also
  when the link is right, counts only when that activation ran to its end (status 0 or 4), waits for PID 1's jobs, and starts what ran before.
- **The pre-switch check is the incoming system's.** It refuses only while the service is there, so a state left behind never stands in the way of a repair.
- **An open ssh connection proves nothing** about new ones: the firewall lets established connections through.
