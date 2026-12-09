{
  config,
  lib,
  pkgs,
  ...
}:
let
  hostPkgs = config.microvm.vmHostPackages;
  # microvm-run runs on the host, so the helper is the host's build.
  tscKhz = hostPkgs.runCommandCC "tsc-khz" { } ''
    mkdir -p $out/bin
    $CC -O2 -Wall -Werror ${./tsc-khz.c} -o $out/bin/tsc-khz
  '';
  # lib/runners/qemu.nix's own -append; checks.microvm-template fails if they differ.
  console = lib.optionalString config.microvm.qemu.serialConsole "earlyprintk=ttyS0 console=ttyS0";
  cmdline = "${console} reboot=t panic=-1 ${toString config.microvm.kernelParams}";
in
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
    # Several vCPUs: the guest gets the host's TSC rate, so a failed PIT calibration cannot hang boot (#2193).
    # QEMU keeps the last -append; a failed measurement adds nothing.
    preStart =
      lib.mkIf
        (
          config.microvm.vcpu > 1
          && pkgs.stdenv.hostPlatform.isx86_64
          && hostPkgs.stdenv.hostPlatform.isx86_64
        )
        ''
          if khz=$(${tscKhz}/bin/tsc-khz); then
            set -- -append ${lib.escapeShellArg cmdline}" tsc_early_khz=$khz" "$@"
          fi
        '';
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
