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
        microvm = {
          mem = 1024;
          cpu = "max";
          qemu.machineOpts = {
            accel = "tcg";
            acpi = "on";
            "mem-merge" = "on";
            pcie = "on";
            pit = "on";
            pic = "on";
            rtc = "on";
            usb = "off";
          };
        };

        # A tag no device offers; QEMU's work0 device and its daemon stay.
        fileSystems."/mnt/.work/0".device = pkgs.lib.mkForce "nixarchy-no-such-tag";

        systemd.services.work-slot-probe = {
          wantedBy = [ "multi-user.target" ];
          after = [ "nixarchy-work-mounts.service" ];
          path = [ pkgs.util-linux ];
          serviceConfig = {
            Type = "oneshot";
            User = "dev";
            StandardOutput = "journal+console";
            ExecStopPost = "+${pkgs.systemd}/bin/systemctl --no-block poweroff";
          };
          script = ''
            set -eu
            # Slot 0 really failed, and the later shares mounted anyway (#2024).
            systemctl is-failed --quiet 'mnt-.work-0.mount'
            ! mountpoint -q /mnt/.work/0 || exit 1
            ! mountpoint -q /srv/broken || exit 1
            systemctl is-active --quiet local-fs.target
            systemctl is-active --quiet nixarchy-work-mounts.service
            mountpoint -q /srv/share
            mountpoint -q /srv/writable
            test "$(cat /srv/share/f)" = original
            test "$(cat /srv/writable/f)" = writable
            echo changed > /srv/share/f
            echo new > /srv/share/g
            test "$(cat /srv/share/f)" = changed
            test "$(cat /srv/share/g)" = new
            test "$(cat /mnt/.work/1/f)" = original
            if (echo raw >> /mnt/.work/1/f) 2>/dev/null; then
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
# Boot the TCG guest directly so this check does not depend on nested emulation.
pkgs.runCommand "nixarchy-microvm-work-slots" { } ''
  export HOME="$TMPDIR/home"
  export XDG_STATE_HOME="$TMPDIR/state"
  mkdir -p "$HOME/broken" "$HOME/ro" "$HOME/rw"
  echo original > "$HOME/ro/f"
  echo writable > "$HOME/rw/f"

  vm=${vm}/bin/nixarchy-vm
  "$vm" create probe --share "$HOME/broken:/srv/broken" \
    --share "$HOME/ro:/srv/share" --share "$HOME/rw:/srv/writable:rw"
  vm_dir="$XDG_STATE_HOME/nixarchy/microvm/probe"
  ln -s ${runner} "$vm_dir/current"
  before=$(sha256sum "$HOME/ro/f")

  if ! timeout -k 10 600 "$vm" run --prebuilt probe </dev/null >runner.log 2>&1; then
    tail -100 runner.log
    exit 1
  fi
  if [ "$(cat "$vm_dir/share/result")" != ok ]; then
    tail -100 runner.log
    exit 1
  fi
  test "$(sha256sum "$HOME/ro/f")" = "$before"
  test ! -e "$HOME/ro/g"
  test "$(cat "$HOME/rw/from-guest")" = guest-write
  touch "$out"
''
