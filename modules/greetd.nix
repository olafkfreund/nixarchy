omarchySessionLauncher:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.nixarchy;
  inherit (config.services.displayManager) autoLogin;
  inherit (config.services.xserver) xkb;
  greetd = config.services.greetd;
  normalUser = name: name != null && (config.users.users.${name}.isNormalUser or false);
  regularSettings = builtins.removeAttrs greetd.settings [ "initial_session" ];
  toml = pkgs.formats.toml { };
  regularConfig = toml.generate "greetd.toml" regularSettings;
  autoLoginConfig = toml.generate "greetd-autologin.toml" (
    regularSettings
    // {
      initial_session = {
        command = toString omarchySessionLauncher;
        user = if autoLogin.user == null then "" else autoLogin.user;
      };
    }
  );
  startGreetd = pkgs.writeShellScript "nixarchy-greetd-start" ''
    # Claim before greetd can start the initial session and write its own runfile.
    if ${lib.getExe' pkgs.coreutils "mkdir"} -m 0700 -- "$NIXARCHY_GREETD_AUTOLOGIN_MARKER"; then
      exec ${lib.getExe greetd.package} --config ${autoLoginConfig}
    fi
    exec ${lib.getExe greetd.package} --config ${regularConfig}
  '';
  waylandSession = {
    startSession = true;
    rules.session.nixarchy-wayland = {
      # pam_systemd reads the desktop and session type during pam_open_session.
      order = config.security.pam.services.nixarchy-greetd.rules.session.systemd.order - 1;
      control = "required";
      modulePath = "${config.security.pam.package}/lib/security/pam_env.so";
      settings = {
        conffile = pkgs.writeText "nixarchy-greetd-pam-env" ''
          XDG_SESSION_TYPE DEFAULT=wayland OVERRIDE=wayland
          XDG_SESSION_DESKTOP DEFAULT=Hyprland OVERRIDE=Hyprland
          XDG_CURRENT_DESKTOP DEFAULT=Hyprland OVERRIDE=Hyprland
        '';
        readenv = 0;
      };
    };
  };
in
{
  config = lib.mkIf (cfg.enable && cfg.displayManager && cfg.displayManagerBackend == "greetd") {
    assertions = [
      {
        assertion = normalUser cfg.user;
        message = "Nixarchy greetd requires programs.nixarchy.user to name a declared normal local account.";
      }
      {
        assertion = !autoLogin.enable || normalUser autoLogin.user;
        message = "Nixarchy greetd requires services.displayManager.autoLogin.user to name a declared normal local account when autologin is enabled.";
      }
      {
        assertion = !(greetd.settings ? initial_session);
        message = "Nixarchy greetd requires configuring autologin through services.displayManager.autoLogin.";
      }
      {
        assertion = !config.services.displayManager.sddm.enable;
        message = "Nixarchy greetd and SDDM cannot both manage login. Disable SDDM or set programs.nixarchy.displayManager = false to manage login yourself.";
      }
    ];

    # Let the account assertion report a typo before the theme engine's Home Manager
    # entry for that name fails to evaluate. A configured home keeps its state version.
    home-manager.sharedModules = [
      ({ name, ... }: {
        home.stateVersion = lib.mkIf (name == cfg.user && !normalUser cfg.user) (
          lib.mkOptionDefault config.system.stateVersion
        );
      })
    ];

    services.greetd = {
      enable = lib.mkDefault true;
      settings = {
        general = {
          service = "nixarchy-greetd";
          source_profile = false;
        };
        default_session = {
          user = "greeter";
          service = "nixarchy-greetd-greeter";
          command = lib.escapeShellArgs [
            "${cfg.package}/libexec/nixarchy-greetd"
            (if cfg.user == null then "" else cfg.user)
            (toString omarchySessionLauncher)
            (lib.optionalString (
              cfg.greeterThemeUser != null
            ) "/var/lib/nixarchy-greeter/out/current/greetd-colors.conf")
            xkb.layout
            xkb.variant
          ];
        };
      };
    };

    security.pam.services = {
      nixarchy-greetd = waylandSession // {
        allowNullPassword = false;
        fprintAuth = false;
        enableGnomeKeyring = config.services.gnome.gnome-keyring.enable;
      };
      nixarchy-greetd-greeter = waylandSession // {
        fprintAuth = false;
      };
    };

    systemd.services.greetd = lib.mkIf (greetd.enable && autoLogin.enable) {
      environment.NIXARCHY_GREETD_AUTOLOGIN_MARKER = "/run/nixarchy-greetd-autologin";
      serviceConfig = {
        ExecStart = lib.mkForce (toString startGreetd);
        # Even a failed initial launch must recover to the password greeter.
        Restart = lib.mkForce "always";
      };
    };
  };
}
