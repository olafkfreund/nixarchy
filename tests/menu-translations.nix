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
        programs.nixarchy.services.boxes.enable = true;
        programs.nixarchy.services.devenv.enable = true;
        virtualisation.podman.enable = true;
        services.snapper.configs.home.SUBVOLUME = "/home";
        programs.nixarchy.menu.extraEntries."install.search".label = "My search";
      }
    ];
  };
  cfg = eval.config.programs.nixarchy;
  userIds = builtins.attrNames (
    lib.filterAttrs (_: e: e ? label || e ? title || e ? description) cfg.menu.extraEntries
  );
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
    userIds = builtins.toJSON userIds;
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
