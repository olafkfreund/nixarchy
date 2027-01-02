inputs:
{
  config,
  options,
  lib,
  nixarchyPkgs,
  pkgs,
  ...
}:
let
  cfg = config.programs.nixarchy;
  # nixpkgs' readOnlyPkgs declares nixpkgs.overlays internal and refuses a definition.
  keyringReadOnly = options.nixpkgs.overlays.internal or false;
  fileManagerServiceChosen =
    cfg.fileManager.service != null && cfg.fileManager.service != cfg.package.passthru.fileManager;
  defaultDisplayManager =
    import ../pkgs/omarchy/default-display-manager.nix lib cfg.package.version
      inputs.omarchy;
  sddmOn = cfg.displayManager && cfg.displayManagerBackend == "sddm";
  # Quattro only: timesyncd hears no network events under NetworkManager (#2150).
  # The selected package's own source, so a swapped package is asked, not the input.
  shipsResync = builtins.pathExists "${
    cfg.package.src or inputs.omarchy
  }/etc/NetworkManager/dispatcher.d/90-omarchy-resync-time";
  # Why: docs/internals/modules/nixos.md#default-fontconfig-conf-avail-50-omarchy-conf-whic
  # conf.d/50-omarchy.conf sorts before 50-user.conf, so `omarchy font cjk` wins per user (#2144).
  omarchyFontconfig = pkgs.writeTextDir "etc/fonts/conf.d/50-omarchy.conf" (
    let
      upstream = builtins.readFile "${inputs.omarchy}/default/fontconfig/conf.avail/50-omarchy.conf";
      region =
        {
          "zh-cn" = "SC";
          "zh-tw" = "TC";
          "zh-hk" = "HK";
          ko = "KR";
        }
        .${cfg.fonts.cjkDefault};
      families = [
        "Sans"
        "Serif"
        "Sans Mono"
      ];
      family = style: suffix: "<family>Noto ${style} CJK ${suffix}</family>";
    in
    if cfg.fonts.cjkDefault == "ja" then
      upstream
    else
      lib.replaceStrings (
        map (style: family style "JP") families
        ++ [
          "takes Japanese forms in every app, rather than\n       Korean in some and Japanese in others."
        ]
      ) (map (style: family style region) families ++ [ "uses the configured regional forms." ]) upstream
  );
  greeterThemeOn = cfg.displayManager && cfg.greeterThemeUser != null;

  filteredBrowserPolicy =
    name: source:
    pkgs.runCommandLocal name
      {
        nativeBuildInputs = [ pkgs.jq ];
        inherit source;
        policyNames = builtins.toJSON (
          if config.programs.chromium.enable then
            builtins.attrNames config.programs.chromium.extraOpts
          else
            [ ]
        );
      }
      ''
        jq --argjson names "$policyNames" 'reduce $names[] as $name (. ; del(.[$name]))' "$source" > "$out"
      '';

  # Omarchy's language registry (#1289). Absent on v4.0.4, so the option's enum
  # is empty there and `language` can only be null.
  registryFile = "${inputs.omarchy}/default/i18n/locales.json";
  registry =
    if builtins.pathExists registryFile then
      builtins.fromJSON (builtins.readFile registryFile)
    else
      { };

  # Quattro's after-sleep SDDM recovery (#1905). The wrapper sets its own PATH: an unresolved awk
  # reads as "no seat" and the script would restart SDDM, ending the session.
  hasSddmRecover =
    builtins.pathExists "${inputs.omarchy}/bin/omarchy-system-sddm-recover"
    || builtins.pathExists "${inputs.omarchy}/default/splash/ui/greeter.qml";
  sddmRecover = pkgs.writeShellApplication {
    name = "omarchy-sddm-recover";
    runtimeInputs = [
      config.systemd.package
      pkgs.gawk
    ];
    inheritPath = false;
    text = ''
      for c in systemctl loginctl awk; do
        command -v "$c" >/dev/null || { echo "omarchy-sddm-recover: $c not found" >&2; exit 1; }
      done
      exec ${cfg.package}/libexec/nixarchy-sddm-recover "$@"
    '';
  };

  # Hyprland's own nixpkgs pin, so its GPU drivers share its glibc. See the
  # hardware.graphics block below.
  hyprPkgs = inputs.hyprland.inputs.nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system};

  # glibc is backward compatible, not forward: everything on the machine can
  # load Hyprland's Mesa only if the system's glibc is at least as new. On
  # nixos-26.05 it is older, and the greeter could not start (#1211).
  hyprMesaFits = lib.versionAtLeast pkgs.glibc.version hyprPkgs.glibc.version;

  # #1163: while hardware.graphics.package is nixarchy's Mesa, a *different*
  # Mesa in extraPackages collides with it in buildEnv. Matched by pname, so an
  # overridden or i686 Mesa is caught too.
  g = config.hardware.graphics;
  # Main output only: mesa.opencl etc. share pname but ship no egl_vendor.d.
  isMesa = p: (p.pname or (lib.getName p)) == "mesa" && (p.outputName or "out") == "out";
  ours = hyprPkgs.mesa;
  ours32 = hyprPkgs.pkgsi686Linux.mesa;
  mesaClash =
    mine: oursPkg: extras:
    let
      candidates = lib.filter isMesa extras;
    in
    lib.optionals (candidates != [ ] && mine.outPath == oursPkg.outPath) (
      lib.filter (p: p.outPath != mine.outPath) candidates
    );
  clash64 = mesaClash g.package ours g.extraPackages;
  clash32 = lib.optionals g.enable32Bit (mesaClash g.package32 ours32 g.extraPackages32);

  # The rows of upstream's /etc overlay that are installed as themselves.
  isEdge = import ../pkgs/omarchy/is-quattro.nix lib cfg.package.version;
  # Not isEdge, which main's 4.6.x tag satisfies too: the tree decides (#2258).
  nativeSession = builtins.pathExists "${
    cfg.package.src or inputs.omarchy
  }/bin/omarchy-system-session";
  appLauncher = if nativeSession then "omarchy-launch-app" else "uwsm-app";
  # uwsm ships app-graphical.slice too; beside it, upstream's becomes a drop-in (#2272).
  appGraphicalSlice = pkgs.runCommand "nixarchy-app-graphical-slice" { } ''
    dest=$out/lib/systemd/user/${
      if config.programs.uwsm.enable then
        "app-graphical.slice.d/10-omarchy.conf"
      else
        "app-graphical.slice"
    }
    mkdir -p "$(dirname "$dest")"
    ln -s ${cfg.package}/share/omarchy/etc/systemd/user/app-graphical.slice "$dest"
  '';
  # Hyprland from the store entry point, as both session starts pass it.
  hyprlandStart = "${config.programs.hyprland.package}/bin/start-hyprland -- --config ${cfg.package}/share/omarchy/config/hypr/hyprland.lua";
  installedEtc = lib.attrNames (
    lib.filterAttrs (
      _: row:
      row.class == "installed"
      && !(row.edge or "" == "only" && !isEdge || row.edge or "" == "absent" && isEdge)
    ) (import ../data/etc-overlay.nix)
  );

  # Every storage driver nixpkgs would put in a "supports most hardware"
  # initrd, taken from nixpkgs rather than copied out of it.
  #
  # Offline install stage 3 (#436) installs the REFERENCE closure rather than
  # one built from the machine's own detected hardware-configuration.nix. So
  # the installed machine boots the reference's initrd, and whatever is not in
  # it cannot be mounted. Measured before this existed: the ISO carried 103
  # initrd modules and the reference 63, the 61 missing including md_mod and
  # raid0/1/10/456, hpsa, arcmsr, aic79xx, hv_storvsc, vmxnet3 and thirty-odd
  # pata_/sata_ controllers.
  #
  # ## Why not `hardware.enableAllHardware = true`
  #
  # Because it also sets `hardware.enableRedistributableFirmware = true` at
  # NORMAL priority (nixos/modules/hardware/all-hardware.nix:175), and this
  # module sets that same option at mkDefault so an adopter can turn blobs off
  # with a plain `false`. tests/firmware-guard.nix asserts exactly that, and
  # says why: "a guard that only checked the value would pass on an mkForce
  # that takes their choice away".
  #
  # Two normal-priority definitions cannot be reconciled by adding a third at
  # any priority -- anything that wins over all-hardware wins over the adopter
  # too. So enabling the option is incompatible with the guarantee, and it was
  # tried: it failed evaluation with "hardware.enableRedistributableFirmware
  # has conflicting definition values".
  #
  # ## So the list is asked for instead of the option
  #
  # Evaluate nixpkgs' all-hardware.nix by itself inside a minimal lib.evalModules
  # (only the three options all-hardware.nix reads or defines) rather than a full
  # ~1,000-module lib.nixosSystem. The list stays nixpkgs-maintained -- it rises
  # when they raise it -- while the firmware decision stays ours, and evaluation
  # takes ~1 ms instead of ~0.9s.
  allHardwareInitrdModules =
    (lib.evalModules {
      specialArgs = {
        inherit pkgs;
      };
      modules = [
        "${inputs.nixpkgs}/nixos/modules/hardware/all-hardware.nix"
        {
          options = {
            boot.initrd.availableKernelModules = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
            };
            boot.kernelPackages = lib.mkOption {
              type = lib.types.raw;
            };
            hardware.enableRedistributableFirmware = lib.mkOption {
              type = lib.types.bool;
              default = false;
            };
          };
          config = {
            hardware.enableAllHardware = true;

            # THE SAME KERNEL this machine runs, and it is load-bearing.
            #
            # all-hardware.nix gates part of its list on the kernel version --
            # `pata_qdi` only for versions older than 7.0, at line 108. A probe
            # on nixpkgs' default kernel therefore asked for a module that does
            # not exist in 7.2.4, and the failure surfaced three derivations
            # away, in modules-shrunk:
            #
            #   root module: pata_qdi
            #   modprobe: FATAL: Module pata_qdi not found in directory
            #             .../linux-7.2.4-modules/lib/modules/7.2.4
            #
            # config.boot.kernelPackages rather than a literal, so an adopter who
            # pins a different kernel gets a list computed for THEIR kernel. No
            # cycle: the probe produces initrd module names and reads only the
            # kernel, which does not depend on them.
            boot.kernelPackages = config.boot.kernelPackages;
          };
        }
      ];
    }).config.boot.initrd.availableKernelModules;

  # Where the resolved-path half of the flake's safe.directory entry lives.
  #
  # Under /var/lib rather than /etc: /etc/gitconfig is a store symlink that
  # nothing can append to, and this value is not knowable until the machine
  # it describes exists. Root-owned and root-writable only, because git reads
  # it as configuration for whoever loads it -- a file a normal user could
  # write would be a way to hand root arbitrary git settings.
  safeDirInclude = "/var/lib/nixarchy/gitconfig-flake";

  sessionClassUser =
    let
      loginSession = "${cfg.package.src or inputs.omarchy}/default/splash/login-session";
    in
    builtins.pathExists loginSession
    && lib.hasInfix "export XDG_SESSION_CLASS=user" (builtins.readFile loginSession);

  # Why: docs/internals/modules/nixos.md#omarchys-session-launched-from-its-own-hyprland-lu
  omarchySessionLauncher = pkgs.writeShellScript "omarchy-session" (
    ''
      export OMARCHY_PATH=${cfg.tree}
    ''
    + (
      if nativeSession then
        ''
          # Omarchy's scripts are unwrapped; a display manager may start this with no system PATH (#2258).
          export PATH="/run/wrappers/bin:/run/current-system/sw/bin''${PATH:+:$PATH}"
        ''
        # greetd clears the session class after PAM; upstream's login-session restores it (#2281).
        + lib.optionalString sessionClassUser ''
          export XDG_SESSION_CLASS=user
        ''
        + ''
          exec ${cfg.package}/bin/omarchy-system-session start
        ''
      else
        ''
          exec ${pkgs.uwsm}/bin/uwsm start -N Omarchy -D Hyprland -- ${hyprlandStart}
        ''
    )
  );

  # Whether fcitx5 is the input method actually in force, which is both what
  # the unit below can start and what the environment variables would be true
  # about. Read back out of the option rather than assumed, because the
  # defaults this module sets for it are mkDefault.
  usingFcitx5 = config.i18n.inputMethod.enable && config.i18n.inputMethod.type == "fcitx5";

  # Why: docs/internals/modules/nixos.md#default-environment-d-10-omarchy-fcitx-conf-plus-t
  pinyinWithoutBrowser = pkgs.qt6Packages.fcitx5-chinese-addons.overrideAttrs (o: {
    buildInputs = lib.remove pkgs.qt6Packages.qtwebengine o.buildInputs;
    cmakeFlags = (o.cmakeFlags or [ ]) ++ [ "-DENABLE_BROWSER=OFF" ];
  });

  # Env set here, not on the unit: Environment= and path would also reach the daemon.
  # PATH appends so checks.input-methods can stub hyprctl.
  fcitx5AlignProfile = pkgs.writeShellScript "omarchy-fcitx5-align-profile" ''
    export OMARCHY_PATH=${cfg.package}/share/omarchy
    export PYTHONPATH=$OMARCHY_PATH/default/input-methods
    export PATH=$PATH:${config.programs.hyprland.package}/bin
    exec ${pkgs.python3}/bin/python3 ${../pkgs/omarchy/fcitx5-align-profile.py}
  '';

  # providedSessions has to match the .desktop basename or NixOS refuses it.
  #
  # The label is Nixarchy and the id stays `omarchy`, which is not an
  # oversight. `Name=` is what a greeter prints; the basename is what it
  # *remembers* -- SDDM, GDM and greetd all persist the last session by file
  # id, so renaming the file would log everyone who already picked this
  # session into whatever the greeter falls back to, once, with no
  # explanation. A label costs nothing to change and an id costs a support
  # thread.
  omarchySession =
    (pkgs.writeTextFile {
      name = "omarchy-wayland-session";
      destination = "/share/wayland-sessions/omarchy.desktop";
      text = ''
        [Desktop Entry]
        Name=Nixarchy
        Comment=Omarchy on NixOS, through Hyprland
        Exec=${omarchySessionLauncher}
        Type=Application
        DesktopNames=Hyprland
      '';
    }).overrideAttrs
      (_: {
        passthru.providedSessions = [ "omarchy" ];
      });
  # The prebuilt nix-index database and the two wrappers that read it (#628).
  #
  # Through `import <input> { inherit pkgs; }` rather than through the input's
  # own NixOS module, and the reason is Mode A. `imports` cannot be
  # conditional, and their module's `programs.nix-index-database.enable`
  # defaults to TRUE -- so importing it would turn nix-index on for somebody
  # who imported nixosModules.nixarchy and left programs.nixarchy.enable at
  # false, which is the one thing this module promises never to do. Taking the
  # packages and putting them inside our own mkIf costs three lines and keeps
  # the promise.
  nixIndexPackages = import inputs.nix-index-database { inherit pkgs; };

  # The `command not found` answer, which is not nix-index's own.
  #
  # nix-index's handler ends at `nix shell nixpkgs#foo`. That is the right
  # sentence on a machine whose software is imperative, and the wrong one
  # here: this machine's packages live in a file, and an ephemeral shell is
  # gone at the next prompt. The two lines a stuck beginner needs are the one
  # that runs it now and the one that writes it down -- `, foo` and
  # `nixarchy pkg add <attr>`.
  #
  # Declare nix-locate: writeShellApplication prepends runtimeInputs but also
  # inherits the caller's PATH. Without it, one machine may work while another
  # reports "nothing provides that command" for a missing tool.
  shellTree = import ./shell-tree.nix "${cfg.tree}";

  commandNotFound = pkgs.writeShellApplication {
    name = "nixarchy-command-not-found";
    runtimeInputs = [
      nixIndexPackages.nix-index-with-db
      pkgs.coreutils
    ];
    text = ''
      cmd=''${1:-}
      [ -n "$cmd" ] || exit 127

      # Without --all, nix-locate shows packages from nix-env -qa; --minimal
      # drops everything but the name. x and s cover executables and symlinks.
      if ! hits=$(nix-locate --minimal --no-group \
        --type x --type s --whole-name "bin/$cmd"); then
        echo "$cmd: command not found; nix-locate failed (is its database available?)." >&2
        exit 127
      fi
      hits=$(printf '%s\n' "$hits" | head -n 5 || true)

      if [ -z "$hits" ]; then
        echo "$cmd: command not found, and nothing in nixpkgs provides bin/$cmd." >&2
        echo "  nixarchy search $cmd    looks for it by name instead" >&2
        exit 127
      fi

      first=$(printf '%s\n' "$hits" | head -n 1)

      echo "$cmd: command not found. In nixpkgs it comes from:" >&2
      printf '%s\n' "$hits" | while IFS= read -r attr; do
        [ -n "$attr" ] || continue
        echo "  $attr" >&2
      done
      echo >&2
      echo "  Run it once:      , $cmd" >&2
      echo "  Keep it:          nixarchy pkg add $first    (then: nixarchy apply)" >&2
      exit 127
    '';
  };

  # nixd, told where the flake is -- which is the whole of #630.
  #
  # These expressions are what a user is otherwise asked to write by hand, out
  # of two facts they have to know: the path of their flake and the attribute
  # their machine is under. Both are already in this evaluation, so neither
  # has to be guessed. Shared with modules/home.nix through
  # `programs.nixarchy.nixdSettings`, because the settings have to land in
  # five editors' config files and a second copy would be a second answer.
  #
  # builtins.getFlake on a path, not a flake reference: nixd evaluates this in
  # its own nix, with no flake registry entry for this machine.
  nixdSettings = {
    nixpkgs.expr = "import (builtins.getFlake \"${cfg.flake}\").inputs.nixpkgs { }";
    formatting.command = [ "${lib.getExe pkgs.nixfmt}" ];
  }
  # The option expressions name `nixosConfigurations.<host>`, so they need a
  # host to name. An empty networking.hostName is a real state -- every
  # nixosTest node has one, and so does a configuration evaluated before the
  # installer has written a hostname -- and interpolating it produces
  # `nixosConfigurations..options`, which nixd would evaluate, fail on, and
  # report as nothing at all. Completion against nixpkgs still works without
  # this half, so the half that cannot work is left out rather than shipped
  # broken.
  // lib.optionalAttrs (config.networking.hostName != "") {
    options = {
      nixos.expr = "(builtins.getFlake \"${cfg.flake}\").nixosConfigurations.${config.networking.hostName}.options";
      # home-manager's options are not a top-level attribute of the system;
      # they are the per-user submodule's, and getSubOptions is the only way
      # to reach them from outside an evaluated user. Without this line nixd
      # completes NixOS options and silently knows nothing about home.*.
      home-manager.expr = "(builtins.getFlake \"${cfg.flake}\").nixosConfigurations.${config.networking.hostName}.options.home-manager.users.type.getSubOptions []";
    };
  };

  # Why: docs/internals/modules/nixos.md#the-catalogue-for-1166-built-here-rather-than-in-f
  # A tree with no commit (a dirty checkout) has no self.rev; it links to main.
  src = toString ../.;
  rev = inputs.self.rev or "main";
  # Reaches our HM module through sharedModules only; a per-user import of it
  # is not catalogued.
  hmOpts =
    (options.home-manager.users.type.getSubOptions [
      "home-manager"
      "users"
    ]).programs.nixarchy or { };
  # strict: true fails on a warning, such as an option with no description;
  # only checks.option-descriptions builds that one (#2326).
  optionsDoc =
    strict:
    (pkgs.nixosOptionsDoc {
      options = {
        programs.nixarchy = options.programs.nixarchy;
        hm = hmOpts;
      };
      # A missing description elsewhere must not abort the shipped build.
      warningsAreErrors = strict;
      transformOptions =
        opt:
        opt
        // {
          # The strict check needs only the descriptions; the commit links would make
          # its proof follow every commit (#2341).
          declarations =
            if strict then
              [ ]
            else
              map (
                d:
                if lib.hasPrefix (src + "/") (toString d) then
                  let
                    subpath = lib.removePrefix (src + "/") (toString d);
                  in
                  {
                    url = "https://github.com/olafkfreund/nixarchy/blob/${rev}/${subpath}";
                    name = subpath;
                  }
                else
                  d
              ) opt.declarations;
        };
    }).optionsJSON;
  nixarchyOptions = optionsDoc false;
  # The manual and llms.txt only, not the 23 MB docs/ (mostly screenshots).
  nixarchyDocs = pkgs.linkFarm "nixarchy-docs" [
    {
      name = "manual";
      path = ../docs/manual;
    }
    {
      name = "llms.txt";
      path = ../docs/llms.txt;
    }
  ];
in
{
  # Names this file as "declared in" (#1166). Here, not as an imports wrap in
  # flake.nix: an extra import level reorders list merges (free-space, #1176).
  _file = ./nixos.nix;

  imports = [
    # Keep the shared argument lazy and outside the feature gates.
    { _module.args.nixarchyPkgs = inputs.self.lib.overlayPkgs pkgs; }
    inputs.home-manager.nixosModules.home-manager
    inputs.nixarchy-omatheme.nixosModules.default
    (import ./apps.nix inputs)
    ./local-ai.nix
    ./fleet.nix
    ./auto-update.nix
    ./confirm.nix
    (import ./services inputs)
    ./preview.nix
    (import ./greetd.nix omarchySessionLauncher)
    ./firstboot.nix
    ./flatpaks.nix
    inputs.nix-flatpak.nixosModules.nix-flatpak
    # Flatpak & Snap from the menu (#912). `default` = the plugin's module plus
    # nix-snapd; nixarchy is now the one place nix-snapd is imported. Inert until
    # ~/.config/nixarchy/flatsnap.nix declares something: no snapd, no unit.
    inputs.nixarchy-flatsnap.nixosModules.default

    # Declarative secrets, for the bundled services that need one. Imported
    # unconditionally and INERT: upstream gates its whole config on
    # `sops.secrets != {}` and `sops.templates != {}`, so a machine that
    # declares neither -- every Mode A machine, and every machine today --
    # gains no unit, no activation script and no package from this line.
    # nixarchy sets no sops option of its own; the host-key identity is
    # already upstream's default. tests/options.nix asserts both halves.
    inputs.sops-nix.nixosModules.sops
  ];

  options.programs.nixarchy = {
    enable = lib.mkEnableOption "Nixarchy, the Omarchy desktop vendored for NixOS";

    # #774. A NixOS switch in front of a Home Manager module, which is the
    # bridge services.boxes already uses: data/apps.nix and Install > Search
    # write NixOS options, and upstream's voice module defines
    # programs.omarchy-voice under Home Manager. Without something at this
    # level the catalogue row writes an option that does not exist, which is
    # exactly what the first attempt did.
    #
    # Off by default and deliberately not a default plugin: the closure is
    # 7.2 GiB measured at 2.4.0 (#1147), most of it whisper and the Piper
    # models, and the models are IN the package so an off switch would not
    # shrink the machine.
    voice.enable = lib.mkEnableOption ''
      nixarchy-voice: speech into desktop actions. 7.2 GiB installed. Desktop
      control, the wake word and notification logging each stay off until you
      turn them on in `programs.omarchy-voice`
    '';

    # #942. Separate from `voice` above and deliberately so: voice is speech
    # into desktop ACTIONS, dictation is speech into the focused window. They
    # are different packages and the manual keeps them distinct.
    dictation.enable = lib.mkEnableOption ''
      voxtype dictation: Alt+Space toggles it and Right Alt holds it, typing
      into the focused window. Downloads a ~150 MB whisper model on first activation,
      into your data directory rather than the store, so a machine with no
      network gets a failed unit you can see rather than a feature that
      silently does nothing
    '';

    # Why: docs/internals/modules/nixos.md#nixarchy-wrote-this-machine-as-a-property-of-the-c
    installerManaged = lib.mkOption {
      type = lib.types.bool;
      default = false;
      internal = true;
      description = ''
        Whether this configuration descends from the host module the Nixarchy
        installer generates. Set by installer/host.nix and by nothing else.

        Surfaced to shell tools as /etc/nixarchy/managed, which is the single
        predicate every armed command gates on: nixarchy commits, pushes and
        rewrites configuration only on a machine it wrote.
      '';
    };

    tree = lib.mkOption {
      type = lib.types.path;
      default = "${cfg.package}/share/omarchy";
      internal = true;
      description = ''
        What OMARCHY_PATH points at: Omarchy's tree, with the files nixarchy
        generates for THIS machine in it. modules/apps.nix sets it to a mirror
        of the package whose default/omarchy/omarchy-menu.jsonc carries the
        Install-row rewrites, which is what keeps that menu off pacman without
        taking the extension file upstream documents as the user's -- #210.

        Not readOnly, and defaulted to the package's own tree: a configuration
        with the apps module inert still has to resolve to something.
      '';
    };

    package = lib.mkOption {
      type = lib.types.package;
      # Why: docs/internals/modules/nixos.md#built-from-your-nixpkgs-through-this-flakes-overla
      default = nixarchyPkgs.omarchy;
      defaultText = lib.literalExpression "(nixarchy.lib.overlayPkgs pkgs).omarchy";
      description = "The vendored Omarchy tree providing OMARCHY_PATH.";
    };

    fileManager = lib.mkOption {
      type = lib.types.submodule {
        options = {
          desktop = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = cfg.package.passthru.fileManagerDesktop;
            defaultText = lib.literalExpression "config.programs.nixarchy.package.passthru.fileManagerDesktop";
            description = ''
              Desktop file ID to use as the system default for `inode/directory`.
              `null` leaves the folder association unset by Nixarchy.
            '';
          };

          command = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            description = ''
              Shell command used by the Omarchy file manager keybindings and
              menu launchers. The `-cwd` launcher appends one directory
              argument, which the command must accept. `null` uses the launchers
              from the selected Omarchy package.
            '';
          };

          service = lib.mkOption {
            type = lib.types.nullOr lib.types.package;
            default = cfg.package.passthru.fileManager;
            defaultText = lib.literalExpression "config.programs.nixarchy.package.passthru.fileManager";
            description = ''
              Package providing the `org.freedesktop.FileManager1` D-Bus service.
              A replacement must ship exactly one `.service` file with that
              `Name=` in `share/dbus-1/services`. `null` is allowed when the
              selected Omarchy package has no file manager.
            '';
          };

          chooserPortal = lib.mkOption {
            type = lib.types.nullOr (lib.types.strMatching "[A-Za-z0-9._-]+");
            default = null;
            description = ''
              Portal backend name for the `FileChooser=` preference in
              `hyprland-portals.conf`, with GTK as the fallback. `null` uses the
              shipped preference when Nixarchy owns the line.
            '';
          };
        };
      };
      default = { };
      description = "File manager choices for the Nixarchy desktop.";
    };

    fileManagerLaunchers = lib.mkOption {
      type = lib.types.attrsOf lib.types.package;
      default = { };
      internal = true;
      description = "File manager launcher packages shared by the system profile and the Omarchy tree, keyed by script name.";
    };

    session = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Register "Nixarchy" as its own entry in wayland-sessions, so any
        greeter can offer it alongside whatever else the machine runs. The
        session id stays `omarchy`, so a greeter that already remembers this
        session keeps remembering it.

        This is what makes nixarchy coexist with an existing Hyprland setup.
        The session names Omarchy's own hyprland.lua with Hyprland's --config,
        so it does not need to own ~/.config/hypr/hyprland.lua -- yours keeps
        serving your session, and this one keeps serving Omarchy's.

        The two still share ~/.config/hypr/{monitors,input,bindings,looknfeel,
        autostart}.lua, because Omarchy's bootstrap builds Hyprland's Lua
        module path from $HOME/.config and nothing else. Editing those changes
        both sessions.
      '';
    };

    displayManager = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Enable the selected display manager with Omarchy's greeter. Turn it off on a machine that
        already has one: GDM, greetd, LightDM and ly all launch Omarchy's
        session out of wayland-sessions perfectly well, and you lose the
        branded greeter rather than the desktop. Two display managers at once
        is not a working configuration -- NixOS gets two definitions of
        displayManager.generic.execCmd and refuses to build.

        This is an option rather than something derived from whether another
        greeter is enabled, because deriving it does not work: NixOS computes
        parts of the display-manager machinery *from* sddm.enable, so reading
        gdm.enable or greetd.enable back out of the config closes a loop and
        evaluation dies with "infinite recursion". Asking outright cannot.
      '';
    };

    displayManagerBackend = lib.mkOption {
      type = lib.types.enum [
        "sddm"
        "greetd"
      ];
      default = defaultDisplayManager;
      defaultText = lib.literalMD "`greetd` on Edge when the upstream SDDM theme is absent, otherwise `sddm`.";
      description = "Display manager to configure when programs.nixarchy.displayManager is enabled.";
    };

    user = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "alice";
      description = ''
        The user who runs the desktop.

        Set this and nixarchy can do the few things that need to name someone.
        Today that is the `input` group: upstream's installer runs
        `usermod -aG input`, and without it the dictation tools and game
        controllers Omarchy offers cannot read their devices. There is no way
        to infer it -- a NixOS machine has many users and the module cannot
        guess which one logs into Omarchy -- so leaving this unset simply skips
        that step rather than picking someone.

        It is required when `displayManagerBackend` is `"greetd"`, which is the
        default on an Omarchy pin that no longer ships SDDM: greetd signs this
        account in. Set `displayManagerBackend = "sddm"` to keep SDDM instead.

        `browserThemeUser` is deliberately *not* inherited from this. Naming
        the desktop user should not also hand them the browsers' policy
        directories, which on a shared machine means policy for everyone; set
        that one separately if you want it.
      '';
    };

    browserThemeUser = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      # Not `cfg.user`: naming the desktop user should not silently hand them
      # the browsers' policy directories. See the description below for why
      # that is a decision to make on purpose.
      default = null;
      example = "alice";
      description = ''
        Let this user's theme switches set the Chromium/Chrome/Edge/Brave
        accent colour, by creating the browsers' policy directories and giving
        them to that user.

        Off by default, and worth understanding before turning on. Chromium
        reads policy only from /etc/<browser>/policies/managed -- there is no
        per-user equivalent, by design, because policy is an administrator
        control. Making that directory writable by a user therefore lets them
        set policy for *every* user of the machine: proxies, forced
        extensions, the lot. On a single-user desktop that is a distinction
        without a difference; on a shared machine it is a real one.

        What it buys is the accent colour alone. Light and dark already follow
        the theme without this, through the settings portal rather than a
        policy file -- so the browser is themed either way, just not tinted.
      '';
    };

    greeterThemeUser = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "alice";
      description = ''
        Show this user's theme colours on the login screen, and their theme
        wallpaper on SDDM. Other users see them at login too. Requires displayManager.
      '';
    };

    flatpaks = {
      uninstallUnmanaged = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Remove Flatpaks that this configuration does not declare, including
          ones installed by hand with `flatpak install`.

          On, the file is the truth: the machine's Flatpaks are exactly what
          your configuration lists, and anything else is gone at the next
          rebuild. That is the same promise nixarchy already makes about
          packages, and it is the reason someone would want this.

          Off by default, and the default is the point. Removing software a
          person installed themselves is the one thing this project has said
          it will not do -- the README puts it as "deselecting is the only
          removal nixarchy is allowed to perform. An app that arrived from
          your own configuration is not this menu's to take away." Turning
          this on crosses that line, deliberately, on a machine where you have
          decided the configuration is the only truth.

          Neither answer is wrong. What would be wrong is deleting somebody's
          software without their having asked.
        '';
      };
    };

    nixSkills = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Give this machine's agents the Nix skills from
        [nix-skills](https://github.com/olafkfreund/nix-skills), alongside
        nixarchy's own.

        They are grounded in the upstream Nix manual and answer the questions
        nixarchy's own skills do not: the language itself, packaging, Home
        Manager, nix-darwin, MicroVMs, devenv projects, and the NixOS wiki.

        They never take a name one of nixarchy's skills already holds, nor one
        you wrote yourself: a name already in use is reported and left alone.
        Turning this off removes their links at the next switch, and leaves
        everything else where it was.
      '';
    };

    allowUnfree = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Allow unfree packages.

        Most of what the Install menu offers is unfree -- the browsers, the
        editors, Steam, the AI clients. Leaving licence policy to the consumer
        sounded principled and in practice meant picking an app, running
        nixarchy-apply, and watching the rebuild die on a licence error with
        nothing on screen explaining that the fix was a line in a file you had
        never opened.

        Set this to false for nixpkgs' own default instead. Turn it off HERE
        rather than by writing nixpkgs.config.allowUnfree = false yourself:
        nixpkgs.config is a free-form attribute set, so two definitions of the
        same key do not resolve by priority the way a normal option does, and
        yours would not win -- not even with mkForce.
      '';
    };

    binaryCaches = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Add nixarchy.cachix.org and hyprland.cachix.org as substituters.
        Without them, enabling nixarchy means compiling a compositor.

        This is the one thing here that changes a machine without any chance
        of a conflict to warn you: substituters and trusted-public-keys are
        lists, so they merge silently into whatever you already trust. Set
        this to false if that is not a decision you want made for you --
        everything still builds, it just builds locally.
      '';
    };

    cudaCache = lib.mkOption {
      type = lib.types.bool;
      default = cfg.binaryCaches;
      defaultText = lib.literalExpression "config.programs.nixarchy.binaryCaches";
      description = ''
        Add the community CUDA cache, `cache.nixos-cuda.org`, on a machine that
        declares an NVIDIA card. Nothing on any other machine: the substituter
        appears only when `hardware.nvidia.enabled` is true, so an AMD or a VM
        host pays nothing for this option existing.

        Why it needs to exist at all: `cache.nixos.org` does not carry
        `cudaSupport` builds -- the NixOS Foundation does not redistribute
        CUDA binaries -- so a machine that turns CUDA on compiles PyTorch,
        and `magma-cuda-static` alone is around a 10GB closure.

        Follows programs.nixarchy.binaryCaches, because somebody who turned
        that off said something about trust rather than about Hyprland. Its own
        option so the decision can still be made per cache -- this one is a
        community cache rather than one Cachix runs for a named project.

        **The trap, which costs more than this option saves.** Narrowing
        `cudaCapabilities` to your own card, with `cudaForwardCompat = false`,
        genuinely cuts closure size and compile time -- and it takes you OFF
        this cache, because what the cache holds is the DEFAULT capability set.
        It is a source-build optimisation, and on a machine that could have
        substituted everything it makes the rebuild strictly slower. Leave the
        capabilities alone unless you have decided to build locally anyway.

        There is no ROCm equivalent. `rocmSupport` means local builds, full
        stop; the vulkan Ollama build is how an AMD machine sidesteps that.
      '';
    };

    preinstalls = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Install the desktop applications Omarchy ships preinstalled -- the set
        omarchy-install-preinstalls restores and Remove > Preinstalls takes
        away. Upstream has these on a fresh machine, so they are on here too.

        Omarchy's own applications (Hype, Signed, Monologue, Cards, Checkmate, Omacalc, Omacut,
        Omawrite, Aether) come through `omarchyApps.enable`, which follows this
        option. obsidian is unfree, so it would abort the whole rebuild rather
        than fail on its own: enable `apps.obsidian` for it instead. cliamp is
        included. lazydocker is already a runtime dependency. OBS Studio,
        Kdenlive and Xournal++ left with Omarchy 4.5; `nixarchy pkg add` brings
        any of them back.

        gliff, Omarchy's Hyprland remote desktop over ssh, is included: it is in
        upstream's base packages rather than its preinstalls, and lives here so
        it can be left out the same way, and the Gliff-Manager bar widget comes
        with it. A machine you connect *to* also needs `services.openssh.enable`.

        Turning this off is the declarative Remove > Preinstalls.
      '';
    };

    defaultAgent = lib.mkOption {
      type = lib.types.nullOr (
        lib.types.enum [
          "claude"
          "codex"
          "opencode"
          "crush"
          "gemini"
          "agy"
          "copilot"
          "grok"
        ]
      );
      default = null;
      example = "opencode";
      description = ''
        Which coding agent this machine's Omarchy menu treats as the default:
        the one `omarchy-agent` launches, and the one the Ask menu's whole
        group is gated on.

        Setting this installs the agent and records the choice, so it survives
        a rebuild and travels to the next machine installed from this flake.
        Without it the choice exists only in
        `~/.config/omarchy/defaults/agent`, written by the menu at runtime --
        which is the one thing this project exists to replace.

        The menu still works and still writes that file, so a machine can be
        changed at a prompt. This option is authoritative on the next
        activation: the configuration is the source of truth, and a menu click
        that outlived a rebuild would be a second, invisible one.

        The ids match `omarchy-default-agent`'s. This option installs these
        eight. The menu installs more of them from nixpkgs, such as `pi` and
        `omp`, and names where the ones nixpkgs lacks are packaged.
      '';
    };

    bootSplash = lib.mkOption {
      type = lib.types.enum [
        "defer"
        "force"
        "off"
      ];
      default = "defer";
      description = ''
        What to do about nixarchy's Plymouth boot splash.

        The theme DIRECTORY is called `omarchy`, and stays called that:
        `boot.plymouth.theme` names a directory, so renaming it means moving
        `themePackages` in the same breath. What is inside it is ours -- every
        image `omarchy.script` draws is drawn by `pkgs/omarchy/nixarchy-logo.py`
        and `nixarchy-plymouth-chrome.py`, and the theme's own `Name=` is
        nixarchy. `checks.options` asserts that, for this splash and for the
        live image's.

        `defer` sets it at `mkDefault`, so anything that names a theme of its
        own keeps it -- stylix does, which is why a stylix machine boots to the
        stylix splash with nixarchy installed. This is the default because a
        boot splash is a taste, and one already chosen should survive.

        `force` takes nixarchy's instead. Both `boot.plymouth.theme` and
        `boot.plymouth.themePackages` are forced together, because forcing only
        the name leaves NixOS asserting a theme that is not in the package list
        and failing the build -- which is exactly what someone reaching for
        `lib.mkForce` on the theme alone runs into.

        `off` leaves `boot.plymouth` untouched, including `enable`.
      '';
    };

    preinstallsExclude = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "pinta" ];
      description = ''
        Preinstalled applications to leave out, by nixpkgs attribute name.

        `preinstalls` is all-or-nothing, which is the one thing the Remove menu
        cannot express: an app in the selection can be deselected on its own,
        but the preinstalled set could only be taken away whole. This is the
        per-application half of it -- the declarative equivalent of removing
        one app rather than the group.

        Names that match nothing are an error rather than a typo you find by
        noticing the app is still installed. obs-studio, kdenlive and xournalpp
        left with Omarchy 4.5; those names are still accepted and do nothing.
      '';
    };

    shellIntegration = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Source Omarchy's shell chain into interactive zsh, when zsh is
        enabled. Upstream ships bash and nothing else, so this is the same
        aliases and functions -- compress, dip, hdl, iso2sd, the tmux layouts
        -- reaching a shell that had none of them.

        Three of upstream's five rc files are portable and are sourced as-is.
        The two that are genuinely bash (shopt and BASH_COMPLETION internals;
        `starship init bash`, fzf's bash key bindings)
        are done against the same tools' zsh support instead. bash-specific
        completions and the readline inputrc are left alone: zsh has compinit
        and ZLE, and a half-ported version of either is worse than neither.

        See programs.nixarchy.bashIntegration for bash.
      '';
    };

    bashIntegration = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Source Omarchy's bash rc chain -- default/bash/{envs,shell,aliases,
        functions,init,inputrc} plus every file in default/bash/fns -- into
        interactive bash. This is what provides the shell functions the manual
        documents (compress, dip, hdl, tdl, iso2sd, worktree and tmux
        helpers), and it needs no patching here because every path in that
        chain resolves through OMARCHY_PATH, which this module already
        exports.

        Nothing in the desktop depends on it: the menus and bin/ call the
        omarchy-* executables directly, not these functions. It is on by
        default because it is a real part of Omarchy, but it is opinionated --
        it aliases `ls` to eza, `cd` to zoxide, `g` to git, and sets EDITOR
        and BROWSER -- so it is worth turning off if you bring your own shell
        config. It loads from /etc/bashrc, i.e. before ~/.bashrc, so anything
        you define yourself still wins.
      '';
    };

    commandNotFound = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Answer `command not found` with the package that carries the command,
        a way to run it once, and the line that installs it for good.

        The Arch reflex is `pacman -S thing`, and on NixOS it is a dead end at
        precisely the moment a beginner is already stuck. NixOS' own
        `programs.command-not-found` cannot help on a flake machine: it reads
        a database that only the channel mechanism ships, so on every machine
        this project writes it is either absent or stale and the shell says
        nothing at all.

        What this turns on instead is `nix-index`, with the PREBUILT database
        from the nix-index-database input -- the distinction that makes the
        feature exist rather than being a package nobody can use. nix-index's
        own index is produced by walking nixpkgs for hours, and an answer that
        arrives after an afternoon is not an answer to somebody at a prompt.

        It also installs `comma`, so `, somecommand` runs a thing once without
        installing it, and it replaces the handler's stock advice with this
        machine's: `nixarchy pkg add <attr>` then `nixarchy apply`, which is
        the permanent form on a machine whose software lives in a file.

        Turning it off leaves `programs.nix-index` and
        `programs.command-not-found` exactly as your own configuration has
        them.
      '';
    };

    mcp = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Declare the NixOS MCP server (`mcp-nixarchy`, a fork of `mcp-nixos` that
        also answers nixarchy's own options and manual) in the coding agents this
        machine already seeds skills into.

        LLMs write bad Nix because the corpus is small, the language is lazy
        and untyped, and option names are not guessable -- the failure this
        repository's own AGENTS.md files are full of is an agent confidently
        naming an option that does not exist. An MCP server answers that
        question against the real package and option sets rather than against
        a model's memory of them.

        Three agents get it everywhere, and pi as a fourth where it is
        installed. Claude Code (`~/.claude.json`), Codex (`~/.codex/config.toml`)
        and opencode (`~/.config/opencode/opencode.json`) each have a
        documented MCP configuration file, and each wants the same server in a
        different shape -- which is why the config is generated by
        mcp-servers-nix rather than written out three times here. Pi documents
        `~/.pi/agent/mcp.json`, in Claude Code's shape, from pi 0.99.2 onward,
        and gets it only on a machine that has pi, through `localAi.agents`,
        running a pi at least that new. The other skill directory this
        machine writes, `~/.agents/skills`, has no documented MCP
        configuration file to write, and inventing a path for it would be a
        feature that silently does nothing.

        Never clobbers: each file is merged into, key by key, so a server you
        declared yourself survives and nothing else in the file is touched.
      '';
    };

    # #773. Its own switch, off, and deliberately NOT behind `mcp` above,
    # which is on for everyone. Why: spec/2026-09-22-773-ai-mirror-default.md
    aiMirror.mcp = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Connect Claude Code, Codex and opencode -- and pi, where it is
        installed and at least 0.99.2 -- to ai-mirror, which lets an
        agent see this desktop and, once you say yes on screen, drive its
        keyboard and mouse. The ai-mirror widget in the bar shows when an agent
        is watching or driving, and Super+Shift+Escape takes control back.

        What the yes does and does not cover: an agent reaching ai-mirror
        through this connection cannot answer its own request. An agent with a
        shell on your account can -- it can run `ai-mirror control confirm`
        itself -- and no prompt inside your session can stop that. Run an agent
        you do not trust in a sandbox or a MicroVM instead.

        Turning this off takes the connection back out of the agents'
        configuration files, unless you wrote the entry yourself.
      '';
    };

    # #1153, backported onto v4.0.4 from omacom/omarchy #6792 and #12429. On
    # by default for an installer-managed machine; Mode A gets nothing, same
    # as everything under this option (config = lib.mkIf cfg.enable below).
    owe.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Video and GIF desktop backgrounds, and the same video on the lock
        screen, through owe (pkgs/apps/owe.nix) -- Omarchy's wallpaper
        engine, backported here ahead of the Omarchy release that ships it.
        A video background plays its sound through the default audio
        output, the same as upstream.

        owe is experimental upstream; this option is how you take it back
        off a single machine. With it off, video and GIF files are still
        listed and selectable as backgrounds, but the backported shell's
        base layer draws nothing for one -- the desktop goes empty, not an
        error -- because nothing is left running to feed it frames.
      '';
    };

    languageServer = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Install `nixd` and point this machine's editors at it, already told
        where the flake is.

        `nixd` links the real evaluator, so it completes NixOS and Home
        Manager option names AND their defaults against this machine's actual
        configuration -- which is the question a person learning NixOS cannot
        answer and cannot guess. `nil`, the other Nix language server, does
        keywords, locals and builtins; it cannot tell you that
        `services.foo.enable` exists.

        nixd's one real weakness is that it has to be told where the flake is
        and which attribute to evaluate, and that is exactly the thing a
        distribution knows and a user does not. `programs.nixarchy.flake` and
        `networking.hostName` are both already here, so the `nixpkgs`,
        `options.nixos` and `options.home-manager` expressions are written out
        rather than left as a snippet in a manual for somebody to copy.

        The editors wired are the ones the Install menu offers plus the Neovim
        configuration this desktop seeds: VSCode and Cursor (through the Nix
        IDE extension's settings), Zed, Helix and Neovim. Each is written only
        when that editor is actually selected, and never over a setting you
        made yourself.
      '';
    };

    nixdSettings = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      internal = true;
      default = { };
      description = ''
        The nixd configuration this machine derives from its own flake path
        and hostname. Derived, not chosen -- which is why it is `internal`
        rather than `readOnly`: an option default is itself a definition, and
        `readOnly` counts it, so a read-only option with a default throws
        "set multiple times" the moment anything defines it. Measured, not
        assumed.

        It exists as an option rather than as a `let` binding because
        modules/home.nix is a separate module tree that has to write the same
        settings into five editors' configuration files, and two copies of an
        expression that names `nixosConfigurations.<host>` is two answers to
        the same question -- the failure programs.nixarchy.localAi already
        avoids by being read across rather than declared twice.
      '';
    };

    language = lib.mkOption {
      type = lib.types.nullOr (lib.types.enum (builtins.attrNames registry));
      default = null;
      description = ''
        Interface language, as a code from Omarchy's registry (for example
        `"da"`). Generates that language's locale so Setup > Language can
        switch to it; `nixarchy-language-select` writes this line for you.
        `null` adds nothing. The registry ships with Omarchy releases newer
        than v4.0.4, so on older ones only `null` is accepted.
      '';
    };

    fonts.cjkDefault = lib.mkOption {
      type = lib.types.enum [
        "ja"
        "zh-cn"
        "zh-tw"
        "zh-hk"
        "ko"
      ];
      default = "ja";
      description = ''
        Regional forms for Han glyphs when the application does not specify
        CJK forms. Applies to the default Fontconfig rules supplied by Nixarchy.
      '';
    };

  };

  config = lib.mkIf cfg.enable {
    # nixpkgs' keyring module has no package option, so the patch for #2319 can
    # only reach it by an overlay.
    # Why: docs/internals/modules/nixos.md#the-one-global-overlay-gnome-keyring-2319
    nixpkgs.overlays = lib.mkIf (!keyringReadOnly) [ inputs.self.overlays.gnome-keyring ];

    warnings =
      lib.optional
        (
          keyringReadOnly && !lib.hasInfix "gnome-keyring-property-race" (pkgs.gnome-keyring.postPatch or "")
        )
        "nixarchy: nixpkgs.pkgs is read-only and its gnome-keyring lacks the #2319 patch; apply nixarchy.overlays.gnome-keyring to it"
      ++ lib.optional (
        cfg.defaultAgent == "gemini"
      ) ''Gemini was replaced by Antigravity in Omarchy 4.5; defaultAgent = "gemini" now selects agy''
      # The theme needs nixarchy's greeter: one user, its colours and its compositor (#2000).
      ++
        lib.optional
          (
            config.services.displayManager.sddm.enable
            && config.services.displayManager.sddm.theme == "omarchy"
            && !sddmOn
          )
          ''services.displayManager.sddm.theme = "omarchy" needs the login screen nixarchy manages (programs.nixarchy.displayManager = true with the "sddm" backend). On your own SDDM it cannot take input; choose another theme, such as "breeze".'';
    assertions = [
      {
        assertion = cfg.fileManager.service != null || cfg.package.passthru.fileManager == null;
        message = "programs.nixarchy.fileManager.service may be null only when the selected Omarchy package has no file manager.";
      }
      (
        let
          # Left with Omarchy 4.5. Still accepted, and do nothing, so a machine that
          # already opted out keeps evaluating.
          # moonlight-qt and sushi leave with the pin that stops installing them.
          pin = cfg.package.passthru;
          hasMoonlight = pin.preinstallsMoonlight;
          hasSushi = builtins.elem "sushi" pin.basePackages;
          # Quattro 882c109 dropped Pinta (#2281).
          hasPinta = builtins.elem "pinta" pin.basePackages;
          retired = [
            "xournalpp"
            "obs-studio"
            "kdenlive"
          ]
          ++ lib.optional (!hasMoonlight) "moonlight-qt"
          ++ lib.optional (!hasSushi) "sushi"
          ++ lib.optional (!hasPinta) "pinta";
          current = [
            "libreoffice"
            "gnome-disk-utility"
            "cliamp"
            "gliff"
          ]
          ++ lib.optional hasMoonlight "moonlight-qt"
          ++ lib.optional hasSushi "sushi"
          ++ lib.optional hasPinta "pinta";
        in
        {
          # removeAttrs ignores a name that is not there, so a typo would leave
          # the app installed and the user hunting for why. Named here instead.
          assertion = lib.all (n: builtins.elem n (current ++ retired)) cfg.preinstallsExclude;
          message =
            "programs.nixarchy.preinstallsExclude names something that is not a "
            + "preinstalled application: "
            + lib.concatStringsSep " " (lib.subtractLists (current ++ retired) cfg.preinstallsExclude)
            + ". The set is: "
            + lib.concatStringsSep " " current
            + ".";
        }
      )
      {
        # versionAtLeast, not string >=: Nix compares strings lexicographically,
        # so "0.100.0" >= "0.55" is false and the day Hyprland reaches 0.100
        # this assertion would fire wrongly on every machine at once.
        assertion = lib.versionAtLeast (config.programs.hyprland.package.version or "0") "0.55";
        message = ''
          Nixarchy needs Hyprland >= 0.55 for the Lua config API that
          Omarchy 4.x is written against (hl.bind / hl.window_rule / hl.on).
          Use inputs.hyprland's package, not nixpkgs'.
        '';
      }
      {
        assertion = clash64 == [ ];
        message =
          let
            p = builtins.head clash64;
          in
          "programs.nixarchy: hardware.graphics.extraPackages contains "
          + "${lib.getName p}-${p.version or "?"} (${p.outPath}), but nixarchy sets "
          + "hardware.graphics.package to Hyprland's own Mesa (${ours.outPath}) so "
          + "the drivers Hyprland loads share its glibc (#1158). Two different "
          + "Mesa builds collide in graphics-drivers (#1163). Remove mesa from "
          + "hardware.graphics.extraPackages: Hyprland's Mesa already provides "
          + "it. Or, to keep your own, set hardware.graphics.package = pkgs.mesa; "
          + "yourself, and then keeping its glibc in step with Hyprland's is "
          + "yours to check "
          + "(docs/internals/flake.md#hyprlands-mesa-follows-its-own-nixpkgs).";
      }
      {
        assertion = clash32 == [ ];
        message =
          let
            p = builtins.head clash32;
          in
          "programs.nixarchy: hardware.graphics.extraPackages32 contains "
          + "${lib.getName p}-${p.version or "?"} (${p.outPath}), but nixarchy sets "
          + "hardware.graphics.package32 to Hyprland's own Mesa (${ours32.outPath}) "
          + "so the drivers Hyprland loads share its glibc (#1158). Two different "
          + "Mesa builds collide in graphics-drivers-32bit (#1163). Remove mesa "
          + "from hardware.graphics.extraPackages32: Hyprland's Mesa already "
          + "provides it. Or, to keep your own, set "
          + "hardware.graphics.package32 = pkgs.driversi686Linux.mesa; yourself, "
          + "and then keeping its glibc in step with Hyprland's is yours to check "
          + "(docs/internals/flake.md#hyprlands-mesa-follows-its-own-nixpkgs).";
      }
    ];

    # Why: docs/internals/modules/nixos.md#most-of-what-the-install-menu-offers-is-unfree
    nixpkgs.config = lib.mkIf cfg.allowUnfree (lib.mkDefault { allowUnfree = true; });

    programs.nixarchy = {
      # Superwhisper is unfree, so without it dictation falls back to Voxtype (#1613).
      dictation.enable = lib.mkIf (!cfg.allowUnfree) (lib.mkDefault true);

      # Derived, not chosen -- see the option. Published here so modules/home.nix
      # can write the same settings into every editor it configures.
      inherit nixdSettings;

      fileManagerLaunchers = lib.optionalAttrs (cfg.fileManager.command != null) {
        omarchy-launch-files = pkgs.writeShellScriptBin "omarchy-launch-files" ''
          exec setsid ${appLauncher} -- ${cfg.fileManager.command}
        '';
        omarchy-launch-files-cwd = pkgs.writeShellScriptBin "omarchy-launch-files-cwd" ''
          exec setsid ${appLauncher} -- ${cfg.fileManager.command} "$(omarchy-cmd-terminal-cwd)"
        '';
      };
    };

    nix.settings =
      let
        # The declared NVIDIA path, which is the same signal
        # modules/local-ai.nix reads to pick an Ollama build: a machine with an
        # NVIDIA card has said so, and `hardware.nvidia.enabled` is the
        # read-only option computed from having said it. Nothing probes.
        cudaCache = cfg.cudaCache && config.hardware.nvidia.enabled;
      in
      {
        # nixarchy-apply runs `nh os switch <flake>`, so flakes are not
        # optional here. Plainly assigned: a list merges, and under mkDefault a
        # user adding one feature of their own silently replaced these (§7).
        experimental-features = [
          "nix-command"
          "flakes"
        ];

        # hyprland.cachix.org covers Hyprland when the pinned commit is one
        # hyprwm built; nixarchy.cachix.org covers it when it is not, plus the
        # vendored Omarchy tree and the packages this flake builds itself.
        #
        # Behind an option rather than mkForce: these are lists, so they merge
        # into a user's existing trust with no conflict and no warning, which
        # makes them the only thing in this module that can change a machine
        # silently. See programs.nixarchy.binaryCaches.
        # Two lists rather than two mkIfs, because there are now two caches with
        # two different gates. An empty list contributes nothing to a merging
        # option, so `optionals false` and a removed definition are the same
        # thing here.
        #
        # The CUDA cache is gated on the NVIDIA path as well as on its own
        # toggle -- see programs.nixarchy.cudaCache, and the cudaCapabilities
        # trap written out there. Substituter and key are written from the same
        # condition on purpose: a machine that trusts a cache it cannot reach
        # still works, and a machine that reaches one it does not trust silently
        # builds everything, which is the failure nobody notices.
        substituters =
          lib.optionals cfg.binaryCaches [
            "https://nixarchy.cachix.org"
            "https://hyprland.cachix.org"
          ]
          ++ lib.optional cudaCache "https://cache.nixos-cuda.org";
        trusted-public-keys =
          lib.optionals cfg.binaryCaches [
            "nixarchy.cachix.org-1:05JOuIlsQOWY2/5DQMq7JEA1hwlhgvmMWowMfka8mMM="
            "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc="
          ]
          ++ lib.optional cudaCache "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M=";
      };

    # One `programs` block rather than three scattered assignments: statix
    # flags a repeated top-level key, and it is right that they read better
    # together.
    programs = {
      nixarchyThemeEngine = {
        enable = lib.mkDefault (cfg.user != null);
        package = lib.mkDefault (import ../pkgs/theme-engine.nix { inherit inputs pkgs; });
        user = lib.mkDefault (if cfg.user != null then cfg.user else "omarchy");
        managePlugin = false;
        # Keep new application config writers opt-in on existing hosts.
        targets = {
          thunderbird = lib.mkDefault false;
          vesktop = lib.mkDefault false;
        };
      };

      # Omarchy's screen recording, which could not work as shipped.
      #
      # gpu-screen-recorder is in the omarchy wrapper's runtime PATH, and that
      # installs the PACKAGE. Recording needs more than the package:
      # gsr-kms-server opens the DRM device and needs cap_sys_admin, which on
      # NixOS comes only from this module's setcap wrapper. Without it the
      # capture backend exits before it starts --
      #
      #   kms server died or never started, exit code: 127
      #
      # -- and pkexec, which gpu-screen-recorder then tries, was no fallback:
      # NixOS' polkit shipped no setuid helper for it. A tester hit exactly this.
      # #765 ships that helper, so without this wrapper recording would now ask
      # for a password in the polkit dialog; this wrapper is the no-prompt path.
      #
      # Enabling the module is enough, and it is worth writing down why the
      # package in our wrapper picks the privileged binary up rather than the
      # unprivileged one beside it: gpu-screen-recorder's own wrapper does
      # `--prefix PATH : ${wrapperDir}` and `--suffix PATH : $out/bin`, and
      # wrapperDir already defaults to /run/wrappers/bin. Wrapper first, store
      # second. The module's `.override { inherit wrapperDir; }` only matters
      # on a non-default security.wrapperDir, which is why plain
      # `pkgs.gpu-screen-recorder` in runtimeDeps is not a second bug.
      #
      # ui.enable stays off: that is GPU Screen Recorder's own overlay, and
      # Omarchy drives recording from its own keybindings.
      gpu-screen-recorder.enable = lib.mkDefault true;

      # Why: docs/internals/modules/nixos.md#etc-nixos-belongs-to-the-installed-user-installer-
      git = {
        enable = lib.mkDefault true;
        config = {
          safe.directory = [ cfg.flake ];

          # Why: docs/internals/modules/nixos.md#the-literal-path-above-is-not-always-enough-becaus
          include.path = safeDirInclude;
        };
      };

      hyprland = {
        # Plain priority, deliberately NOT mkDefault like everything else
        # here: Omarchy *is* Hyprland, so nixarchy on with Hyprland off is a
        # contradiction rather than a preference, and replacing the
        # compositor a whole desktop is written against is what lib.mkForce
        # is for. These are nixpkgs' options. hyprwm's NixOS module, which
        # set `package` at mkDefault on every machine importing nixarchy,
        # is not imported (#1083); only its packages are.
        enable = true;
        package = nixarchyPkgs.nixarchy-hyprland;
        portalPackage =
          inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.xdg-desktop-portal-hyprland;
        # The old pin's session and user units start through uwsm. The native
        # launcher does not use it, so a host's own uwsm session may keep it (#2258).
        withUWSM = if nativeSession then lib.mkDefault false else true;
      };

      # Why: docs/internals/modules/nixos.md#nix-ld-stays-for-downloaded-binaries
      nix-ld = {
        enable = lib.mkDefault true;

        # What a desktop's downloaded binaries actually dlopen. Plain
        # assignment: this MERGES with nixpkgs' own base set (zlib, openssl,
        # libxml2, curl, systemd, ...), it does not replace it -- and
        # mkDefault here would silently drop the whole list the moment a
        # user adds one library of their own (see modules/services/
        # default.nix). Each entry names what dies without it, in the same
        # register as pkgs/omarchy/default.nix's runtime list: a missing
        # library is a runtime ImportError no build ever sees.
        libraries = with pkgs; [
          # libstdc++/libgcc_s -- nearly every C++ or Rust prebuilt binary;
          # without it the loader stops at libstdc++.so.6. In nixpkgs' base
          # set too, but it is the one entry nothing here can afford to lose
          # to upstream drift.
          stdenv.cc.cc.lib
          # libGL.so.1 -- the #566 ImportError: anything that renders, from
          # matplotlib and opencv wheels to downloaded games.
          libGL
          # Wayland client socket -- this is a Wayland desktop; a prebuilt
          # GUI binary that speaks Wayland needs libwayland-client.so.0.
          wayland
          # Keyboard maps for both Wayland and X clients (libxkbcommon.so.0);
          # SDL and GLFW binaries fail to create a window without it.
          libxkbcommon
          # The X client stack, for everything that runs under XWayland:
          # Electron, Java AWT, SDL/GLFW games. libX11 is the core protocol;
          # the rest are the extensions Chromium's own sandbox probes for.
          libx11
          libxcb
          libxcursor
          libxrandr
          libxi
          libxext
          # Text on screen: fontconfig finds the fonts, freetype rasterises
          # them. A GUI binary without them renders blank labels or aborts.
          fontconfig
          freetype
          # GObject/GIO (libglib-2.0.so.0) -- Electron, GTK-adjacent
          # binaries, and gdk-pixbuf loaders all pull it in.
          glib
          # NSS/NSPR -- Chromium's TLS stack; every Electron app dlopens
          # libnss3.so at startup and exits without it.
          nss
          nspr
          # libasound.so.2 -- sound for games and Electron; PipeWire serves
          # the ALSA API but the client library still has to exist.
          alsa-lib
          # libav*/libsw* -- media wheels (pyav, opencv-python's videoio,
          # torchaudio) link these rather than bundling them.
          ffmpeg
          # In nixpkgs' base set today, but load-bearing enough to pin here
          # deliberately: libz (Pillow, every compressed asset), libssl/
          # libcrypto (anything speaking TLS), libxml2 (lxml and friends).
          zlib
          openssl
          libxml2
        ];
      };

      # The AppImage rung of #566's ladder: binfmt registration is what makes
      # a downloaded AppImage double-clickable rather than "run it through
      # appimage-run", which nobody who just downloaded one knows to do. The
      # wrapper extracts and runs it against the nix-ld set above.
      appimage = {
        enable = lib.mkDefault true;
        binfmt = lib.mkDefault true;
      };

      # See programs.nixarchy.bashIntegration. This lands in /etc/bashrc, which
      # bash sources BEFORE ~/.bashrc, so a user's own aliases still win.
      #
      # The chain needs no patching: `default/bash/rc` resolves everything
      # through OMARCHY_PATH, exported above, and the two /usr paths it does
      # mention -- Arch's env-bootstrap and bash_completion -- are both behind
      # `[ -r ... ]` guards, and their jobs are already done by this module and
      # by NixOS respectively.
      #
      # The tree lines come first in all three shells, because the rc reads
      # OMARCHY_PATH. No integration option gates them: this module sets that
      # variable for every shell, so it also keeps it current (#2379).
      bash.interactiveShellInit = lib.mkMerge [
        (lib.mkBefore shellTree.posix)
        (lib.mkIf cfg.bashIntegration ''
          source ${cfg.package}/share/omarchy/default/bash/rc
        '')

        # bash's hook is spelled command_not_found_handle -- no trailing `r`,
        # unlike zsh's. Getting that wrong defines a function nothing ever
        # calls, which is silent, so both names are written out here rather
        # than shared through a variable that would hide the difference.
        (lib.mkIf cfg.commandNotFound ''
          command_not_found_handle() {
            ${lib.getExe commandNotFound} "$1"
            return $?
          }
        '')
      ];

      # The same for zsh, which upstream does not ship. Only when zsh is
      # actually enabled: programs.zsh.interactiveShellInit on a machine with
      # no zsh writes an rc nothing reads, and turning zsh on for someone who
      # did not ask is not this module's business.
      zsh.interactiveShellInit = lib.mkMerge [
        (lib.mkIf config.programs.zsh.enable (lib.mkBefore shellTree.posix))
        (lib.mkIf (cfg.shellIntegration && config.programs.zsh.enable) ''
          source ${cfg.package}/share/omarchy/default/zsh/rc
        '')
        (lib.mkIf (cfg.commandNotFound && config.programs.zsh.enable) ''
          command_not_found_handler() {
            ${lib.getExe commandNotFound} "$1"
            return $?
          }
        '')
      ];

      # fish, same condition. Its rc derives everything from the same bash
      # files rather than translating them, so it tracks upstream the way the
      # other two do.
      fish.interactiveShellInit = lib.mkMerge [
        (lib.mkIf config.programs.fish.enable (lib.mkBefore shellTree.fish))
        (lib.mkIf (cfg.shellIntegration && config.programs.fish.enable) ''
          source ${cfg.package}/share/omarchy/default/fish/rc
        '')
        # fish uses an event function, not a name the shell looks up, and it
        # passes the command as $argv[1].
        (lib.mkIf (cfg.commandNotFound && config.programs.fish.enable) ''
          function fish_command_not_found
            ${lib.getExe commandNotFound} $argv[1]
          end
        '')
      ];

      # NixOS' own command-not-found reads a programs.sqlite that only the
      # channel mechanism ships. On a flake machine -- every machine this
      # project writes -- it is absent or stale, so the shell says nothing at
      # all, which is worse than saying the wrong thing because there is no
      # symptom to search for. mkDefault: somebody who has a channel and wants
      # it keeps it by saying so.
      command-not-found.enable = lib.mkIf cfg.commandNotFound (lib.mkDefault false);
    };

    # Hyprland is built against its own nixpkgs (no follows: the cache) and
    # loads these drivers into its process, so they must share its glibc.
    # Why: docs/internals/flake.md#hyprlands-mesa-follows-its-own-nixpkgs (#1158)
    #
    # mkOverride 900, not mkDefault: graphics.nix sets these at mkDefault itself,
    # and a tie fails evaluation. A user's plain assignment still wins; their
    # own mkDefault does not.
    # Only where hyprMesaFits: on an older-glibc system (nixos-26.05) its own
    # Mesa stays, which Hyprland's newer glibc can still load (#1211). There
    # nixpkgs' own mkDefault is the only definition, so a user's mkDefault
    # ties with it rather than losing quietly.
    hardware.graphics = lib.mkIf hyprMesaFits {
      package = lib.mkOverride 900 hyprPkgs.mesa;
      package32 = lib.mkOverride 900 hyprPkgs.pkgsi686Linux.mesa;
    };

    # Merged into one `system` set: statix rejects three separate top-level
    # `system.*` statements in one attrset.
    system = {
      build.nixarchyOptions = nixarchyOptions;
      build.nixarchyOptionsStrict = optionsDoc true;

      # The resolved half of the flake's safe.directory entry -- see the
      # programs.git block above for why it cannot be written at evaluation
      # time. Writes a real path only when it differs from the configured one,
      # so on the normal case (a real directory at /etc/nixos) this leaves an
      # empty file and changes nothing.
      #
      # Always writes, never appends: the file is derived state, and a stale
      # entry left behind after somebody repoints programs.nixarchy.flake would
      # keep exempting a directory nobody asked about.
      activationScripts.nixarchyFlakeSafeDirectory = ''
        install -d -m 0755 -o root -g root /var/lib/nixarchy

        # readlink -f, not realpath: coreutils is guaranteed here and this runs
        # before much else. A flake directory that does not exist yet resolves
        # to nothing, which is the empty-file case and correct -- the machine
        # simply has no flake to exempt.
        nixarchy_flake_resolved=$(${pkgs.coreutils}/bin/readlink -f ${lib.escapeShellArg cfg.flake} 2>/dev/null || true)

        printf '%s\n' "# Written by programs.nixarchy. Do not edit; see modules/nixos.nix." > ${safeDirInclude}.tmp
        if [ -n "$nixarchy_flake_resolved" ] &&
           [ "$nixarchy_flake_resolved" != ${lib.escapeShellArg cfg.flake} ]; then
          ${pkgs.git}/bin/git config --file ${safeDirInclude}.tmp safe.directory "$nixarchy_flake_resolved"
        fi

        chmod 0644 ${safeDirInclude}.tmp
        chown root:root ${safeDirInclude}.tmp
        mv -f ${safeDirInclude}.tmp ${safeDirInclude}
      '';

      # Clear generated user links from first-run and the retired bt-agent.
      # NixOS already installs these units through wantedBy.
      activationScripts.nixarchyRemoveOldUserUnitLinks = ''
        ${pkgs.bash}/bin/bash ${../pkgs/omarchy/cleanup-user-unit-links.sh} ${
          lib.concatMapStringsSep " " lib.escapeShellArg (
            lib.mapAttrsToList (_: user: user.home) (
              lib.filterAttrs (_: user: user.isNormalUser) config.users.users
            )
          )
        }
      '';
    };

    environment = {
      # #2205: Folio's file is org.omarchy.folio.FileManager1.service, so the copy
      # does not shadow it; the bus keeps whichever duplicate it reads first.
      extraSetup = lib.mkIf fileManagerServiceChosen ''
        for service in "$out"/share/dbus-1/services/*.service; do
          [ "''${service##*/}" = org.freedesktop.FileManager1.service ] && continue
          if grep -Fxq 'Name=org.freedesktop.FileManager1' "$service"; then
            rm -f "$service"
          fi
        done
      '';

      # The single indirection point. bin/, shell/, themes/, the Hyprland Lua
      # defaults and the menu's defaults file are all resolved relative to
      # this. It is the package's own tree unless the apps module has
      # generated one for this machine -- see programs.nixarchy.tree.
      sessionVariables = {
        OMARCHY_PATH = cfg.tree;

        # omarchy-capture-screenshot defaults this to tensaku-edit, which is an
        # Arch package and is not in nixpkgs, so the Edit on every screenshot
        # notification did nothing (#204). satty-edit is the wrapper the
        # omarchy package puts around satty -- already installed on every
        # machine here, and named by nothing until now. mkDefault so a machine
        # that does package tensaku, or wants gimp, just says so.
        OMARCHY_SCREENSHOT_EDITOR = lib.mkDefault "satty-edit";

        # The replacement omarchy-update reads this. It is a plain script
        # inside the package with no way to see module options, and it is
        # reached from the shell's bar widget and notifications as well as the
        # menu.
        NIXARCHY_FLAKE = cfg.flake;
      };

      # nixarchy-menu and nixi import MenuModel.js from a build-time store path
      # since #1070. This link is belt and braces for anything else that
      # assumes /run/current-system/sw/share/omarchy (#1069).
      # /share/hypr is what hyprwm's module linked under
      # programs.hyprland.enable (its lua stubs); kept when that import went (#1083).
      pathsToLink = [
        "/share/omarchy"
        "/share/hypr"
      ]
      # workspace-modes.lua loads the plugin from /run/current-system/sw/lib (#1572).
      ++ lib.optional cfg.session "/lib/omarchy-hyprland-titlebars"
      # Greeters and the doctor read sessions here; uwsm used to link it, and the native session has none (#2258).
      ++ lib.optional cfg.session "/share/wayland-sessions"
      # omarchy-theme-set-fcitx5 links the stock theme's glyphs through the system profile.
      # Themes only: all of share/fcitx5 would put addon files on XDG_DATA_DIRS.
      ++ lib.optional usingFcitx5 "/share/fcitx5/themes";

      # Omarchy's scripts are unwrapped by design (wrapping breaks the CLI's
      # metadata scan), so their dependencies have to be on the session PATH.
      # lowPrio: a user's own copy wins any binary it shares (#1167, as #809).
      systemPackages = builtins.concatLists [
        (map lib.lowPrio [
          cfg.package
        ])
        (lib.attrValues cfg.fileManagerLaunchers)
        (lib.optional fileManagerServiceChosen (
          pkgs.runCommandLocal "nixarchy-file-manager-service" { source = cfg.fileManager.service; } ''
            shopt -s nullglob
            matches=()
            for service in "$source"/share/dbus-1/services/*.service; do
              if grep -Fxl -- 'Name=org.freedesktop.FileManager1' "$service" > /dev/null; then
                matches+=("$service")
              fi
            done
            if [ "''${#matches[@]}" -ne 1 ]; then
              echo "programs.nixarchy.fileManager.service: $source must provide exactly one .service file with Name=org.freedesktop.FileManager1 (found ''${#matches[@]})." >&2
              exit 1
            fi
            install -Dm644 -- "''${matches[0]}" "$out/share/dbus-1/services/org.freedesktop.FileManager1.service"
          ''
        ))
        # Why: docs/internals/modules/nixos.md#minus-hyprland-itself
        (map lib.lowPrio (
          builtins.filter (
            d: !(lib.hasPrefix "hyprland-" (d.name or "") || (d.pname or "") == "systemd")
          ) cfg.package.passthru.runtimeDeps
        ))
        [ (lib.lowPrio (pkgs.writeShellScriptBin "vi" ''exec nvim "$@"'')) ]
        # Omarchy's pipewire-jack: nixpkgs deprecated the global jack.enable for the pw-jack wrapper.
        (map lib.lowPrio (lib.optional config.services.pipewire.enable pkgs.pipewire.jack))
        # sessionPackages alone does not populate
        # /run/current-system/sw/share/wayland-sessions, and that is where greetd
        # greeters actually look -- so the session package goes here as well.
        (map lib.lowPrio (lib.optional cfg.session omarchySession))
        (map lib.lowPrio (lib.optional cfg.package.passthru.hasQtengine pkgs.qtengine))
        # Built against the session's own Hyprland, so its ABI matches (#1572).
        # lowPrio like everything else here: a user's own copy wins (#1167).
        (lib.optional cfg.session (
          lib.lowPrio (
            pkgs.callPackage ../pkgs/apps/omarchy-hyprland-titlebars.nix {
              inherit (pkgs.hyprlandPlugins.override { hyprland = config.programs.hyprland.package; })
                mkHyprlandPlugin
                ;
            }
          )
        ))
        (map lib.lowPrio (
          with pkgs;
          [
            # omarchy-theme-set-gnome applies the light/dark half of every theme
            # with `gsettings set org.gnome.desktop.interface`, and on Arch the
            # schemas it writes arrive as transitive dependencies. Nothing pulls
            # them into a NixOS system profile, so gsettings answered "No schemas
            # installed" and every one of those writes was a no-op -- which is why
            # a dark theme left GTK apps and Chromium in light mode.
            glib
            gsettings-desktop-schemas

            # install/omarchy-base.packages:46. GTK 3 has no Adwaita-dark of its
            # own; gnome-themes-extra is the package that supplies it, and it is
            # the exact name gsettings gets set to.
            gnome-themes-extra

            # install/omarchy-base.packages:147. Every theme's icons.theme names a
            # Yaru variant -- Yaru-magenta, Yaru-sage, Yaru-olive and so on -- so
            # without this the icon theme is set to something that does not exist.
            yaru-theme
            # Yaru inherits from Adwaita for anything it does not draw itself.
            adwaita-icon-theme
          ]
        ))
        (lib.optionals (
          config.programs.nixarchyThemeEngine.enable && config.programs.nixarchyThemeEngine.targets.gtk
        ) [ (lib.lowPrio pkgs.adw-gtk3) ])
        (map lib.lowPrio (
          # Why: docs/internals/modules/nixos.md#config-hypr-xdph-conf-which-the-package-seeds-into
          #
          # Conditional, and loud when it is absent. nixos-26.05 carries no
          # such attribute at all -- not an older one, none -- so on stable
          # this was an `undefined variable` that stopped the whole
          # configuration from evaluating (#526). Guarding it is what lets
          # stable evaluate.
          #
          # Not a bare `optional`, which would trade a loud eval error for
          # precisely the failure #202 took a day to find: the portal execs a
          # name that is not there, reads selection -1 and destroys the
          # session, so screen sharing dies in every application with no dialog
          # and no error anywhere a user would look. A missing package that
          # announces itself is a different thing from one that does not.
          #
          # Spliced in here rather than appended to the end of the list because
          # `environment.systemPackages` order reaches buildEnv: keeping the
          # position keeps the package list byte-identical, in order as well as
          # in content, for every user whose nixpkgs has the picker -- which is
          # everyone on unstable. A fix for stable should cost them nothing,
          # and "nothing" is checkable rather than asserted.
          lib.warnIf (!(pkgs ? hyprland-preview-share-picker)) ''
            nixarchy: this nixpkgs has no hyprland-preview-share-picker, so
            screen sharing will fail in every application -- silently, with no
            dialog (#202). nixos-26.05 is the known case; unstable has it.
          '' (lib.optional (pkgs ? hyprland-preview-share-picker) pkgs.hyprland-preview-share-picker)
        ))
        (map lib.lowPrio (
          with pkgs;
          [
            # Omarchy sets a cursor size but never a cursor theme -- on Arch one
            # comes with the desktop packages. NixOS ships none, so Hyprland used
            # its own built-in pointer. Bibata is here rather than Yaru or Adwaita
            # because those ship a single cursor each, and the point is to follow
            # the theme: Ice is white for dark themes, Classic black for light.
            bibata-cursors
          ]
        ))
        (map lib.lowPrio (
          lib.optionals cfg.commandNotFound [
            # nix-locate, backed by the prebuilt database rather than by one this
            # machine would have to spend an afternoon building -- and `comma`,
            # so `, foo` runs something once. Both wrappers come from the
            # nix-index-database input; the plain pkgs.comma reads an index that
            # is not there and answers nothing.
            nixIndexPackages.nix-index-with-db
            nixIndexPackages.comma-with-db

            # The handler itself, on PATH rather than only inside the shell hook.
            # Two reasons, and the second is the load-bearing one: `nixarchy
            # doctor` and a user can both ask it a question directly, and a check
            # can RUN it. A handler reachable only through a shell function is one
            # no evaluation-time check can do more than grep for.
            commandNotFound
          ]
        ))
        (map lib.lowPrio (
          lib.optionals cfg.languageServer [
            # The language server itself. The editors are pointed at it by
            # modules/home.nix, which is where an editor's configuration file
            # lives; what has to be on PATH is the binary they exec.
            pkgs.nixd
            # The formatter conform.nvim runs by bare name (#657). nixd is handed
            # an absolute path in nixdSettings above; the editor plugin is not,
            # and a formatter that is not on PATH is format-on-save doing nothing.
            # It has to be the tool flake.nix's `formatter` wraps, or every save
            # produces a diff `nix fmt -- --ci` rejects; tests/options.nix runs
            # both on one file and diffs the result.
            pkgs.nixfmt
            # What LazyVim's nvim-treesitter compiles every parser with. Upstream
            # ships `clang` and `tree-sitter-cli` in omarchy-base.packages; neither
            # was here, so `ensure_installed` -- including the nix grammar the
            # generated spec adds (#656) -- failed on every start with "no C
            # compiler". gcc rather than clang because it is stdenv's, and so
            # already in the store of any machine that has built anything.
            pkgs.tree-sitter
            pkgs.gcc
          ]
        ))
        (map lib.lowPrio (
          lib.optionals (config.sops.secrets != { } || config.sops.templates != { }) [
            # nvim-sops execs `sops` by name (#658). Gated on the same predicate
            # sops-nix gates itself on, so a machine that declares no secret gains
            # no package -- the inertness tests/options.nix asserts for sops-nix.
            pkgs.sops
          ]
        ))
        (map lib.lowPrio (
          lib.optionals cfg.preinstalls (
            # Filtered by attribute name rather than by pname: the name someone
            # writes in preinstallsExclude is the one they would look up on
            # search.nixos.org, and pname disagrees with it often enough to matter
            # -- gnome-disk-utility's matches, pinta's was "Pinta", capitalised.
            lib.attrValues (
              lib.removeAttrs (
                {
                  # omarchy-install-preinstalls, minus what cannot be here.
                  inherit (pkgs) libreoffice;

                  # install/omarchy-base.packages. The GUIs manual sends people to
                  # Disks for formatting and SMART.
                  inherit (pkgs) gnome-disk-utility;

                  # Omarchy's own music TUI, bound to SUPER + SHIFT + ALT + M. The
                  # text above said it was not in nixpkgs; it arrived after that was
                  # written, so the keybinding had been failing on a package that was
                  # available the whole time.
                  # nixpkgs installs no desktop entry; upstream's repo ships one, and the
                  # dock drops a pin with no entry of that id (#1777).
                  cliamp = pkgs.symlinkJoin {
                    name = "cliamp-${pkgs.cliamp.version}";
                    paths = [ pkgs.cliamp ];
                    postBuild = ''
                      install -Dm644 ${pkgs.cliamp.src}/cliamp.desktop $out/share/applications/cliamp.desktop
                      install -Dm644 ${pkgs.cliamp.src}/Cliamp.svg $out/share/icons/hicolor/scalable/apps/cliamp.svg
                    '';
                    inherit (pkgs.cliamp) meta;
                  };

                  # install/omarchy-base.packages names it (omacom/omarchy#14712).
                  # Not in nixpkgs, and this module's pkgs has no overlay of ours.
                  inherit (nixarchyPkgs) gliff;
                }
                # Only what the pin still installs: moonlight-qt left the preinstalls
                # and sushi left base.packages when Files replaced Nautilus.
                // lib.optionalAttrs cfg.package.passthru.preinstallsMoonlight { inherit (pkgs) moonlight-qt; }
                // lib.optionalAttrs (builtins.elem "pinta" cfg.package.passthru.basePackages) {
                  inherit (pkgs) pinta;
                }
                // lib.optionalAttrs (builtins.elem "sushi" cfg.package.passthru.basePackages) {
                  inherit (pkgs) sushi;
                }
              ) cfg.preinstallsExclude
            )
          )
        ))
        (lib.optional greeterThemeOn (lib.lowPrio nixarchyPkgs.nixarchy-greeter-sync))
      ];
    };

    # install/config/*.sh and install/config/enable-services.sh, expressed as
    # options instead of the imperative scripts upstream runs once at install.
    # Every enable here is mkDefault. Nixarchy is a desktop, but it is a
    # NixOS module before it is a distribution, and someone adding it to a
    # machine they already run should not have to fight it: without mkDefault,
    # a laptop on TLP, a GNOME user on GDM, a podman user, anyone on
    # systemd-networkd or PulseAudio got an evaluation failure and had to
    # mkForce their way out one option at a time. Their setting wins now, and
    # they lose only the feature that depended on it.
    services = {
      udev.packages =
        lib.optional
          (builtins.pathExists "${cfg.package.src or inputs.omarchy}/default/udev/shure-mv7plus.rules")
          (
            pkgs.runCommandLocal "shure-mv7plus-udev" { } ''
              mkdir -p "$out/lib/udev/rules.d"
              if [ -f ${cfg.package}/share/omarchy/default/udev/shure-mv7plus.rules ]; then
                cp ${cfg.package}/share/omarchy/default/udev/shure-mv7plus.rules "$out/lib/udev/rules.d/62-shure-mv7plus.rules"
              fi
            ''
          )
        # Byte-identical: the rule's own DRIVER, vendor and device match is the hardware gate (#2281).
        ++
          lib.optional
            (builtins.pathExists "${
              cfg.package.src or inputs.omarchy
            }/etc/udev/rules.d/60-omarchy-motorcomm-pm.rules")
            (
              pkgs.runCommandLocal "omarchy-motorcomm-pm-udev" { } ''
                install -Dm444 ${cfg.package}/share/omarchy/etc/udev/rules.d/60-omarchy-motorcomm-pm.rules \
                  "$out/lib/udev/rules.d/60-omarchy-motorcomm-pm.rules"
              ''
            );

      # The shebang half of #566: a script starting `#!/bin/bash` or
      # `#!/usr/bin/env python` fails with "no such file or directory" on a
      # bare NixOS, because /bin holds only sh and /usr/bin only env. envfs
      # mounts both as a FUSE view of the current PATH, so every tutorial
      # script and every downloaded installer's shebang resolves.
      envfs.enable = lib.mkDefault true;

      # Why: docs/internals/modules/nixos.md#passed-straight-through
      flatpak.uninstallUnmanaged = lib.mkDefault cfg.flatpaks.uninstallUnmanaged;

      # See programs.nixarchy.displayManager for why this is an option of our
      # own rather than a look at whether another greeter is already enabled.
      displayManager.sddm = lib.mkIf sddmOn {
        enable = lib.mkDefault true;
        wayland.enable = lib.mkDefault true;

        # etc/sddm.conf.d/10-theme.conf. The theme itself rides in the package
        # at share/sddm/themes/omarchy, and /share/sddm is already one of the
        # paths linked into the system profile, so naming it here is enough.
        # Without this SDDM uses its own stock theme -- a blue gradient with a
        # placeholder avatar -- as the first screen of an Omarchy machine.
        theme = lib.mkDefault "omarchy";
      };

      # Left at mkDefault true rather than derived from services.pulseaudio:
      # NixOS' own graphical-desktop.nix already turns PipeWire on for any
      # graphical session, so deriving `false` here fights nixpkgs instead of
      # yielding to the user, and conflicts with that definition. A PulseAudio
      # user hits nixpkgs' assertion with or without nixarchy; that one is not
      # ours to resolve.
      pipewire = {
        enable = lib.mkDefault true;
        alsa.enable = lib.mkDefault true;
        alsa.support32Bit = lib.mkDefault true;
        pulse.enable = lib.mkDefault true;
        # Clients ask rtkit directly: a portal started before rtkit reports a zero realtime budget.
        extraConfig = {
          client."50-omarchy-rtkit"."module.rt.args"."rtportal.enabled" = false;
          jack."50-omarchy-rtkit"."module.rt.args"."rtportal.enabled" = false;
        };
      };

      # install/config/locate.sh
      locate.enable = lib.mkDefault true;

      # Why: docs/internals/modules/nixos.md#cups-avahi-and-nss-mdns-are-all-in-base-packages
      printing.enable = lib.mkDefault true;
      printing.browsed.enable = lib.mkDefault false;
      avahi = {
        enable = lib.mkDefault true;
        nssmdns4 = lib.mkDefault true;
        openFirewall = lib.mkDefault true;
      };

      # gnome-keyring + libsecret, and the gvfs backends nautilus needs
      gnome.gnome-keyring.enable = lib.mkDefault true;
      # Off, NixOS sets GTK_A11Y=none and NO_AT_BRIDGE=1, and no app publishes its
      # controls to a screen reader or an agent. Arch has it as a dependency of GTK.
      gnome.at-spi2-core.enable = lib.mkDefault true;
      gvfs.enable = lib.mkDefault true;
      udisks2.enable = lib.mkDefault true;

      # power-profiles-daemon is in base.packages, and NixOS asserts that it
      # and TLP cannot both be on. Same reasoning as pipewire above: a laptop
      # already running TLP never sets this, so mkDefault alone left the
      # assertion firing. omarchy-powerprofiles-set stops working, which is
      # the honest consequence of choosing the other power daemon. TLP's value
      # is read only when set above mkDefault, or nixos-hardware's laptop profile recurses.
      # Why: docs/internals/modules/lessons.md#a-laptop-profiles-tlp-default-does-not-turn-off-po
      power-profiles-daemon.enable = lib.mkDefault (
        !(options.services.tlp.enable.highestPrio < 1000 && config.services.tlp.enable)
      );

      # The bar's battery widget and the power panel both read UPower over
      # DBus, and omarchy-powerprofiles-set autodetect gates on its OnBattery
      # property. That read is `2>/dev/null` with a fallback, so without the
      # daemon it does not fail -- it silently concludes you are on AC and
      # never switches to power-saver.
      upower.enable = lib.mkDefault true;

      # etc/systemd/logind.conf.d/, both files.
      logind.settings.Login = {
        # Omarchy binds the power button to its own power menu. NixOS' default
        # of "poweroff" got there first, so the button shut the machine down
        # and the menu was unreachable.
        HandlePowerKey = lib.mkDefault "ignore";

        # omarchy-sleep-lock holds a delay inhibitor while the shell secures
        # the screen, and a delay inhibitor is a timer rather than a promise:
        # logind suspends anyway when it expires. Upstream's own comment says
        # five seconds -- logind's default -- is not enough when closing the
        # lid also reconfigures displays, because Quickshell waits for the
        # screen set to settle before it can secure. This costs nothing when
        # locking works; a healthy lock releases in well under a second.
        InhibitDelayMaxSec = lib.mkDefault 15;
      };
    };

    # An Omarchy entry of its own in wayland-sessions. Without it the only way
    # to reach the desktop is for Omarchy to own ~/.config/hypr/hyprland.lua,
    # which a machine that already runs Hyprland cannot give it.
    #
    # DesktopNames stays "Hyprland" rather than "omarchy":
    # xdg-desktop-portal-hyprland declares UseIn=wlroots;Hyprland;... and would
    # not bind for any other name, which silently breaks ScreenCast and
    # Screenshot inside the session.
    services.displayManager.sessionPackages = lib.mkIf cfg.session [ omarchySession ];
    # Without uwsm's hyprland-uwsm.desktop, SDDM's first session is the bare hyprland.desktop (#2258).
    # Only for the greeter nixarchy runs: a host's own display manager keeps its own default.
    services.displayManager.defaultSession = lib.mkIf (
      cfg.session && cfg.displayManager && nativeSession
    ) (lib.mkDefault "omarchy");

    environment.etc =
      # The anchor ~/.XCompose includes. That file is written once at first
      # login and never rewritten, so it cannot name a store path: this one is
      # regenerated with the system and always points at the current package.
      {
        "omarchy/xcompose".source = "${cfg.package}/share/omarchy/default/xcompose";

        # Omarchy's managed Chromium policy (#1491). Drop names set by the user
        # through programs.chromium.extraOpts, whose extra.json lives beside it.
        "chromium/policies/managed/omarchy.json".source =
          filteredBrowserPolicy "nixarchy-chromium-policy.json" "${cfg.package}/share/omarchy/default/chromium/policies/omarchy.json";

        # The flake nixarchy-apply rebuilds, for the tools and plugins that
        # cannot ask the module system and cannot rely on the session
        # environment (#950). environment.sessionVariables carries
        # NIXARCHY_FLAKE for anything started inside a session; a systemd unit,
        # a sudo without a login shell, and a plugin spawned outside one get
        # none of it and answer /etc/nixos whatever this option says.
        #
        # Declarative for the same reason nixarchy/managed below is: it is in
        # the closure and rewritten by every rebuild, so it cannot go stale
        # against the option it is generated from. No trailing newline -- a
        # reader doing $(cat ...) would strip one anyway, and one answer is
        # easier to document than two.
        #
        # No mkIf: cfg.flake has a default, so this exists wherever the module
        # is on. A reader wants an answer, not "the file is there when somebody
        # changed the default".
        "nixarchy/flake".text = cfg.flake;

        # Why: docs/internals/modules/nixos.md#the-ownership-marker-for-the-shell-tools-that-cann
        "nixarchy/managed" = lib.mkIf cfg.installerManaged {
          text = ''
            This machine's configuration descends from the host module the Nixarchy
            installer generates (installer/host.nix), so nixarchy commands that
            commit, push or rewrite configuration will act on it.

            Written declaratively by programs.nixarchy.installerManaged and renewed
            by every rebuild. Deleting it changes nothing until the next switch.

            nixarchy ${cfg.package.version}
          '';
        };
      }
      // lib.optionalAttrs (cfg.package.passthru.chromeExtensionsPolicy or false) {
        "opt/chrome/policies/managed/omarchy.json".source =
          filteredBrowserPolicy "nixarchy-chrome-policy.json" "${cfg.package}/share/omarchy/default/chromium/policies/omarchy.json";
        "opt/chrome/policies/managed/omarchy-extensions.json".source =
          filteredBrowserPolicy "nixarchy-chrome-extensions-policy.json" "${cfg.package}/share/omarchy/default/chromium/policies/chrome-extensions.json";
      }
      # Upstream's /etc overlay, the rows data/etc-overlay.nix classes
      # `installed`: the file itself, at the path Omarchy's Arch package puts
      # it, so a source bump carries upstream's edits. tests/options.nix names
      # each one in both states.
      # Why: docs/internals/modules/nixos.md#two-files-from-upstreams-etc-overlay-installed-as-themselves
      // lib.genAttrs installedEtc (name: {
        source = "${cfg.package}/share/omarchy/etc/${name}";
      })
      # /etc/nixarchy: the catalogue and manual, for #1166's `nixos` MCP tool.
      // {
        "nixarchy/options.json".source = "${nixarchyOptions}/share/doc/nixos/options.json";
        "nixarchy/docs".source = nixarchyDocs;
        "nixarchy/version".text = lib.mkDefault (
          let
            r = import ./revision.nix inputs.self;
          in
          "${r.shortRev} ${r.date}\n"
        );
      };

    # glib looks for compiled schemas in $XDG_DATA_DIRS/glib-2.0/schemas, but
    # nixpkgs' glib setup hook relocates them to
    # share/gsettings-schemas/<name>/glib-2.0/schemas so that two packages
    # shipping schemas cannot collide -- and environment.pathsToLink does not
    # carry that path into the system profile at all. Installing the package is
    # therefore not enough to make it readable: without this, gsettings answers
    # "No schemas installed" and omarchy-theme-set-gnome writes nothing.
    environment.sessionVariables.XDG_DATA_DIRS = [
      "${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}"
    ];

    # install/config/docker.sh, but rootless.
    #
    # The rooted daemon's socket is owned by root, so making `docker ps` work
    # without sudo means the `docker` group -- and that group is passwordless
    # root for anything running as the user. Rootless runs the daemon AS the
    # user instead: same `docker` command, no group, and an escape gets the
    # account rather than the machine.
    #
    # Why: docs/internals/modules/nixos.md#docker-is-enabled-above-at-mkdefault-for-every-mac
    virtualisation.docker.rootless = {
      # Gated on the rooted daemon being off rather than set flat, so somebody
      # who turns Docker back on gets the classic arrangement and not both --
      # setSocketVariable would otherwise point their DOCKER_HOST at a daemon
      # they did not ask for.
      enable = lib.mkDefault (!config.virtualisation.docker.enable);
      setSocketVariable = lib.mkDefault (!config.virtualisation.docker.enable);

      # etc/docker/daemon.json's log rotation. Its bip/dns half pairs with a
      # bridge rootless Docker does not have.
      # Why: docs/internals/modules/nixos.md#the-rest-of-upstreams-etc-overlay-as-nixos-options
      daemon.settings = {
        log-driver = lib.mkDefault "json-file";
        log-opts = {
          max-size = lib.mkDefault "10m";
          max-file = lib.mkDefault "5";
        };
      };
    };

    networking = {
      # install/config/firewall.sh (upstream uses ufw)
      firewall = {
        enable = lib.mkDefault true;

        # Why: docs/internals/modules/nixos.md#the-other-half-of-that-script-which-this-module-le
        allowedTCPPorts = [ 53317 ];
        allowedUDPPorts = [ 53317 ];
      };
      networkmanager = {
        enable = lib.mkDefault true;
        # etc/NetworkManager/conf.d/omarchy-wifi-powersave.conf: false writes
        # wifi.powersave = 2.
        # Why: docs/internals/modules/nixos.md#the-rest-of-upstreams-etc-overlay-as-nixos-options
        wifi.powersave = lib.mkDefault false;
        # etc/NetworkManager/conf.d/omarchy-connectivity.conf, as settings so the
        # user's own win: upstream's captive-portal flow waits on the check.
        # Why: docs/internals/modules/nixos.md#the-rest-of-upstreams-etc-overlay-as-nixos-options
        settings.connectivity.uri = lib.mkDefault "http://ping.omacom.io/nm-check.txt";
        settings.connectivity.response = lib.mkDefault "";
        # etc/NetworkManager/dispatcher.d/90-omarchy-resync-time, as shipped.
        # Why: docs/internals/modules/nixos.md#the-rest-of-upstreams-etc-overlay-as-nixos-options
        dispatcherScripts = lib.optionals (config.services.timesyncd.enable && shipsResync) [
          {
            source = "${cfg.package}/share/omarchy/etc/NetworkManager/dispatcher.d/90-omarchy-resync-time";
          }
        ];
      };
    };

    # Why: docs/internals/modules/nixos.md#install-config-lockscreen-pam-sh-whose-one-line-is
    security.pam.services = {
      # Upstream's autologin uses an unencrypted default keyring; here the first
      # unlock after an autologin boot opens the encrypted login keyring (#1492).
      omarchy-lock-password.enableGnomeKeyring = lib.mkDefault config.services.gnome.gnome-keyring.enable;
    }
    # Upstream writes omarchy-lock-fingerprint only when fprintd-list reports
    # enrolled fingers, and the shell gates on that same pair (the file plus
    # fprintd-list). optionalAttrs rather than mkIf because mkIf on an
    # attrsOf entry still defines the service, and the service NixOS would
    # then generate with fprintAuth false is a pam_unix stack -- a
    # "fingerprint" method that silently waits for a password nothing asks for.
    // lib.optionalAttrs config.services.fprintd.enable {
      # pam_fprintd alone, as upstream: fprintAuth already defaults to
      # services.fprintd.enable, and unixAuth off keeps the fingerprint stack
      # from falling back to a password prompt the lock screen never renders.
      omarchy-lock-fingerprint.unixAuth = false;
    };

    # fprintd loses the reader across suspend and stays wedged (fprintd#173);
    # restart it on resume so the lock screen's finger works again.
    powerManagement.resumeCommands = lib.mkIf config.services.fprintd.enable ''
      ${config.systemd.package}/bin/systemctl --no-block try-restart fprintd.service || true
    '';

    security = {
      # Upstream's base package list adds rtkit (omacom/omarchy#9390).
      rtkit.enable = lib.mkDefault true;

      # nixpkgs grants confined apps read access to its own fontconfig files only (#2144).
      apparmor.includes."abstractions/fonts" = "r ${omarchyFontconfig}/etc/fonts/conf.d/50-omarchy.conf,";

      # etc/sudoers.d/omarchy-passwd-tries.
      # Why: docs/internals/modules/nixos.md#the-rest-of-upstreams-etc-overlay-as-nixos-options
      sudo.extraConfig = "Defaults passwd_tries=10";

      # The rebuild elevates through pkexec so the Omarchy polkit dialog asks (#765).
      # Why: docs/internals/modules/lessons.md#the-rebuild-asks-through-polkit
      # Unstable made the setuid wrapper opt-in; stable ships it and has no option.
      polkit = {
        extraConfig = ''
          // nh elevates each step of a switch as `pkexec env ...`: one password, kept.
          polkit.addRule(function (action, subject) {
            if (action.id == "org.freedesktop.policykit.exec" &&
                subject.local && subject.active && subject.isInGroup("wheel") &&
                (action.lookup("program") || "").split("/").pop() == "env") {
              return polkit.Result.AUTH_ADMIN_KEEP;
            }
          });
        '';
      }
      // lib.optionalAttrs (options.security.polkit ? enablePkexecWrapper) {
        enablePkexecWrapper = lib.mkDefault true;
      };
    };

    # upstream's user.conf.d/20-omarchy-nofile.conf. Outside the block below,
    # which already has two `user.` keys.
    # Why: docs/internals/modules/nixos.md#the-rest-of-upstreams-etc-overlay-as-nixos-options
    # systemd.user.settings is unstable-only; nixos-26.05 has only extraConfig,
    # which unstable hides behind a rename (checks.stable-eval).
    systemd.user.${if options.systemd.user ? settings then "settings" else "extraConfig"} =
      if options.systemd.user ? settings then
        {
          Manager = {
            DefaultLimitNOFILE = lib.mkDefault "65536:524288";
          }
          # and quattro's user.conf.d/10-faster-shutdown.conf, which the tag does not ship.
          // lib.optionalAttrs isEdge { DefaultTimeoutStopSec = lib.mkDefault "2s"; };
        }
      else
        "DefaultLimitNOFILE=65536:524288" + lib.optionalString isEdge "\nDefaultTimeoutStopSec=2s";

    systemd = {
      # The native session's user units; the slice yields to a host's uwsm (#2272).
      packages =
        lib.optionals nativeSession [
          cfg.package
          appGraphicalSlice
        ]
        # Drop-ins, not options: only one of the two units exists, and an option would create the other.
        ++ lib.optional cfg.session (
          pkgs.runCommand "nixarchy-session-oom" { } ''
            for unit in wayland-wm@ omarchy-hyprland; do
              mkdir -p "$out/lib/systemd/user/$unit.service.d"
              printf '[Service]\nOOMPolicy=continue\n' > "$out/lib/systemd/user/$unit.service.d/20-oom.conf"
            done
          ''
        );

      # systemd/system.conf.d/20-mount-events.conf: PID 1's mount-event burst.
      managerEnvironment.SYSTEMD_DEFAULT_MOUNT_RATE_LIMIT_BURST = "30";

      # upstream's system.conf.d: a 5s stop timeout and a raised descriptor
      # soft limit.
      # Why: docs/internals/modules/nixos.md#the-rest-of-upstreams-etc-overlay-as-nixos-options
      settings.Manager = {
        DefaultTimeoutStopSec = lib.mkDefault "5s";
        DefaultLimitNOFILE = lib.mkDefault "65536:524288";
      };

      # etc/systemd/oomd.conf.d/10-omarchy.conf.
      # Why: docs/internals/modules/nixos.md#the-rest-of-upstreams-etc-overlay-as-nixos-options
      oomd.settings.OOM = {
        DefaultMemoryPressureDurationSec = lib.mkDefault "10s";
        DefaultMemoryPressureLimit = lib.mkDefault "60%";
      };

      # Why: docs/internals/modules/nixos.md#the-rest-of-upstreams-etc-overlay-as-nixos-options
      services = {
        # user@.service.d/10-faster-shutdown.conf, the user manager's half.
        "user@".serviceConfig.TimeoutStopSec = lib.mkDefault "5s";
        # user@.service.d/28-omarchy-nice.conf: Chromium raises a lowered priority back to
        # nice 0 before it lowers background tabs. Gated on the source: main's tag lacks it (#2281).
        "user@".serviceConfig.LimitNICE =
          lib.mkIf (builtins.pathExists "${cfg.package.src or inputs.omarchy}/etc/systemd/system/user@.service.d/28-omarchy-nice.conf") (
            lib.mkDefault 20
          );
        nixarchy-gvfs-sleep = lib.mkIf config.services.gvfs.enable (
          import ./gvfs-sleep.nix { inherit config pkgs; }
        );
        # Why: docs/internals/modules/nixos.md#keeping-the-desktop-in-memory
        "user@".serviceConfig.MemoryMin = lib.mkIf cfg.session (lib.mkDefault "1G");
        # plocate-updatedb.service.d/ac-only.conf, on the unit NixOS names
        # update-locatedb.
        update-locatedb.unitConfig.ConditionACPower = lib.mkIf config.services.locate.enable (
          lib.mkDefault true
        );

        # avahi-daemon cannot restart onto its own stale pid file, and a
        # nixarchy install hits this because the check rebuilds right after the
        # first boot (#891).
        #
        # The daemon creates /run/avahi-daemon itself, as root, then drops to
        # uid 999 -- so the removal of a stale pid and the create sit on
        # opposite sides of the privilege drop, and the second loses:
        # "open(/run/avahi-daemon//pid): File exists". The directory is not
        # systemd-managed, so it and the file survive any unclean exit.
        #
        # The `+` prefix is load-bearing and was arrived at by measurement, not
        # by reading: the unit has ProtectSystem=strict, which leaves /run
        # read-only, AND a CapabilityBoundingSet without CAP_DAC_OVERRIDE, so a
        # plain ExecStartPre rm fails with Permission denied even as root. `+`
        # runs it outside the sandbox with full privileges, which is the only
        # form that works.
        #
        # RuntimeDirectory= is the obvious fix and is WRONG: the daemon insists
        # on creating that directory itself and refuses when systemd got there
        # first -- "Failed to create runtime directory /run/avahi-daemon/" --
        # so it breaks avahi on every boot rather than fixing the restart.
        avahi-daemon = lib.mkIf config.services.avahi.enable {
          serviceConfig.ExecStartPre = "+${pkgs.coreutils}/bin/rm -f /run/avahi-daemon/pid";
        };
      }
      // lib.optionalAttrs greeterThemeOn {
        nixarchy-greeter-publish = {
          wantedBy = [ "multi-user.target" ];
          unitConfig.StartLimitIntervalSec = 0;
          after = [
            "systemd-tmpfiles-setup.service"
            "systemd-tmpfiles-resetup.service"
          ];
          environment = {
            NIXARCHY_GREETER_USER = cfg.greeterThemeUser;
          }
          //
            lib.optionalAttrs (lib.attrByPath [ cfg.greeterThemeUser "uid" ] null config.users.users != null)
              {
                NIXARCHY_GREETER_UID = toString config.users.users.${cfg.greeterThemeUser}.uid;
              };
          serviceConfig = {
            Type = "oneshot";
            User = "nixarchy-greeter";
            Group = "nixarchy-greeter";
            ExecStart = "${nixarchyPkgs.nixarchy-greeter-publish}/bin/nixarchy-greeter-publish";
            TimeoutStartSec = 300;
            ProtectSystem = "strict";
            ProtectHome = true;
            NoNewPrivileges = true;
            PrivateTmp = true;
            PrivateNetwork = true;
            PrivateDevices = true;
            ReadWritePaths = [ "/var/lib/nixarchy-greeter/out" ];
            MemoryMax = "1G";
            RestrictAddressFamilies = [ "AF_UNIX" ];
            LockPersonality = true;
            ProtectKernelTunables = true;
            ProtectKernelModules = true;
            ProtectKernelLogs = true;
            ProtectControlGroups = true;
            RestrictNamespaces = true;
            RestrictSUIDSGID = true;
            SystemCallArchitectures = "native";
          };
        };
      }
      # A stale device handle after resume can make fprintd ignore SIGTERM, and
      # the restart above then waits out the stop timeout; upstream's 3 s keeps
      # the reader's return quick whatever the global default. optionalAttrs, not mkIf:
      # mkIf on an attrsOf entry still defines a unit with no ExecStart.
      // lib.optionalAttrs config.services.fprintd.enable {
        fprintd.serviceConfig.TimeoutStopSec = lib.mkDefault "3s";
      }
      # Quattro's systemd/system/<unit>.service.d/10-omarchy-sddm-recover.conf: runs
      # after each sleep, even a failed one. No unit PATH, so systemd-sleep's is untouched.
      // lib.optionalAttrs (sddmOn && config.services.displayManager.sddm.enable && hasSddmRecover) (
        lib.genAttrs
          [
            "systemd-suspend"
            "systemd-hibernate"
            "systemd-hybrid-sleep"
            "systemd-suspend-then-hibernate"
          ]
          (_: {
            enableDefaultPath = lib.mkDefault false;
            serviceConfig.ExecStopPost = [ "-${sddmRecover}/bin/omarchy-sddm-recover" ];
          })
      );

      paths = lib.optionalAttrs greeterThemeOn {
        nixarchy-greeter-publish = {
          wantedBy = [ "paths.target" ];
          # The directory as well as `ready`: after `ready` is deleted, the file
          # watch alone missed the next rename into place (seen in
          # checks.greeter-theme). A publish mid-sync is harmless; the
          # publisher re-reads the nonce and runs again until it settles.
          pathConfig.PathChanged = [
            "/var/lib/nixarchy-greeter/inbox/ready"
            "/var/lib/nixarchy-greeter/inbox"
          ];
        };
      };

      # omarchy-theme-set-browser writes {"BrowserThemeColor": ...} into each
      # browser's policy directory on every theme switch, and skips any that
      # does not exist -- which on NixOS is all of them, so the accent silently
      # never applied. Creating them is all that is needed; the script is
      # upstream's and works unchanged once it has somewhere to write.
      tmpfiles.rules =
        # Preserve the cookies used by running Chromium and Chrome processes
        # when systemd-tmpfiles ages other entries out of /tmp.
        [
          "x /tmp/org.chromium.Chromium.*"
          "x /tmp/.com.google.Chrome.*"
          "x /tmp/com.google.Chrome.*"
        ]
        ++ (lib.optionals (cfg.browserThemeUser != null) (
          map (dir: "d ${dir} 0755 ${cfg.browserThemeUser} users - -") [
            "/etc/chromium/policies"
            "/etc/chromium/policies/managed"
            "/etc/opt/chrome/policies"
            "/etc/opt/chrome/policies/managed"
            "/etc/opt/edge/policies"
            "/etc/opt/edge/policies/managed"
            "/etc/brave/policies"
            "/etc/brave/policies/managed"
          ]
        ))
        ++ (
          if greeterThemeOn then
            [
              "d /var/lib/nixarchy-greeter 0755 root root -"
              "d /var/lib/nixarchy-greeter/inbox 0750 ${cfg.greeterThemeUser} nixarchy-greeter -"
              "d /var/lib/nixarchy-greeter/out 0755 nixarchy-greeter nixarchy-greeter -"
            ]
          else
            [ "R /var/lib/nixarchy-greeter" ]
        );

      # Why: docs/internals/modules/nixos.md#omarchy-path-default-systemd-user-which-upstream-i
      user.services = {
        # systemd/user/wayland-wm@hyprland.desktop.service.d/10-keep-shell.conf,
        # on the template: uwsm names the instance start\x2dhyprland, so
        # upstream's instance name never matches.
        # enableDefaultPath: declaring the unit otherwise writes a coreutils-only
        # PATH that hides Hyprland from start-hyprland. Unstable's uwsm module
        # sets it; 26.05's does not, and the session died at login there.
        "wayland-wm@" = lib.mkIf (!nativeSession) {
          serviceConfig.KillMode = "mixed";
          enableDefaultPath = false;
        };

        # The native session's compositor (#2258), started from the store
        # entry point. enableDefaultPath for the reason given above.
        omarchy-hyprland = lib.mkIf nativeSession {
          overrideStrategy = "asDropin";
          enableDefaultPath = false;
          serviceConfig.ExecStart = [
            ""
            hyprlandStart
          ];
          # Why: docs/internals/modules/nixos.md#nothing-may-take-over-the-sessions-unit
          serviceConfig.ExecStartPost = "-${pkgs.coreutils}/bin/timeout 5 ${config.systemd.package}/bin/systemd-notify NOTIFYACCESS=exec";
        };

        # Not only "!root": the display manager's user has no subuid range, so
        # rootless Docker fails at every boot for it. mkForce corrects nixpkgs'
        # literal, not a user's choice.
        # Why: docs/internals/modules/nixos.md#rootless-docker-and-the-display-manager
        docker.unitConfig.ConditionUser = lib.mkIf config.virtualisation.docker.rootless.enable (
          lib.mkForce "!@system"
        );

        omarchy-sleep-lock = {
          description = "Lock Omarchy before suspend";
          after = [
            "dbus.socket"
            (if nativeSession then "omarchy-hyprland.service" else "wayland-session-waitenv.service")
          ];
          requires = [ "dbus.socket" ];
          # Upstream's lifetime per pin: native ties it to -pre, so it outlives the compositor's stop (#2258).
          partOf = [ (if nativeSession then "graphical-session-pre.target" else "graphical-session.target") ];
          wantedBy = [ "graphical-session.target" ];
          path = [ "/run/current-system/sw" ];
          # The installed generation may differ from the live desktop.
          # Inherit its display; IPC resolves the live shell independently.
          unitConfig = {
            ConditionEnvironment = "HYPRLAND_INSTANCE_SIGNATURE";
            ConditionUser = "!@system";
          };
          serviceConfig = {
            Type = "simple";
            ExecStart = "${cfg.package}/bin/omarchy-system-sleep-monitor";
            Restart = "always";
            RestartSec = 2;
          };
        };

        omarchy-crash-watch = {
          description = "Announce process crashes and offer an AI diagnosis";
          after = [ "graphical-session.target" ];
          partOf = [ "graphical-session.target" ];
          wantedBy = [ "graphical-session.target" ];
          path = [ "/run/current-system/sw" ];
          unitConfig = {
            ConditionEnvironment = "HYPRLAND_INSTANCE_SIGNATURE";
            # Not in the greeter: SDDM's user manager (uid 175) also reaches
            # graphical-session.target, and the watcher fails there (#1192).
            ConditionUser = "!@system";
            # Written by omarchy-toggle-crash-capture. Checked here so a
            # watcher switched off stays off across logins, which matters more
            # on NixOS than on Arch: the unit is declared, so `systemctl --user
            # disable` has nothing it can remove.
            ConditionPathExists = "!%h/.local/state/omarchy/toggles/crash-capture-off";
          };
          serviceConfig = {
            Type = "simple";
            ExecStart = "${cfg.package}/bin/omarchy-crash-watch";
            Restart = "always";
            RestartSec = 5;
          };
        };

        omarchy-recover-internal-monitor = {
          description = "Recover the internal monitor toggle when no external display is connected";
          before = [ "graphical-session-pre.target" ];
          wantedBy = [ "graphical-session-pre.target" ];
          path = [ "/run/current-system/sw" ];
          # No ConditionEnvironment: this runs BEFORE graphical-session-pre,
          # ahead of the compositor, so no session variable exists yet and a
          # gate on one would skip it at every login (#1276).
          unitConfig = {
            ConditionUser = "!@system";
            ConditionPathExists = "%h/.local/state/omarchy/toggles/hypr/internal-monitor-disable.lua";
          };
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${cfg.package}/bin/omarchy-hw-recover-internal-monitor";
          };
        };
      }
      # fcitx5 is what turns the CapsLock compose sequences in ~/.XCompose into
      # text -- the file is seeded correctly by the Home Manager module, and
      # nothing was ever running to interpret it. Skipped entirely if someone
      # chose a different input method, since ExecStart would then name a binary
      # that package does not ship.
      // lib.optionalAttrs usingFcitx5 {
        omarchy-fcitx5 = {
          description = "Fcitx5 input method (XCompose sequences)";
          after = [ "graphical-session.target" ];
          partOf = [ "graphical-session.target" ];
          wantedBy = [ "graphical-session.target" ];
          # After= is ordering only. An `omarchy update` over SSH has a live user
          # manager and no compositor, and a fcitx5 started there owns the bus
          # name with no WAYLAND_DISPLAY -- the later graphical login then finds
          # the unit already active and never starts a working one.
          unitConfig = {
            ConditionEnvironment = "HYPRLAND_INSTANCE_SIGNATURE";
            ConditionUser = "!@system";
          };
          serviceConfig = {
            Type = "simple";
            # notificationitem duplicates the tray entry Omarchy renders itself.
            ExecStart = "${config.i18n.inputMethod.package}/bin/fcitx5 --disable notificationitem";
            # always, not on-failure: fcitx5 exits 0 when another instance owns
            # its bus name, and a clean exit still leaves no input method.
            Restart = "always";
            RestartSec = 2;
          }
          // lib.optionalAttrs (config.i18n.inputMethod.fcitx5.settings.inputMethod == { }) {
            # "-": a hyprctl that does not answer must not stop fcitx5.
            # A profile in ~/.config would shadow the user's /etc/xdg/fcitx5/profile.
            ExecStartPre = "-${fcitx5AlignProfile}";
          };
        };
      };

      user = {
        # Why: docs/internals/modules/nixos.md#default-systemd-user-app-slice-d-10-oomd-conf
        units."app.slice" = {
          overrideStrategy = "asDropin";
          text = ''
            [Slice]
            ManagedOOMMemoryPressure=kill
          ''
          # Quattro dropped the swap kill: it took the idle browser, not the app using memory.
          + lib.optionalString (lib.hasInfix "ManagedOOMSwap=kill" (builtins.readFile "${cfg.package.src or inputs.omarchy}/default/systemd/user/app.slice.d/10-oomd.conf")) "ManagedOOMSwap=kill\n";
        };

        # Why: docs/internals/modules/nixos.md#keeping-the-desktop-in-memory
        slices.session.sliceConfig = lib.mkIf cfg.session {
          MemorySwapMax = lib.mkDefault "0";
          MemoryMin = lib.mkDefault "12.5%";
          CPUWeight = lib.mkDefault 500;
        };
      };
      slices.user.sliceConfig.MemoryMin = lib.mkIf cfg.session (lib.mkDefault "1G");
      slices."user-" = lib.mkIf cfg.session {
        overrideStrategy = "asDropin";
        sliceConfig.MemoryMin = lib.mkDefault "1G";
      };

    };

    # Compressed swap in RAM, because there is otherwise none at all.
    #
    # installer/disk-config.nix lays down @, @home, @nix, @log and the snapshot
    # subvolumes and no swap of any kind -- no partition, no file, no zram. A
    # tester asked why, which is the right question: a machine with no swap has
    # no headroom, and the first thing that notices is a big rebuild.
    #
    # What it costs today, on a machine with none:
    #
    #   systemd-oomd is enabled here and its per-slice policy is
    #   ManagedOOMSwap=kill -- a rule about swap pressure, on a system where
    #   swap pressure cannot happen. It falls back to memory pressure, which
    #   fires later and kills more.
    #
    #   A `nixos-rebuild` that evaluates a large closure is exactly the
    #   workload that wants to page out something idle, and cannot.
    #
    # zram rather than a swap file, and the reason is btrfs. A file on btrfs
    # needs its own nodatacow subvolume and the right attributes set before a
    # single byte is written; get it wrong and the kernel refuses to swapon,
    # usually on somebody else's machine. zram needs no disk layout at all, so
    # it works identically on an existing install and a fresh one -- and this
    # module is imported by machines whose partitioning nixarchy never chose.
    #
    # What it deliberately does NOT buy: hibernation. Suspend-to-disk needs
    # real swap at least the size of RAM, and zram cannot provide it -- see
    # docs/manual/troubleshooting.md for the swap file that can.
    #
    # 50% of RAM is the NixOS default and stays. It is a ceiling on the
    # COMPRESSED size, so at a typical 2-3x ratio it buys more than it reserves,
    # and the pages it holds are ones the machine was not touching.
    #
    # mkDefault, so an adopter who has real swap, or who hibernates, turns it
    # off in one line.
    zramSwap.enable = lib.mkDefault true;

    hardware = {
      # bin/omarchy-brightness-display-ddc talks to monitors over i2c
      i2c.enable = lib.mkDefault true;

      # Why: docs/internals/modules/nixos.md#bluez-bluez-tools-and-bluez-utils-are-all-in
      bluetooth.enable = lib.mkDefault true;

      # The CPU microcode, for whichever vendor this machine has.
      #
      # Same argument as the firmware below, and the same trap:
      # nixos-generate-config.pl:328-329 emits exactly these two lines, and
      # emits them only inside `if ($virt eq "none")`. So a real machine asks
      # for microcode and no VM ever does -- which meant the REFERENCE hosts
      # baked onto the image did not have it and every installed machine did.
      #
      # That difference is the drift tests/install.nix warns about: the seeded
      # system and the installed one must match, or the install has to build
      # what the medium cannot supply. It surfaced as an offline install
      # walking backwards into the texinfo bootstrap trying to compile
      # microcode-intel with no compiler -- a bare-metal report we had and
      # could not place.
      #
      # Setting it here rather than leaving it to the generated config is what
      # makes them match: reference and installed now agree by construction,
      # on metal and in a VM alike. nixpkgs ignores the vendor that is not
      # present, so naming both costs nothing. x86 only: microcode-intel's
      # meta.platforms is x86, so an aarch64 machine refuses to evaluate it (#2152).
      cpu.intel.updateMicrocode = lib.mkIf pkgs.stdenv.hostPlatform.isx86 (
        lib.mkDefault config.hardware.enableRedistributableFirmware
      );
      cpu.amd.updateMicrocode = lib.mkIf pkgs.stdenv.hostPlatform.isx86 (
        lib.mkDefault config.hardware.enableRedistributableFirmware
      );

      # Wireless, Bluetooth and most graphics need a firmware blob, and this is
      # the option that puts one on the machine.
      #
      # It reads as belonging in hardware-configuration.nix, and nominally it is:
      # nixos-generate-config imports installer/scan/not-detected.nix, whose
      # entire content is `enableRedistributableFirmware = lib.mkDefault true`.
      # But it imports it only inside `if ($virt eq "none")` -- bare metal only,
      # nixos-generate-config.pl:321. So the installed system's firmware depends
      # on a generated import, and the generated import depends on a virt probe.
      #
      # That is untestable here by construction. Every guest we install into
      # reports a virt type, so every VM check takes the branch where this is
      # FALSE and no test can ever exercise the branch real users are on. The ISO
      # sets it (installation-device.nix), which is worse rather than better: the
      # installer has wifi and the machine it installs may not, and the report
      # that arrives is "it worked during the install".
      #
      # Redistributable, not All: this needs no allowUnfree and is what a desktop
      # wants. hardware.enableAllFirmware adds b43, brcm, facetimehd and the Xbox
      # dongles for ~2 MB more and does need it, so the doctor's Wireless section
      # names it per-card instead of it being turned on for everyone.
      #
      # mkDefault, so an adopter who has a reason to ship no blobs still wins.
      enableRedistributableFirmware = lib.mkDefault true;
    };

    # Why: docs/internals/modules/nixos.md#our-own-splash-in-the-theme-directory-upstreams-oc
    users.users =
      (lib.optionalAttrs (cfg.user != null) {
        ${cfg.user}.extraGroups = [
          "input"
        ]
        # Why: docs/internals/modules/nixos.md#docker-is-enabled-above-at-mkdefault-for-every-mac
        ++ lib.optional config.virtualisation.docker.enable "docker";
      })
      // lib.optionalAttrs greeterThemeOn {
        nixarchy-greeter = {
          isSystemUser = true;
          group = "nixarchy-greeter";
        };
      };
    users.groups = lib.optionalAttrs greeterThemeOn { nixarchy-greeter = { }; };

    # The newest kernel nixpkgs has, not the release default.
    #
    # This is a laptop distribution. NixOS defaults to an older, longer-lived
    # kernel because it also has to serve machines that have been running for
    # two years; nixarchy's problem is the opposite one, a machine bought last
    # month whose graphics or wifi has no driver in a kernel from last spring.
    #
    # Concretely, and the reason this changed: Dell, Intel and Omarchy shipped
    # `linux-ptl` for Panther Lake XPS machines -- roughly twenty backports
    # taken from Linux 7.0 release candidates, carried on Omarchy's own mirror
    # "until Linux 7.0 drops". nixarchy was shipping 6.18, older than the
    # kernel they had to work around, on hardware that needed 7.0-rc.
    #
    # Porting those backports would be the wrong answer. Linux 7.0 dropped;
    # nixpkgs carries 7.2 and will carry whatever is newest at the moment an
    # image is built, so tracking `linuxPackages_latest` gets the same fixes
    # from upstream with no patch set to maintain and nothing to forget to
    # retire. That is the NixOS-shaped version of what linux-ptl did.
    #
    # mkDefault, so an adopter who needs an LTS -- an out-of-tree module that
    # lags, a machine that is happy where it is -- sets boot.kernelPackages
    # and wins without touching this file.
    #
    # The two known hazards were measured rather than assumed: nothing in this
    # tree references ZFS, and the NVIDIA open driver evaluates against the
    # newest kernel in the current pin. When a future pin breaks that, it
    # breaks at evaluation with the package named, which is a better failure
    # than a machine that cannot see its screen.
    boot = {
      # Wine and Proton use it when it is there (#2458). A kernel without it logs one line.
      kernelModules = [ "ntsync" ];

      # See allHardwareInitrdModules above: the drivers, without the firmware
      # decision that hardware.enableAllHardware would take away.
      initrd.availableKernelModules = allHardwareInitrdModules;

      # nixpkgs' VirtualBox guest additions for kernel 7.2.11 ship depmod's
      # modules.* index beside their .ko files, which the kernel's own tree
      # already has, so the aggregated module tree refuses the clash (#1381).
      kernelPackages = lib.mkDefault (
        pkgs.linuxPackages_latest.extend (
          _: super: {
            virtualboxGuestAdditions = super.virtualboxGuestAdditions.overrideAttrs (old: {
              postInstall = (old.postInstall or "") + "\nrm -f $out/lib/modules/*/modules.*\n";
            });
          }
        )
      );

      # Upstream's sysctl.d, value for value. 1250 rather than mkDefault: these
      # merge through mergeOneOption, so a user's own mkDefault would tie and
      # refuse to evaluate. Their value wins either way.
      # Why: docs/internals/modules/nixos.md#the-rest-of-upstreams-etc-overlay-as-nixos-options
      kernel.sysctl = lib.mapAttrs (_: lib.mkOverride 1250) {
        "net.ipv4.tcp_mtu_probing" = 1;
        "net.core.default_qdisc" = "fq";
        "net.ipv4.tcp_congestion_control" = "bbr";
        "vm.swappiness" = 150;
        "vm.vfs_cache_pressure" = 50;
        "vm.page-cluster" = 0;
        "vm.watermark_boost_factor" = 0;
        "vm.watermark_scale_factor" = 125;
        "vm.dirty_background_bytes" = 67108864;
        "vm.dirty_bytes" = 268435456;
        "vm.dirty_writeback_centisecs" = 1500;
        # sysctl.d/90-omarchy-arp.conf: Wi-Fi must not answer ARP for a dock's
        # Ethernet address.
        "net.ipv4.conf.all.arp_ignore" = 1;
        "net.ipv4.conf.default.arp_ignore" = 1;
        "net.ipv4.conf.all.arp_announce" = 2;
        "net.ipv4.conf.default.arp_announce" = 2;
      };

      # etc/modprobe.d/omarchy-usb-autosuspend.conf. Lines merge, so plain
      # assignment (§7).
      # Why: docs/internals/modules/nixos.md#the-rest-of-upstreams-etc-overlay-as-nixos-options
      extraModprobeConfig = "options usbcore autosuspend=-1";

      plymouth = lib.mkMerge [
        (lib.mkIf (cfg.bootSplash != "off") {
          enable = lib.mkDefault true;
        })
        (lib.mkIf (cfg.bootSplash == "defer") {
          themePackages = lib.mkDefault [ cfg.package ];
          theme = lib.mkDefault "omarchy";
        })
        (lib.mkIf (cfg.bootSplash == "force") {
          themePackages = lib.mkForce [ cfg.package ];
          theme = lib.mkForce "omarchy";
        })
      ];
    };

    fonts.fontconfig.confPackages = [ omarchyFontconfig ];

    fonts.packages = [
      # Omarchy's own icon font travels inside the package, at
      # share/fonts/truetype/omarchy.ttf. Without it registered here the menu
      # button's U+E900 draws as tofu -- an empty box in the bar.
      cfg.package
    ]
    ++ (with pkgs; [
      noto-fonts
      noto-fonts-cjk-sans
      noto-fonts-color-emoji
      nerd-fonts.jetbrains-mono
      font-awesome

      # What 50-omarchy.conf assigns sans-serif, serif and the system-ui
      # aliases to. On Arch it arrives with the base packages; here its
      # absence made those rules name a family fontconfig could not resolve,
      # so they fell through to whatever was installed.
      liberation_ttf

      # Any user may pick a serif face with `omarchy font cjk` (#2144).
      noto-fonts-cjk-serif
    ]);

    i18n = {
      # programs.nixarchy.language (#1289): the one locale Setup > Language needs.
      extraLocales = lib.mkIf (cfg.language != null) [ "${registry.${cfg.language}.locale}/UTF-8" ];

      # Why: docs/internals/modules/nixos.md#default-environment-d-10-omarchy-fcitx-conf-plus-t
      inputMethod = {
        enable = lib.mkOverride 1250 true;
        type = lib.mkOverride 1250 "fcitx5";
      };
    };

    # Why: docs/internals/modules/nixos.md#fcitx5-says-this-itself-in-a-notification-on-every
    i18n.inputMethod.fcitx5.waylandFrontend = lib.mkIf usingFcitx5 (lib.mkDefault true);

    i18n.inputMethod.fcitx5.addons = lib.mkIf usingFcitx5 [
      pkgs.fcitx5-mozc
      pkgs.fcitx5-hangul
      pkgs.fcitx5-chewing
      pkgs.fcitx5-table-extra
      pinyinWithoutBrowser
    ];

    # The two of upstream's four that the nixpkgs module does not set. It has
    # no opinion on either, and SDL applications and the older INPUT_METHOD
    # convention read nothing else.
    environment.sessionVariables.INPUT_METHOD = lib.mkIf usingFcitx5 (lib.mkDefault "fcitx");
    environment.sessionVariables.SDL_IM_MODULE = lib.mkIf usingFcitx5 (lib.mkDefault "fcitx");

    # #1153: the lock screen's LockFeedSurface.qml imports Owe.LockFeed from
    # here. A one-element LIST, not a plain string: environment.sessionVariables
    # merges list-valued entries (colon-joined, like PATH), so anything else
    # that sets QML_IMPORT_PATH -- a user's own module, or a future nixarchy
    # one -- is appended to rather than overwritten by this one definition.
    environment.sessionVariables.QML_IMPORT_PATH = lib.mkIf cfg.owe.enable [
      "${nixarchyPkgs.nixarchy-apps.owe}/${pkgs.qt6.qtbase.qtQmlPrefix}"
    ];

    # Hyprland sets QT_QPA_PLATFORMTHEME=qtengine; Qt finds that platform-theme
    # plugin only through QT_PLUGIN_PATH (#1736).
    environment.profileRelativeSessionVariables.QT_PLUGIN_PATH =
      lib.mkIf cfg.package.passthru.hasQtengine
        [
          "/lib/qt-6/plugins"
        ];

    # Without defaults, sorted mimeinfo.cache hands PDFs to the browser.
    # mkDefault per key avoids conflicting strings when a user picks a handler.
    xdg.mime.defaultApplications = lib.mapAttrs (_: lib.mkDefault) (
      {
        "application/pdf" = cfg.package.passthru.pdfDesktop;
        "text/plain" = cfg.package.passthru.editorDesktop;
      }
      // (
        if (cfg.package.passthru.mediaViewerDesktop or null) != null then
          # Upstream's default/applications/mimeapps.list Omaview rows (#1793).
          lib.genAttrs [
            "image/png"
            "image/jpeg"
            "image/gif"
            "image/webp"
            "image/bmp"
            "image/tiff"
            "image/svg+xml"
            "image/x-icon"
            "image/x-tga"
            "image/x-portable-pixmap"
            "image/x-portable-graymap"
            "image/x-portable-bitmap"
            "image/x-xbitmap"
            "image/x-xpixmap"
            "image/heif"
            "image/heic"
            "image/avif"
            "image/jxl"
            "video/mp4"
            "video/x-msvideo"
            "video/x-matroska"
            "video/x-flv"
            "video/x-ms-wmv"
            "video/mpeg"
            "video/ogg"
            "video/webm"
            "video/quicktime"
            "video/3gpp"
            "video/3gpp2"
            "video/x-ms-asf"
            "video/x-ogm+ogg"
            "video/x-theora+ogg"
            "video/mp2t"
            "video/x-m4v"
            "application/ogg"
            "audio/mpeg"
            "audio/flac"
            "audio/ogg"
            "audio/x-wav"
            "audio/wav"
            "audio/mp4"
            "audio/aac"
            "audio/opus"
            "audio/x-vorbis+ogg"
            "audio/x-matroska"
          ] (_: cfg.package.passthru.mediaViewerDesktop)
        else
          {
            "video/mp4" = "mpv.desktop";
            "video/x-matroska" = "mpv.desktop";
            "video/quicktime" = "mpv.desktop";
            "video/webm" = "mpv.desktop";
            "video/x-msvideo" = "mpv.desktop";
            "video/mpeg" = "mpv.desktop";
          }
      )
      // lib.optionalAttrs (cfg.fileManager.desktop != null) {
        "inode/directory" = cfg.fileManager.desktop;
      }
    );

    xdg.portal = {
      enable = lib.mkDefault true;
      # xdg-desktop-portal-gtk is in upstream's base.packages. A portal is
      # registered, not merely installed, so it belongs here rather than in
      # the package's runtimeDeps. The hyprland portal comes from
      # programs.hyprland.portalPackage above.
      # Folio's FileChooser portal needs no entry here: Folio is in the system
      # path, which links share/xdg-desktop-portal and its D-Bus service (#1793).
      extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
    };
  };
}
