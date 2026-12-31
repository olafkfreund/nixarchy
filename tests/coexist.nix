{ inputs, pkgs }:
# Boots the Omarchy session on a machine whose ~/.config/hypr/hyprland.lua
# belongs to somebody else.
#
# That is the whole reason the session exists. Before it, reaching the desktop
# meant Omarchy owning that file, and a machine already running Hyprland
# through home-manager cannot give it up: the seed keeps the user's file, the
# other seven Omarchy files land beside it read by nothing, and the rebuild
# succeeds into a session with no bar and no keybindings.
#
# The session is launched through its own .desktop Exec rather than picked in
# the greeter, because Omarchy's SDDM theme selects the session whose name
# contains "uwsm" and would never choose this one. What is under test is the
# launcher -- `uwsm start -- Hyprland --config <omarchy hyprland.lua>` -- and
# whether Omarchy's Lua modules still resolve when the entry point is not the
# user's file. Autologin on tty1 gives it a real seat to start from.
let
  # The user's own file manager, as tests/coexistence's file-manager-own (#2205).
  inherit (import ./file-manager-standin.nix { inherit pkgs; }) standin;
  python = pkgs.python3.withPackages (p: [ p.pygobject3 ]);
  typelibs = "${pkgs.glib.out}/lib/girepository-1.0:${pkgs.gobject-introspection.out}/lib/girepository-1.0";
in
pkgs.testers.runNixOSTest {
  name = "nixarchy-coexist";

  nodes.machine = {
    imports = [
      inputs.self.nixosModules.nixarchy
      inputs.home-manager.nixosModules.home-manager
    ];

    programs.nixarchy = {
      enable = true;
      flake = "/etc/nixos";
      # As on a machine that already greets: no SDDM, the session entry is the
      # only way in.
      displayManager = false;
      fileManager = {
        desktop = "standin-fm.desktop";
        command = "standin-fm";
        service = standin;
        chooserPortal = "gtk";
      };
    };
    environment.systemPackages = [ standin ];

    # Quattro 1381fa0 forks 23 agent-usage collectors at once at login (#14040);
    # with the shell that is more than the default 1024 MB guest holds (#1447).
    virtualisation.memorySize = 2048;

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

    home-manager = {
      useGlobalPkgs = true;
      useUserPackages = true;
      sharedModules = [ inputs.self.homeManagerModules.nixarchy ];
      users.omarchy = {
        programs.nixarchy.enable = true;
        home.stateVersion = "25.05";

        # Somebody else's hyprland.lua, exactly as home-manager would leave it:
        # a read-only store symlink the seed will not overwrite. It starts no
        # shell and loads none of Omarchy's defaults, so if the session under
        # test picked this file up instead of Omarchy's, the desktop would come
        # up bare and the assertions below would say so.
        xdg.configFile."hypr/hyprland.lua".text = ''
          -- not Omarchy's config
          hl.env("NIXARCHY_FOREIGN_CONFIG", "1")
        '';
      };
    };
  };

  testScript =
    { nodes, ... }:
    ''
      machine.wait_for_unit("multi-user.target")

      # The seed must have kept the foreign file and installed the rest.
      machine.succeed(
          "grep -q 'not Omarchy' /home/omarchy/.config/hypr/hyprland.lua")
      for module in ["autostart.lua", "bindings.lua", "looknfeel.lua"]:
          machine.succeed(f"test -s /home/omarchy/.config/hypr/{module}")
      print("seed kept the user's hyprland.lua and installed Omarchy's modules")

      # The bus the launch below needs belongs to the user manager, which
      # autologin starts -- so wait for it rather than assume it is up.
      # systemd-logind starts user@1000.service asynchronously once the session
      # opens, so there is a window where the unit is inactive with no job queued
      # yet. wait_for_unit treats exactly that as a hard failure -- it raises
      # "is inactive and there are no pending jobs" immediately rather than
      # waiting -- so on a loaded runner it fails a session that was about to come
      # up fine. Poll for "active" instead, which tolerates the window.
      machine.wait_until_succeeds("systemctl is-active user@1000.service")
      machine.wait_until_succeeds("test -S /run/user/1000/bus")

      # Launch the session the way a greeter would: whatever Exec= says.
      session = "/run/current-system/sw/share/wayland-sessions/omarchy.desktop"
      machine.succeed(f"test -s {session}")
      exec = machine.succeed(f"sed -n 's/^Exec=//p' {session}").strip()
      print(f"session Exec: {exec}")

      # systemd-run gives the unit no usable PATH, and uwsm >= 0.27.3 never sources
      # /etc/profile under `uwsm start`; a login shell supplies the PATH (#2294).
      import shlex
      machine.succeed(
          "systemd-run --uid=1000 --setenv=XDG_RUNTIME_DIR=/run/user/1000 "
          "--setenv=WLR_RENDERER_ALLOW_SOFTWARE=1 --setenv=XDG_SESSION_TYPE=wayland "
          # uwsm needs a session bus and will not autolaunch one, so without this
          # the session dies on
          #
          #   org.freedesktop.DBus.Error.NotSupported: Unable to autolaunch a
          #   dbus-daemon without a $DISPLAY for X11
          #
          # and the screen stays pure black. It passed here for a while anyway,
          # picking up a bus by luck, and failed on a CI runner that did not --
          # which is the useful kind of flake, since the fix is the same either
          # way.
          "--setenv=DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus "
          f"--unit=omarchy-session --collect /run/current-system/sw/bin/bash -lc {shlex.quote(exec)}")

      # The compositor, then the shell it is supposed to start.
      # -u 1000, and not merely -f. `pgrep -f quickshell` run as root matches the
      # root shell that is running the pgrep, because the pattern sits in that
      # shell's own command line -- so it returns instantly and waits for
      # nothing. Restricting it to the user the session belongs to is what makes
      # it a wait. (This one was never load-bearing: the wallpaper delta below is
      # what actually proves the desktop came up. tests/plugin.nix had the same
      # line and there it mattered -- the plugin IPC ran before the shell was up.)
      machine.wait_until_succeeds("pgrep -u 1000 -f Hyprland", timeout=120)
      machine.wait_until_succeeds("pgrep -u 1000 -f quickshell", timeout=180)
      print("Hyprland and the Omarchy shell are running")

      # Started under its watchdog, not as a bare binary.
      #
      # Hyprland 0.56 logs
      #
      #   WARNING: Hyprland is being launched without start-hyprland.
      #   This is highly advised against.
      #
      # when the compositor is exec'd directly, which is what this launcher did
      # until somebody booted it on a laptop and read the journal. A warning is
      # not a failure, so every check here passed while it was happening --
      # asserted on the absence of the line, because that is the only thing that
      # distinguishes the two.
      warned = machine.succeed(
          "journalctl -b --no-pager | grep -c 'without start-hyprland' || true"
      ).strip()
      assert warned == "0", (
          "Hyprland is being launched without start-hyprland. The session "
          "should exec start-hyprland and pass --config through its own `--`.")
      print("the session runs Hyprland under start-hyprland")

      # The proof that Omarchy's own config was loaded rather than the foreign
      # one: quickshell is only ever started by Omarchy's autostart.lua, which
      # only runs if the entry point required it.
      machine.wait_until_succeeds(
          "test -s $(readlink -f "
          "/home/omarchy/.local/state/omarchy/current/background)", timeout=120)
      # And that it is actually drawn, not merely running -- the same check the
      # session test uses, for the same reason: every other assertion here passed
      # once while the screen was black.
      import os, subprocess

      def avg(path):
          out = subprocess.run(
              ["${pkgs.imagemagick}/bin/magick", path, "-resize", "1x1",
               "-format", "%[hex:u]", "info:"],
              capture_output=True, text=True, check=True)
          return tuple(int(out.stdout.strip()[i:i + 2], 16) for i in (0, 2, 4))

      paper = machine.succeed(
          "readlink -f /home/omarchy/.local/state/omarchy/current/background").strip()
      machine.copy_from_machine(paper, "")
      local_paper = os.path.join(os.environ["out"], os.path.basename(paper))
      w_r, w_g, w_b = avg(local_paper)

      # Retried rather than slept at. A fixed wait is a guess about how fast the
      # machine is: 20 seconds was enough here and not on a CI runner, where this
      # failed with the desktop still black. Retrying converges on whatever the
      # machine actually needs, and still fails if it never draws.
      # Here first paint waits for owed's shell enable/disable cycle after the
      # renderer is ready: the last ten CI runs painted on tries 9-16, the
      # slowest 16 of 24 (#1537).
      delta = None
      for attempt in range(24):
          machine.sleep(5)
          machine.screenshot("coexist-desktop")
          shot = os.path.join(os.environ["out"], "coexist-desktop.png")
          s_r, s_g, s_b = avg(shot)
          delta = abs(s_r - w_r) + abs(s_g - w_g) + abs(s_b - w_b)
          print(f"attempt {attempt}: screen #{s_r:02X}{s_g:02X}{s_b:02X} "
                f"wallpaper #{w_r:02X}{w_g:02X}{w_b:02X} delta {delta}")
          if delta < 120:
              break

      assert delta is not None and delta < 120, (
          f"the Omarchy session came up but never looked like its wallpaper "
          f"(delta {delta} after 120s) -- the entry point loaded, the desktop "
          "did not.")

      # #1537: the late-start window kills a renderer owed cannot reach; never open it.
      late = machine.succeed("journalctl -b --no-pager | grep -c 'owe-render has no socket after' || true").strip()
      assert late == "0", f"owed opened owe's late-start window {late} time(s) (#1537)"
      print("the Omarchy session renders its desktop beside a foreign hyprland.lua")

      # ---- #2205: the user's own file manager, as the compositor sees it ----
      import json, time
      tree = "${nodes.machine.programs.nixarchy.tree}"

      def desktop(name, body):
          machine.succeed(
              f"cat > /tmp/{name}.sh <<'PROBE_EOF'\n"
              "export XDG_RUNTIME_DIR=/run/user/1000\n"
              "export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -1)\n"
              "export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus\n"
              + body + "\nPROBE_EOF")
          return machine.succeed(f"su omarchy -c 'bash /tmp/{name}.sh'")

      def clients():
          # hyprctl gives up after 5 s (exit 6) while Hyprland is busy; ask again, three times at most.
          # It says so on stdout, so only a good answer is passed on.
          return json.loads(desktop(
              "clients", 'for _ in 1 2 3; do o=$(hyprctl clients -j) && { echo "$o"; break; }; done'))

      def classes():
          return [(c.get("class") or "").lower() for c in clients()]

      def wait_class(match, what):
          for _ in range(60):
              found = [c for c in classes() if match(c)]
              if found:
                  return found
              time.sleep(1)
          raise AssertionError(f"{what}: no window appeared; classes {classes()}")

      def close_class(match):
          for c in clients():
              if match((c.get("class") or "").lower()):
                  desktop("close", 'hyprctl dispatch "hl.dsp.window.close({ window = \\"address:'
                          + c["address"] + '\\" })" > /tmp/close.out 2>&1')

      # The chooser, on the first login: the activation set the line before the
      # session started, so the portal's first read is already gtk.
      portal_file = "/home/omarchy/.config/xdg-desktop-portal/hyprland-portals.conf"
      machine.succeed(f"grep -qx 'default=hyprland;gtk' {portal_file}")
      machine.succeed(f"grep -qx 'org.freedesktop.impl.portal.FileChooser=gtk' {portal_file}")
      desktop("probe", "GI_TYPELIB_PATH=${typelibs} ${python}/bin/python3 ${./portal-probe.py}"
              " > /tmp/portal-probe.out 2>&1 < /dev/null &")
      try:
          wait_class(lambda c: "portal-gtk" in c, "GTK file chooser")
      except AssertionError as exc:
          raise AssertionError(str(exc) + "; probe: "
                               + machine.execute("cat /tmp/portal-probe.out")[1]) from exc
      assert not any("folio" in c for c in classes()), f"Folio's chooser opened: {classes()}"
      # Closed until the probe hears back: a close sent while the dialog is
      # still mapping can be lost. GTK's portal answers a compositor close with
      # 2 ("ended another way"); only Folio's maps it to 1.
      for _ in range(30):
          close_class(lambda c: "portal-gtk" in c)
          if machine.execute("grep -qx 'response 2' /tmp/portal-probe.out")[0] == 0:
              break
          time.sleep(2)
      else:
          raise AssertionError("#2205: closing the GTK chooser gave no response 2; probe: "
                               + machine.execute("cat /tmp/portal-probe.out")[1]
                               + "; close: " + machine.execute("cat /tmp/close.out")[1]
                               + f"; classes {classes()}")
      machine.succeed(f"grep -qx 'default=hyprland;gtk' {portal_file}")
      print("#2205: the chooser is GTK's, and screen sharing's default line is intact")

      # Hyprland's own PATH puts $OMARCHY_PATH/bin first (envs.lua), so this is
      # where a binding finds its launcher, whatever a login shell's PATH says.
      desktop("resolve", "hyprctl dispatch 'hl.dsp.exec_cmd(\"sh -c \\\"command -v"
              " omarchy-launch-files omarchy-launch-files-cwd > /tmp/fm-path\\\"\")'")
      machine.wait_until_succeeds("test -s /tmp/fm-path", timeout=30)
      resolved = machine.succeed("cat /tmp/fm-path").split()
      assert resolved == [f"{tree}/bin/omarchy-launch-files", f"{tree}/bin/omarchy-launch-files-cwd"], (
          f"Hyprland resolves the launchers to {resolved}")
      for path in resolved:
          machine.succeed(f"grep -q standin-fm $(readlink -f {path})")
      print("#2205: Hyprland's PATH resolves both launchers to the stand-in's")

      # Both bindings, pressed. SUPER+SHIFT+F opens the stand-in and not Folio.
      machine.succeed("rm -f /tmp/standin-fm.args")
      machine.send_key("meta_l-shift-f")
      wait_class(lambda c: c == "standin-fm", "SUPER+SHIFT+F")
      assert not any("folio" in c for c in classes()), f"Folio opened: {classes()}"
      close_class(lambda c: c == "standin-fm")
      # Its window, not pgrep -f: that matches the su shell carrying the pattern.
      for _ in range(30):
          if "standin-fm" not in classes():
              break
          time.sleep(1)
      else:
          raise AssertionError(f"the stand-in's window did not close: {classes()}")

      # SUPER+ALT+SHIFT+F opens it in the focused terminal's directory.
      machine.succeed("install -d -m 0777 /tmp/fm-cwd")
      desktop("term", "hyprctl dispatch 'hl.dsp.exec_cmd(\"${pkgs.foot}/bin/foot --app-id fm-cwd-term"
              " --working-directory=/tmp/fm-cwd\")'")
      wait_class(lambda c: c == "fm-cwd-term", "the terminal")
      for _ in range(30):
          active = json.loads(desktop("active", "hyprctl activewindow -j"))
          if (active.get("class") or "") == "fm-cwd-term" and machine.execute(
                  f"pgrep -P {active['pid']}")[0] == 0:
              break
          time.sleep(1)
      else:
          raise AssertionError(f"the terminal never had focus and a shell: {active}")
      machine.succeed("rm -f /tmp/standin-fm.args")
      machine.send_key("meta_l-alt-shift-f")
      machine.wait_until_succeeds("test -s /tmp/standin-fm.args", timeout=60)
      args = machine.succeed("cat /tmp/standin-fm.args").strip()
      assert args == "/tmp/fm-cwd", f"the cwd binding passed {args!r}, not /tmp/fm-cwd"
      print("#2205: both bindings open the stand-in, the cwd one in the terminal's directory")

      # org.freedesktop.FileManager1 activates the stand-in's service. Its Exec
      # only touches a file and claims no name, so the call itself errors.
      desktop("dbus", "${pkgs.glib.bin}/bin/gdbus call --session --timeout 5"
              " --dest org.freedesktop.FileManager1 --object-path /org/freedesktop/FileManager1"
              " --method org.freedesktop.FileManager1.ShowItems \"['file:///tmp']\" ''' || true")
      machine.wait_until_succeeds("test -e /tmp/standin-fm.dbus", timeout=30)

      got = machine.succeed(
          "su omarchy -c 'XDG_CURRENT_DESKTOP=Hyprland"
          " XDG_DATA_DIRS=/run/current-system/sw/share:/etc/profiles/per-user/omarchy/share"
          " xdg-mime query default inode/directory'").strip()
      assert got == "standin-fm.desktop", f"folders open with {got!r}"
      print("#2205: FileManager1 and inode/directory reach the stand-in")
    '';
}
