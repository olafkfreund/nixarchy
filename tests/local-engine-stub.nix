{ inputs, pkgs }:
# #2332: Omarchy's "Local" agent runs `omarchy-models`, which execs
# `omarchy-local-ai`, a command only services.agent-local installs. With
# localAi (Ollama) on and agent-local off, the stub must answer the two calls
# omarchy-agent makes (`status --json`, and `overlay pi` as three lines it
# splices into pi's command line) with the ollama provider, never a missing
# command. Mode A and agent-local's own engine stay as they were.
let
  inherit (pkgs) lib;
  configWith =
    settings:
    (inputs.nixpkgs.lib.nixosSystem {
      inherit (pkgs.stdenv.hostPlatform) system;
      modules = [
        inputs.self.nixosModules.nixarchy
        inputs.home-manager.nixosModules.home-manager
        {
          programs.nixarchy = {
            enable = true;
          }
          // settings;
        }
        {
          users.users.someone = {
            isNormalUser = true;
            home = "/home/someone";
          };
          home-manager.users.someone.home.stateVersion = "25.05";
          boot.loader.grub.device = "/dev/sda";
          fileSystems."/" = {
            device = "/dev/sda1";
            fsType = "ext4";
          };
          system.stateVersion = "25.05";
        }
      ];
    }).config;

  engines = c: lib.filter (p: lib.getName p == "omarchy-local-ai") c.environment.systemPackages;
  localAi = {
    enable = true;
    model = "llama3.2:3b"; # not the default, so a hard-coded model fails
    allowCpu = true;
  };

  on = configWith { inherit localAi; };
  both = configWith {
    inherit localAi;
    services.agent-local.enable = true;
    user = "someone";
  };
  plain = configWith { };
  noPi = configWith {
    localAi = localAi // {
      agents = [ "opencode" ];
    };
  };
  stub = lib.head (engines on);
in
assert lib.length (engines on) == 1;
# agent-local on: only its own, versioned engine.
assert lib.length (engines both) == 1 && (lib.head (engines both)).name != stub.name;
# Mode A: localAi off, nothing added. pi not among the agents: nothing to point at.
assert engines plain == [ ];
assert engines noPi == [ ];
pkgs.runCommand "nixarchy-local-engine-stub" { } ''
  stub=${stub}/bin/omarchy-local-ai
  mapfile -t overlay < <("$stub" overlay pi)
  [ "''${#overlay[@]}" = 3 ] || { echo "overlay is ''${#overlay[@]} lines: ''${overlay[*]}" >&2; exit 1; }
  [ -f "''${overlay[0]}" ] || { echo "extension ''${overlay[0]} is not a file" >&2; exit 1; }
  [ "''${overlay[1]}" = ollama ] || { echo "provider is ''${overlay[1]}" >&2; exit 1; }
  [ "''${overlay[2]}" = 'llama3.2:3b' ] || { echo "model is ''${overlay[2]}" >&2; exit 1; }
  "$stub" status --json | ${pkgs.jq}/bin/jq -e '.models == {}' >/dev/null
  for call in "use best" "overlay opencode" "overlay pi some-recipe" "status --write"; do
    if "$stub" $call 2>err; then echo "$call succeeded" >&2; exit 1; fi
    grep -q agent-local err
  done
  touch $out
''
