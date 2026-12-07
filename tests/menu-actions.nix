{ inputs, pkgs }:
# Every visible menu row's action, followed into the scripts it runs, against
# the reasons in data/menu-actions.nix (#1304). See
# .github/scripts/check-menu-actions.py for what it can and cannot see.
let
  # The same machine menu-verbs reads, so both checks see the same rows.
  eval = inputs.self.nixosConfigurations.reference.extendModules {
    modules = [
      {
        programs.nixarchy.services.boxes.enable = true;
        programs.nixarchy.services.devenv.enable = true;
      }
    ];
  };
  shipped = pkgs.nixarchy-omarchy or pkgs.omarchy;
  isEdge = import ../pkgs/omarchy/is-quattro.nix pkgs.lib shipped.version;
in
pkgs.runCommand "nixarchy-menu-actions"
  {
    nativeBuildInputs = [ pkgs.python3 ];
    menu = eval.config.environment.etc."nixarchy/omarchy-menu.jsonc".source;
    bin = "${shipped}/share/omarchy/bin";
    upstream = inputs.omarchy;
    entries = pkgs.writeText "menu-actions.json" (
      builtins.toJSON (
        import ../data/menu-actions.nix {
          inherit (pkgs) lib;
          inherit (inputs) omarchy;
        }
      )
    );
    script = ../.github/scripts/check-menu-actions.py;
    ledger = ../.github/scripts/check-bin-ledger.py;
    # The upstreamFile / upstreamMissing gate, against fixture trees (#2155).
    fixtures = ./ledger-gate-fixtures.py;
  }
  ''
    python3 -B $script --no-pending ${pkgs.lib.optionalString isEdge "--edge"} --menu "$menu" --bin "$bin" --entries "$entries" --ledger-script "$ledger" --upstream "$upstream"
    python3 -B $fixtures menu-actions $script $ledger
    touch $out
  ''
