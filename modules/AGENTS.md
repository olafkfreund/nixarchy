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

- An option added without a `checks.options` assertion in both states is not
  finished.
- `writeShellApplication` prepends `runtimeInputs` to the caller's PATH: a
  declared command beats a PATH stub, and an undeclared one depends on the
  caller's installed tools, which no build catches.
- `lib.mkIf false` does not hide a definition from the option tree. Guard an
  option that one channel lacks on its NAME, through the `options` argument,
  and never write the renamed-away name (`checks.stable-eval`,
  `checks.config-warnings`).
- Something that must run with nobody logged in is a system service with `User=`,
  not a user unit with lingering, which outlives its option (#2467).
- The theme engine's GTK 3 overrides need `adw-gtk3`, installed only while the
  engine and GTK target are on (`checks.theme-gnome-gtk`).
- A `# Why:` pointer leads to the reasoning in `docs/internals/modules/`: follow
  it, and if you change the decision, change the entry with it.

These points in full: [working here](../docs/internals/modules/lessons.md#working-here).

## `modules/nixos.nix`

The system: session, greeter, graphics, services, the option surface.
Package dependencies come from the consumer's `pkgs` through
`lib.overlayPkgs`, never `inputs.self.packages` (#2252). Upstream's `/etc`
settings are set through NixOS options at `mkDefault`, the sysctls at
`mkOverride 1250` (#1615). Never add the `docker` group: Docker is rootless
(#617). A unit you add gets `/run/current-system/sw` on PATH where its scripts
need it, and a changed module import depth changes list order, and so
`system-path` (#1176).
[Reasoning](../docs/internals/modules/nixos.md).

## `modules/home.nix`

The seed, plugins and per-user state. Never write `shell.json` while the shell
runs: go through its own writer or IPC (#847). Declare plugins, leave
enablement to the user; nixarchy's defaults are turned on once (#766), and lose
every collision with the user's packages (#809). Work that needs a fresh
session goes in `post-boot.d`, not a user unit (#1342). Activation reconciles
plugin links and does not relink them (#710). A module that turns per-file
links into a directory link breaks upgraded homes without a removal step.
[Reasoning](../docs/internals/modules/home.md).

## `modules/apps.nix`

The app catalogue, the selection model (`nixarchy-apply`), the menu rows and
the picker. Apply's functions propagate every fallible command with
`|| return 1`, because calling them in a condition disables `errexit`. Guard
any name-to-account lookup against all-digit names (#2219). Seeded files are
the user's and are never overwritten. Stage what apply writes, where it wrote
it (#720). Menu overrides go in the defaults tree, never the user's extension
file (#210), and translations are merged into the tree (#2260).
`--confirm-within` (#2513): only `nixarchy-confirm.service` writes its state or
changes the system, and until `confirmed` the old system is the one that boots.
[Reasoning](../docs/internals/modules/apps.md).

## The rebuild asks through polkit

`nixarchy-apply` and `omarchy-update` elevate with the setuid `pkexec`
(#765). The rule is `AUTH_ADMIN_KEEP`, never `YES`. `--detach` runs the
`nixarchy-rebuild` user unit without `--collect` and with no cancel verb, and
the panel never switches without a button press.
[Reasoning](../docs/internals/modules/lessons.md#the-rebuild-asks-through-polkit).

## Declaring an upstream user unit gives it a PATH

Adding a setting to a unit you do not own writes a drop-in with a minimal PATH
that replaces the manager's. Set `enableDefaultPath = false` with it unless the
unit needs that PATH.
[Story](../docs/internals/modules/lessons.md#declaring-an-upstream-user-unit-gives-it-a-path).

## Two tmpfiles.d files naming one path: the first file wins

A nixarchy tmpfiles entry that has to beat upstream's sorts first
(`09-nixarchy-…`) and needs a check, because the loss is silent (#1549,
`checks.microvm-tmpfiles-order`).
[Story](../docs/internals/modules/lessons.md#two-tmpfilesd-files-naming-one-path-the-first-file-wins).

## The dock repair is checked against the running shell (#2068)

The shell rewrites `shell.json` from memory, so `dock-pins` writes, restarts
the shell, then checks both the file and the shell's own copy, at most three
times (`checks.dock-pins`).
[Story](../docs/internals/modules/lessons.md#dock-pins-2068).

## Turning Superwhisper off retires its Hyprland integration (#2182)

Activation moves a runnable `shortcuts.lua` aside and ends the bridge. It
leaves the `superwhisper` selection alone (#1613), never moves a symlink, and
the script's name must not contain `superwhisper` (`cache-budget.sh`).
[Story](../docs/internals/modules/lessons.md#superwhisper-off).

## file-chooser-2205

Set the portal's chooser at activation, after seeding and before the shell
starts. Change only a value activation wrote; a user's value or symlink is
theirs, and only the `FileChooser` entry is replaced.
[Story](../docs/internals/modules/lessons.md#file-chooser-2205).

## A laptop profile's TLP default does not turn off power-profiles-daemon (#2253)

Read TLP's value only when its definition priority is below 1000, or the two
`mkDefault`s recurse. A user turns TLP on with a plain
`services.tlp.enable = true` (`checks.coexistence`, `checks.stable-eval`).
[Story](../docs/internals/modules/lessons.md#a-laptop-profiles-tlp-default-does-not-turn-off-po).

## Search a large file without `lib.hasInfix` (#2281)

It is a regex, and CI's Determinate Nix overflows its stack on a file of about
100 KB where upstream Nix does not, so local checks stay green. Use
`lib.replaceStrings [ x ] [ "" ] text != text`.
