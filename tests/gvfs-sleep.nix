{ pkgs }:
# The gvfs mount is gone when the kernel freezes processes, and back after (#2459).
# Why: docs/internals/tests/vm-boot.md#gvfs-sleep
pkgs.testers.runNixOSTest {
  name = "nixarchy-gvfs-sleep";

  nodes.machine =
    { config, ... }:
    {
      services.gvfs.enable = true;
      users.users.alice = {
        isNormalUser = true;
        uid = 1000;
        linger = true;
      };
      users.users.bob = {
        isNormalUser = true;
        uid = 1001;
      };
      systemd.services = {
        # The unit the desktop runs, not a copy.
        nixarchy-gvfs-sleep = import ../modules/gvfs-sleep.nix { inherit config pkgs; };
        # What is mounted at the last moment before the freeze.
        observe-sleep = {
          wantedBy = [ "systemd-suspend.service" ];
          after = [ "sleep.target" ];
          before = [ "systemd-suspend.service" ];
          serviceConfig.Type = "oneshot";
          script = "cat /proc/1/mountinfo > /var/lib/mounts-before-freeze";
        };
      };
    };

  testScript = ''
    # /proc, never the path: touching the mount could start gvfs by itself.
    mounted = "grep -F ' - fuse.gvfsd-fuse ' /proc/1/mountinfo"

    machine.wait_for_unit("user@1000.service")
    machine.succeed("systemctl --user --machine=alice@ start gvfs-daemon.service")
    machine.wait_until_succeeds(mounted, timeout=60)

    # bob logged out, but his socket file is still there, as after a logout just before the freeze.
    machine.succeed(
        "install -d -m 700 -o bob -g users /run/user/1001",
        "${pkgs.python3}/bin/python3 -c "
        "'import socket; socket.socket(socket.AF_UNIX).bind(\"/run/user/1001/bus\")'",
        "test -S /run/user/1001/bus")
    machine.fail("systemctl is-active user@1001.service")

    # This test's own --machine call above opened one.
    bridges_before = int(machine.succeed("journalctl -b --no-pager | grep -cF systemd-stdio-bridge || true"))

    # Freeze and thaw every process, without powering off.
    machine.succeed("echo freezer > /sys/power/pm_test")
    machine.succeed("systemctl start --wait systemd-suspend.service")
    assert machine.succeed("cat /sys/power/suspend_stats/success").strip() != "0", (
        "the kernel never froze anything, so this proves nothing: "
        + machine.succeed("journalctl -b -k --no-pager | tail -20"))

    seen = machine.succeed("cat /var/lib/mounts-before-freeze")
    assert " / / " in seen, f"the observer recorded no mounts at all: {seen!r}"
    assert "fuse.gvfsd-fuse" not in seen, f"gvfs was still mounted at the freeze: {seen}"

    machine.wait_until_succeeds(mounted, timeout=60)

    # #2274: the wake opens no login session, and starts nothing for bob.
    machine.sleep(5)
    bridges = machine.succeed("journalctl -b --no-pager | grep -F systemd-stdio-bridge || true")
    assert len(bridges.splitlines()) == bridges_before, f"the wake opened a login session: {bridges}"
    machine.fail("systemctl is-active user@1001.service")
  '';
}
