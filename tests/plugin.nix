{ inputs, pkgs }:
# Adds real third-party plugins from real git repos, the way the manual says
# to: `omarchy plugin add <url> --enable`.
#
# The plugin system is the one part of Omarchy that is deliberately imperative.
# Everything else nixarchy touches is declared in a flake and built into the
# store; plugins are cloned at runtime into ~/.config/omarchy/plugins and loaded
# by the running shell. That is upstream's design, and the nixarchy-specific
# question is whether it survives contact with a system whose config directory
# is usually made of read-only store symlinks. The seed writes that tree with
# `cp -rn --no-preserve=mode`, so it is a real writable directory -- and if that
# ever changed, `plugin add` would die on its first mkdir.
#
# The repos are upstream's own, pinned by hash, and cloned over file:// because
# a NixOS test machine has no network. file:// is a real entry in
# omarchy-git-url-check's allowlist rather than a special case bolted on here,
# and every step after the clone -- validate, the id-collision check, the rescan
# IPC, enable -- is identical to what an https URL reaches. What file:// cannot
# prove is that the scheme itself is accepted, so the https URLs are checked
# against omarchy-git-url-check directly below: that is the only code in the
# whole path that reads a scheme at all.
let
  # Two plugins rather than one, because a single sample cannot tell "plugins
  # work" from "this plugin works". Both are bar-widgets, which is what third
  # parties actually publish, and they differ in the ways the registry cares
  # about: id shape (reverse-DNS against a short dotted name) and default
  # section (center against right).
  plugins = [
    {
      id = "io.github.seyhunakyurek.omteleprompt";
      name = "omteleprompt";
      url = "https://github.com/seyhunak/omteleprompt.git";
      src = pkgs.fetchgit {
        url = "https://github.com/seyhunak/omteleprompt.git";
        rev = "9a35865220a0c9d65132329e446a84c466545110";
        hash = "sha256-KJM/AC1DnPwob40lo39Rlk9qkyKTI++bss1wPIcGsTs=";
      };
    }
    {
      id = "remco.bar-toggle";
      name = "bar-toggle";
      url = "https://github.com/r3mcos3/omarchy-bar-toggle.git";
      src = pkgs.fetchgit {
        url = "https://github.com/r3mcos3/omarchy-bar-toggle.git";
        rev = "586750d0fa902b8774d1559fff954da540742a1e";
        hash = "sha256-K45Qwgdf+K943nPHxrgS0IE9slsno9uZjIkr3XnfVBM=";
      };
    }
  ];

  # fetchgit hands over a plain directory with no .git, so the history is
  # rebuilt in the VM -- each plugin's own files, unmodified, at one commit.
  makeRepos = pkgs.lib.concatMapStringsSep "\n" (p: ''
    if [ ! -d /srv/${p.name}/.git ]; then
      mkdir -p /srv/${p.name}
      cp -r --no-preserve=mode,ownership ${p.src}/. /srv/${p.name}/
      cd /srv/${p.name}
      export HOME=/root
      ${pkgs.git}/bin/git init -q -b main
      ${pkgs.git}/bin/git -c user.email=t@t -c user.name=t add -A
      ${pkgs.git}/bin/git -c user.email=t@t -c user.name=t commit -q -m ${p.name}
    fi
    chmod -R a+rX /srv/${p.name}
  '') plugins;

  pluginJSON = builtins.toJSON (map (p: { inherit (p) id name url; }) plugins);

  # The same upstream repo the imperative flow clones, handed to the module as
  # a path instead. Deliberately the *other* plugin from the one added first,
  # so the two never race for the same id.
  declarative = (builtins.elemAt plugins 1).src;

  # A panel-kind default (#770), to hold upstream's setEnabled to what the
  # hook relies on: a panel ignores the `right` placement and lands in
  # plugins[]. A valid manifest is all it needs; the panel never opens.
  # #1610: check 5's normalised result for the v4.0.6 seed.
  inherit (inputs.self.checks.${pkgs.stdenv.hostPlatform.system}.user-migrations) expectedA;

  panelFixture = pkgs.runCommand "nixarchy-panel-fixture" { } ''
    mkdir -p $out
    echo 'import QtQuick' > $out/Panel.qml
    echo '{"schemaVersion":1,"id":"nixarchy.panelfixture","name":"panel fixture","version":"0.0.0","kinds":["panel"],"entryPoints":{"panel":"Panel.qml"}}' > $out/manifest.json
  '';
in
pkgs.testers.runNixOSTest rec {
  name = "nixarchy-plugin";

  # `defaults` is `machine` plus one default plugin (#766), booted only after
  # `machine` is shut down, so the two never compete for the runner.
  nodes.defaults = {
    imports = [ nodes.machine ];
    # The real herdr default (#771), back on over `machine`'s opt-out: its
    # probe needs the herdr binary the entry brings, not a stand-in.
    home-manager.users.omarchy.programs.nixarchy.defaultPlugins.herdr = pkgs.lib.mkForce true;
    home-manager.users.omarchy.programs.nixarchy.defaultPluginSet = {
      teleprompt = {
        inherit (builtins.elemAt plugins 0) id src;
        renamedFrom = "nixarchy.oldtele";
      };
      panel = {
        id = "nixarchy.panelfixture";
        src = panelFixture;
        renamedFrom = "nixarchy.oldpanel";
      };
    };
  };

  nodes.machine = {
    imports = [
      inputs.self.nixosModules.nixarchy
      inputs.home-manager.nixosModules.home-manager
    ];

    programs.nixarchy = {
      enable = true;
      flake = "/etc/nixos";
      displayManager = false;
    };

    # Quattro 1381fa0 forks 23 agent-usage collectors at once at login (#14040);
    # with the shell that is more than the default 1024 MB guest holds (#1447).
    virtualisation.memorySize = 2048;

    # inotifywait: the #710 assertion below watches the plugins directory for
    # the events the shell reloads on.
    environment.systemPackages = [ pkgs.inotify-tools ];

    boot.plymouth.enable = pkgs.lib.mkForce false;
    environment.sessionVariables.WLR_RENDERER_ALLOW_SOFTWARE = "1";

    services.getty.autologinUser = "omarchy";

    users.users.omarchy = {
      isNormalUser = true;
      extraGroups = [
        "wheel"
        "video"
        "input"
      ];
      password = "omarchy";
    };
    security.sudo.wheelNeedsPassword = false;

    system.activationScripts.testFlakeDir = ''
      mkdir -p /etc/nixos
      chmod 0777 /etc/nixos
    '';

    system.activationScripts.pluginRepos = makeRepos;

    home-manager = {
      useGlobalPkgs = true;
      useUserPackages = true;
      sharedModules = [ inputs.self.homeManagerModules.nixarchy ];
      users.omarchy = {
        programs.nixarchy.enable = true;
        home.stateVersion = "25.05";

        # Nixi off, and this is the one machine in the repo where that is
        # right. Nixi ships enabled on every nixarchy desktop and it IS a bar
        # widget, so it installs a plugin folder -- which makes "no plugins
        # installed" unreachable, and the negative half of this file's guard
        # is exactly that state: after `plugin remove` takes the test's own
        # plugins away, the Remove Plugin row must hide itself again.
        #
        # Turning it off here is not hiding the interaction, it is naming the
        # precondition. This file tests the plugin SYSTEM, and an empty
        # plugin directory is a state it has to be able to reach; a machine
        # that always has one plugin cannot tell "the row hides when empty"
        # from "the row never hides".
        #
        # It found this itself: the assertion below failed the moment nixi
        # was defaulted on, which is the guard working rather than a
        # regression. tests/options.nix covers the other direction -- that
        # nixi installed leaves the row visible.
        services.nixi.enable = false;
        programs.nixarchy = {
          # Same reasoning, for #766's default set: nixarchy.pkg is on wherever
          # nixarchy is, so the empty plugin directory needs it off here too.
          # The `defaults` node below adds its own stand-in on top of this.
          defaultPlugins = {
            pkg = false;
            gitlab = false;
            github = false;
            herdr = false;
            microvm = false;
            distrobox = false;
            ai-mirror = false;
            # Ungated (#765 PR 5): on every nixarchy machine, so an empty
            # plugin directory needs it off here like nixarchy.pkg.
            rebuild = false;
            # Ungated too (#913): the Plugin Browser is on wherever nixarchy is.
            plugin-browser = false;
            # Ungated too (#912), for the same reason.
            flatsnap = false;
            # The runtime theme plugin is also a default; this fixture must
            # reach a genuinely empty plugin directory for its negative test.
            omatheme = false;
            # On by default too (#1052).
            menu = false;
            # And Hyprforge (#1059).
            hyprforge = false;
            # And Gliff-Manager (#1238).
            gliff-manager = false;
          };

          # The declarative half. Same plugin the imperative flow adds below,
          # so the two paths can be compared directly -- except this one is
          # never cloned, never touched by `plugin add`, and is a read-only
          # store symlink rather than a git checkout.
          plugins.bar-toggle.src = declarative;
        };
      };
    };
  };

  testScript = ''
    import json
    import re

    PLUGINS = json.loads(r"""${pluginJSON}""")

    machine.wait_for_unit("multi-user.target")
    # systemd-logind starts user@1000.service asynchronously once the session
    # opens, so there is a window where the unit is inactive with no job queued
    # yet. wait_for_unit treats exactly that as a hard failure -- it raises
    # "is inactive and there are no pending jobs" immediately rather than
    # waiting -- so on a loaded runner it fails a session that was about to come
    # up fine. Poll for "active" instead, which tolerates the window.
    machine.wait_until_succeeds("systemctl is-active user@1000.service")
    machine.wait_until_succeeds("test -S /run/user/1000/bus")

    # Bring the session up the way the greeter would, exactly as coexist does.
    # A function, and `machine` a global it reads, so the `defaults` node at
    # the end is brought up by the same code.
    def start_session():
        session = "/run/current-system/sw/share/wayland-sessions/omarchy.desktop"
        exec = machine.succeed(f"sed -n 's/^Exec=//p' {session}").strip()
        # systemd-run gives the unit no usable PATH, and uwsm >= 0.27.3 never sources
        # /etc/profile under `uwsm start`; a login shell supplies the PATH (#2294).
        import shlex
        machine.succeed(
            "systemd-run --uid=1000 --setenv=XDG_RUNTIME_DIR=/run/user/1000 "
            "--setenv=WLR_RENDERER_ALLOW_SOFTWARE=1 --setenv=XDG_SESSION_TYPE=wayland "
            "--setenv=DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus "
            f"--unit=omarchy-session --collect /run/current-system/sw/bin/bash -lc {shlex.quote(exec)}")

    # Probes go through a file rather than su -c '...'. Nested single quotes
    # inside su -c have broken three separate probes in this repo already, and
    # the jq filters these commands carry are full of them.
    def user(script, timeout=120, check=True, wait=False):
        machine.succeed(
            "cat > /tmp/probe.sh <<'PROBE_EOF'\n"
            + "export XDG_RUNTIME_DIR=/run/user/1000\n"
            + "export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus\n"
            + "export HYPRLAND_INSTANCE_SIGNATURE="
            + "$(ls -t /run/user/1000/hypr 2>/dev/null | head -1)\n"
            # Upstream gives every IPC call 2 seconds and calls anything
            # slower "not responding". That is a guess about how fast the
            # machine is, and it was wrong on a CI runner: the second
            # `plugin add` failed there after cloning and printing "Added",
            # because enabling the first plugin had set the shell reloading
            # and it did not answer inside the budget. Raised rather than
            # retried -- the call is not failing, it is being cut off, and
            # this is the knob upstream provides for saying so.
            + "export OMARCHY_SHELL_IPC_TIMEOUT=30s\n"
            + script + "\nPROBE_EOF")
        machine.succeed("chmod 0755 /tmp/probe.sh")
        if wait:
            return machine.wait_until_succeeds("su omarchy -c 'bash /tmp/probe.sh'", timeout=timeout)
        run = machine.succeed if check else machine.execute
        return run("su omarchy -c 'bash /tmp/probe.sh'", timeout=timeout)

    def mark_post_boot():
        user(r"""
    set -e
    hook=$HOME/.config/omarchy/hooks/post-boot.d/zz-plugin-test-ready
    cat > "$hook" <<'HOOK_EOF'
    #!/bin/sh
    test -n "$XDG_RUNTIME_DIR" && test -n "$HYPRLAND_INSTANCE_SIGNATURE" || exit 1
    touch "$XDG_RUNTIME_DIR/plugin-post-boot.$HYPRLAND_INSTANCE_SIGNATURE"
    HOOK_EOF
    chmod 0755 "$hook"
    """)

    def wait_for_post_boot():
        user('test -n "$HYPRLAND_INSTANCE_SIGNATURE" && '
             'test -e "$XDG_RUNTIME_DIR/plugin-post-boot.$HYPRLAND_INSTANCE_SIGNATURE"',
             wait=True, timeout=360)

    # Recreate a stale pin with no matching legacy desktop entry in this guest.
    user(r"""
    set -e
    config=$HOME/.config/omarchy/shell.json
    tmp=$(mktemp "$config.XXXXXXXX")
    trap 'rm -f "$tmp"' EXIT
    jq '.dock.pinned |= map(if . == "omarchy-Game Vibes" then "Game Vibes" else . end)' "$config" > "$tmp"
    mv -T "$tmp" "$config"
    hooks=$HOME/.config/omarchy/hooks/post-boot.d
    cat > "$hooks/01-plugin-test-legacy-pin" <<'HOOK_EOF'
    #!/bin/sh
    test -n "$XDG_DATA_HOME" || XDG_DATA_HOME=$HOME/.local/share
    legacy="$XDG_DATA_HOME/applications/Game Vibes.desktop"
    if test -e "$legacy" || test -L "$legacy"; then
      mv -T "$legacy" "$legacy.fixture-disabled"
    fi
    HOOK_EOF
    chmod 0755 "$hooks/01-plugin-test-legacy-pin"
    """)
    pins_before = user("omarchy-dock pinned").splitlines()
    assert pins_before.count("Game Vibes") == 1 and "omarchy-Game Vibes" not in pins_before, (
        f"plugin guest needs the pre-repair Game Vibes pin: {pins_before!r}")
    print(f"plugin dock pins before post-boot: {pins_before!r}")
    mark_post_boot()
    start_session()

    # Wait for the shell to answer IPC, not for a process to exist.
    #
    # `pgrep -f quickshell` was the obvious thing and is worthless here: the
    # shell running the pgrep has "quickshell" in its own command line, so it
    # matches itself and returns instantly. That is exactly what happened --
    # the wait passed at once and `plugin add` then died on "omarchy-shell is
    # not running", after cloning the plugin and printing "Added".
    #
    # `ping` is also the only probe that distinguishes a shell that is up from
    # one that is still starting: upstream's omarchy-shell turns the
    # "Not ready to accept queries yet" reply into a failure precisely because
    # a starting shell answers stdout and exits 0.
    def wait_for_shell():
        machine.succeed(
            "cat > /tmp/ping.sh <<'EOF'\n"
            "export XDG_RUNTIME_DIR=/run/user/1000\n"
            "export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus\n"
            "export OMARCHY_SHELL_IPC_TIMEOUT=30s\n"
            "omarchy-shell shell ping\n"
            "EOF")
        machine.succeed("chmod 0755 /tmp/ping.sh")
        machine.wait_until_succeeds("su omarchy -c 'bash /tmp/ping.sh'", timeout=240)

    # A later Home Manager activation can recreate the old launcher before
    # the dock repair finishes. Observe the login against the seeded state first.
    print("waiting for the plugin guest's post-boot hook sequence")
    wait_for_post_boot()
    pins_after = user("omarchy-dock pinned").splitlines()
    assert pins_after.count("omarchy-Game Vibes") == 1 and "Game Vibes" not in pins_after, (
        f"post-boot dock repair failed: before={pins_before!r}, after={pins_after!r}")
    print(f"plugin dock pins after post-boot: {pins_after!r}")
    wait_for_shell()
    print("the shell answers IPC; plugin commands have something to talk to")

    # ---- the scheme check, the one thing file:// cannot exercise -----------
    # omarchy-git-url-check is what every URL meets first and the only code in
    # the path that reads the scheme. Both directions, so a check that accepted
    # everything would be caught.
    for p in PLUGINS:
        user(f"omarchy-git-url-check {p['url']}")
        print(f"the https URL from the manual is accepted: {p['url']}")

    status, _ = machine.execute(
        "su omarchy -c 'omarchy-git-url-check ext::sh -c whoami'")
    assert status != 0, (
        "omarchy-git-url-check accepted an ext:: transport helper -- that URL "
        "shape runs a shell command at clone time, before anything is "
        "validated or enabled.")
    print("a transport-helper URL is still refused")

    # ---- the plugin directory has to be writable --------------------------
    # The nixarchy-specific risk in the whole flow. Home-manager's usual answer
    # for a config file is a read-only store symlink, and if ~/.config/omarchy
    # were one, `plugin add` would die on its first mkdir with no useful
    # message. The seed uses cp -rn precisely so this is a real directory.
    user("test -w ~/.config/omarchy")
    print("~/.config/omarchy is writable, so plugins can be cloned into it")

    # ---- the declarative half ---------------------------------------------
    # programs.nixarchy.plugins installs a plugin from the store with no clone
    # and no `plugin add`. What has to be true is not that a symlink exists --
    # that is trivially checkable and proves nothing -- but that the running
    # shell discovers and loads a plugin whose folder is a read-only store
    # symlink rather than a git checkout.
    #
    # Upstream's scan globs "$dir"/*/ and tests -f "$sub/manifest.json", both
    # of which follow a symlink, so this is a supported shape rather than
    # something snuck past. This asserts that, because it is the assumption the
    # whole option rests on.
    decl_id = "remco.bar-toggle"
    decl = f"/home/omarchy/.config/omarchy/plugins/{decl_id}"
    machine.succeed(f"test -L {decl}")
    machine.succeed(f"readlink {decl} | grep -q '^/nix/store/'")
    print(f"{decl_id} is a store symlink, planted with no clone")

    # #710: an activation that changes no plugin must not touch its link. The
    # shell watches this directory and reloads EVERY plugin on any event in it,
    # so relinking an unchanged plugin cost a full reload per rebuild.
    #
    # The events are the property, not the inode: unlink-then-symlink in the
    # same directory usually gets the freed inode straight back, so an inode
    # comparison passes with the bug fully present -- it did here, against the
    # old block, which is AGENTS.md §1's "vary the variable that matters".
    target = machine.succeed(f"readlink {decl}").strip()
    plugdir = "/home/omarchy/.config/omarchy/plugins"
    machine.succeed(
        "systemd-run --unit=plugin-watch --collect "
        f"inotifywait -m -e create,delete,moved_to,moved_from -o /tmp/events {plugdir}")
    machine.wait_until_succeeds("test -e /tmp/events")
    machine.succeed("systemctl restart home-manager-omarchy.service")
    machine.sleep(2)
    machine.succeed("systemctl stop plugin-watch.service || true")
    events = machine.succeed("cat /tmp/events").strip()
    assert events == "", (
        "an activation that changed no plugin still wrote to the watched "
        f"plugins directory, which reloads every plugin (#710):\n{events}")
    print("an activation that changes no plugin leaves its link alone")

    # A reply from an outgoing shell can still contain the disabled row.
    seen = json.loads(user(rf"""
    if ! pid=$(nixarchy-shell-session pid); then
      echo "plugin registry: no current shell PID" >&2
      exit 1
    fi
    ipc_error=$(mktemp) || exit 1
    trap 'rm -f "$ipc_error"' EXIT
    if ! reply=$(LC_ALL=C.UTF-8 timeout --kill-after=1s "$OMARCHY_SHELL_IPC_TIMEOUT" \
      qs ipc --pid "$pid" call -- shell listPlugins 2>"$ipc_error"); then
      printf 'plugin registry PID %s: IPC failed: %.300s %.300s\n' "$pid" "$reply" "$(head -c 300 "$ipc_error")" >&2
      exit 1
    fi
    if ! rows=$(jq -ces --arg id '{decl_id}' \
      'select(length == 1) | .[0] | arrays | select(any(.[]; .id == $id and .enabled == false))' \
      <<< "$reply" 2>/dev/null); then
      printf 'plugin registry PID %s: no disabled row in reply: %.300s\n' "$pid" "$reply" >&2
      exit 1
    fi
    if ! nixarchy-shell-session pid --pid "$pid" >/dev/null; then
      printf 'plugin registry PID %s: shell changed after reply\n' "$pid" >&2
      exit 1
    fi
    printf '%s\n' "$rows"
    """, wait=True, timeout=240))
    print("and the shell discovered it anyway")

    # Declared but not enabled, which is the deliberate half of the design:
    # enablement lives in shell.json, and managing that from Nix would undo a
    # choice made in Setup > Plugins at the next rebuild.
    assert not [q for q in seen if q["id"] == decl_id and q["enabled"]], (
        f"{decl_id} came up enabled. The option installs a plugin; enabling "
        "it is runtime state the user owns.")
    print("installed but not enabled -- the user's choice to make")

    # Enabling it must work exactly as for any other plugin, and it is the one
    # thing that would prove the store symlink is second-class if it did not.
    user(f"omarchy plugin enable {decl_id}")
    now = json.loads(user("omarchy-plugin-list --json"))
    assert [q for q in now if q["id"] == decl_id and q["enabled"]], (
        f"{decl_id} could not be enabled")
    print("and it enables like any other plugin")

    # The two mechanisms must not double-install. `plugin add` checks the id
    # against everything already present, so the declared one is found and the
    # clone is refused -- rather than landing a second copy of the same plugin
    # under a temp directory.
    status, out = user(
        "omarchy plugin add file:///srv/bar-toggle --yes 2>&1", check=False)
    assert status != 0 and "already" in out, (
        "`omarchy plugin add` did not refuse a plugin whose id is already "
        f"installed declaratively. It said: {out!r}")
    print("`plugin add` refuses an id the configuration already provides")

    # And removing it works, through upstream's own symlink branch -- the one
    # that makes this design safe rather than a trick. It comes back at the
    # next rebuild, which is what declaring it means.
    out = user(f"omarchy plugin remove {decl_id} --yes 2>&1 || true")
    assert "Unlinked" in out, (
        f"remove did not take the symlink branch: {out!r}")
    machine.succeed(f"test ! -e {decl}")
    print("and `plugin remove` unlinks it rather than trying to delete /nix/store")

    machine.succeed("systemctl restart home-manager-omarchy.service")
    back = machine.succeed(f"readlink {decl}").strip()
    assert back == target, (
        f"activation did not restore the removed {decl_id} link (got {back!r})")
    print("and the next activation puts a removed declared plugin back")
    # Unlinked again: the add loop below clones this same plugin, and `plugin
    # add` refuses an id that is already present.
    user(f"omarchy plugin remove {decl_id} --yes 2>&1 || true")
    machine.succeed(f"test ! -e {decl}")

    # ---- add each plugin --------------------------------------------------
    for p in PLUGINS:
        print(f"\n--- omarchy plugin add {p['url']} --enable ---")
        print(user(
            f"omarchy plugin add file:///srv/{p['name']} --enable --yes 2>&1",
            timeout=240))

        d = f"/home/omarchy/.config/omarchy/plugins/{p['id']}"
        machine.succeed(f"test -f {d}/manifest.json")
        machine.succeed(f"test -f {d}/BarWidget.qml")
        print(f"cloned into {d}")

    # ---- what the shell itself thinks -------------------------------------
    # listPlugins is answered by the running quickshell, so this is the
    # registry having actually loaded and accepted each manifest -- the thing
    # a bare `test -f` on the clone cannot tell you.
    listed = json.loads(user("omarchy-plugin-list --json"))
    by_id = {p["id"]: p for p in listed}
    for p in PLUGINS:
        got = by_id.get(p["id"])
        assert got, (
            f"the shell does not know about {p['id']} after add --enable. "
            f"It listed: {sorted(by_id)}")
        assert got["enabled"], (
            f"--enable did not enable {p['id']}; the shell reports it "
            "discovered but off.")
        print(f"shell reports {p['id']} enabled, kinds={got['kinds']}")

    # ---- what a plugin can reach once it is loaded ------------------------
    # The generic NixOS risk, and the reason this is a check rather than a
    # note. A plugin is QML running inside the shell process, and it shells out
    # to whatever it likes: omteleprompt's voice mode runs `python3 bin/vad.py`,
    # which in turn runs `parecord` or falls back to `arecord`. On Arch all
    # three are simply present. Here only what pkgs/omarchy/default.nix declares
    # is on PATH, so a plugin that works everywhere else can be the one thing
    # that does not work on nixarchy -- silently, since the failure is inside a
    # QML Process the user never sees.
    #
    # All three are already declared. This is here so that stays true.
    for cmd in ["python3", "parecord", "arecord"]:
        status, _ = machine.execute(f"su omarchy -c 'command -v {cmd}'")
        assert status == 0, (
            f"'{cmd}' is not on a session PATH. omteleprompt's voice mode "
            "shells out to it, and a plugin cannot add its own dependencies "
            "-- it gets whatever pkgs/omarchy/default.nix declares.")
    print("the commands omteleprompt shells out to all resolve")

    # ---- the menu path ----------------------------------------------------
    # Upstream already ships the whole plugin menu -- Setup > Plugins, with
    # add, enable, disable, clone and remove -- so nothing here adds a row.
    # What is worth proving is that nixarchy does not take one away: the menu
    # the user sees is upstream's default with our Install and Remove rewrites
    # merged into it, and a rewrite that reused one of these ids, or a
    # `when: false` landing on the wrong key, would delete the plugin menu
    # silently -- the row simply would not render, with no error anywhere.
    #
    # The menu is read through $OMARCHY_PATH, not from a fixed system path --
    # that is the single indirection point the whole package is built around,
    # so the check resolves it the same way the running code does rather than
    # hardcoding a store path.
    rows = ["setup.plugin", "setup.plugin.add", "setup.plugin.enable",
            "setup.plugin.disable", "setup.plugin.clone", "setup.plugin.remove"]
    probe = (
        'menu="$OMARCHY_PATH/default/omarchy/omarchy-menu.jsonc"\n'
        'test -f "$menu" || { echo "NO-MENU $menu"; exit 1; }\n'
        'for row in ' + " ".join(rows) + '; do\n'
        '  grep -q "\\"$row\\"" "$menu" || echo "MISSING $row"\n'
        'done\n')
    missing = user(probe).strip()
    assert not missing, f"the plugin menu rows are not all there: {missing}"
    print(f"the menu on $OMARCHY_PATH still defines all {len(rows)} plugin rows")

    # And the merge must leave them usable, not merely present. This used to
    # be checked as "no key in our file starts with setup.plugin", which held
    # while that file was a fragment of overrides. It is now the whole merged
    # menu, so upstream's plugin rows are necessarily in it and their absence
    # is no longer the thing to look for -- what matters is that the merge
    # carried their label and action through rather than blanking either.
    raw = machine.succeed("cat /etc/nixarchy/omarchy-menu.jsonc")
    # Parsed the way MenuModel.js does: whole-line comments out, then trailing
    # commas, then plain JSON.
    stripped = re.sub(r"^\s*//[^\n]*(\n|$)", "", raw, flags=re.M)
    ext = json.loads(re.sub(r",(\s*[}\]])", r"\1", stripped))
    broken = []
    for r in rows:
        row = ext.get(r)
        if row is None:
            broken.append(f"{r}: gone from the merged menu")
        elif not row.get("label"):
            broken.append(f"{r}: no label, would render as its id")
        elif str(row.get("when", "")).strip() == "false":
            broken.append(f"{r}: hidden by when:false")
        # setup.plugin is the submenu parent; the other five are leaves and a
        # leaf with no action renders and then does nothing when chosen.
        elif r != "setup.plugin" and not row.get("action"):
            broken.append(f"{r}: no action")
    assert not broken, (
        "the merged menu breaks upstream's plugin rows: " + "; ".join(broken))
    print("the merge leaves all 6 plugin rows labelled and actionable")

    # The commands those rows invoke, which is the other way the menu breaks:
    # a row that renders and then does nothing when chosen.
    for cmd in ["omarchy-menu-plugin", "omarchy-plugin-add",
                "omarchy-menu-select", "omarchy-notification-send",
                "omarchy-launch-floating-terminal-with-presentation"]:
        status, _ = machine.execute(f"su omarchy -c 'command -v {cmd}'")
        assert status == 0, (
            f"the Setup > Plugins menu calls '{cmd}', which is not on PATH. "
            "The row would render and do nothing.")
    print("every command the plugin rows call resolves")

    # Remove is the one row with a condition on it, and it is a bash builtin
    # -- `compgen -G`, which is not in dash or POSIX sh. With both plugins
    # installed it must say yes; the same expression is checked against an
    # empty directory after the removals below.
    user("compgen -G \"$HOME/.config/omarchy/plugins/*/manifest.json\"")
    print("the Remove Plugin row shows itself while plugins are installed")

    # ---- pictures for the README ------------------------------------------
    # Captured here rather than in docs/capture-screenshots.sh because that
    # one drives a real GL VM over ssh, and this is the only place where two
    # third-party plugins are installed and enabled at once. Frames come from
    # qemu's screendump, which needs no display backend -- the same reason
    # tests/demo.nix uses it.
    import subprocess

    def avg(path):
        out = subprocess.run(
            ["${pkgs.imagemagick}/bin/magick", path, "-resize", "1x1",
             "-format", "%[hex:u]", "info:"],
            capture_output=True, text=True, check=True)
        return tuple(int(out.stdout.strip()[i:i + 2], 16) for i in (0, 2, 4))

    def explain_black(name):
        """Print what is (not) drawing the desktop, before shoot() fails (#2160).

        Every section catches its own failure: the screenshot assertion is the
        error that matters, and a probe must never replace it.
        """
        def section(title, run):
            print(f"--- black-desktop probe ({name}): {title} ---")
            try:
                status, out = run()
            except Exception as e:
                print(f"  probe raised: {e!r}"[:4000])
                return
            text = "\n".join(out.strip().splitlines()[-40:])[-4000:]
            print(text or "  (no output)")
            if status != 0:
                print(f"  status {status}")

        section("layers", lambda: user(r"""
    exec 2>&1
    reply=$(hyprctl layers -j) || { printf 'hyprctl failed: %.300s\n' "$reply"; exit 1; }
    jq -ce 'to_entries | .[] | {monitor: .key,
      l0: [.value.levels["0"][]? | "\(.namespace) \(.w)x\(.h)"],
      l1: [.value.levels["1"][]? | "\(.namespace) \(.w)x\(.h)"]}' <<< "$reply" \
      || echo "no monitors in hyprctl reply"
    """, timeout=60, check=False))
        section("shell plugin row", lambda: user(r"""
    exec 2>&1
    if ! pid=$(nixarchy-shell-session pid); then echo "no current shell PID"; exit 1; fi
    if ! reply=$(LC_ALL=C.UTF-8 timeout --kill-after=1s "$OMARCHY_SHELL_IPC_TIMEOUT" \
      qs ipc --pid "$pid" call -- shell listPlugins); then
      printf 'PID %s: IPC failed: %.300s\n' "$pid" "$reply"; exit 1
    fi
    row=$(jq -c '.[] | select(.id == "omarchy.background") | {id, enabled, active}' \
      <<< "$reply") || row=$(printf 'unparsable reply: %.300s' "$reply")
    echo "PID $pid: ''${row:-no omarchy.background row}"
    nixarchy-shell-session pid --pid "$pid" >/dev/null || echo "PID $pid: shell changed after reply"
    """, timeout=60, check=False))
        section("shell.json", lambda: user(r"""
    grep -n -A3 '"omarchy.background"' ~/.config/omarchy/shell.json || echo absent
    """, timeout=60, check=False))
        # Two sections, not one: each is capped at 40 lines, and 20 + 30 in
        # one cap cut owed's lines off entirely (#2160's red run).
        section("journal: owed, owe-render", lambda: user(r"""
    exec 2>&1
    out=$(journalctl --user -b -o short-monotonic --no-pager -n 20 -u owed -u owe-render) \
      || { s=$?; printf 'journalctl failed: %.300s\n' "$out"; exit $s; }
    grep -v '^-- No entries --$' <<< "$out" | grep . || echo 'no journal lines'
    """, timeout=60, check=False))
        section("journal: omarchy-shell", lambda: machine.execute(
            "out=$(journalctl -b -o short-monotonic --no-pager -n 30 -t omarchy-shell 2>&1)"
            " || { s=$?; printf 'journalctl failed: %.300s\\n' \"$out\"; exit $s; };"
            " grep -v '^-- No entries --$' <<< \"$out\" | grep . || echo 'no journal lines'",
            timeout=60))

    def shoot(name, tries=8):
        """Screenshot, and refuse to keep a black one.

        Every assertion in this file passed once while the screen was black,
        which is how the wallpaper check in tests/session.nix came to exist.
        A screenshot for the README is worse than useless if it is a black
        rectangle, so the frame is retried until something is drawn.
        """
        for attempt in range(tries):
            machine.sleep(4)
            machine.screenshot(name)
            r, g, b = avg(os.path.join(os.environ["out"], name + ".png"))
            print(f"  {name} attempt {attempt}: #{r:02X}{g:02X}{b:02X}")
            if r + g + b > 60:
                return
        explain_black(name)
        raise AssertionError(
            f"{name} came out black after {tries} tries; a screenshot of "
            "nothing is not worth shipping")

    import os

    shoot("plugins-desktop")
    print("captured the desktop with both plugins in the bar")

    # The Setup > Plugins menu itself, opened the way capture-screenshots.sh
    # opens one: the only menu IPC is toggle, so its state is observed rather
    # than assumed.
    user("omarchy-shell shell toggle omarchy.menu "
         "'{\"menu\":\"setup.plugin\"}' || true")
    shoot("plugins-menu")
    print("captured the Setup > Plugins menu")
    user("omarchy-shell shell toggle omarchy.menu "
         "'{\"menu\":\"setup.plugin\"}' || true")

    # ---- and off again ----------------------------------------------------
    # An add that cannot be undone is half a feature, and remove is what a user
    # reaches for when a plugin misbehaves -- which, for arbitrary unsandboxed
    # code running inside the shell process, is the case that matters.
    for p in PLUGINS:
        user(f"omarchy plugin disable {p['id']}")
    off = json.loads(user("omarchy-plugin-list --json"))
    still_on = [q["id"] for q in off
                if q["enabled"] and q["id"] in {p["id"] for p in PLUGINS}]
    assert not still_on, f"disable left these enabled: {still_on}"
    print("disable works for both")

    # The same frame again with both plugins off. Paired with plugins-desktop
    # above this is what actually demonstrates a plugin: the bar loses the
    # widgets. A single screenshot of a bar cannot show which icons came from
    # a plugin, and captioning one as if it could would be a guess dressed up
    # as evidence.
    shoot("plugins-desktop-off")
    print("captured the same bar with both plugins disabled")

    for p in PLUGINS:
        user(f"omarchy plugin remove {p['id']} --yes 2>&1 || true")
        machine.succeed(
            f"test ! -d /home/omarchy/.config/omarchy/plugins/{p['id']}")
    print("remove takes the directories away again")

    # and the Remove Plugin row hides itself again, which is the negative half
    # of the guard checked above. Without this the grep would pass on a `when`
    # that simply always succeeds.
    status, _ = machine.execute(
        "su omarchy -c 'compgen -G \"$HOME/.config/omarchy/plugins/*/manifest.json\"'")
    assert status != 0, (
        "the Remove Plugin row still shows itself with no plugins installed")
    print("and hides itself again once they are gone")

    # ---- #766: a default plugin is turned on once, and then left alone ----
    # `defaults` is this machine plus one default plugin (the omteleprompt
    # pin above). Its home has a seeded shell.json, like every real home, so
    # the enable has to go through the running shell: nothing else may write
    # that file while a session is up.
    machine.shutdown()
    machine = defaults
    machine.wait_for_unit("multi-user.target")
    machine.wait_until_succeeds("systemctl is-active user@1000.service")
    machine.wait_until_succeeds("test -S /run/user/1000/bus")
    machine.succeed("test -s /home/omarchy/.config/omarchy/shell.json")
    # #1391: the panel default was once called nixarchy.oldpanel, and the user
    # had it on. Seeded before the session starts, so no shell is writing.
    machine.succeed(
        "cat > /tmp/seed-old.sh <<'PROBE_EOF'\n"
        "d=$HOME/.local/state/nixarchy/enabled-once\n"
        "mkdir -p $d && touch $d/nixarchy.oldpanel\n"
        "c=$HOME/.config/omarchy/shell.json\n"
        "${pkgs.jq}/bin/jq '.plugins += [{\"id\":\"nixarchy.oldpanel\"}]' $c > $c.new\n"
        "mv $c.new $c\n"
        "PROBE_EOF")
    machine.succeed("su omarchy -c 'bash /tmp/seed-old.sh'")
    mark_post_boot()
    start_session()
    # The default-plugin hook can succeed before dock-pins restarts the shell.
    wait_for_post_boot()
    wait_for_shell()

    tele = PLUGINS[0]["id"]
    enabled_probe = (
        "omarchy-plugin-list --json | python3 -c 'import json,sys; "
        f"sys.exit(0 if any(p[\"id\"] == \"{tele}\" and p[\"enabled\"] "
        "for p in json.load(sys.stdin)) else 1)'")
    # The post-boot hook runs from Hyprland's autostart, after the shell
    # answers. Waiting on the result, not on the hook.
    # Its own file: user() rewrites /tmp/probe.sh on every call.
    machine.succeed(
        "cat > /tmp/enabled.sh <<'PROBE_EOF'\n"
        "export XDG_RUNTIME_DIR=/run/user/1000\n"
        "export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus\n"
        "export OMARCHY_SHELL_IPC_TIMEOUT=30s\n"
        + enabled_probe + "\nPROBE_EOF")
    machine.wait_until_succeeds("su omarchy -c 'bash /tmp/enabled.sh'", timeout=300)
    print(f"the default plugin {tele} came up enabled, with no one asking")

    # #770: a panel-kind default lands in plugins[], not on the bar. Waited
    # for on disk, because the shell writes shell.json after IPC answers (#783).
    machine.succeed(
        "cat > /tmp/panel.py <<'PROBE_EOF'\n"
        "import json, os, sys\n"
        "c = json.load(open(os.path.expanduser('~/.config/omarchy/shell.json')))\n"
        "ids = [p if isinstance(p, str) else p.get('id') for p in c.get('plugins', [])]\n"
        "sys.exit(0 if 'nixarchy.panelfixture' in ids else 1)\n"
        "PROBE_EOF")
    machine.wait_until_succeeds("su omarchy -c 'python3 /tmp/panel.py'", timeout=120)
    user("test -e ~/.local/state/nixarchy/enabled-once/nixarchy.panelfixture")
    print("a panel default is in plugins[], with its marker")
    # #1391: the rename moved the user's "on" to the new id and dropped the
    # old marker. Whether the old id is also gone from shell.json is measured,
    # not asserted: the disable goes through the shell and may find it unknown.
    user("test ! -e ~/.local/state/nixarchy/enabled-once/nixarchy.oldpanel")
    left = user(
        "${pkgs.jq}/bin/jq -c '[.plugins[]? | if type == \"object\" then .id else . end]' "
        "~/.config/omarchy/shell.json")
    print(f"renamed panel default migrated; plugins[] now {left.strip()}")

    # #771: herdr is on the session's PATH -- the one the shell, and so the
    # widget's herdr-sessions, inherits -- and with no sessions the widget's
    # backend answers ok rather than "herdr is not installed".
    sessions = user(
        "p=$(systemctl --user show-environment | sed -n 's/^PATH=//p')\n"
        "PATH=$p command -v herdr >&2\n"
        "PATH=$p ~/.config/omarchy/plugins/nixarchy.herdr/bin/herdr-sessions list")
    assert json.loads(sessions).get("ok") is True, (
        f"herdr-sessions list did not answer ok on the session PATH: {sessions}")
    print("herdr is on the session PATH, and the widget's backend answers ok")

    # nixarchy-herdr#62: QML refuses a whole file for one property that this
    # Omarchy's shell does not have. The backend above answers all the same,
    # and enabling the plugin says ok, so look at what the shell draws.
    user("omarchy-shell shell toggle nixarchy.herdr '{}'")
    user("hyprctl layers -j | grep '\"nixarchy-herdr-menu\"' >/dev/null", timeout=60, wait=True)
    user("omarchy-shell shell toggle nixarchy.herdr '{}'")
    failed = machine.execute("journalctl -b -t omarchy-shell --no-pager | grep -A3 'nixarchy.herdr failed'")[1]
    assert not failed, f"the herdr bar widget does not load: {failed[:2000]}"
    print("the herdr menu opens, and its bar widget loads")

    # #2481: its host page writes herdr.json under a lock, with tools the
    # package does not name. In a home of its own; no host is contacted.
    hosts = user(
        "p=$(systemctl --user show-environment | sed -n 's/^PATH=//p')\n"
        "b=~/.config/omarchy/plugins/nixarchy.herdr/bin/herdr-sessions\n"
        "h=$(mktemp -d); trap 'rm -rf \"$h\"' EXIT; f=$h/.config/omarchy/herdr.json\n"
        "mkdir -p $h/.config/omarchy; echo '{\"other\":1}' > $f\n"
        "run() { env -u XDG_CONFIG_HOME -u XDG_CACHE_HOME HOME=$h PATH=$p $b \"$@\" >&2; }\n"
        "run hosts-add demo-host; ${pkgs.jq}/bin/jq -c . $f\n"
        "run hosts-remove demo-host; ${pkgs.jq}/bin/jq -c . $f")
    states = [json.loads(line) for line in hosts.splitlines()]
    assert states == [{"other": 1, "hosts": ["demo-host"]}, {"other": 1, "hosts": []}], (
        f"herdr-sessions did not add and remove a host on the session PATH: {hosts}")
    print("a host can be added to herdr.json and removed again")

    # #2492: `e` on a host. First what the key runs, config-open: the desktop's
    # terminal opens with the edit in it, which then says that the VM knows no
    # demo-host. Then the edit itself in a pseudo-terminal, with the real
    # herdr's check. Its ssh runs the command in the host's home, a temporary
    # one, for demo-host only; each answer waits for its question.
    machine.succeed("cat > /tmp/herdr-edit.sh <<'EDIT_EOF'\n" + r"""
    set -euo pipefail
    b=~/.config/omarchy/plugins/nixarchy.herdr/bin/herdr-sessions
    PATH=$(systemctl --user show-environment | sed -n 's/^PATH=//p')
    t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
    unset XDG_CONFIG_HOME XDG_CACHE_HOME HERDR_CONFIG_PATH VISUAL
    mkdir -p "$t/bin" "$t/here/.config/herdr" "$t/far/.config/herdr"
    here=$t/here/.config/herdr/config.toml c=$t/far/.config/herdr/config.toml said=$t/said
    printf '# here\n' > "$here"; printf '# old\n' > "$c"
    cat > "$t/bin/ssh" <<'SSH'
    #!/bin/sh
    while [ "$1" != -- ]; do shift; done
    [ "$2" = demo-host ] || exit 255
    shift 2; export HOME="$FAR"; exec sh -c "$*"
    SSH
    printf '%s\n' '#!/bin/sh' 'cp "$NEW" "$1"' > "$t/bin/edit"
    chmod +x "$t/bin/ssh" "$t/bin/edit"
    export HOME=$t/here FAR=$t/far PATH=$t/bin:$PATH EDITOR=edit NEW=$t/new
    # answer <question> <answer>...: a question that never comes gets no answer.
    answer() {
      while [ $# -gt 0 ]; do
        for _ in $(seq 150); do ! grep -qF -- "$1" "$said" || break; sleep 0.2; done
        grep -qF -- "$1" "$said" || return 0
        sleep 0.3; printf '%s\n' "$2"; shift 2
      done
    }
    edit_host() {
      : > "$said"
      answer "$@" | timeout 60 ${pkgs.util-linux}/bin/script -qefc "$b --host demo-host config-edit" "$said" >/dev/null || { cat "$said" >&2; return 1; }
      sed -i 's/\r$//' "$said"; cat "$said" >&2
    }
    printf '# new\n' > "$NEW"
    edit_host 'Save this on demo-host?' n 'Enter closes this.' ""
    grep -qx '# old' "$c"; test -z "$(ls "$c".bak-* 2>/dev/null)"
    edit_host 'Save this on demo-host?' y 'Enter closes this.' ""
    grep -qxF -- '-# old' "$said"; grep -qxF -- '+# new' "$said"
    cmp "$NEW" "$c"; printf '# old\n' | cmp - "$c".bak-*
    printf 'no_such_key = 1\n' > "$NEW"; cp "$c" "$t/before"
    edit_host 'Save this on demo-host?' y 'Edit again?' n 'Enter closes this.' ""
    grep -q 'demo-host: herdr does not accept the new file' "$said"; grep -q '^unknown config key no_such_key' "$said"
    cmp "$t/before" "$c"; test "$(ls "$c".bak-* | wc -l)" = 1
    printf '# here\n' | cmp - "$here"
    # Its notifications: this Omarchy's command takes the arguments the plugin
    # gives, and hands the desktop both texts. 2.0.0 used an option that only
    # quattro has.
    printf '%s\n' '#!/bin/sh' 'printf "[%s]" "$@" > "$T/bus"' > "$t/bin/busctl"; chmod +x "$t/bin/busctl"
    grep -qF '"--app-name", "Herdr",' "''${b%/bin/*}/HerdrStore.qml"; grep -qF 'text.summary, text.body])' "''${b%/bin/*}/HerdrStore.qml"
    T=$t omarchy-notification-send -u normal --app-name Herdr 'Herdr: A needs you' 'In Workspace 3'
    grep -qF '[Herdr: A needs you][In Workspace 3]' "$t/bus"
    """.replace("\n    ", "\n") + "\nEDIT_EOF")
    user("bash /tmp/herdr-edit.sh")
    print("e saves a host's herdr config, and refuses one that herdr does not accept")

    opened = user(
        "for v in PATH WAYLAND_DISPLAY; do\n"
        "  export $v=\"$(systemctl --user show-environment | sed -n s/^$v=//p)\"\n"
        "done\n"
        "~/.config/omarchy/plugins/nixarchy.herdr/bin/herdr-sessions --host demo-host config-open")
    assert json.loads(opened).get("ok") is True, f"config-open did not answer ok: {opened}"
    machine.wait_until_succeeds(
        "ps -u omarchy -o tty=,args= | grep '^pts/.*herdr-sessions --host demo-host config-edit' >/dev/null", timeout=60)
    machine.succeed("pkill -u omarchy -f 'herdr-sessions --host demo-host config-[e]dit'")
    print("the key's command opens the desktop's terminal with the edit in it")

    # IPC enablement precedes the asynchronous shell.json write.
    machine.wait_until_succeeds(
        f"${pkgs.jq}/bin/jq -e --arg id '{tele}' "
        "'any(.bar.layout.right[]?; .id == $id)' "
        "/home/omarchy/.config/omarchy/shell.json", timeout=60)
    layout = json.loads(user("cat ~/.config/omarchy/shell.json"))
    right = [w.get("id") for w in layout.get("bar", {}).get("layout", {}).get("right", [])]
    assert tele in right, f"{tele} is enabled but not in the bar's right section: {right}"
    user(f"test -e ~/.local/state/nixarchy/enabled-once/{tele}")
    print("in the right section, and its marker is written")

    # Off in Setup > Plugins must survive the next login. The hook is run
    # again by hand, which is exactly what the next login does.
    user(f"omarchy plugin disable {tele}")
    user("~/.config/omarchy/hooks/post-boot.d/default-plugins")
    status, _ = machine.execute("su omarchy -c 'bash /tmp/enabled.sh'")
    assert status != 0, (
        f"{tele} was turned back on at the next login after the user turned "
        "it off. A default is enabled once; after that the choice is theirs.")
    print("turned off, it stays off at the next login")

    # #1391: a default that was renamed while the user had it OFF stays off.
    # The old id's marker is all the hook has to go on.
    user(f"rm -f ~/.local/state/nixarchy/enabled-once/{tele}; "
         "touch ~/.local/state/nixarchy/enabled-once/nixarchy.oldtele")
    user("~/.config/omarchy/hooks/post-boot.d/default-plugins")
    status, _ = machine.execute("su omarchy -c 'bash /tmp/enabled.sh'")
    assert status != 0, (
        f"{tele} was turned back on by the rename of nixarchy.oldtele. "
        "The user had it off under the old id, and that choice moves with it.")
    user(f"test -e ~/.local/state/nixarchy/enabled-once/{tele}")
    user("test ! -e ~/.local/state/nixarchy/enabled-once/nixarchy.oldtele")
    print("a renamed default that was off stays off, its marker moved")

    # #1610: the user-migrations hook against the real shell's IPC, on a v4.0.6
    # seed. Stop the shell, copy, start it: a live shell rewrites shell.json from memory.
    user("d=$(systemctl --user show-environment | sed -n 's/^OMARCHY_PATH=//p' | tail -n 1); "
         ": \"''${d:=$OMARCHY_PATH}\"; "
         "while timeout 30 quickshell kill -p \"$d/shell\" --any-display >/dev/null 2>&1; do :; done")
    machine.wait_until_fails("su omarchy -c 'bash /tmp/ping.sh'", timeout=60)
    user("cp ${./fixtures/shell-json/v4.0.6.json} ~/.config/omarchy/shell.json")  # 847-allow
    user("chmod u+w ~/.config/omarchy/shell.json; rm -rf ~/.local/state/omarchy/migrations")
    models_insert = ${
      if builtins.pathExists "${inputs.omarchy}/migrations/1795200237.sh" then "True" else "False"
    }
    models_remove = ${
      if builtins.pathExists "${inputs.omarchy}/migrations/1795380483.sh" then "True" else "False"
    }
    migration_state = "~/.local/state/omarchy/migrations"
    if models_insert and models_remove:
        # Let the login hook apply the insertion by itself first.
        user(f"mkdir -p {migration_state}; touch {migration_state}/1795380483.sh")
    user("omarchy-restart-shell", check=False)
    wait_for_shell()
    user("~/.config/omarchy/hooks/post-boot.d/user-migrations", timeout=300)
    ids = ('[.bar.layout | to_entries[] | {key, value: [.value[] | '
           'if type == "object" then .id else . end]}] | from_entries')
    if models_insert:
        intermediate = json.loads(user(f"jq -S '{ids}' ~/.config/omarchy/shell.json"))
        right = intermediate["right"]
        assert right.index("omarchy.local-models") + 1 == right.index("omarchy.agents"), right
        user(f"test -e {migration_state}/1795200237.sh")
    if models_insert and models_remove:
        user(f"rm {migration_state}/1795380483.sh")
        user("~/.config/omarchy/hooks/post-boot.d/user-migrations", timeout=300)
    if models_remove:
        user(f"test -e {migration_state}/1795380483.sh")
    got = json.loads(user(f"jq -S '{ids}' ~/.config/omarchy/shell.json"))
    # expectedA covers the three legacy migrations. Apply the newer upstream
    # scripts to a disposable copy for the final comparison.
    user("mkdir -p /tmp/want/.config/omarchy && cp ${expectedA} /tmp/want/.config/omarchy/shell.json && "
         "chmod u+w /tmp/want/.config/omarchy/shell.json")
    user("d=$(systemctl --user show-environment | sed -n 's/^OMARCHY_PATH=//p' | tail -n 1); "
         ": \"''${d:=$OMARCHY_PATH}\"; "
         "for m in 1795200237 1795380483; do [ ! -f \"$d/migrations/$m.sh\" ] || "
         "HOME=/tmp/want PATH=${pkgs.jq}/bin:$PATH bash \"$d/migrations/$m.sh\"; done")
    want = json.loads(user(f"${pkgs.jq}/bin/jq -S '{ids}' /tmp/want/.config/omarchy/shell.json"))
    for section in ("left", "centerBegin", "center", "centerEnd", "right"):
        assert got.get(section, []) == want.get(section, []), (
            f"{section} after the real shell's IPC is {got.get(section)}, "
            f"the stub-checked port gives {want.get(section)}")
    for m in ("1790042972", "1791968925", "1791969355"):
        user(f"test -e ~/.local/state/omarchy/migrations/{m}.sh")
    print("the v4.0.6 seed's bar migrated through the real shell, with all applicable markers")
  '';
}
