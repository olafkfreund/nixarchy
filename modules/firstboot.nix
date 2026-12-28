{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.nixarchy.firstboot;
  marker = "/var/lib/nixarchy/provisioned";

  # The installer's questions, cut out of installer/install.sh rather than
  # copied, so the two cannot drift. A rename there fails this build instead of
  # leaving first boot calling a function that is not there.
  ask = pkgs.runCommandLocal "nixarchy-firstboot-ask" { } ''
    for fn in set_keyboard xkb_for_keymap ask_keymap validate_username validate_hostname \
      validate_timezone validate_keymap password_moved_char ask_password load_repo_keymap ask_identity; do
      sed -n "/^$fn()/,/^}/p" ${../installer/install.sh} > fn.sh
      if ! grep -q "^$fn()" fn.sh || [ "$(tail -n 1 fn.sh)" != "}" ]; then
        echo "installer/install.sh no longer defines $fn(); first boot asks with it" >&2
        exit 1
      fi
      cat fn.sh >> $out
    done
  '';

  wizard = pkgs.writeShellApplication {
    name = "nixarchy-firstboot";
    runtimeInputs = [
      pkgs.gum
      pkgs.coreutils
      pkgs.gnused
      pkgs.gnugrep
      pkgs.gawk
      pkgs.findutils
      pkgs.mkpasswd
      pkgs.kbd
      pkgs.git
      pkgs.getent
      config.nix.package
      config.systemd.package
      config.system.build.nixos-rebuild
    ];
    passthru = { inherit ask; };
    text =
      builtins.replaceStrings
        [
          "@gumenv@"
          "@ui@"
          "@logo@"
          "@logocompact@"
          "@keymaps@"
          "@tzdata@"
          "@ask@"
          "@marker@"
        ]
        [
          "${../installer/gum-env.sh}"
          "${../installer/lib/ui.sh}"
          "${../installer/brand/logo.txt}"
          "${../installer/brand/logo-compact.txt}"
          "${../installer/brand/keymaps.txt}"
          "${pkgs.tzdata}"
          "${ask}"
          marker
        ]
        (builtins.readFile ../installer/firstboot.sh);
  };
in
{
  options.programs.nixarchy.firstboot = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Create the desktop account on the machine's first boot instead of at
        install time.

        This is what the published VM image sets: it ships with no user, and
        a wizard on tty1 asks for one, rebuilds the machine for it offline and
        only then starts the login screen. Off everywhere else, including any
        configuration that imports nixarchy's module into one of its own.
      '';
    };

    # The image's per-user build inputs are computed from a second evaluation
    # with this set (installer/host.nix); never set it by hand.
    placeholderUser = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      internal = true;
      visible = false;
    };
  };

  config = lib.mkIf cfg.enable {
    system.build.nixarchyFirstboot = wizard;

    systemd.services = {
      # tty1 belongs to the wizard until the account exists, the same
      # arbitration installer/cd.nix uses for the live installer.
      nixarchy-firstboot = {
        description = "Create this machine's account (nixarchy first boot)";
        wantedBy = [ "multi-user.target" ];
        after = [
          "systemd-user-sessions.service"
          "plymouth-quit-wait.service"
        ];
        before = [
          "getty@tty1.service"
          "greetd.service"
          "display-manager.service"
        ];
        conflicts = [ "getty@tty1.service" ];
        # A switch must not restart the unit that is running the switch.
        restartIfChanged = false;
        environment.TERM = "linux";
        unitConfig = {
          ConditionPathExists = "!${marker}";
          # An abort restarts the questions; never give up and leave tty1 empty.
          StartLimitIntervalSec = 0;
        };
        serviceConfig = {
          Type = "simple";
          ExecStart = lib.getExe wizard;
          StandardInput = "tty";
          StandardOutput = "tty";
          TTYPath = "/dev/tty1";
          TTYReset = true;
          TTYVHangup = true;
          TTYVTDisallocate = true;
          Restart = "on-failure";
          RestartSec = 2;
        };
      };

      # No login screen without an account, however it is started. greetd is
      # its own unit; SDDM is display-manager.service.
      greetd = lib.mkIf config.services.greetd.enable {
        unitConfig.ConditionPathExists = marker;
      };
      display-manager = lib.mkIf config.services.displayManager.generic.enable {
        unitConfig.ConditionPathExists = marker;
      };
    };
  };
}
