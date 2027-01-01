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

    def since_cursor(match):
        return machine.succeed(f"journalctl -b --no-pager --after-cursor='{cursor}' {match}")

    # logind records a session start; this test's own --machine call above opened one.
    new_session = "-o cat MESSAGE_ID=8d45620c1a4348dbb17410da57c60c66"
    seen_before = machine.succeed(f"journalctl -b --no-pager {new_session}")
    assert "alice" in seen_before, f"the journal does not show session starts: {seen_before!r}"
    cursor = machine.succeed("journalctl -n0 --show-cursor").split("-- cursor: ")[1].strip()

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

    # #2274: the wake opens no login session, and starts nothing for bob. Read both before judging either.
    machine.wait_until_succeeds(
        "systemctl show -p ActiveState --value nixarchy-gvfs-sleep.service | grep -x inactive", timeout=60)
    machine.succeed("journalctl --sync")
    opened = since_cursor(new_session)
    bob = since_cursor("-o cat _PID=1 UNIT=user@1001.service")
    print(f"sessions opened by the wake: {opened!r}; bob's user manager: {bob!r}")
    assert "user" not in opened, f"the wake opened a login session: {opened}"
    assert "tart" not in bob, f"the wake started a logged-out user's manager: {bob}"
  '';
}
