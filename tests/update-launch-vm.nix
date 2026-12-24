{
  inputs,
  pkgs,
  names ? [ "omacut" ],
}:
let
  hasSddm = builtins.pathExists "${inputs.omarchy}/default/sddm";
  table = builtins.fromJSON (builtins.readFile ../data/update-launch.json);
  system = pkgs.stdenv.hostPlatform.system;
  apps = map (
    name:
    let
      row = table.${name} or (throw "update-launch-vm: unmapped ${name}");
      package = inputs.self.packages.${system}.${name};
    in
    assert pkgs.lib.assertMsg (row.kind == "gui") "update-launch-vm: ${name} is not a GUI probe";
    {
      inherit name package;
      inherit (row) class;
      command = "${package}/bin/${package.meta.mainProgram}";
    }
  ) names;
in
pkgs.testers.runNixOSTest {
  name = "nixarchy-update-launch-vm";
  # The login waits for the greeter by its text, as tests/session.nix does.
  enableOCR = true;
  nodes.machine =
    { config, lib, ... }:
    {
      imports = [
        inputs.self.nixosModules.nixarchy
        inputs.home-manager.nixosModules.home-manager
      ];
      programs.nixarchy = {
        enable = true;
        user = lib.mkIf (!hasSddm) "omarchy";
        greeterThemeUser = "omarchy";
        flake = "/etc/nixos";
      };
      services.displayManager.sddm.wayland.compositorCommand = lib.mkIf hasSddm (
        lib.mkForce (
          "${config.programs.hyprland.package}/bin/Hyprland --config "
          + "${config.programs.nixarchy.package}/share/omarchy/default/sddm/hyprland.lua"
        )
      );
      boot.plymouth.enable = lib.mkForce false;
      environment.sessionVariables.WLR_RENDERER_ALLOW_SOFTWARE = "1";
      environment.systemPackages = map (app: app.package) apps;
      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        sharedModules = [ inputs.self.homeManagerModules.nixarchy ];
        users.omarchy = {
          programs.nixarchy.enable = true;
          home.stateVersion = "25.05";
        };
      };
      users.users.omarchy = {
        isNormalUser = true;
        uid = 1000;
        password = "omarchy";
        extraGroups = [
          "video"
          "input"
        ];
      };
      virtualisation = {
        memorySize = 3072;
        cores = 2;
      };
      system.activationScripts.testFlakeDir = ''
        mkdir -p /etc/nixos
        chmod 0777 /etc/nixos
      '';
    };

  testScript = ''
    ${builtins.readFile ./greeter-drawn.py}
    from datetime import timedelta
    import importlib.util
    import json
    import os
    from pathlib import Path
    import shlex
    import time

    spec = importlib.util.spec_from_file_location("update_launch", "${../.github/scripts/update-launch.py}")
    assert spec is not None and spec.loader is not None, "update-launch.py did not load"
    launch = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(launch)
    apps = json.loads(${
      builtins.toJSON (builtins.toJSON (map (app: { inherit (app) name class command; }) apps))
    })

    machine.start()
    machine.wait_for_unit("display-manager.service")
    machine.wait_until_succeeds("loginctl list-sessions | grep greeter")
    drawn = ""
    for attempt in range(45):
        machine.sleep(4)
        machine.screenshot("greeter")
        drawn = machine.get_screen_text().strip()
        print(f"attempt {attempt}: greeter OCR {drawn!r}")
        if greeter_drawn(drawn):
            break
    assert greeter_drawn(drawn), (
        "the greeter never drew in 3 minutes: "
        + ("the screen was blank" if not drawn else "the screen showed boot console text, so keys would go to the console (#2337)"))
    # A key sent before the greeter reads input is lost (tests/keyboard-boot.nix), and one
    # lost password waited out the whole 900 s on a slow hosted runner: retype until it lands.
    authed = "loginctl list-sessions --no-legend | awk '$3 == \"omarchy\" {found=1} END {exit !found}'"
    def typed_in():
        for _ in range(20):
            if machine.execute(authed)[0] == 0:
                return True
            machine.sleep(1)
        return False

    for attempt in range(12):
        for _ in range(12):
            machine.send_key("backspace")
        machine.send_chars("omarchy\n")
        if typed_in():
            break
    else:
        raise AssertionError("the greeter never took the password in 12 tries")
    machine.wait_until_succeeds("systemctl is-active user@1000.service")
    machine.wait_until_succeeds("test -S /run/user/1000/hypr/$(ls -t /run/user/1000/hypr | head -1)/.socket.sock", timeout=90)

    def desktop(command):
        prefix = ("export XDG_RUNTIME_DIR=/run/user/1000 "
                  "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus "
                  "HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -1); ")
        return "su omarchy -c " + shlex.quote(prefix + command)

    def clients():
        return json.loads(machine.succeed(desktop("hyprctl clients -j")))

    def query_clients(limit):
        timeout = timedelta(microseconds=int(limit * 1_000_000))
        if not timeout:
            return 124, "remaining readiness budget is below driver timeout resolution"
        command = (
            "ipc_error=$(mktemp) || exit; trap 'rm -f \"$ipc_error\"' EXIT; "
            f"timeout --foreground --signal=KILL {timeout.total_seconds():.6f}s "
            "hyprctl clients -j 2>\"$ipc_error\" || { "
            "status=$?; head -c 200 \"$ipc_error\"; exit \"$status\"; }"
        )
        status, output = machine.execute(desktop(command), timeout=timeout)
        # GNU timeout reports its forced SIGKILL as 137.
        return (124 if status == 137 else status), output

    failures = []
    verdicts = {}
    for index, app in enumerate(apps):
        name = app["name"]
        before = launch.wait_for_clients(query_clients) if index == 0 else clients()
        script = "/tmp/launch-" + name + ".sh"
        log = "/tmp/launch-" + name + ".log"
        command = ("#!/bin/sh\n"
                   "echo $$ > /tmp/launch-" + name + ".pid\n"
                   "export XDG_CONFIG_HOME=/tmp/profile-" + name + "/config\n"
                   "export XDG_DATA_HOME=/tmp/profile-" + name + "/data\n"
                   "exec " + shlex.quote(app["command"]) + " >" + log + " 2>&1\n")
        machine.succeed("printf '%s' " + shlex.quote(command) + " > " + script + " && chmod 755 " + script)
        # Hyprland's Lua config takes a Lua dispatch, as tests/session.nix sends.
        machine.succeed(desktop("hyprctl dispatch " + shlex.quote(f'hl.dsp.exec_cmd("sh {script}")')))
        pid = 0
        opened = []
        try:
            machine.wait_for_file("/tmp/launch-" + name + ".pid", timeout=15)
            pid = int(machine.succeed("cat /tmp/launch-" + name + ".pid"))
            deadline = time.monotonic() + 45
            while time.monotonic() < deadline:
                opened = clients()
                if any(c.get("address") not in {b.get("address") for b in before}
                       and c.get("class", "").lower() == app["class"].lower()
                       and c.get("pid") == pid for c in opened):
                    break
                time.sleep(1)
            else:
                raise AssertionError("no new app-owned window within 45 seconds")
            time.sleep(10)
            settled = clients()
            alive = {pid} if machine.execute("kill -0 " + str(pid))[0] == 0 else set()
            assert launch.observed(before, opened, settled, app["class"], alive), "window or process did not survive settle"
            print("launch-verdict " + name + " PASS")
            verdicts[name] = "PASS"
        except Exception as exc:
            print("launch-verdict " + name + " FAIL: " + str(exc))
            verdicts[name] = "FAIL"
            print("launcher log: " + machine.succeed("cat " + log + " || true"))
            print("clients: " + json.dumps(clients()))
            failures.append(name)
        finally:
            if pid:
                machine.succeed("pkill -P " + str(pid) + " || true; kill " + str(pid) + " 2>/dev/null || true")
    Path(os.environ["out"]).mkdir(exist_ok=True)
    (Path(os.environ["out"]) / "verdicts.json").write_text(json.dumps(verdicts))
    assert not failures, "launch failures: " + ", ".join(failures)
  '';
}
