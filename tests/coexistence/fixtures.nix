# Plain NixOS modules a user might carry alongside nixarchy, some with a
# programs.nixarchy.* of their own. checks.coexistence (tests/coexistence/
# default.nix) checks the reference configuration with each fixture. The SDDM
# cases also use stock NixOS as a baseline. See #1162 -> #1163 for an example of
# what a coexistence bug looks like without one of these.
let
  ownSddm.services.displayManager.sddm.enable = true;
  laptopProfile =
    { inputs, ... }:
    {
      imports = [ inputs.nixos-hardware.nixosModules.common-pc-laptop ];
    };
in
{
  # nixos-hardware's laptop profile defaults TLP to !ppd while nixarchy defaults ppd to !TLP (#2253).
  nixos-hardware-laptop = laptopProfile;
  nixos-hardware-laptop-tlp = {
    imports = [ laptopProfile ];
    services.tlp.enable = true;
  };
  nixos-hardware-laptop-noppd = {
    imports = [ laptopProfile ];
    services.power-profiles-daemon.enable = false;
  };
  # No profile: a TLP mkDefault is no longer read as the user's choice, so NixOS's conflict assertion fails (#2253).
  tlp-mkdefault =
    { lib, ... }:
    {
      services.tlp.enable = lib.mkDefault true;
    };

  boot-and-btop =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      # The installer reference explicitly enables systemd-boot.
      boot = {
        loader = {
          systemd-boot.enable = lib.mkForce false;
          grub = {
            enable = true;
            device = "nodev";
            efiSupport = true;
          };
        };
        kernelPackages = pkgs.linuxPackages_6_12;
      };
      hardware.nvidia.package = config.boot.kernelPackages.nvidiaPackages.legacy_580;
      home-manager.users.omarchy.xdg.configFile."btop/btop.conf".source =
        builtins.toFile "own-btop.conf" ''shown_gpus = "nvidia"'';
    };

  hyprland-own-uwsm.programs.hyprland.withUWSM = true;

  # A user's own gnome-keyring patch, with its own flags, applied before nixarchy's overlay (#2319).
  keyring-own-patch =
    { lib, ... }:
    {
      nixpkgs.overlays = lib.mkBefore [
        (_: prev: {
          gnome-keyring = prev.gnome-keyring.overrideAttrs (o: {
            patches = (o.patches or [ ]) ++ [ (builtins.toFile "own-keyring.patch" "") ];
            patchFlags = [ "-p0" ];
          });
        })
      ];
    };

  greetd-own =
    { lib, ... }:
    {
      programs.nixarchy = {
        displayManager = lib.mkForce false;
        displayManagerBackend = "greetd";
      };
      services.greetd = {
        enable = true;
        settings.default_session.command = "own-greeter";
      };
      security.pam.services.greetd.text = "# own-pam\n";
    };

  greetd-nixarchy =
    { lib, ... }:
    {
      programs.nixarchy = {
        displayManagerBackend = "greetd";
        greeterThemeUser = "omarchy";
      };
      services.displayManager.autoLogin = {
        enable = lib.mkForce false;
        user = lib.mkForce "omarchy";
      };
      services.xserver.xkb = {
        layout = "de";
        variant = "nodeadkeys";
      };
    };

  home-pkgs-other-conflict = {
    home-manager.users.omarchy =
      { pkgsOther, ... }:
      {
        _module.args.pkgsOther = "user-choice";
        home.sessionVariables.NIXARCHY_OWN_PKGS_OTHER = pkgsOther;
      };
  };

  home-extra-special-args = {
    home-manager.extraSpecialArgs.foo = 1;
  };

  file-manager-own =
    { pkgs, ... }:
    let
      inherit (import ../file-manager-standin.nix { inherit pkgs; }) standin;
    in
    {
      environment.systemPackages = [ standin ];
      programs.nixarchy.fileManager = {
        desktop = "standin-fm.desktop";
        command = "standin-fm";
        service = standin;
        chooserPortal = "gtk";
      };
    };

  # The commonest pattern: add a package to the merged graphics-drivers env.
  # Use nixarchy's selected package: its Mesa follows Hyprland's own nixpkgs,
  # not necessarily this configuration's pkgs.mesa.
  graphics-own-mesa =
    { config, ... }:
    {
      hardware.graphics.extraPackages = [ config.hardware.graphics.package ];
    };

  # p620's original pattern: 32-bit drivers added the same way.
  graphics-32bit =
    { config, ... }:
    {
      hardware.graphics.enable32Bit = true;
      hardware.graphics.extraPackages32 = [ config.hardware.graphics.package32 ];
    };

  # The documented escape hatch from #1163: replace nixarchy's package
  # outright rather than add beside it.
  graphics-own-package =
    { pkgs, ... }:
    {
      hardware.graphics.package = pkgs.mesa;
    };

  # Rusticl: mesa.opencl shares pname "mesa" with the main output but ships
  # no egl_vendor.d file, so it must not collide (#1165's review).
  graphics-opencl =
    { pkgs, ... }:
    {
      hardware.graphics.extraPackages = [ pkgs.mesa.opencl ];
    };

  # nixarchy adds ffmpeg to environment.systemPackages via the omarchy
  # package's runtimeDeps (pkgs/omarchy/default.nix). A user who installs
  # ffmpeg-full of their own must get THEIR bin/ffmpeg, not nixarchy's.
  systempkg-own-ffmpeg =
    { pkgs, ... }:
    {
      environment.systemPackages = [ pkgs.ffmpeg-full ];
    };

  # A person's own mise and a file at the path nixarchy used to own (#1625).
  mise-own =
    { pkgs, ... }:
    {
      environment.systemPackages = [
        (pkgs.mise.overrideAttrs (o: {
          pname = o.pname + "-coexist";
        }))
      ];
      environment.etc."mise/conf.d/omarchy.toml".text = "# theirs\n";
    };

  systempkg-own-vi =
    { pkgs, ... }:
    {
      environment.systemPackages = [ (pkgs.writeShellScriptBin "vi" "echo own-vi-marker") ];
    };

  neovim-vialias = {
    programs.neovim = {
      enable = true;
      viAlias = true;
    };
  };

  # #1612: a machine that already opted out of an app Omarchy 4.5 retired.
  preinstalls-exclude-retired = {
    programs.nixarchy.preinstallsExclude = [
      "obs-studio"
      "kdenlive"
      "xournalpp"
    ];
  };

  # #1612: the seven default apps are unasked, so a user's own binary wins.
  systempkg-own-hype =
    { pkgs, ... }:
    {
      environment.systemPackages = [ (pkgs.writeShellScriptBin "hype" "echo own-hype-marker") ];
    };

  # #1612: a user's own PDF handler wins over nixarchy's default.
  xdg-mime-own-pdf = {
    xdg.mime.defaultApplications."application/pdf" = "own.desktop";
  };

  # #1750: a user's own file manager and editor win over Files and Plain.
  xdg-mime-own-files-editor = {
    xdg.mime.defaultApplications = {
      "inode/directory" = "thunar.desktop";
      "text/plain" = "org.gnome.TextEditor.desktop";
    };
  };

  # #1613: a person's own portable Superwhisper on PATH, the app off. Nixarchy
  # adds no package, no unit, and no second copy of the name.
  superwhisper-own-copy =
    { pkgs, ... }:
    {
      environment.systemPackages = [
        (pkgs.writeShellScriptBin "superwhisper" "echo own-superwhisper-marker")
      ];
    };

  # #1613: their own ALT + SPACE, in the hypr file they own. Nothing of
  # nixarchy's may bind that key beside it.
  superwhisper-own-alt-space = {
    home-manager.users.omarchy.xdg.configFile."hypr/bindings.lua".text = ''
      o.bind("ALT + SPACE", "Their launcher", "own-launcher")
    '';
  };

  # #1613: dictation.enable keeps Voxtype whatever a seeded selection file says,
  # and the file is theirs: nixarchy does not manage it.
  superwhisper-dictation-selection = {
    programs.nixarchy.dictation.enable = true;
  };

  superwhisper-unfree-off = {
    programs.nixarchy.allowUnfree = false;
  };

  superwhisper-forced-on =
    { pkgs, ... }:
    {
      programs.nixarchy = {
        allowUnfree = true;
        apps.superwhisper.enable = true;
        # A person's pinned or patched build: the unit must start this one, not the default.
        apps.superwhisper.package = pkgs.writeShellScriptBin "superwhisper" "exit 0";
      };
    };

  # #2468: the older Voice app alone. It must not bring the new packages.
  voice-older-app = {
    programs.nixarchy.apps.omarchy-voice.enable = true;
  };

  # #2468: both, which live side by side.
  voice-both-apps = {
    programs.nixarchy.apps = {
      omarchy-voice.enable = true;
      offline-voice.enable = true;
    };
  };

  # #1613: their own association for the vendor's sign-in scheme.
  superwhisper-own-scheme = {
    xdg.mime.defaultApplications."x-scheme-handler/superwhisper" = "own-superwhisper.desktop";
  };

  # A user who swaps Hyprland (their own pin, a patched build). The titlebars
  # plugin loads into the session's compositor, so it must be built against
  # THAT one, not the flake's input (#1572). Only the pname changes, so the
  # package is distinguishable without a rebuild.
  hyprland-own-package =
    { lib, pkgs, ... }:
    {
      # mkForce: the reference config sets it plainly, as a user's flake would.
      programs.hyprland.package = lib.mkForce (
        pkgs.hyprland.overrideAttrs (o: {
          pname = o.pname + "-coexist";
        })
      );
    };

  # A user's own connectivity check, or none: nixarchy's is mkDefault (#1428).
  nm-connectivity-own = {
    networking.networkmanager.settings.connectivity = {
      uri = "http://example.invalid/check";
      enabled = false;
    };
  };

  # A user's own programs.chromium writes policies/managed/{default,extra}.json;
  # nixarchy's policy files sit beside them and drop every policy name the user
  # sets in extraOpts (#1491, #1764).
  chromium-own-policy = {
    programs.chromium = {
      enable = true;
      extensions = [ "aeblfdkhhhdcdjpifhhbdiojplfjncoa" ];
      extraOpts = {
        BookmarkBarEnabled = true;
        DefaultBrowserSettingEnabled = true;
      };
    };
  };

  chromium-policy-disabled = {
    programs.chromium = {
      enable = false;
      extraOpts.DefaultBrowserSettingEnabled = true;
    };
  };

  # Omarchy's local model runner on a machine whose owner already runs podman
  # their way (#1577). agent-local only mkDefaults podman on, so their
  # dockerCompat must stand and nothing may assert.
  podman-own-config =
    { lib, ... }:
    {
      programs.nixarchy.user = lib.mkDefault "omarchy";
      programs.nixarchy.services.agent-local.enable = true;
      virtualisation.podman = {
        enable = true;
        dockerCompat = true;
      };
    };

  # A user who lingers on purpose, already runs a service of their own and changes
  # agent-remote's keeps all three (#2467).
  agent-remote-own-linger =
    { lib, ... }:
    {
      programs.nixarchy.user = lib.mkDefault "omarchy";
      programs.nixarchy.services.agent-remote.codex.enable = true;
      users.users.omarchy.linger = true;
      systemd = {
        user.services.own-agent.serviceConfig.ExecStart = "/run/current-system/sw/bin/true";
        services.nixarchy-agent-codex = {
          description = "My Codex";
          serviceConfig.WorkingDirectory = "/srv/work";
        };
      };
    };

  # The same service on an NVIDIA machine whose owner turned the container
  # toolkit off: theirs wins over agent-local's mkDefault (#1577).
  nvidia-ctk-own =
    { lib, ... }:
    {
      programs.nixarchy.user = lib.mkDefault "omarchy";
      programs.nixarchy.services.agent-local.enable = true;
      services.xserver.videoDrivers = [ "nvidia" ];
      # nixpkgs' NVIDIA module asserts this is chosen, as a real machine does.
      hardware.nvidia.open = true;
      hardware.nvidia-container-toolkit.enable = false;
    };

  # A user who chooses IBus outright (#1614): no fcitx5 addons or unit.
  input-own-ibus = {
    i18n.inputMethod.type = "ibus";
  };

  # Another module (e.g. GNOME) setting IBus at mkDefault beats nixarchy's
  # mkOverride 1250 (#1614).
  input-default-ibus =
    { lib, ... }:
    {
      i18n.inputMethod.type = lib.mkDefault "ibus";
    };

  # Input methods turned off outright (#1614): no fcitx5 addons or unit.
  input-disabled = {
    i18n.inputMethod.enable = false;
  };

  # An extra fcitx5 addon merges with nixarchy's five (#1614).
  input-own-addon =
    { pkgs, ... }:
    {
      i18n.inputMethod.fcitx5.addons = [ pkgs.fcitx5-rime ];
    };

  # Shedding nixarchy's default addons with mkForce (#1614).
  input-no-addons =
    { lib, ... }:
    {
      i18n.inputMethod.fcitx5.addons = lib.mkForce [ ];
    };

  # Declarative fcitx5 profile settings skip the ExecStartPre alignment (#1614).
  input-own-profile = {
    i18n.inputMethod.fcitx5.settings.inputMethod = {
      GroupOrder."0" = "Default";
    };
  };

  # The owner's razer (modules/common/networking.nix there): mkDefault on four,
  # plain on one. Its values equal ours, so this proves it evaluates, not who won.
  sysctl-razer =
    { lib, ... }:
    {
      boot.kernel.sysctl = {
        "net.core.default_qdisc" = lib.mkDefault "fq";
        "net.ipv4.tcp_congestion_control" = lib.mkDefault "bbr";
        "net.ipv4.tcp_notsent_lowat" = lib.mkDefault 16384;
        "net.ipv4.tcp_mtu_probing" = 1;
        "net.ipv4.tcp_fastopen" = lib.mkDefault 3;
      };
    };

  # A user's own mkDefault with different values: only this sees who won.
  sysctl-own-mkdefault =
    { lib, ... }:
    {
      boot.kernel.sysctl = {
        "net.core.default_qdisc" = lib.mkDefault "fq_codel";
        "net.ipv4.tcp_congestion_control" = lib.mkDefault "cubic";
        "vm.swappiness" = lib.mkDefault 10;
      };
    };

  # Both of nixarchy's oomd thresholds, set by the user (#2460).
  oomd-own.systemd.oomd.settings.OOM = {
    DefaultMemoryPressureLimit = "80%";
    DefaultMemoryPressureDurationSec = "45s";
  };

  # Accessibility, as nixarchy ships it and turned off by the user.
  a11y-default = { };
  a11y-own-off.services.gnome.at-spi2-core.enable = false;

  # The advice in pkgs/omarchy/skills/nixos-performance/SKILL.md.
  sysctl-own-plain = {
    boot.kernel.sysctl = {
      "net.core.default_qdisc" = "cake";
      "net.ipv4.tcp_congestion_control" = "cubic";
    };
  };

  openssh-on-reference =
    { lib, ... }:
    {
      programs.nixarchy.user = lib.mkDefault "omarchy";
      programs.nixarchy.services.openssh.enable = true;
    };

  # A user's own wrapper as pkgs.devenv: it has no `override` to call (#2446).
  devenv-own-wrapper =
    { lib, ... }:
    {
      programs.nixarchy.user = lib.mkDefault "omarchy";
      programs.nixarchy.services.devenv.enable = true;
      nixpkgs.overlays = [
        (_: prev: { devenv = prev.runCommand "own-devenv" { version = "2.4.0"; } "mkdir $out"; })
      ];
    };

  openssh-own-passwords =
    { lib, ... }:
    {
      programs.nixarchy.user = lib.mkDefault "omarchy";
      programs.nixarchy.services.openssh.enable = true;
      services.openssh.settings.PasswordAuthentication = true;
    };

  openssh-own-null =
    { lib, ... }:
    {
      programs.nixarchy.user = lib.mkDefault "omarchy";
      programs.nixarchy.services.openssh.enable = true;
      services.openssh.settings.PasswordAuthentication = null;
    };

  openssh-own-mkdefault =
    { lib, ... }:
    {
      programs.nixarchy.user = lib.mkDefault "omarchy";
      programs.nixarchy.services.openssh.enable = true;
      services.openssh.settings.PasswordAuthentication = lib.mkDefault true;
    };

  # nixarchy exports /lib/qt-6/plugins for qtengine (#1736); the qt module adds
  # the same string. Both must reach the merged list, so a check for one
  # element would stay green with nixarchy's line removed.
  qt-own-platform-theme = {
    qt.enable = true;
    qt.platformTheme = "kde";
  };

  openssh-plain-line =
    { lib, ... }:
    {
      programs.nixarchy.user = lib.mkDefault "omarchy";
      services.openssh.enable = true;
    };

  keyboard-own-xkb = {
    programs.nixarchy.displayManagerBackend = "sddm";
    services.xserver.xkb.layout = "fr";
  };

  keyboard-own-options = {
    programs.nixarchy.displayManagerBackend = "sddm";
    services.xserver.xkb = {
      layout = "us,ru";
      options = "grp:caps_toggle";
    };
  };

  keyboard-own-vconsole =
    { lib, ... }:
    {
      services.xserver.xkb.layout = "de";
      environment.etc."vconsole.conf".text = lib.mkForce "KEYMAP=own\n";
    };

  keyboard-xkb-console = {
    console.useXkbConfig = true;
    services.xserver.xkb.layout = "de";
  };

  keyboard-imperative = {
    i18n.imperativeLocale = true;
    services.xserver.xkb.layout = "de";
  };

  keyboard-kwin-greeter = {
    programs.nixarchy.displayManagerBackend = "sddm";
    services.displayManager.sddm.wayland.compositor = "kwin";
    services.xserver.xkb.layout = "de";
  };

  sddm-own-plain = ownSddm;

  sddm-own-plasma = {
    imports = [ ownSddm ];
    services.desktopManager.plasma6.enable = true;
  };

  # #2000's workaround: the Omarchy theme picked on an SDDM nixarchy does not manage.
  sddm-own-omarchy-theme = {
    imports = [ ownSddm ];
    services.displayManager.sddm.theme = "omarchy";
  };

  # Phone beside the plain scrcpy and adb apps: all three name the same files (#2351).
  phone-own-scrcpy.programs.nixarchy.apps = {
    phone.enable = true;
    scrcpy.enable = true;
    android-tools.enable = true;
  };

  # nixarchy-voice ships omarchy-voice, and so does quattro (#2200).
  voice-on.home-manager.users.omarchy.programs.omarchy-voice.enable = true;
}
