# tests: Plugins, boxes and MicroVMs

Moved verbatim from `tests/AGENTS.md` (#2302), which indexes these sections.

## The plugin shadow check: a state no VM can reach, and a limit it admits

`checks.doctor-plugins` fakes six homes because the state it is about cannot be
produced by any machine here: it needs a user who cloned a plugin by hand
*before* nixarchy shipped one at that id. No installer makes that, and no VM has
ever done it. Faking `$XDG_CONFIG_HOME` is the only layer that reaches it.

The fixture that matters is **`newer`**. A clone ahead of what we ship is
somebody working, not a fault -- one sat 28 commits ahead on a maintainer's own
machine -- and a rule that moved it aside would have destroyed it. The check
asserts doctor does **not** offer a fix there, and that assertion has been seen
failing: breaking the branch produces

    FAIL: newer: offered to move aside a clone that is AHEAD of ours

**What it compares, and cannot:** versions from `manifest.json`, not commits.
There is no commit to compare -- the module holds a store path and the revision
lives in the flake lock. So two diverged branches at the same version read as
"same version", and doctor says that rather than "identical". Version equality
is not content equality and the wording never claims it is.

**What no check here reaches:** nothing runs doctor automatically. A shadowed
plugin is found when somebody asks, not when it happens. That is an improvement
on a journal line nobody reads and it is not the same as being told.

## The stub-only detach: `run --detach` never runs a real unit on a PR

`checks.microvm-template` proves `nixarchy vm run --detach` against **stub**
`systemd-run` and `dtach` (exported bash functions, because
`writeShellApplication` puts its runtimeInputs first on PATH, and a stub file
is never reached). The stubs run the launch for real, so the lock hand-off
and the timeout are real. But a real `systemd --user` unit, a real dtach
socket and a real guest behind them are not: a sandboxed derivation has no
user manager.

`microvm-boot` boots a declared machine as root. The standalone
`tests/microvm-agent-forwarding-live.sh` exercises the operator CLI's own
attached and detached launches. Run it on an **idle** x86_64 Linux host with
a working user systemd manager and session bus, unprivileged user namespaces,
space for two concurrent shell guests under `/mnt/data/vmtest`, and the
candidate outputs already built and GC-rooted. The host needs dtach, jq,
store-backed Python 3, util-linux, GnuPG and OpenSSH on PATH. Both variants
require permission to open `/dev/vhost-vsock` and to bind an AF_VSOCK listener.
KVM also requires usable `/dev/kvm`. TCG still needs host vsock.

```bash
bash tests/microvm-agent-forwarding-live.sh kvm "$cli_output" "$microvm_shell_output"
bash tests/microvm-agent-forwarding-live.sh tcg "$cli_output" "$microvm_shell_tcg_output"
```

Pass the output directories of `nixarchy-vm`, `microvm-shell` and
`microvm-shell-tcg` from the same candidate. The harness intercepts the
build/out-link request to select the supplied real runner. On a KVM host the
TCG invocation deliberately substitutes TCG for the normal KVM selection.
Serial autologin as dev and a fresh workspace response witness guest startup.
The harness generates both signing keys and uses separate counted responders
for the simultaneous guests. A test-only shutdown wrapper holds the real
guest up while the test checks stream closure and both listings.

Record the host, kernel, candidate revision, runner variant and exit status
for each invocation separately. Exit 77 leaves that variant outstanding.
For the red/green evidence, repeat the concurrent-guest case on an isolated
test candidate with the host peer-CID check removed, capture its failing
assertion, then restore the guard and rerun. The shell runners do not contain
the AI Mirror desktop listener or the agent template's egress policy.
Their port-7000 and controlled SSH-destination probes require those respective
templates. A passing shell run cannot supply that evidence.

`tests/microvm-clone-home-live.sh` boots the `nixarchy-clone` template on a
fixture home copied by the production CLI (#2369). It has the forwarding
script's host needs plus socat and a free `/home/fixture` alias, and must not
run where `/etc/profiles/per-user/clonefixture` exists. Agents never run it:
the owner runs it, or approves the run at that time.

```bash
check=.#checks.x86_64-linux.microvm-clone-home
bash tests/microvm-clone-home-live.sh kvm "$cli_output" \
  "$(nix build --no-link --print-out-paths "$check.liveRunner")" \
  "$(nix build --no-link --print-out-paths "$check.desktopRunner")" \
  "$(nix build --no-link --print-out-paths "$check.fixtureProfile")"
```

It prints one `PASS` or `FAIL` line per case and exits non-zero on any
failure; exit 77 means KVM or host vsock is unavailable. `liveRunner` adds an
execve audit rule and a unit that reports the clone units' states, so the
script can show the token reached no argv and every dev entry point started.

For #2029, use the same host and prebuilt outputs, with Git on PATH.

```bash
bash tests/microvm-commands-live.sh kvm "$cli_output" "$microvm_shell_output"
bash tests/microvm-commands-live.sh tcg "$cli_output" "$microvm_shell_tcg_output"
```

The two detached shell guests have separate temporary worktrees and secrets.
The harness checks literal argv, binary streams, exit records, concurrent
commands with synthetic SSH forwarding, one vsock device per guest, and
host-copy preservation under a read-only overlay. It presents the other
guest's key, the forwarding credential and the pre-restart key to a command
endpoint. Each must return a pre-dispatch transport result. The replacement
must remain ready after its serial login ends with forwarding disabled.
Record each variant separately, including exit 77 for missing hardware.

Use the packaged lifecycle fixture in `checks.microvm-template` for the
stalled one-second deadline (0.9–2 seconds including CLI startup), replacement
during a pinned wait and disconnect after dispatch with an unknown result.
The exporter swap has its own barrier in `checks.microvm-work-slots`.

`microvm-dev-twin-boot` covers the declared guest and two disposable
launches with the actual packaged CLI: `included` takes the non-shared path,
`project-twin` the portable exclusion and the share. Each launch is a full
TCG boot of about 12 minutes, and a third one overran the nightly's
50-minute step (#2356). Its included control proves the
excluded module would have been activated. It checks the guest system
closure separately from the read-only shared store and exercises a
project share without its host credential grant.
Agent-template egress, forced CID reuse and GPG forwarding are outside this
shell command harness.

## A verb check is not an arity check

`checks.menu-verbs` proves that every verb a menu row runs is one its CLI
accepts. It never proved that the call could succeed. The Sandbox group
shipped five rows (`nixarchy-vm create`, `run`, `stop`, `rm`, `list`), and the
first four needed a VM name that no row passed. They printed usage and exited 1
for everyone, with the check green throughout (#781). They were only noticed
while planning the panel that replaced them (#766 PR E). A row that needs an
argument the menu cannot supply is not a menu row at all. Before adding one,
run its exact action string once by hand. The MicroVMs contract scan has the
same limit: it checks the verbs `Model.js` runs, not the arguments it passes.

## Default plugins are tested with stand-ins, never the real four

nixarchy's default plugins (#766) are exercised through the internal
`programs.nixarchy.defaultPluginSet`:

- `options` fills it with two fixture manifests built in the check itself;
- `plugin` fills its `defaults` node with the omteleprompt pin it already
  fetches.

Neither uses nixarchy-pkg, -podman, -distrobox or -microvm. Those arrive as
flake inputs that move with every pin bump, so a test built on them would
change for reasons unrelated to what it tests, and the mechanism would be
untestable until the first of them landed. What the stand-ins cannot show is
that a real plugin's panel opens. That belongs to the PR that adds each
plugin, and the build asserts each default's manifest id.

**Adding an UNGATED default means teaching two all-defaults-off fixtures**, and
they are in different files:

- `noDefaultsHome` (`tests/options.nix`), so `defaultPluginsNoHookWhenEmpty` can
  assert "nothing resolved, no hook";
- the `machine` node's `defaultPlugins` block (`tests/plugin.nix`), so the
  machine really has an **empty plugin directory** — several assertions there
  depend on it, including that the Remove Plugin row hides itself.

Miss the first and `checks.options` fails on that assertion's *off* half. Miss
the second and `checks.plugin` fails with `the Remove Plugin row still shows
itself with no plugins installed`. Neither message names your plugin or your own
new assertion, so both read as unrelated regressions — #765 PR 5 hit them in
that order, the second only in CI because `checks.plugin` is a booted VM. They
are §4's hand-maintained list failing closed rather than open, which is the
right direction, but only for somebody who knows where to look.

A **gated** default (podman, distrobox, devenv) does not hit either, because it
resolves to nothing on those nodes anyway. That is why the lists are shorter
than the default set, and why the trap only springs on an ungated one.

And when proving such an assertion can fail, **delete the entry rather than
renaming it.** A plugin is installed under its manifest's `id`, not its
attribute name, so a rename leaves it installed and turns a *different* check
red. Read the assertion's own value in the log (`rebuildIsADefault: on= off=`),
never the exit status alone.

One exception, about a plugin's *tools* rather than the plugin: the
`defaults` node turns the real herdr default back on (#771). What it proves is
that the `herdr` binary the entry brings is on the session's PATH and the
widget's backend reaches it, and a stand-in herdr would prove only that a
stand-in is there. It asserts the backend's answer (`"ok":true`), never the
widget's rendering, so a pin bump that changes the widget does not move it.

The `defaults` node boots only after `machine` shuts down. Two VMs up at once
is a load the runners were never measured for (AGENTS.md §6).

## The box checks moved onto a plugin, and three things went with them

#801 retired `nixarchy box`. The two box checks were retargeted rather than
deleted, but what they now exercise is not what they exercised before, and the
difference is worth stating rather than discovering.

**They MIRROR a pinned rev; they do not run it.** `box-boot` builds the argv
`Model.js`'s `createArgv()` builds -- `env DBX_CONTAINER_MANAGER=podman
distrobox create --yes --name <name> --image <image>`, with the image read out
of the generated INI the way the panel reads it. The panel is a flake input
pinned by rev, and a bump that changes `createArgv` will not move this check.
The mirror can rot silently; that is the trade.

The first attempt at this retarget ran `distrobox-assemble` against the same
INI and called it "the panel's create path". It is not one, and the error is
worth keeping because it survived a spec, a plan, five commits and a review of
my own: the panel parses that INI **in JavaScript and never hands it to
assemble**, because assemble writes each `key=value` into a file it sources as
shell. Reading the dependency's source is what caught it; nothing in this
repository could have. The panel opening at all is the plugin PR's
business (see the stand-ins section above), and `menu-verbs` asserts only that
the Boxes row names an installed plugin id.

**The cheap static half is gone.** `box-template` used to grep the built
`nixarchy-box` for a literal store path to distrobox, which is the rule
`modules/services/boxes.nix`'s header states (nixpkgs#478154): reached any way
other than by bare name, distrobox bakes a generation-specific entrypoint into
every container it creates, and garbage collection can delete that path from
under a running box. A QML panel has no generated script to grep, so that
assertion has no equivalent -- it was not moved, it was lost. What remains is
`box-boot` observing the recorded mount on a real container, which is the
stronger measurement and the one that needs `/dev/kvm`. A regression a grep
would have caught on every pull request now waits for a VM.

**Nothing asserts the retired verb still answers.** `modules/apps.nix` keeps a
`box)` case that prints a pointer at the panel. Delete that row and `nixarchy
box` falls through to `exec omarchy "$@"`, which answers a command this
project shipped with *"Unknown Omarchy command: omarchy box"* -- the #538
failure, in reverse. No check covers it. It is one `case` row, so the cheapest
honest guard would be a grep over the built dispatcher, and this paragraph is
here rather than that check because nobody has written it.

One more, adjacent and worse, found while retargeting: **`tests/demo/`'s
scenes are `packages`, not `checks`, and no workflow builds any of them.** The
`boxes` scene drove `nixarchy box` and would have gone on producing a
published GIF of a command that errors, silently, with `main` green. Anything
in there that names a command is unguarded by construction.

**`send_key` drops a key name QEMU does not know, silently** (#1223). The
driver maps a *character* (`"?"` becomes `shift-0x35`) but passes a *name* to
`sendkey` as is, and QEMU ignores names it has no code for: no error, nothing
typed. `send_key("question")` never opened the key sheet, in the `pkg`
scene or in the `services` scene copied from it, and `services` still passed
its gate twice, on transitions earned by a toast fading and the panel closing.
Send the character, and look at the verify frames of any gate that passes at
its floor. A diversity count proves the screen changed, not what changed it.

## Nothing here can watch a compositor die, or a window open on your desktop

The `hyprland` microvm template (#821) has two properties no check in this
repository can reach, and both are named here rather than closed on paper,
which is what §3 asks for.

**A dead compositor.** Hyprland runs as a *user* service in that guest, so it
never appears on the system console a VM check reads. Its unit has
`Restart=no`, `enable_stdout_logs = true` and a note telling the reader to run
`journalctl --user -u hyprland` -- all asserted by evaluation, so the
mechanism that makes a failure discoverable is guarded. Not the unit state:
since #1510 it runs under start-hyprland, which exits 0 when Hyprland fails,
so the unit reads `inactive (dead)`, never `failed`. **Whether a killed
compositor is actually noticed by a person is not.** Two `runNixOSTest`
attempts to kill it and look wedged: the driver reported the test running with
no qemu process at all and a log untouched for 26 minutes -- CLAUDE.md §6's
"a wedged `nix build` looks exactly like a working one", exactly. The harness
was what failed, not the template.

**A window on the host.** The template opens nothing on the desktop of whoever
runs it because it never enables `microvm.graphics`: microvm.nix's default
`graphics.enable = false` makes the runner pass `-nographic`, and the GPU is a
plain `-device virtio-gpu-pci` added through `qemu.extraArgs`, with no host
display or GL behind it. No check here has a desktop to look at; what is
checked is the runner's command line (`-nographic`, no `-display`).

It used to be `graphics.backend = "headless"` (`-display egl-headless -device
virtio-gpu-gl`). That runs with no display too, but on p620 (radeonsi, Mesa
26.2.4) qemu segfaulted in `eglTerminate` on every exit and each crash raised a
desktop notification (#1506). Do not move back to it to get host GL without
measuring an exit first: `coredumpctl list | grep qemu` after a `vm stop`.

## hyprland-ai-mirror: the scripts are checked, the round trip is not (#1508)

`checks.microvm-ai-mirror` runs the template's own CID script, chosen once
and then stable. It refuses a symlinked, non-numeric or wrapping `vsock-cid`:
2^64+3 wraps to 3 under `$((…))`, which is why there is a length guard. It
runs the autoconfirm unit's own `script` against a fixture `state.json` and a
stub that logs only `confirm`. And it reads the wiring as values, including
that `microvm.vsock.cid` is null, so a fixed CID cannot come back unnoticed.

**What nothing here runs:** an MCP call over vsock into a booted guest, or two
guests at once. The guest is the `hyprland` one, which wedges `runNixOSTest`
(the section above). Both were measured by hand on p620 for #1508, and the
transcript is in its PR.

**`microvm.extraArgsScript` is how a per-VM value reaches qemu.** The runner
is one closure per template, so anything compiled into it (a vsock CID, a
forwarded port) is shared by every VM of that template. `microvm-run` runs the
script from the VM's own directory, `$dir` for `nixarchy vm` and
`/var/lib/microvms/<name>` for a declared machine, and appends its stdout to
qemu's arguments under `set -eou pipefail`, so a refusal stops qemu. A file
there, beside `share/` and not in it, is per-VM and out of the guest's reach.
The device suffix is microvm.nix's `devType`, and it is `pci` for every guest
here: `requirePci` is true when the VM has shares, and `guest.nix` always 9p-shares
the store and `share/`. It is not `graphics.enable` that forces it: #1506 turned
that off and `vhost-vsock-pci` was re-measured working. Only a guest with no
shares and no graphics on the `microvm` machine needs `vhost-vsock-device`.

## omarchy-app-template: the Nix in a markdown file is read from the patch (#1406)

`checks.omarchy-app-template` builds the omarchy-app skill's `templates.md` as
a project called `tally`, so a typo in `pkgs/omarchy/1406-omarchy-app-nix.patch`
fails a pull request rather than the first agent that follows the skill.
`tests/omarchy-app-template.py` is its extractor, not a check: it is run by the
`.nix` beside it, which is why `test-registration` (which counts `*.nix`) does
not list it.

`package.nix` cannot be `import`ed from the built skill without
import-from-derivation, so the Nix text that is built comes from the patch's
added lines (`builtins.toFile`), and the shipped copy is `cmp`ed against it at
build time. The two cannot drift. Two breaks proved it: a template with
`wrapQtAppsHook` removed fails inside nixpkgs' own qt hook, and one that
installs the `.desktop` file elsewhere fails the `grep` on
`share/applications/tally.desktop`. It does not run the template's tests, the
`bin/` scripts, or evaluate the template `flake.nix`.
