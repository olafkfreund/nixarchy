{ inputs, pkgs }:
let
  probes = builtins.fromJSON (builtins.readFile ../data/update-launch.json);
  packages = inputs.self.packages.${pkgs.stdenv.hostPlatform.system};
  inherit (packages.update) pinned;
  # update.yml's launch job resolves each changed pkgs/apps file by meta.position (#1943).
  file =
    name:
    let
      pos = packages.${name}.meta.position or "";
      rel = builtins.elemAt (builtins.match "(.*-source/)?([^:]*)(:.*)?" pos) 1;
    in
    rel;
  misplaced = builtins.filter (n: file n != "pkgs/apps/${n}.nix") pinned;
in
assert pkgs.lib.assertMsg (
  builtins.attrNames probes == pinned
) "data/update-launch.json must map every pinned app";
assert pkgs.lib.assertMsg (misplaced == [ ]) (
  "these pinned apps' meta.position is not their pkgs/apps file, so update.yml's launch job refuses them: "
  + toString (map (n: "${n} -> ${file n}") misplaced)
);
pkgs.runCommand "nixarchy-update-launch"
  {
    nativeBuildInputs = [
      pkgs.python3
      pkgs.jq
    ];
    UPDATE_WORKFLOW = ../.github/workflows/update.yml;
    UPDATE_VM_TEST = ./update-launch-vm.nix;
  }
  ''
    python3 ${./update-launch-fixture.py} ${../.github/scripts/update-launch.py}
    touch $out
  ''
