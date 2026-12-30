{ inputs, pkgs }:
# The packaged Codex still knows the options agent-remote starts it with (#2467).
# Codex calls them experimental, so a bump can rename them. The unit's own start
# script runs, with --help behind its options. Claude Code is unfree: not here.
let
  # Not the reference machine: that is x86_64 on every builder.
  configWith =
    settings:
    (inputs.nixpkgs.lib.nixosSystem {
      system = pkgs.stdenv.hostPlatform.system;
      modules = [
        inputs.self.nixosModules.nixarchy
        {
          programs.nixarchy = {
            enable = true;
            user = "someone";
          }
          // settings;
          users.users.someone.isNormalUser = true;
          home-manager.users.someone.home.stateVersion = "25.05";
          system.stateVersion = "25.05";
        }
      ];
    }).config;
  codexApp =
    pkgs.lib.findFirst (p: (p.pname or "") == "codex") (throw "the Codex app row installs no codex")
      (configWith { apps.codex.enable = true; }).environment.systemPackages;
  start =
    (configWith { services.agent-remote.codex.enable = true; })
    .systemd.services.nixarchy-agent-codex.serviceConfig.ExecStart;
in
pkgs.runCommand "nixarchy-agent-remote-flags" { } ''
  export HOME=$TMPDIR
  # The Codex of the app row, not a second one.
  grep -F ${codexApp}/bin ${start} || { echo "the service runs another Codex than the app row:"; cat ${start}; exit 1; }
  if ! ${start} --help > out 2>&1; then
    echo "Codex refuses the options agent-remote uses:"; cat out; exit 1
  fi
  if ${start} --not-an-option --help > out 2>&1; then
    echo "Codex accepts any option before --help, so this check proves nothing"; exit 1
  fi
  grep -F -- --not-an-option out || { echo "refused, but for another reason:"; cat out; exit 1; }
  touch $out
''
