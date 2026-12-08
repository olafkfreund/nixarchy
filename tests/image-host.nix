{ inputs, pkgs }:
# The VM image's host evaluates with no account (#2158): installer/host.nix and
# modules/greetd.nix step aside only under firstboot with no user, and the
# image carries the per-user build inputs its offline first-boot switch needs.
# Integers, not drvPaths: see tests/AGENTS.md on drvPaths as build inputs.
let
  inherit (inputs.nixpkgs) lib;
  image = inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    specialArgs = { inherit inputs; };
    modules = [
      inputs.self.nixosModules.nixarchy
      inputs.home-manager.nixosModules.home-manager
      inputs.disko.nixosModules.disko
      {
        imports = [
          (import ../installer/host.nix {
            hostname = "nixarchy";
            username = null;
          })
          (import ../installer/disk-config.nix {
            device = "/dev/vda";
            encrypt = false;
          })
          ../installer/template/host-image/configuration.nix
        ];
      }
    ];
  };
  inherit (image) config;
  normal = lib.filter (user: user.isNormalUser) (lib.attrValues config.users.users);
  # main's Omarchy pin logs in through SDDM and Edge through greetd: both are
  # asked, whichever this pin defaults to.
  backend =
    name:
    (image.extendModules {
      modules = [ { programs.nixarchy.displayManagerBackend = name; } ];
    }).config;
  greetd = backend "greetd";
  sddm = backend "sddm";
  marker = "/var/lib/nixarchy/provisioned";
in
pkgs.runCommand "nixarchy-image-host"
  {
    toplevel = builtins.stringLength (
      builtins.unsafeDiscardStringContext config.system.build.toplevel.drvPath
    );
    normalUsers = lib.length normal;
    homes = lib.length (lib.attrNames config.home-manager.users);
    firstboot = lib.boolToString config.programs.nixarchy.firstboot.enable;
    greetdFailed = lib.concatMapStringsSep "; " (a: a.message) (
      lib.filter (a: !a.assertion) greetd.assertions
    );
    greetdGate = greetd.systemd.services.greetd.unitConfig.ConditionPathExists or "";
    sddmGate = sddm.systemd.services.display-manager.unitConfig.ConditionPathExists or "";
    wizardGate = config.systemd.services.nixarchy-firstboot.unitConfig.ConditionPathExists;
    tty = config.systemd.services.nixarchy-firstboot.serviceConfig.TTYPath;
    # Built: shellcheck, and the guard that every extracted question exists.
    wizard = config.system.build.nixarchyFirstboot;
    carried =
      lib.length config.system.extraDependencies - lib.length (inputs.self.lib.inputSources inputs);
  }
  ''
    fail() { echo "FAIL: $*"; exit 1; }
    [ "$toplevel" -gt 0 ] || fail "the image host's toplevel did not evaluate"
    [ "$normalUsers" = 0 ] || fail "the image host declares $normalUsers normal account(s); first boot creates the only one"
    [ "$homes" = 0 ] || fail "the image host instantiates $homes Home Manager user(s)"
    [ "$firstboot" = true ] || fail "the image template does not enable firstboot"
    [ -z "$greetdFailed" ] || fail "under greetd: $greetdFailed"
    [ "$greetdGate" = ${marker} ] || fail "greetd starts without an account (ConditionPathExists='$greetdGate')"
    [ "$sddmGate" = ${marker} ] || fail "SDDM starts without an account (ConditionPathExists='$sddmGate')"
    [ "$wizardGate" = '!${marker}' ] || fail "the wizard is not gated on the marker's absence: '$wizardGate'"
    [ "$tty" = /dev/tty1 ] || fail "the wizard is on $tty, not tty1"
    [ -x "$wizard/bin/nixarchy-firstboot" ] || fail "no wizard was built"
    [ "$carried" -gt 0 ] || fail "the image carries no per-user build inputs; its offline first-boot switch would have nothing to build with"
    echo "the image host evaluates with no account, and carries $carried per-user build inputs"
    touch $out
  ''
