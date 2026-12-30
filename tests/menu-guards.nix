{ inputs, pkgs }:
# The menu's guards, judged by the menu's own model (#1301). The guard batch
# once defined omarchy-pkg-present from pacman, and nixarchy's `disabled`
# was dropped by stable's normalizeItem; the old check ran each condition
# with bash -c and so could see neither. Two worlds differ only in what is
# on PATH. Menu.qml is not exercised: dimming and blocked clicks are QML.
# Why: docs/internals/tests/menu.md#menu-guards-runs-the-menu-s-model-not-the-strings
let
  cfg = inputs.self.nixosConfigurations.reference.config.programs.nixarchy;
  basePath = pkgs.lib.makeBinPath [
    pkgs.coreutils
    pkgs.gnugrep
    pkgs.gawk
    pkgs.bash
  ];
in
pkgs.runCommand "nixarchy-menu-guards" { } ''
  ${pkgs.nodejs}/bin/node ${./menu-guards.js} \
    ${cfg.tree} \
    ${cfg.package}/share/omarchy/default/omarchy/omarchy-menu.jsonc \
    ${basePath} "$TMPDIR/worlds" ${pkgs.bash}/bin/bash
  # Voxtype's row is ours under the id this Omarchy has, and there is no second one (#2281).
  grep -v '^ *//' ${cfg.tree}/default/omarchy/omarchy-menu.jsonc | ${pkgs.jq}/bin/jq -c \
    '[to_entries[] | select(.key | test("^setup\\..*\\.voxtype$"))] | map({key, action: .value.action})' > voxtype
  ${pkgs.jq}/bin/jq -e 'length == 1 and (.[0].action | contains("nixarchy-app-enable dictation"))' voxtype || {
    echo "menu-guards: not one Voxtype row with nixarchy's action: $(cat voxtype)" >&2
    exit 1
  }
  touch $out
''
