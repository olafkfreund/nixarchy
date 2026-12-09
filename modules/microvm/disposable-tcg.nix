{
  config,
  lib,
  pkgs,
  ...
}:
{
  # Why: docs/internals/flake.md#two-runners-per-data-microvm-templates-nix-entry-b
  microvm = {
    cpu = "max";
    # The TSC follows instruction count, as the PIT does, so the kernel's PIT calibration cannot fail and hang boot (#2193).
    # Single-vCPU only: -icount puts every vCPU on one thread, about 3.4x slower to boot at four.
    qemu.extraArgs = lib.mkIf (config.microvm.vcpu == 1) [
      "-icount"
      "shift=auto"
    ];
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
