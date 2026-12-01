{
  inputs,
  pkgs,
  mkMicrovm,
}:
let
  system = pkgs.stdenv.hostPlatform.system;
  vm = inputs.self.packages.${system}.nixarchy-vm;
  runner = mkMicrovm {
    inherit system;
    template = ../modules/microvm/templates/shell.nix;
    modules = [
      ../modules/microvm/work-slots.nix
      {
        microvm.cpu = "max";
        microvm.qemu.machineOpts = {
          accel = "tcg";
          acpi = "on";
          "mem-merge" = "on";
          pcie = "on";
          pit = "on";
          pic = "on";
          rtc = "on";
          usb = "off";
        };

        systemd.services.work-slot-probe = {
          wantedBy = [ "multi-user.target" ];
          after = [ "nixarchy-work-mounts.service" ];
          serviceConfig = {
            Type = "oneshot";
            User = "dev";
            StandardOutput = "journal+console";
            ExecStopPost = "+${pkgs.systemd}/bin/systemctl --no-block poweroff";
          };
          script = ''
            set -eu
            test "$(cat /srv/share/f)" = original
            test "$(cat /srv/writable/f)" = writable
            echo changed > /srv/share/f
            echo new > /srv/share/g
            test "$(cat /srv/share/f)" = changed
            test "$(cat /srv/share/g)" = new
            test "$(cat /mnt/.work/0/f)" = original
            if (echo raw >> /mnt/.work/0/f) 2>/dev/null; then
              echo 'the raw read-only virtiofs slot accepted a write' >&2
              exit 1
            fi
            echo guest-write > /srv/writable/from-guest
            echo ok > /mnt/host/result
          '';
        };
      }
    ];
  };
in
pkgs.testers.runNixOSTest {
  name = "nixarchy-microvm-work-slots";

  nodes.machine = {
    users.users.alice = {
      isNormalUser = true;
      uid = 1000;
    };
    virtualisation = {
      memorySize = 4096;
      cores = 4;
    };
  };

  testScript = ''
    machine.wait_for_unit("multi-user.target")
    vm_dir = "/home/alice/.local/state/nixarchy/microvm/probe"
    machine.succeed(f"runuser -u alice -- mkdir -p {vm_dir}/share /home/alice/ro /home/alice/rw")
    machine.succeed("runuser -u alice -- sh -c 'echo original > /home/alice/ro/f; echo writable > /home/alice/rw/f'")
    machine.succeed(f"runuser -u alice -- ln -s ${runner} {vm_dir}/current")
    machine.succeed(
        "runuser -u alice -- sh -c 'printf \"%s\\t%s\\t%s\\t%s\\n\" "
        "work0 /home/alice/ro /srv/share ro work1 /home/alice/rw /srv/writable rw "
        f"> {vm_dir}/work'"
    )
    before = machine.succeed("sha256sum /home/alice/ro/f")

    machine.succeed(
        "timeout -k 10 1200 runuser -u alice -- env XDG_STATE_HOME=/home/alice/.local/state "
        "${vm}/bin/nixarchy-vm run --prebuilt probe </dev/null",
        timeout=1250,
    )

    assert machine.succeed(f"cat {vm_dir}/share/result").strip() == "ok"
    assert machine.succeed("sha256sum /home/alice/ro/f") == before
    machine.succeed("test ! -e /home/alice/ro/g")
    machine.succeed("test \"$(cat /home/alice/rw/from-guest)\" = guest-write")
  '';
}
