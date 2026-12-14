{ inputs, pkgs }:
# Every menu row nixarchy adds or retitles has a translation in every locale
# Omarchy ships, and the tree's merged catalogs carry it (#2260).
# Why: tests/AGENTS.md#menu-translations
let
  inherit (pkgs) lib;
  # Every condition in modules/apps.nix's overrideSpec turned on, plus one
  # declarative user retitle, which must win over every translation.
  eval = inputs.self.nixosConfigurations.reference.extendModules {
    modules = [
      {
        programs.nixarchy = {
          services.boxes.enable = true;
          services.devenv.enable = true;
          # A label, a renamed AI id, and a description alone (#2260).
          menu.extraEntries = {
            "system.lock".label = "My lock";
            "install.ai.amp".label = "My Amp";
            "system.shutdown".description = "My power off";
          };
        };
        virtualisation.podman.enable = true;
        services.snapper.configs.home.SUBVOLUME = "/home";
      }
    ];
  };
  cfg = eval.config.programs.nixarchy;
  # What the fixture above sets, under the ids the menu emits: install.ai.amp
  # is install.ai.desktop.amp on a quattro pin. Written out, not derived, so a
  # wrong rename in modules/apps.nix cannot agree with itself.
  userFields = {
    "system.lock" = [ "label" ];
    "install.ai.desktop.amp" = [ "label" ];
    "system.shutdown" = [ "description" ];
  };
in
pkgs.runCommand "nixarchy-menu-translations"
  {
    nativeBuildInputs = [ pkgs.python3 ];
    menu = eval.config.environment.etc."nixarchy/omarchy-menu.jsonc".source;
    inherit (cfg) tree;
    # The raw input: the package already adds the trigger.ask, setup.local-ai
    # and setup.remote rows, so comparing against it would hide them.
    upstreamMenu = "${inputs.omarchy}/default/omarchy/omarchy-menu.jsonc";
    upstreamI18n = "${inputs.omarchy}/default/i18n";
    ours = ../pkgs/omarchy/i18n;
    userFields = builtins.toJSON userFields;
    sources = [
      ../modules/apps.nix
      ../pkgs/omarchy/default.nix
      ../data
    ];
    script = ./menu-translations.py;
  }
  ''
    python3 -I -B "$script"
    touch $out
  ''
