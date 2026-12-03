# Opt-in harness for tests/bench/microvm-readiness.py, never a CI check.
{
  nixarchy,
  system ? "x86_64-linux",
  registered ? false,
  seed ? true,
}:
let
  inherit (nixarchy.inputs) nixpkgs;
  runners = nixarchy.packages.${system};
in
nixpkgs.lib.nixosSystem {
  inherit system;
  modules = [
    nixarchy.nixosModules.default
    (
      { lib, pkgs, ... }:
      {
        system.stateVersion = "26.05";
        networking.hostName = "microvm-readiness";
        services.getty.autologinUser = "benchmark";
        users.users.benchmark.isNormalUser = true;
        programs.nixarchy = {
          enable = true;
          user = "benchmark";
          services.microvm.prebuiltRunners = lib.optionalAttrs registered {
            shell = [ "tcg" ];
            hyprland = [ "tcg" ];
          };
        };
        environment.etc."nixarchy/microvm-readiness-test-host".text = "disposable";
        environment.systemPackages = [
          pkgs.strace
          (pkgs.writeShellScriptBin "microvm-readiness" ''
            exec ${pkgs.python3}/bin/python3 ${./microvm-readiness.py} "$@"
          '')
        ];
        system.extraDependencies = lib.optionals seed [
          runners.microvm-shell-tcg
          runners.microvm-hyprland-tcg
        ];
        virtualisation.vmVariant.virtualisation = {
          useNixStoreImage = true;
          writableStore = true;
          writableStoreUseTmpfs = false;
          sharedDirectories = lib.mkForce { };
          diskSize = 64 * 1024;
          memorySize = 8192;
          cores = 4;
          graphics = false;
        };
      }
    )
  ];
}
