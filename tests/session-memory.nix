{
  inputs,
  pkgs,
}:
# The kernel kills the shell for lack of memory, and the desktop goes on (#2462).
# Why: docs/internals/tests/vm-boot.md#session-memory
let
  desktop =
    memorySize: extra:
    { lib, ... }:
    {
      imports = [
        inputs.self.nixosModules.nixarchy
        inputs.home-manager.nixosModules.home-manager
        extra
      ];
      programs.nixarchy = {
        enable = true;
        user = "omarchy";
      };
      services.displayManager.autoLogin = {
        enable = true;
        user = "omarchy";
      };
      boot.plymouth.enable = lib.mkForce false;
      environment = {
        sessionVariables.WLR_RENDERER_ALLOW_SOFTWARE = "1";
        systemPackages = [ pkgs.foot ];
      };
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
      };
      virtualisation = {
        inherit memorySize;
        cores = 2;
      };
    };
  test = pkgs.testers.runNixOSTest (
    { config, ... }:
    {
      name = "nixarchy-session-memory";

      nodes = {
        small = desktop 4096 { };
        big = desktop 16384 { };
        # The user's own values, written without mkForce.
        own = desktop 4096 {
          systemd.user.slices.session.sliceConfig.MemoryMin = "256M";
          systemd.user.services."${unit config}".serviceConfig.OOMPolicy = "stop";
        };
      };

      testScript = ''
        import json

        UNIT = "${unit config}"
        USER = "systemctl --user -M omarchy@.host "
        ROOT = "/sys/fs/cgroup"
        GIB = 1024**3


        def hypr(node, what):
            return json.loads(node.succeed(
                f"runuser -u omarchy -- env XDG_RUNTIME_DIR=/run/user/1000 hyprctl -i 0 {what} -j"))


        def compositor(node):
            return hypr(node, "instances")[0]["pid"]


        def shells(node):
            """Whoever draws the bar. Not every surface: a restart shows a cover from another service."""
            return {
                surface["pid"]
                for monitor in hypr(node, "layers").values()
                for level in monitor["levels"].values()
                for surface in level
                if surface["namespace"] == "omarchy-bar"
            }


        def group(node, pid):
            return node.succeed(f"cut -d: -f3 /proc/{pid}/cgroup").strip()


        def windows(node):
            return {c["pid"] for c in hypr(node, "clients") if c["class"] == "foot"}


        def wait(node, what, check):
            """Hyprland may not answer yet, so an error is a no."""
            def attempt(_last):
                try:
                    return bool(check())
                except Exception:
                    return False
            with node.nested(f"waiting for {what}"):
                retry(attempt, timeout_seconds=180)


        def kill_shell(node):
            """Lets the kernel choose the shell, as when memory runs out."""
            shell = max(shells(node))
            home = group(node, shell)
            assert home == group(node, compositor(node)), f"the shell is not in the desktop's service: {home}"
            node.succeed("sysctl -w vm.panic_on_oom=0")  # the test framework sets 2, NixOS leaves 0
            node.succeed(f"echo 1000 > /proc/{shell}/oom_score_adj")
            node.succeed("echo f > /proc/sysrq-trigger")
            node.wait_until_succeeds(f"journalctl -k -b --no-pager | grep -F 'Killed process {shell} '", timeout=30)
            return shell


        nodes = [small, big, own]
        start_all()
        for node in nodes:
            wait(node, "the shell", lambda: shells(node))
            # The first login's hook restarts the shell once; that must not pass for a recovery.
            node.wait_until_succeeds("journalctl -b --no-pager | grep 'omarchy-hook' >&2", timeout=60)
            node.wait_until_fails("pgrep -u omarchy -f 'omarchy-hook post-boot'", timeout=180)
            wait(node, "the shell after the hook", lambda: shells(node))
            node.succeed(
                "systemd-run --user -M omarchy@.host --slice=app-graphical.slice --unit=program "
                "/run/current-system/sw/bin/foot")
            wait(node, "the program's window", lambda: windows(node))

        with subtest("O2, O3: every level has its protection, and a user's value wins"):
            for node in nodes:
                assert "memory_recursiveprot" in node.succeed(f"grep ' {ROOT} ' /proc/mounts")
                path = group(node, compositor(node))
                assert UNIT.split("@")[0] in path.rsplit("/", 1)[1], f"another service runs Hyprland: {path}"
                levels = path.strip("/").split("/")
                assert levels[:4] == ["user.slice", "user-1000.slice", "user@1000.service", "session.slice"], path
                total = int(node.succeed("awk '/^MemTotal/{print $2}' /proc/meminfo")) * 1024
                for depth in 1, 2, 3:
                    got = int(node.succeed(f"cat {ROOT}/{'/'.join(levels[:depth])}/memory.min"))
                    assert got == GIB, f"{levels[depth - 1]}: {got}"
                session = f"{ROOT}/{'/'.join(levels[:4])}"
                got = int(node.succeed(f"cat {session}/memory.min"))
                want = 256 * 1024**2 if node is own else total / 8
                assert abs(got - want) < 1024**2, f"session.slice keeps {got}, not {want}"
                assert node.succeed(f"cat {session}/memory.swap.max").strip() == "0"
                assert node.succeed(f"cat {session}/cpu.weight").strip() == "500"

        with subtest("O1: the desktop goes on when the kernel kills the shell"):
            for node in small, big:
                before, program = compositor(node), windows(node)
                old = kill_shell(node)
                wait(node, "a new shell", lambda: shells(node) - {old})
                new = max(shells(node) - {old})
                assert group(node, new) == group(node, before), "the new shell is outside the desktop's service"
                node.wait_until_succeeds(
                    "runuser -l omarchy -c 'XDG_RUNTIME_DIR=/run/user/1000 omarchy-shell shell ping'", timeout=60)
                assert compositor(node) == before, "Hyprland was restarted"
                assert windows(node) == program, "the program was closed"

        with subtest("O3: with the user's OOMPolicy=stop the desktop ends"):
            before = compositor(own)
            kill_shell(own)
            own.wait_until_fails(f"test -d /proc/{before}", timeout=60)
      '';
    }
  );
  # uwsm's session, or Omarchy's own where nixarchy has it.
  unit =
    config: if config.nodes.small.programs.hyprland.withUWSM then "wayland-wm@" else "omarchy-hyprland";
in
test
