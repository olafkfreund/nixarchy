{ inputs, pkgs }:
# A new shell started by a program older than the last update must end on this
# machine's tree, and one pointed at a checkout must be left alone (#2379).
let
  inherit (pkgs) lib;
  machine =
    (inputs.nixpkgs.lib.nixosSystem {
      inherit (pkgs.stdenv.hostPlatform) system;
      modules = [
        inputs.self.nixosModules.nixarchy
        inputs.home-manager.nixosModules.home-manager
        {
          programs = {
            nixarchy.enable = true;
            zsh.enable = true;
            fish.enable = true;
          };
          boot.loader.grub.device = "/dev/sda";
          fileSystems."/" = {
            device = "/dev/sda1";
            fsType = "ext4";
          };
          system.stateVersion = "25.05";
        }
      ];
    }).config;
  tree = "${machine.programs.nixarchy.tree}";
  lines = import ../modules/shell-tree.nix tree;

  # hook: the lines alone. full: everything the system runs. without: the same
  # with the lines taken out, which is what O2 is compared with.
  files =
    shell: text:
    let
      full = machine.programs.${shell}.interactiveShellInit;
      without = lib.replaceStrings [ text ] [ "" ] full;
    in
    assert lib.assertMsg (without != full) "${shell} startup does not contain the tree lines";
    ''
      cp ${pkgs.writeText "${shell}-hook" text} ${shell}.hook
      cp ${pkgs.writeText "${shell}-full" full} ${shell}.full
      cp ${pkgs.writeText "${shell}-without" without} ${shell}.without
    '';
in
pkgs.runCommand "nixarchy-stale-shell-tree"
  {
    nativeBuildInputs = [
      pkgs.zsh
      pkgs.fish
      pkgs.gawk
      pkgs.gnugrep
    ];
  }
  ''
    export TEST_BASH=${lib.getExe pkgs.bashInteractive}
    export TREE=${tree} PACKAGE=${machine.programs.nixarchy.package}/share/omarchy
    ${files "bash" lines.posix}
    ${files "zsh" lines.posix}
    ${files "fish" lines.fish}
    bash ${./stale-shell-tree.sh}
    touch "$out"
  ''
