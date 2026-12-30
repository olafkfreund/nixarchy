# Claude Code or Codex, reachable from another device with nobody logged in (#2467).
#
# System services that run as the desktop user, not user units with lingering:
# `users.users.<name>.linger` is null by default, meaning "leave it", so a
# rebuild with the option off would leave lingering on.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.nixarchy;
  svc = cfg.services.agent-remote;
  inherit (cfg) user;
  validUser = user != null && (config.users.users.${user}.isNormalUser or false);

  # The same Codex as the app row (modules/apps.nix).
  codex =
    (import ../../pkgs/cargo-system-libs.nix {
      inherit lib;
      prev = pkgs;
    }).packages.codex or pkgs.codex;

  # Each condition runs as the user before the agent. Exit 1 makes systemd skip
  # the unit without calling it failed, and the reason is in the journal.
  condition =
    agent: package: text:
    pkgs.writeShellApplication {
      name = "nixarchy-agent-${agent}-ready";
      runtimeInputs = [
        package
        pkgs.jq
      ];
      text = ''
        skip() {
          echo "Not starting: $1" >&2
          echo "Then run: sudo systemctl start nixarchy-agent-${agent}" >&2
          exit 1
        }

        own="''${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/omarchy-agent-${agent}.service"
        [ ! -e "$own" ] || skip "$own already runs this agent. Remove one of the two."
      ''
      + text;
    };

  claudeReady = condition "claude" pkgs.claude-code ''
    directory=${lib.escapeShellArg svc.claude.directory}
    [ -d "$directory" ] || skip "the folder $directory does not exist. Create it."

    claude auth status --json 2>/dev/null |
      jq -e '.loggedIn == true and .authMethod == "claude.ai"' >/dev/null ||
      skip "Claude Code is not signed in with a claude.ai account. Run: claude auth login"

    jq -e --arg dir "$directory" '.projects[$dir].hasTrustDialogAccepted == true' \
      "$HOME/.claude.json" >/dev/null 2>&1 ||
      skip "Claude Code does not trust $directory yet. Run claude there once and accept the folder."
  '';

  claudeStart = pkgs.writeShellApplication {
    name = "nixarchy-agent-claude";
    runtimeInputs = [ pkgs.claude-code ];
    # Not WorkingDirectory=: systemd applies that to the condition too, and
    # would fail on a missing folder before the condition can say so.
    text = ''
      cd -- ${lib.escapeShellArg svc.claude.directory}
      exec claude remote-control --name "$1" --spawn=same-dir --no-create-session-in-dir
    '';
  };

  codexReady = condition "codex" codex ''
    status=$(codex login status 2>&1) || true
    [[ $status == *"Logged in using ChatGPT"* ]] ||
      skip "Codex is not signed in with ChatGPT. Run: codex login. If you did, the sign-in is in the desktop's keyring, which is closed before you log in: set cli_auth_credentials_store = \"file\" in ~/.codex/config.toml and sign in again."

    if codex app-server daemon version >/dev/null 2>&1; then
      skip "another Codex server already runs for this user. Stop it with: codex app-server daemon stop"
    fi
  '';

  # What Codex's own daemon runs, in the foreground. `daemon bootstrap` would
  # copy Codex into the home folder and update that copy from the internet.
  codexStart = pkgs.writeShellApplication {
    name = "nixarchy-agent-codex";
    runtimeInputs = [ codex ];
    text = ''exec codex app-server --remote-control --listen unix:// "$@"'';
  };

  unit = description: ready: start: unset: {
    inherit description;
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    # The user's own tools, as in a terminal.
    path = [
      "/run/wrappers"
      "${config.users.users.${user}.home}/.nix-profile"
      "/etc/profiles/per-user/${user}"
      "/run/current-system/sw"
    ];
    serviceConfig = {
      User = user;
      WorkingDirectory = "~";
      ExecCondition = lib.getExe ready;
      ExecStart = start;
      UnsetEnvironment = unset;
      # No sudo, not even where the user needs no password.
      NoNewPrivileges = lib.mkDefault true;
      Restart = lib.mkDefault "on-failure";
      RestartSec = lib.mkDefault "10s";
      RestartSteps = lib.mkDefault 5;
      RestartMaxDelaySec = lib.mkDefault "5min";
    };
  };
in
{
  options.programs.nixarchy.services.agent-remote = {
    claude = {
      enable = lib.mkEnableOption ''
        Claude Code's Remote Control as a service, from boot and with nobody
        logged in.

        Anybody signed in to the same claude.ai account can then read and change
        everything your user can, from anywhere. It runs as
        `programs.nixarchy.user`, without `sudo`, and starts only after you
        signed in with `claude auth login` and accepted the folder in Claude Code
      '';

      directory = lib.mkOption {
        type = lib.types.strMatching "/.+";
        example = "/home/me/Work";
        description = ''
          The folder Claude Code works in, as an absolute path. There is no
          default: you decide where it starts.
        '';
      };
    };

    codex.enable = lib.mkEnableOption ''
      Codex's remote control as a service, from boot and with nobody logged in.

      Anybody signed in to the same ChatGPT account can then read and change
      everything your user can, from anywhere. It runs as
      `programs.nixarchy.user`, without `sudo`, and starts only after you
      signed in with `codex login`
    '';
  };

  config = lib.mkIf (cfg.enable && (svc.claude.enable || svc.codex.enable)) (
    lib.mkMerge [
      {
        assertions = [
          {
            assertion = validUser;
            message = ''
              programs.nixarchy.services.agent-remote needs programs.nixarchy.user to name
              a normal user: the agent runs as that user, never as root.
            '';
          }
          {
            assertion =
              !svc.claude.enable || (pkgs ? claude-code && (builtins.tryEval pkgs.claude-code.drvPath).success);
            message = ''
              programs.nixarchy.services.agent-remote.claude needs Claude Code, which is
              unfree. Set programs.nixarchy.allowUnfree = true.
            '';
          }
        ];
      }
      (lib.mkIf (validUser && svc.claude.enable) {
        # lowPrio: a user's own copy wins (#1167).
        environment.systemPackages = [ (lib.lowPrio pkgs.claude-code) ];
        systemd.services.nixarchy-agent-claude =
          unit "Claude Code Remote Control" claudeReady "${lib.getExe claudeStart} %H"
            [
              "CLAUDE_CONFIG_DIR"
              "ANTHROPIC_API_KEY"
              "CLAUDE_CODE_OAUTH_TOKEN"
              "ANTHROPIC_AUTH_TOKEN"
            ];
      })
      (lib.mkIf (validUser && svc.codex.enable) {
        environment.systemPackages = [ (lib.lowPrio codex) ];
        systemd.services.nixarchy-agent-codex =
          unit "Codex remote control" codexReady (lib.getExe codexStart)
            [
              "CODEX_HOME"
              "OPENAI_API_KEY"
              "CODEX_ACCESS_TOKEN"
            ];
      })
    ]
  );
}
