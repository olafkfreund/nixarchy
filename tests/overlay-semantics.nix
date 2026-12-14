{ inputs, system }:
let
  inherit (inputs.nixpkgs) lib;
  extend = pkgs: pkgs.extend inputs.self.overlays.default;

  # ImageMagick must see the gliff from the later Nixarchy overlay. The
  # Omarchy recipe also has to pass through the consumer's callPackage.
  consumerOverlay = scope: final: prev: {
    gliff = prev.hello;
    imagemagick = prev.imagemagick.overrideAttrs (old: {
      buildInputs = (old.buildInputs or [ ]) ++ [ final.gliff ];
    });
    callPackage =
      recipe: args:
      let
        package = prev.callPackage recipe args;
      in
      if builtins.isPath recipe && builtins.baseNameOf recipe == "omarchy" then
        package.overrideAttrs (_: {
          NIXARCHY_OVERLAY_FIXTURE = scope;
        })
      else
        package;
  };

  nixos = lib.nixosSystem {
    inherit system;
    modules = [
      inputs.self.nixosModules.nixarchy
      {
        nixpkgs.overlays = [ (consumerOverlay "system") ];
        programs.nixarchy = {
          enable = true;
          user = "someone";
          greeterThemeUser = "someone";
          apps.superwhisper.enable = true;
          services.agent-local.enable = true;
        };
        users.users.someone = {
          isNormalUser = true;
          home = "/home/someone";
        };
        home-manager.users.someone.home.stateVersion = "25.05";
        system.stateVersion = "25.05";
      }
    ];
  };
  cfg = nixos.config;
  systemReference = extend nixos.pkgs;
  scopedGliff = pkgs: (pkgs.newScope { } ({ gliff }: gliff) { }).drvPath;
  systemPackage =
    name:
    lib.findFirst (
      p: lib.getName p == name
    ) (throw "overlay fixture: missing ${name}") cfg.environment.systemPackages;
  selection = {
    greeterPublisher = cfg.systemd.services.nixarchy-greeter-publish.serviceConfig.ExecStart;
    omarchy = cfg.programs.nixarchy.package.drvPath;
    superwhisper = cfg.programs.nixarchy.apps.superwhisper.package.drvPath;
    localAgent = (systemPackage "omarchy-local-ai").drvPath;
  };
  overridden = nixos.extendModules {
    modules = [ { programs.nixarchy.package = nixos.pkgs.hello; } ];
  };

  # A standalone home with a distinct consumer override from the system's.
  homePkgs = import inputs.nixpkgs {
    inherit system;
    overlays = [
      (consumerOverlay "home")
      # This hook uses coreutils, so its path must reflect the home's scope.
      (_: prev: {
        coreutils = prev.coreutils.overrideAttrs (_: {
          NIXARCHY_OVERLAY_FIXTURE = "home";
        });
      })
    ];
    config = { };
  };
  home =
    (inputs.home-manager.lib.homeManagerConfiguration {
      pkgs = homePkgs;
      modules = [
        inputs.self.homeManagerModules.nixarchy
        {
          home = {
            username = "someone";
            homeDirectory = "/home/someone";
            stateVersion = "25.05";
          };
          programs.nixarchy.enable = true;
        }
      ];
    }).config;
  homeReference = extend homePkgs;

  # #2252: a set already carrying this revision's overlay comes back as is, keeping a later override;
  # one marked by another revision is extended again.
  laterApplied = (extend nixos.pkgs).extend (
    _: prev: { omarchy = prev.omarchy.overrideAttrs { NIXARCHY_LATER = "kept"; }; }
  );
  otherRevision = nixos.pkgs.extend (_: _: { nixarchyOverlay = "another revision"; });

  compare =
    actual: expected:
    let
      mismatches = lib.filterAttrs (name: value: value != expected.${name}) actual;
      details = lib.mapAttrsToList (
        name: value: "${name}: got ${value}, expected ${expected.${name}}"
      ) mismatches;
    in
    lib.assertMsg (mismatches == { }) (
      builtins.unsafeDiscardStringContext (
        "consumer overlay semantics mismatch:\n" + lib.concatStringsSep "\n" details
      )
    );
in
{
  inherit selection;
  systemProof =
    compare
      (
        selection
        // {
          newScopeGliff = scopedGliff (inputs.self.lib.overlayPkgs nixos.pkgs);
          packageOverride = overridden.config.programs.nixarchy.package.drvPath;
          laterOverride = (inputs.self.lib.overlayPkgs laterApplied).omarchy.NIXARCHY_LATER or "lost";
          otherRevision = lib.boolToString (
            (inputs.self.lib.overlayPkgs otherRevision).nixarchyOverlay == inputs.self.outPath
          );
        }
      )
      {
        greeterPublisher = "${systemReference.nixarchy-greeter-publish}/bin/nixarchy-greeter-publish";
        omarchy = systemReference.omarchy.drvPath;
        superwhisper = systemReference.nixarchy-apps.superwhisper.drvPath;
        localAgent = systemReference.nixarchy-apps.omarchy-local-ai.drvPath;
        newScopeGliff = scopedGliff systemReference;
        packageOverride = nixos.pkgs.hello.drvPath;
        laterOverride = "kept";
        otherRevision = "true";
      };
  homeProof =
    compare
      {
        homeOmarchy = home.programs.nixarchy.package.drvPath;
        greeterHook = home.xdg.configFile."omarchy/hooks/theme-set.d/20-greeter".text;
      }
      {
        homeOmarchy = homeReference.omarchy.drvPath;
        greeterHook = ''
          #!/usr/bin/env bash
          exec ${homeReference.nixarchy-greeter-sync}/bin/nixarchy-greeter-sync
        '';
      };
}
