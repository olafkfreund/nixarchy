# Direct Step 2 evaluation. Only force the host options used by the registry.
{ inputs }:
let
  inherit (inputs.nixpkgs) lib;
  base = lib.nixosSystem {
    system = "x86_64-linux";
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
  inherit (base.pkgs) hello coreutils;
  profiles = {
    one.kvm = hello;
    Two_2-tcg.tcg = coreutils;
    both = {
      kvm = hello;
      tcg = coreutils;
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
    one.kvm = toString hello;
    Two_2-tcg.tcg = toString coreutils;
    both = {
      kvm = toString hello;
      tcg = toString coreutils;
    };
  };
assert builtins.getContext registry.text == builtins.getContext "${hello}${coreutils}";
assert rejects { "../escape".kvm = hello; };
assert rejects { "-flag".kvm = hello; };
assert rejects { shell.tcg = coreutils; };
assert rejects { empty = { }; };
true
