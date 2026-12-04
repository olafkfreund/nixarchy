{
  inputs,
  stableInputs,
  mkMicrovmSystem,
  pkgs,
}:
let
  inherit (inputs.nixpkgs) lib;
  system = pkgs.stdenv.hostPlatform.system;
  marker = pkgs.writeText "dev-twin-host-only-marker" "synthetic host-only fixture";
  portableTool = pkgs.writeShellScriptBin "twin-tool" "echo portable";
  portableModules = {
    portable = {
      home.stateVersion = "26.05";
      home.packages = [ portableTool ];
      programs.bash = {
        enable = true;
        shellAliases.twin = "twin-tool";
      };
      xdg.configFile."twin/setting".text = "portable";
    };
    hostOnly = {
      home.file.".host-only".source = marker;
      systemd.user.services.twin-host-only = {
        Unit.Description = "Synthetic host-only fixture";
        Service.ExecStart = "${pkgs.coreutils}/bin/cat ${marker}";
      };
    };
  };
  mkSelection =
    pair: modules: exclude:
    inputs.self.lib.mkDevTwin {
      homeManagerModule = pair.home-manager.nixosModules.home-manager;
      portableModules = modules;
      inherit exclude;
    };
  guestModule = exclude: mkSelection inputs portableModules exclude;
  guest =
    pair: selection:
    (mkMicrovmSystem pair {
      inherit system;
      template = ../modules/microvm/templates/shell.nix;
      modules = [ selection ];
    }).config;
  selected = guest inputs (guestModule [ "hostOnly" ]);
  control = guest inputs (guestModule [ ]);
  excludedThrow = guest inputs (
    mkSelection inputs (
      portableModules
      // {
        hostOnly = throw "excluded module was forced";
      }
    ) [ "hostOnly" ]
  );
  alternate = guest stableInputs (
    mkSelection stableInputs {
      alternate = { pkgs, ... }: {
        home.stateVersion = "26.05";
        home.packages = [ pkgs.jq ];
        xdg.configFile."twin/setting".text = "alternate";
      };
    } [ ]
  );
  home = cfg: cfg.home-manager.users.dev;
  closure = root: "${pkgs.closureInfo { rootPaths = [ root ]; }}/store-paths";
  base = lib.nixosSystem {
    inherit system;
    modules = [
      (import ../modules/services/microvm.nix inputs)
      {
        config.system.stateVersion = "26.05";
        options.programs.nixarchy.enable = lib.mkEnableOption "nixarchy";
        options.programs.nixarchy.user = lib.mkOption { default = "owner"; };
      }
    ];
  };
  eval =
    enable: service:
    (base.extendModules {
      modules = [
        {
          programs.nixarchy = {
            inherit enable;
            services.microvm = service;
          };
        }
      ];
    }).config;
  file = "nixarchy/microvm-profiles.json";
  kvmRunner = pkgs.writeShellScriptBin "microvm-run" "echo kvm";
  tcgRunner = pkgs.writeShellScriptBin "microvm-run" "echo tcg";
  profiles = {
    one.kvm = kvmRunner;
    Two_2-tcg.tcg = tcgRunner;
    both = {
      kvm = kvmRunner;
      tcg = tcgRunner;
    };
  };
  host = eval true { inherit profiles; };
  permanent = eval true {
    inherit profiles;
    enable = true;
    machines.build-box.template = "shell";
  };
  registry = host.environment.etc.${file};
  rejects =
    invalid:
    !(builtins.tryEval (eval true { profiles = invalid; }).environment.etc.${file}.text).success;
in
{
  inherit guestModule marker;
  check =
    assert (home selected).home.homeDirectory == "/home/dev";
    assert selected.microvm.writableStoreOverlay == "/nix/.rw-store";
    assert selected.fileSystems."/nix/store".overlay.upperdir == "/nix/.rw-store/store";
    assert alternate.microvm.writableStoreOverlay == "/nix/.rw-store";
    assert builtins.elem portableTool (home selected).home.packages;
    assert (home selected).programs.bash.shellAliases.twin == "twin-tool";
    assert (home selected).xdg.configFile."twin/setting".text == "portable";
    assert !((home selected).home.file ? ".host-only");
    assert !((home selected).systemd.user.services ? twin-host-only);
    assert (home control).home.file.".host-only".source == marker;
    assert
      (home control).systemd.user.services.twin-host-only.Service.ExecStart
      == [ "${pkgs.coreutils}/bin/cat ${marker}" ];
    assert (home excludedThrow).xdg.configFile."twin/setting".text == "portable";
    assert !(builtins.tryEval (guestModule [ "typo" ])).success;
    assert builtins.elem stableInputs.nixpkgs.legacyPackages.${system}.jq
      (home alternate).home.packages;
    assert (home alternate).xdg.configFile."twin/setting".text == "alternate";
    assert !(eval false { inherit profiles; }).environment.etc ? ${file};
    assert !(eval true { }).environment.etc ? ${file};
    assert !host.microvm.host.enable && host.microvm.vms == { };
    assert !(host.users.users ? owner);
    assert permanent.microvm.host.enable && permanent.microvm.vms.build-box.autostart;
    assert builtins.elem "kvm" permanent.users.users.owner.extraGroups;
    assert permanent.environment.etc.${file}.text == registry.text;
    assert registry.user == "+0" && registry.group == "+0" && registry.mode == "0444";
    assert
      registry.text == builtins.toJSON {
        one.kvm = toString kvmRunner;
        Two_2-tcg.tcg = toString tcgRunner;
        both = {
          kvm = toString kvmRunner;
          tcg = toString tcgRunner;
        };
      };
    assert builtins.getContext registry.text == builtins.getContext "${kvmRunner}${tcgRunner}";
    assert rejects { "../escape".kvm = kvmRunner; };
    assert rejects { "-flag".kvm = kvmRunner; };
    assert rejects { shell.tcg = tcgRunner; };
    assert rejects { empty = { }; };
    pkgs.runCommand "microvm-dev-twin" { } ''
      paths=${closure selected.system.build.toplevel}
      if grep -Fxq ${marker} "$paths"; then
        echo "Excluded host-only marker in guest toplevel closure" >&2
        exit 1
      else
        test "$?" -eq 1
      fi
      grep -Fxq ${marker} ${closure control.system.build.toplevel}
      grep -Fxq ${kvmRunner} ${closure registry.source}
      grep -Fxq ${tcgRunner} ${closure registry.source}
      touch "$out"
    '';
}
