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
      pkgs.git
      pkgs.python3
      pkgs.jq
    ];
    UPDATE_WORKFLOW = ../.github/workflows/update.yml;
    UPDATE_VM_TEST = ./update-launch-vm.nix;
  }
  ''
    python3 ${./update-launch-fixture.py} ${../.github/scripts/update-launch.py}
    # Every guard's mutation must turn the fixture red; exit 2 means it no longer applies.
    mutations=$(python3 ${./update-launch-fixture.py} ${../.github/scripts/update-launch.py} list)
    test "$(wc -l <<< "$mutations")" -ge 15
    for m in $mutations; do
      rc=0
      python3 ${./update-launch-fixture.py} ${../.github/scripts/update-launch.py} "$m" > /dev/null 2>&1 || rc=$?
      [ "$rc" = 1 ] || { echo "FAIL: mutation $m left the fixture at exit $rc, not red" >&2; exit 1; }
    done
    touch $out
  ''
