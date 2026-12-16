# modules/: working rules in full, and incidents

Moved verbatim from `modules/AGENTS.md` (#2302); the rules are in that register.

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
