{
  config,
  lib,
  pkgs,
  ...
}:
{
  # Why: docs/internals/flake.md#two-runners-per-data-microvm-templates-nix-entry-b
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

  systemd.units."dev-ttyS0.device" =
    lib.mkIf (pkgs.stdenv.hostPlatform.isx86 && config.microvm.qemu.serialConsole)
      {
        overrideStrategy = "asDropin";
        text = ''
          [Unit]
          JobRunningTimeoutSec=180s
        '';
      };
}
