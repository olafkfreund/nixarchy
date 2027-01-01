{ inputs, pkgs }:
# The options that add or remove something, checked both ways.
#
# An option nobody turns off is an option nobody knows is broken. Each of
# these is on by default and covered in that state by some other check, so
# what is untested is the half a user reaches for when they do not want the
# default -- and that half is exactly what a refactor breaks quietly.
#
# Evaluated rather than booted. Every option here does its work by putting a
# package in a list or a line in a file, so evaluation is where the answer is;
# booting a VM to look would be slower and prove no more. That is not the case
# generally -- see tests/integration.nix for the bugs that only a build finds.
let
  system = pkgs.stdenv.hostPlatform.system;
  nixarchyPkgs = inputs.self.lib.overlayPkgs pkgs;

  configWith =
    settings:
    (inputs.nixpkgs.lib.nixosSystem {
      inherit system;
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

  # A host where some other module already has an opinion, so what is being
  # measured is whose definition survives -- not what nixarchy asks for alone.
  configBeside =
    extra:
    (inputs.nixpkgs.lib.nixosSystem {
      inherit system;
      modules = [
        inputs.self.nixosModules.nixarchy
        inputs.home-manager.nixosModules.home-manager
        { programs.nixarchy.enable = true; }
        extra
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

  # The home side, which nothing here had needed before. Every case above this
  # point is a NixOS option, and modules/home.nix is a separate module tree
  # that the NixOS one does not evaluate -- so nixi, whose module is a Home
  # Manager module, is answerable only here.
  #
  # A standalone home-manager configuration rather than one nested in a NixOS
  # machine, because it is the cheaper of the two and it is also the harsher:
  # `osConfig` is null, which is the shape a nixarchy home module has to keep
  # working in anyway.
  homeWithPkgs =
    p: settings:
    (inputs.home-manager.lib.homeManagerConfiguration {
      pkgs = p;
      modules = [
        inputs.self.homeManagerModules.nixarchy
        {
          # Reuse the caller's pkgs directly instead of letting home-manager's
          # misc/nixpkgs.nix re-import nixpkgs from pkgs.path on every fixture.
          _module.args.pkgs = pkgs.lib.mkForce p;
          home = {
            username = "someone";
            homeDirectory = "/home/someone";
            stateVersion = "25.05";
          };
          programs.nixarchy.enable = true;
        }
        settings
      ];
    }).config;

  homeWith = homeWithPkgs pkgs;

  # Shared NixOS/Home Manager fixtures bound once so repeated cases do not
  # re-evaluate identical configurations (#738, #747).
  defaultNamedMachine = configNamed "testbox" { };
  commandNotFoundOff = configWith { commandNotFound = false; };
  languageServerOff = configWith { languageServer = false; };
  nixarchyOffMachine = configWith { enable = false; };
  aliceFlakeMachine = configWith { flake = "/home/alice/cfg"; };
  mcpOffHome = homeOn { mcp = false; } { };
  dictationOnHome = homeOn { dictation.enable = true; } { };
  everyEditorHome = homeOn everyEditor { };
  aiMirrorMcpOs = configNamed "testbox" {
    aiMirror.mcp = true;
    localAi = {
      enable = true;
      allowCpu = true;
    };
  };

  # The three default fixtures, bound once each. Nix does not memoise a
  # function call, so every `(configWith { })` written out below was another
  # evaluation of the same machine -- 50 of them across this file (#738). One
  # configuration is about 1.7 GB (#747); the 10.6 GB this comment used to
  # quote was the whole check, which is why it now runs as shards (#1463).
  #
  # They stay three. `homeOn` supplies a named NixOS configuration and
  # `homeWith` has no osConfig at all; collapsing them would delete the Mode A
  # distinction this file exists to assert.
  defaultMachine = configWith { };
  fileManagerMachine = configBeside {
    imports = [ (import ./coexistence/fixtures.nix).file-manager-own ];
    home-manager.users.someone = {
      imports = [ inputs.self.homeManagerModules.nixarchy ];
      programs.nixarchy.enable = true;
    };
  };
  agyDefault = configWith { defaultAgent = "agy"; };
  geminiDefault = configWith { defaultAgent = "gemini"; };
  agyDisabled = configWith {
    enable = false;
    defaultAgent = "agy";
  };
  geminiDisabled = configWith {
    enable = false;
    defaultAgent = "gemini";
  };
  modeAKeyboard = configBeside { services.xserver.xkb.layout = "de"; };
  unitLinkNormalHome = "/srv/nixarchy unit's home";
  unitLinkSystemHome = "/srv/nixarchy-system-probe";
  unitLinkMachine = configBeside {
    users.users.unitprobe = {
      isNormalUser = true;
      home = unitLinkNormalHome;
    };
    users.users.systemprobe = {
      isSystemUser = true;
      uid = 899;
      group = "users";
      home = unitLinkSystemHome;
    };
  };
  unitLinkActivation = unitLinkMachine.system.activationScripts.nixarchyRemoveOldUserUnitLinks;
  omathemeMachine = configNamed "omatheme" { user = "someone"; };
  defaultHome = homeWith { };
  defaultHomeOn = homeOn { } { };
  neovimOffHome = homeOn { } { programs.nixarchy.neovim = "off"; };
  # #888: the same machine with the nix-skills input turned off.
  skillsOffHome = homeOn { nixSkills = false; } { };
  # #1238: gliff excluded, so its manager panel has nothing to manage. Bound
  # once (#747).
  homeNoGliff = homeOn { preinstallsExclude = [ "gliff" ]; } { };

  # #766's default plugins, exercised with fixtures rather than the real four:
  # those arrive with their own inputs in later PRs, and a test that fetched
  # them would move with every pin. A plugin is only a valid manifest here.
  fixturePlugin =
    id:
    pkgs.runCommand "nixarchy-fixture-${id}" { } ''
      mkdir -p $out
      echo 'import QtQuick' > $out/Panel.qml
      echo '{"schemaVersion":1,"id":"${id}","name":"fixture","version":"0.0.0","kinds":["panel"],"entryPoints":{"panel":"Panel.qml"}}' > $out/manifest.json
    '';
  fixtureDefaults = extra: {
    imports = [ extra ];
    programs.nixarchy.defaultPluginSet = {
      fixture = {
        id = "nixarchy.fixture";
        src = fixturePlugin "nixarchy.fixture";
        # #770: a default's runtime tools ride with it, behind the same gate.
        packages = [ pkgs.hello ];
      };
      other = {
        id = "nixarchy.other";
        src = fixturePlugin "nixarchy.other";
      };
      # #946: a clone of a first-party plugin, like nixarchy-menu.
      clone = {
        id = "nixarchy.clone";
        src = pkgs.runCommand "nixarchy-fixture-clone" { } ''
          mkdir -p $out
          echo 'import QtQuick' > $out/Menu.qml
          echo '{"schemaVersion":1,"id":"nixarchy.clone","name":"fixture","version":"0.0.0","clonedFrom":"omarchy.menu","kinds":["menu"],"entryPoints":{"menu":"Menu.qml"}}' > $out/manifest.json
        '';
        placement = "";
      };
    };
  };
  hookText = h: h.xdg.configFile.${defaultHook}.text;
  # The hook's enable-once loop (`for id in <ids>; do`), the one line that
  # decides what gets turned on. The other `for id in` lines iterate arrays.
  todoLists =
    id: h:
    builtins.any (
      l:
      pkgs.lib.hasPrefix "for id in " (pkgs.lib.trim l)
      && !(pkgs.lib.hasInfix "[@]" l)
      && pkgs.lib.elem id (pkgs.lib.splitString " " l)
    ) (pkgs.lib.splitString "\n" (hookText h));
  menuNixarchyHome = homeOn { menu.default = "nixarchy"; } { };
  # The switch rows follow the home user's defaultPlugins.menu.
  menuRowsWith =
    hm:
    configBeside {
      programs.nixarchy.user = "someone";
      home-manager.users.someone = {
        imports = [ inputs.self.homeManagerModules.nixarchy ];
        programs.nixarchy = {
          enable = true;
        }
        // hm;
      };
    };
  menuRowsOn = menuRowsWith { };
  menuRowsOff = menuRowsWith { defaultPlugins.menu = false; };
  # The real nixarchy-menu entry declined (#1052).
  menuOffHome = homeOn { } { programs.nixarchy.defaultPlugins.menu = false; };
  defaultHook = "omarchy/hooks/post-boot.d/default-plugins";
  installsFixture = h: h.programs.nixarchy.plugins ? "nixarchy.fixture";
  hookLists =
    id: h:
    h.xdg.configFile ? ${defaultHook} && pkgs.lib.hasInfix id h.xdg.configFile.${defaultHook}.text;
  fixtureHome = homeOn { fileManager.chooserPortal = "fixture"; } (fixtureDefaults { });
  # Bound once each: every homeOn is a NixOS evaluation (#747).
  fixtureStandalone = homeWith (fixtureDefaults { });
  fixtureNixarchyOff = homeOn {
    enable = false;
    fileManager.chooserPortal = "fixture";
  } (fixtureDefaults { });
  # Every real default opted out: the home with nothing resolved.
  noDefaultsHome = homeOn { } {
    programs.nixarchy.defaultPlugins = {
      pkg = false;
      gitlab = false;
      github = false;
      herdr = false;
      microvm = false;
      distrobox = false;
      devenv = false;
      ai-mirror = false;
      rebuild = false;
      plugin-browser = false;
      flatsnap = false;
      omatheme = false;
      menu = false;
      hyprforge = false;
      gliff-manager = false;
    };
  };
  # Bound once for the same reason (#747): the #773 cases share it.
  # It also stands in for a user running ai-mirror's own module: a stub option
  # is enough, since the default reads only `programs.ai-mirror.enable`.
  # localAi on, so pi is installed, but held at 0.87.1, which does not read
  # ~/.pi/agent/mcp.json (#1177), so this machine's three writers are
  # Claude, Codex and opencode -- pi's MCP writer is asserted on its own, on
  # `piMcpReferenceHome` below, the same machine. A second `homeOn` call with identical settings would be
  # a second full evaluation of the same machine, which is exactly the
  # duplication #747's comment above `defaultMachine` warns against.
  aiMirrorMcpHome = homeOnOs aiMirrorMcpOs (pkgsWithPiVersion "0.87.1") {
    imports = [
      { options.programs.ai-mirror.enable = pkgs.lib.mkEnableOption "stub"; }
    ];
    programs.ai-mirror.enable = true;
  };
  # #1153: the off state. owe.enable only reads osConfig, so the home side
  # needs no hmSettings of its own.
  oweOffHome = homeOn { owe.enable = false; } { };
  hasGh = h: builtins.any (p: (p.pname or "") == "gh") h.home.packages;
  hasHello = h: builtins.any (p: (p.pname or "") == "hello") h.home.packages;

  # A home evaluated as if it were on a nixarchy MACHINE, which `homeWith`
  # above deliberately is not.
  #
  # Everything #623 and #630 add to modules/home.nix is read across from
  # `osConfig` -- the MCP declaration, the language server settings, and which
  # editors from the Install menu are selected -- so under `homeWith`, where
  # osConfig is null, every one of them is correctly inert and a check built
  # on it would assert nothing. This passes a real NixOS configuration in
  # through extraSpecialArgs, which is the same route home-manager takes when
  # it is used as a NixOS module.
  homeOnOs =
    osConfig: p: hmSettings:
    (inputs.home-manager.lib.homeManagerConfiguration {
      pkgs = p;
      extraSpecialArgs = {
        inherit osConfig;
      };
      modules = [
        inputs.self.homeManagerModules.nixarchy
        {
          # Reuse the caller's pkgs directly instead of letting home-manager's
          # misc/nixpkgs.nix re-import nixpkgs from pkgs.path on every fixture.
          _module.args.pkgs = pkgs.lib.mkForce p;
          home = {
            username = "someone";
            homeDirectory = "/home/someone";
            stateVersion = "25.05";
          };
          programs.nixarchy.enable = true;
        }
        hmSettings
      ];
    }).config;

  homeOn =
    osSettings: hmSettings:
    homeOnOs (
      if osSettings == { } then defaultNamedMachine else configNamed "testbox" osSettings
    ) pkgs hmSettings;

  # #1177: pi reads ~/.pi/agent/mcp.json from 0.99.2; 0.87.1 does not.
  # Because homeOnOs overrides `_module.args.pkgs` directly, a shallow override
  # on `pkgs` reaches `modules/home.nix` without re-importing nixpkgs.
  # Both sides of the gate pin pi's version here, never nixpkgs': #1188 moved
  # nixpkgs' pi from 0.87.1 to 0.99.2 and flipped a reference that read the pin.
  pkgsWithPiVersion =
    version:
    pkgs
    // {
      pi-coding-agent = pkgs.pi-coding-agent // {
        inherit version;
      };
    };

  # The reference machine for #1177's gate: localAi on, pi among its default
  # agents, with pi held at 0.87.1 (no mcp.json reader). Shares aiMirrorMcpOs
  # with aiMirrorMcpHome and piMcpNewPiHome so the NixOS side evaluates once.
  piMcpReferenceHome = homeOnOs aiMirrorMcpOs (pkgsWithPiVersion "0.87.1") { };
  # Same machine, pi at 0.99.2, the first version that
  # documents ~/.pi/agent/mcp.json.
  piMcpNewPiHome = homeOnOs aiMirrorMcpOs (pkgsWithPiVersion "0.99.2") { };

  # configWith, with a hostname. The nixd option expressions name
  # `nixosConfigurations.<host>`, and every machine configWith builds has an
  # EMPTY networking.hostName -- so a check written against configWith alone
  # would exercise only the branch where those expressions are left out, and
  # would pass with the branch that writes them completely broken.
  configNamed =
    hostName: settings:
    (inputs.nixpkgs.lib.nixosSystem {
      inherit system;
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
          networking.hostName = hostName;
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

  # The four editors the Install menu offers that take a language server
  # configuration file. Named once: the "on" and "off" halves have to ask
  # about the same machine or the pair proves nothing.
  everyEditor = {
    apps = {
      vscode.enable = true;
      cursor.enable = true;
      zed.enable = true;
      helix.enable = true;
    };
  };

  nixdActivationNames = [
    "nixarchyNixdVscode"
    "nixarchyNixdCursor"
    "nixarchyNixdZed"
    "nixarchyNixdHelix"
  ];

  # pi is deliberately not here: on `aiMirrorMcpHome`'s machine (pi 0.87.1)
  # its writer never fires (#1177), so including it would make the `on`
  # assertion below false on the very fixture meant to prove it true.
  # nixarchyAiMirrorMcpPi is asserted on its own, in piMcpGate.
  aiMirrorActivationNames = [
    "nixarchyAiMirrorMcpClaude"
    "nixarchyAiMirrorMcpCodex"
    "nixarchyAiMirrorMcpOpencode"
  ];
  hasAiMirrorPackage = home: builtins.any (p: (p.pname or "") == "ai-mirror") home.home.packages;
  hasOwePackage = home: builtins.any (p: (p.pname or "") == "owe") home.home.packages;
  forcesA11y =
    home:
    home.home.sessionVariables ? GTK_MODULES
    || home.home.sessionVariables ? QT_LINUX_ACCESSIBILITY_ALWAYS_ON;
  vmClients = [
    "Claude"
    "Codex"
    "Opencode"
    "Pi"
  ];
  vmWrites =
    home: client: !(pkgs.lib.hasInfix " remove " home.home.activation."nixarchyVmMcp${client}".data);
  vmScripts =
    home:
    pkgs.writeText "vm-mcp-writers.sh" (
      pkgs.lib.concatMapStringsSep "\n" (
        client: home.home.activation."nixarchyVmMcp${client}".data
      ) vmClients
    );
  mcpActivationNames = [
    "nixarchyMcpClaude"
    "nixarchyMcpCodex"
    "nixarchyMcpOpencode"
  ];

  # Every activation script this home would run, as one string. The "off"
  # half of a pair asks whether the name appears ANYWHERE, not whether one
  # named block is missing -- a block renamed rather than removed would pass
  # the narrower question with the feature fully present.
  activationText =
    home: pkgs.lib.concatStringsSep "\n" (map (a: a.data) (builtins.attrValues home.home.activation));

  hasAll = home: names: builtins.all (n: home.home.activation ? ${n}) names;
  hasAny = home: names: builtins.any (n: home.home.activation ? ${n}) names;

  # Whether a package with this name is in the machine's profile.
  #
  # By NAME rather than by `pathExists "${p}/bin/<command>"`, which is the
  # obvious way to ask and is a trap here: coercing a derivation to a path
  # makes pathExists answer about a store path that has not been built, so the
  # honest-looking version reports false for both halves of every pair and the
  # case passes while proving nothing. The names are the wrappers'
  # (`comma-with-db`, `nix-index-with-full-db`), and being wrapper names is
  # itself part of what is asserted: plain pkgs.comma reads an index that is
  # not on the machine and answers nothing, which is the failure #628 is about.
  hasPackageNamed =
    cfg: name: builtins.any (p: pkgs.lib.hasPrefix name (p.name or "")) cfg.environment.systemPackages;

  # By pname, exactly, for the one name a prefix would over-match: "sops"
  # is also the prefix of sops-nix's own sops-install-secrets.
  omarchyAppPnames = [
    "omawrite"
    "omacalc"
    "omacut"
    "aether"
    "hype"
    "monologue"
    "cards"
    "checkmate"
    "signed"
  ];

  hasPname = cfg: name: builtins.any (p: (p.pname or "") == name) cfg.environment.systemPackages;

  # homeOn, for a machine where some other module has an opinion -- here a
  # declared secret, which programs.nixarchy cannot express and which the
  # sops-gated Neovim spec (#658) has to see through osConfig.
  homeBeside =
    extra: hmSettings:
    (inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = {
        osConfig = configBeside extra;
      };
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
        hmSettings
      ];
    }).config;

  # ---- #656-#659: Neovim that knows it is on NixOS ----------------------
  #
  # The four Install-menu agents the AI specs follow, in the order the "off"
  # half of each case picks its neighbour from: the failure that matters is a
  # spec for an agent the user did not select, so "off" is a machine that
  # selected a DIFFERENT one rather than none at all.
  aiApps = [
    "claude-code"
    "codex"
    "gemini-cli"
    "opencode"
  ];
  aiNeighbour =
    app:
    let
      i = pkgs.lib.lists.findFirstIndex (a: a == app) 0 aiApps;
    in
    builtins.elemAt aiApps (pkgs.lib.mod (i + 1) (builtins.length aiApps));
  aiHomeWith = app: homeOn { apps.${app}.enable = true; } { };
  aiCase = app: {
    on = (aiHomeWith app).home.activation ? "nixarchyNeovimAi-${app}";
    off = (aiHomeWith (aiNeighbour app)).home.activation ? "nixarchyNeovimAi-${app}";
  };
  # #2182: retire on a nixarchy home with Superwhisper off, ahead of writeBoundary; none
  # with it on, on standalone Home Manager (osConfig null), or with nixarchy off (Mode A).
  superwhisperOffCase = {
    on =
      defaultHomeOn.home.activation ? nixarchySuperwhisperRetire
      && builtins.elem "writeBoundary" defaultHomeOn.home.activation.nixarchySuperwhisperRetire.before;
    off =
      (homeOn { apps.superwhisper.enable = true; } { }).home.activation ? nixarchySuperwhisperRetire
      || defaultHome.home.activation ? nixarchySuperwhisperRetire
      || fixtureNixarchyOff.home.activation ? nixarchySuperwhisperRetire;
  };
  t3CodeThemeCase = {
    on = (homeOn { apps.t3-code.enable = true; } { }).home.activation ? "nixarchyT3CodeTheme";
    off = defaultHomeOn.home.activation ? "nixarchyT3CodeTheme";
  };

  # The local model with pi as one of its agents, and without: the spec rides
  # on pi being pointed at the model, not on the model merely running.
  localHome =
    agents:
    homeOn {
      localAi = {
        enable = true;
        allowCpu = true;
      }
      // agents;
    } { };

  # One home with every spec present, so the runCommand can read each file
  # the way the nixd cases above read the editor settings.
  neovimHome = homeBeside {
    programs.nixarchy = {
      apps = pkgs.lib.genAttrs aiApps (_: {
        enable = true;
      });
      localAi = {
        enable = true;
        allowCpu = true;
      };
    };
    sops = sopsDecl;
  } { };
  neovimSpecNames = builtins.filter (n: pkgs.lib.hasPrefix "nixarchyNeovim" n) (
    builtins.attrNames neovimHome.home.activation
  );

  # nixi's overlay plugin, linked as one directory since nixi 0.10 (#709); the
  # bar button is a second plugin beside it. Named once: the "on" and "off"
  # halves have to ask about the same path or the pair proves nothing.
  nixiPluginDir = "omarchy/plugins/io.github.olafkfreund.nixi";

  # The machine that said no. A plain definition, so it beats the mkDefault in
  # modules/home.nix without mkForce -- which is itself part of what is being
  # asserted: an ordinary user writing an ordinary `false` must win.
  nixiOff = homeWith { services.nixi.enable = false; };

  # Everything the guide leaves in a home. The weekly manual timer, the
  # grounding knowledge, the overlay plugin, the activation step that turns the
  # card on, and the package itself -- five different mechanisms, so a gate that
  # came loose on any one of them shows up rather than hiding behind the other
  # four. nixi 0.10 has no server, unit or port any more (#709).
  nixiTracesIn = cfg: [
    (cfg.systemd.user.timers ? nixi-manual)
    (cfg.xdg.configFile ? "nixi/KNOWLEDGE.md")
    (cfg.xdg.configFile ? ${nixiPluginDir})
    (cfg.home.activation ? nixiEnableCard)
    (builtins.any (p: (p.pname or "") == "nixi") cfg.home.packages)
  ];

  sessionNames =
    cfg: map (p: p.passthru.providedSessions or [ ]) cfg.services.displayManager.sessionPackages;

  hasOmarchySession = cfg: builtins.elem "omarchy" (pkgs.lib.flatten (sessionNames cfg));

  # ---- the escape hatches for prebuilt binaries (#566) ----------------
  #
  # nix-ld's library set, envfs and AppImage support all ride on
  # programs.nixarchy.enable rather than on options of their own, so their
  # "off" state is the Mode A machine: the module imported, nothing enabled.
  # That machine must carry none of them -- no FUSE mount over /usr/bin, no
  # binfmt handler, no loader library set -- because every one of them is a
  # system-wide behaviour change on a configuration somebody already runs.
  loaderOff =
    (inputs.nixpkgs.lib.nixosSystem {
      inherit system;
      modules = [
        inputs.self.nixosModules.nixarchy
        {
          boot.loader.grub.device = "/dev/sda";
          fileSystems."/" = {
            device = "/dev/sda1";
            fsType = "ext4";
          };
          system.stateVersion = "25.05";
        }
      ];
    }).config;

  # For bash, zsh and fish each: whether the startup text names the machine's own
  # tree once, and `ok` holds for the text before and after that line. A list,
  # because "not all three" would hide a leak into one.
  shellTreeIn =
    extra: ok:
    let
      machine = configBeside {
        imports = [ extra ];
        programs.zsh.enable = true;
        programs.fish.enable = true;
      };
      plain = builtins.unsafeDiscardStringContext;
      tree = plain "${machine.programs.nixarchy.tree}";
      holds =
        shell: line:
        let
          parts = pkgs.lib.splitString line (plain machine.programs.${shell}.interactiveShellInit);
        in
        builtins.length parts == 2 && ok shell (builtins.head parts) (pkgs.lib.last parts);
    in
    [
      (holds "bash" "export OMARCHY_PATH=${tree} ;;")
      (holds "zsh" "export OMARCHY_PATH=${tree} ;;")
      (holds "fish" "set -gx OMARCHY_PATH ${tree}\n")
    ];
  shellTreeFirst =
    shell: before: after:
    let
      rc = "/share/omarchy/default/${shell}/rc\n";
    in
    !pkgs.lib.hasInfix rc before && pkgs.lib.hasInfix rc after;

  # loaderOff's twin with the module not imported at all. Mode A's promise is
  # that the two are the same system, and only a drvPath says so for all of it.
  notImported =
    (inputs.nixpkgs.lib.nixosSystem {
      inherit system;
      modules = [
        {
          boot.loader.grub.device = "/dev/sda";
          fileSystems."/" = {
            device = "/dev/sda1";
            fsType = "ext4";
          };
          system.stateVersion = "25.05";
        }
      ];
    }).config;

  # By name rather than builtins.elem on the derivation: the nixosSystem
  # under test instantiates its own pkgs, and outPath equality across two
  # instantiations is a coincidence, not a property.
  hasNixLdLib = cfg: name: builtins.any (p: pkgs.lib.getName p == name) cfg.programs.nix-ld.libraries;

  # Upstream's /etc overlay, the three rows data/etc-overlay.nix classes
  # `installed` (#649). modules/nixos.nix reads that class and declares each
  # through environment.etc, so the module cannot be out of step with the
  # manifest -- which is exactly why the three are named HERE rather than
  # read from it: a check that reads the same list the module reads would
  # pass with the class removed from all three, and with the genAttrs gone.
  # `on` is a machine that asked for the desktop; `off` is Mode A, the module
  # imported and nothing enabled, which must gain no file in /etc at all.
  etcInstalled =
    path:
    let
      declared = cfg: cfg.environment.etc ? ${path};
    in
    {
      on = declared adopter.config;
      off = declared loaderOff;
    };

  # The same two machines, for the overlay rows carried as NixOS options: `on`
  # is the upstream value on the desktop machine, `off` is anything else on
  # Mode A.
  etcNative = read: want: {
    on = read adopter.config == want;
    off = read loaderOff == want;
  };

  # Each case is (what it should look like on, what it should look like off).
  # #2467: each agent alone, Codex without a folder, and lingering left as NixOS
  # has it. Off is the machine that names a user and nothing else.
  agentRemoteCase =
    agent: other: settings:
    let
      on = configWith {
        user = "someone";
        services.agent-remote.${agent} = {
          enable = true;
        }
        // settings;
      };
      off = configWith { user = "someone"; };
      has = c: name: c.systemd.services ? "nixarchy-agent-${name}";
    in
    {
      on =
        has on agent
        && !(has on other)
        && on.systemd.services."nixarchy-agent-${agent}".serviceConfig.User == "someone"
        && on.users.users.someone.linger == null
        && builtins.filter (a: !a.assertion) on.assertions == [ ];
      off =
        has off agent
        ||
          off.system.build.toplevel.drvPath != (configWith {
            user = "someone";
            services.agent-remote.${agent}.enable = false;
          }).system.build.toplevel.drvPath;
    };

  casesA = {
    # #2468: each folder Omarchy's voice code reads, and Hex's program and unit, only when chosen.
    offlineVoice =
      let
        chosen = configWith { apps.offline-voice.enable = true; };
        folders = [
          "/lib/omarchy-speech"
          "/lib/omarchy-voice"
          "/share/omarchy-speech"
          "/share/omarchy-voice"
        ];
        linked = cfg: builtins.filter (f: builtins.elem f cfg.environment.pathsToLink) folders;
        speech =
          cfg:
          builtins.filter (hasPackageNamed cfg) [
            "offline-voice"
            "omarchy-dictation"
            "hex-dictation"
          ];
      in
      {
        # A pin without the voice code installs nothing for it.
        on =
          if chosen.programs.nixarchy.package.hasOfflineVoice then
            linked chosen == folders && speech chosen == [ "offline-voice" ]
          else
            linked chosen == [ ] && speech chosen == [ ];
        off = linked defaultMachine != [ ] || speech defaultMachine != [ ];
      };
    hexUnit =
      let
        chosen = configWith { apps.hex.enable = true; };
        unit = chosen.systemd.user.services.hex;
      in
      {
        on =
          hasPackageNamed chosen "hex-dictation"
          && unit.serviceConfig.ExecStart == "${chosen.programs.nixarchy.apps.hex.package}/bin/hex service"
          && unit.wantedBy == [ "graphical-session.target" ]
          && unit.unitConfig.ConditionPathExists == "%D/hex/session.env"
          && unit.serviceConfig.EnvironmentFile == "-%D/hex/session.env";
        off = defaultMachine.systemd.user.services ? hex;
      };
    agentRemoteClaude = agentRemoteCase "claude" "codex" { directory = "/home/someone/Work"; };
    agentRemoteCodex = agentRemoteCase "codex" "claude" { };
    fileManagerDesktop = {
      on = fileManagerMachine.xdg.mime.defaultApplications."inode/directory" == "standin-fm.desktop";
      off = defaultMachine.xdg.mime.defaultApplications."inode/directory" != "folio.desktop";
    };
    fileManagerCommand =
      let
        names = [
          "omarchy-launch-files"
          "omarchy-launch-files-cwd"
        ];
        systemLaunchers =
          cfg: builtins.filter (p: builtins.elem (p.name or "") names) cfg.environment.systemPackages;
      in
      {
        on =
          builtins.attrNames fileManagerMachine.programs.nixarchy.fileManagerLaunchers == names
          && map (p: p.name) (systemLaunchers fileManagerMachine) == names;
        off =
          defaultMachine.programs.nixarchy.fileManagerLaunchers != { }
          || systemLaunchers defaultMachine != [ ];
      };
    fileManagerService = {
      on = hasPackageNamed fileManagerMachine "nixarchy-file-manager-service";
      off = hasPackageNamed defaultMachine "nixarchy-file-manager-service";
    };
    fileManagerChooserPortal =
      let
        callsChooser =
          home: value:
          let
            inherit (pkgs) lib;
            seed = home.home.activation.nixarchySeed.data;
            lines = lib.concatMapStringsSep "\n" lib.trim (lib.splitString "\n" seed);
            state = lib.escapeShellArg "${home.home.homeDirectory}/.local/state/nixarchy/file-chooser";
          in
          lib.hasInfix "file-chooser.sh \\\n" lines
          && lib.hasInfix "${state} \\\n${lib.escapeShellArg value}\n" lines;
      in
      {
        on = callsChooser fileManagerMachine.home-manager.users.someone "gtk";
        off = !callsChooser defaultHomeOn "";
      };
    fileManagerServiceNullRefusal =
      let
        message = "programs.nixarchy.fileManager.service may be null only when the selected Omarchy package has no file manager.";
      in
      {
        on = builtins.elem message (
          failedAssertions (configWith {
            fileManager.service = null;
          })
        );
        off = builtins.elem message (failedAssertions defaultMachine);
      };

    # #701: an installed machine keeps its flake inputs' sources in its closure,
    # or min-free's collection deletes them and an offline machine cannot
    # evaluate itself. The vm configuration imports installer/host.nix, so it is
    # the installed host; Mode A never imports host.nix and must gain nothing.
    # checks.install proves the property (collect, then evaluate offline); this
    # is the half that runs anywhere.
    flakeInputsRooted =
      let
        rooted = cfg: map toString cfg.system.extraDependencies;
        vmDeps = rooted inputs.self.nixosConfigurations.vm.config;
      in
      {
        on =
          builtins.elem (toString inputs.nixpkgs.outPath) vmDeps
          && builtins.elem (toString inputs.self.outPath) vmDeps;
        off =
          builtins.elem (toString inputs.nixpkgs.outPath) (rooted loaderOff)
          || builtins.elem (toString inputs.self.outPath) (rooted loaderOff);
      };

    # #2158: the image's first boot owns tty1 and holds the login screen until
    # the account exists. An ordinary desktop and Mode A gain neither.
    firstboot =
      let
        settings = {
          displayManager = true;
          user = "someone";
        };
        on = configWith (settings // { firstboot.enable = true; });
        desktop = configWith settings;
        unit = c: c.systemd.services.nixarchy-firstboot or null;
        gate =
          c:
          let
            dm = if c.services.greetd.enable then "greetd" else "display-manager";
          in
          (c.systemd.services.${dm} or { }).unitConfig.ConditionPathExists or null;
      in
      {
        on =
          (unit on).unitConfig.ConditionPathExists == "!/var/lib/nixarchy/provisioned"
          && (unit on).serviceConfig.TTYPath == "/dev/tty1"
          && builtins.elem "getty@tty1.service" (unit on).conflicts
          && gate on == "/var/lib/nixarchy/provisioned";
        off = unit desktop != null || unit loaderOff != null || gate desktop != null;
      };

    # ---- #628: command-not-found that answers, and comma ----------------
    #
    # Every pair here is "a default machine has it / a machine that said
    # commandNotFound = false does not". The off half is the one nothing else
    # exercises, and it is also the half that matters to somebody who already
    # runs nix-index their own way.
    commandNotFoundComma = {
      on = hasPackageNamed defaultMachine "comma-with-db";
      off = hasPackageNamed commandNotFoundOff "comma-with-db";
    };

    # The PREBUILT database, which is the whole reason this is an input rather
    # than pkgs.nix-index. A machine carrying nix-index without it has a tool
    # that answers nothing until somebody spends an afternoon indexing.
    commandNotFoundDatabase = {
      on = hasPackageNamed defaultMachine "nix-index-with-full-db";
      off = hasPackageNamed commandNotFoundOff "nix-index-with-full-db";
    };

    # The handler reachable by name, which is what lets the runCommand below
    # actually RUN it rather than grep for it.
    commandNotFoundHandler = {
      on = hasPackageNamed defaultMachine "nixarchy-command-not-found";
      off = hasPackageNamed commandNotFoundOff "nixarchy-command-not-found";
    };

    # And the hook, per shell, because the three names differ and getting one
    # wrong defines a function nothing ever calls -- silently.
    #
    # The parenthesis is not decoration. Written as a bare
    # `hasInfix "command_not_found_handle"`, this case PASSED with bash's hook
    # renamed to zsh's -- `command_not_found_handler` contains
    # `command_not_found_handle`, so the probe could not vary with the bug it
    # existed to catch. Found by breaking it and watching it stay green, which
    # is the only way that shape is ever found (AGENTS.md §1).
    commandNotFoundBashHook = {
      on = pkgs.lib.hasInfix "command_not_found_handle()" defaultMachine.programs.bash.interactiveShellInit;
      off = pkgs.lib.hasInfix "command_not_found_handle()" commandNotFoundOff.programs.bash.interactiveShellInit;
    };

    commandNotFoundZshHook = {
      on =
        pkgs.lib.hasInfix "command_not_found_handler()"
          (configBeside {
            programs.zsh.enable = true;
          }).programs.zsh.interactiveShellInit;
      off = pkgs.lib.hasInfix "command_not_found_handler()" commandNotFoundOff.programs.zsh.interactiveShellInit;
    };

    commandNotFoundFishHook = {
      on =
        pkgs.lib.hasInfix "function fish_command_not_found"
          (configBeside {
            programs.fish.enable = true;
          }).programs.fish.interactiveShellInit;
      off = pkgs.lib.hasInfix "function fish_command_not_found" commandNotFoundOff.programs.fish.interactiveShellInit;
    };

    # Mode A -- `loaderOff`, the machine that imported nixosModules.nixarchy and enabled nothing,
    # and must therefore have none of this -- no handler replacing their
    # shell's, no second nix-index, and no opinion about
    # programs.command-not-found.
    commandNotFoundLeavesAdopterAlone = {
      on = hasPackageNamed defaultMachine "comma-with-db";
      off = hasPackageNamed loaderOff "comma-with-db";
    };

    # A new shell moves itself onto this machine's tree, whatever integration
    # is on; a machine that only imported the module gets none of it (#2379).
    shellTreeInEveryShell = {
      on = builtins.all pkgs.lib.id (
        shellTreeIn
          {
            programs.nixarchy = {
              bashIntegration = false;
              shellIntegration = false;
            };
          }
          (
            _: _: _:
            true
          )
      );
      off = builtins.any pkgs.lib.id (
        shellTreeIn { programs.nixarchy.enable = pkgs.lib.mkForce false; } (
          _: _: _:
          true
        )
      );
    };

    # Before the rc, which reads OMARCHY_PATH; with no rc there is no order.
    shellTreeBeforeTheRc = {
      on = builtins.all pkgs.lib.id (shellTreeIn { } shellTreeFirst);
      off = builtins.any pkgs.lib.id (
        shellTreeIn {
          programs.nixarchy = {
            bashIntegration = false;
            shellIntegration = false;
          };
        } shellTreeFirst
      );
    };

    # nixarchy-apply needs flakes. A user adding one feature of their own must
    # get theirs AND flakes -- under mkDefault the list was replaced outright.
    # programs.nixarchy.flake reaches the session commands that fall back to
    # /etc/nixos (modules/nixos.nix exports it), and the auto-update service,
    # which is not in a session, rebuilds the same directory.
    flakeReachesCommands = {
      on = aliceFlakeMachine.environment.sessionVariables.NIXARCHY_FLAKE or null == "/home/alice/cfg";
      off = loaderOff.environment.sessionVariables ? NIXARCHY_FLAKE;
    };
    autoUpdateFollowsFlake = {
      on = aliceFlakeMachine.programs.nixarchy.autoUpdate.flake == "/home/alice/cfg";
      off = defaultMachine.programs.nixarchy.autoUpdate.flake == "/home/alice/cfg";
    };

    flakesSurviveUserFeature = {
      on = builtins.elem "flakes" (
        (configBeside { nix.settings.experimental-features = [ "ca-derivations" ]; })
        .nix.settings.experimental-features or [ ]
      );
      off = builtins.elem "flakes" (loaderOff.nix.settings.experimental-features or [ ]);
    };

  };

  casesB = {
    vmMcpGates = {
      on = builtins.all (vmWrites piMcpNewPiHome) vmClients;
      off =
        builtins.any (home: builtins.any (vmWrites home) vmClients) [
          defaultHome
          fixtureNixarchyOff
          mcpOffHome
        ]
        || vmWrites piMcpReferenceHome "Pi"
        || vmWrites defaultHomeOn "Pi";
    };
    # ---- #623: the NixOS MCP server, in the agents that have one ---------
    #
    # All three in one case, because "off" has to be all of them and a
    # per-agent case would let one survivor hide behind two passes.
    mcpServers = {
      on = hasAll defaultHomeOn mcpActivationNames;
      off = hasAny mcpOffHome mcpActivationNames;
    };

    # And that a generated config is what gets merged in, rather than a
    # literal this file would have had to keep in step by hand. The store path
    # is in the activation script, so its name is readable without building
    # anything; what is IN it is asserted in the runCommand below, which
    # greps the file itself.
    mcpWiresGeneratedConfig = {
      on = pkgs.lib.hasInfix "nixarchy-mcp-claude.json" (activationText defaultHomeOn);
      off = pkgs.lib.hasInfix "nixarchy-mcp-claude.json" (activationText mcpOffHome);
    };

    # #2514: Codex's entry follows the store path, for the two servers written
    # by store path and no other appendToml caller.
    codexMcpRefreshed =
      let
        calls =
          args: home: name:
          builtins.match ".*/bin/nixarchy-codex-mcp-refresh \"[$]conf\" ${args}\n.*"
            home.home.activation.${name}.data != null;
      in
      {
        on =
          calls "mcp_servers[.]nixos [^ ]+ mcp-nixarchy mcp-nixos" defaultHomeOn "nixarchyMcpCodex"
          && calls "mcp_servers[.]ai-mirror [^ ]+ ai-mirror" aiMirrorMcpHome "nixarchyAiMirrorMcpCodex";
        off =
          calls "[^\n]*" piMcpNewPiHome "nixarchyVmMcpCodex"
          || calls "[^\n]*" everyEditorHome "nixarchyNixdHelix";
      };

    # A standalone home-manager user is the other off state, and it is not the
    # same one: there is no NixOS module to have set `mcp` either way, so the
    # blocks must be inert rather than disabled. That is the shape that breaks
    # when somebody replaces an `or false` with a bare attribute access.
    mcpInertWithoutOsConfig = {
      on = hasAny defaultHomeOn mcpActivationNames;
      off = hasAny defaultHome mcpActivationNames;
    };

    # #1177: pi's two MCP files are written only where pi is installed AND the
    # installed pi is new enough to read them. `mcp` is on for everyone and
    # mergeJson creates the file it merges into, so an ungated writer would
    # put ~/.pi/agent/mcp.json on every machine. `off` includes the reference
    # machine itself (localAi on, pi among its agents) with pi held at 0.87.1,
    # which does not read the file, so even that machine must write
    # nothing. `on` is the same machine with pi overridden to 0.99.2, by
    # evaluation only -- the deviation recorded in plan/2026-10-03-1177-pi-mcp.md.
    piMcpGate =
      let
        # localAi on, but pi not among its agents: the half of piOn that
        # `enable` alone does not reach. A regression to `piOn =
        # localAi.enable` passes every other case here and fails this one.
        withoutPi = homeOn {
          aiMirror.mcp = true;
          localAi = {
            enable = true;
            allowCpu = true;
            agents = [ "opencode" ];
          };
        } { };
        # And the `mcpEnabled &&` half of the NixOS server's gate, which no
        # other case reaches: nixarchyMcpPi is deliberately not in
        # mcpActivationNames, because the default home has no pi.
        mcpOffWithPi = homeOn {
          mcp = false;
          localAi = {
            enable = true;
            allowCpu = true;
          };
        } { };
        names = [
          "nixarchyMcpPi"
          "nixarchyAiMirrorMcpPi"
        ];
      in
      {
        # `piMcpNewPiHome`: pi overridden to the version that documents
        # ~/.pi/agent/mcp.json. Only this case may show the writers; a
        # regression to `piMcp = piOn` would make `piMcpReferenceHome` show
        # them too, and this test would not catch it, since both would read
        # "on" -- which is why `piMcpReferenceHome` is asserted below under
        # `off`, not dropped. A separate "localAi off" case is not needed:
        # with localAi off, piOn is already false regardless of version,
        # which is exactly what `defaultHomeOn` (localAi off by default)
        # already proves.
        on = hasAll piMcpNewPiHome names;
        off =
          hasAny piMcpReferenceHome names
          || hasAny defaultHomeOn names
          || vmWrites withoutPi "Pi"
          || vmWrites mcpOffWithPi "Pi"
          || hasAny withoutPi names
          || hasAny mcpOffWithPi [ "nixarchyMcpPi" ];
      };

    # The ai-mirror remover for pi's file, which the writer assertions above
    # never reach -- it is gated on `!piMcp`, the opposite sense. On
    # `piMcpReferenceHome` (pi 0.87.1, piMcp false) nixarchy's own entry from
    # a formerly-newer pi, or from a dropped `pi` in `agents`, must still be
    # removable: present. On `piMcpNewPiHome` (0.99.2) the writer itself is
    # running, and the remover must stand aside: absent.
    piMcpRemoveGate = {
      on = piMcpReferenceHome.home.activation ? nixarchyAiMirrorMcpPiRemove;
      off = piMcpNewPiHome.home.activation ? nixarchyAiMirrorMcpPiRemove;
    };

    # ---- #888: the Nix skills, and the switch that takes them away --------
    #
    # The store path is in the activation script, so both halves are readable
    # without building anything. `share/nix-skills` is the input tree's own
    # segment, which nothing of ours produces -- so this cannot be satisfied
    # by our own skills being linked.
    nixSkillsGuardsTheInput = {
      on = pkgs.lib.hasInfix "share/nix-skills" (activationText defaultHomeOn);
      off = pkgs.lib.hasInfix "share/nix-skills" (activationText skillsOffHome);
    };

    # Turning the input off must not turn OURS off with it. Without this the
    # pair above passes for a relink that stopped running altogether.
    nixSkillsOffLeavesOursAlone = {
      on = pkgs.lib.hasInfix "default/agents/skills" (activationText skillsOffHome);
      off = pkgs.lib.hasInfix "share/nix-skills" (activationText skillsOffHome);
    };

    # A standalone home-manager user has no NixOS module to have set it either
    # way, so `osConfig.programs.nixarchy.nixSkills or false` must read false
    # rather than throw. The shape that breaks when the `or false` goes.
    nixSkillsInertWithoutOsConfig = {
      on = pkgs.lib.hasInfix "share/nix-skills" (activationText defaultHomeOn);
      off = pkgs.lib.hasInfix "share/nix-skills" (activationText defaultHome);
    };

    # #1306: activation offers a restart into the tree it activated -- the
    # generated one on NixOS -- and offers none without a NixOS tree to reach.
    syncSessionOffersActivatedTree =
      let
        sync = home: home.home.activation.nixarchySyncSession.data;
      in
      {
        on = builtins.any (
          l: builtins.match ".*--current /nix/store/[a-z0-9]{32}-nixarchy-omarchy-tree( .*)?" l != null
        ) (pkgs.lib.splitString "\n" (sync defaultHomeOn));
        off = pkgs.lib.hasInfix "--current" (sync defaultHome);
      };

    # ---- #773: ai-mirror, on every machine, connected to no agent -------
    #
    # Off unless asked for, and independent of `mcp` above, which is on for
    # everyone: the default home has the NixOS server and not this one.
    aiMirrorMcp = {
      on = hasAll aiMirrorMcpHome aiMirrorActivationNames;
      off = hasAny defaultHomeOn aiMirrorActivationNames;
    };

    # The helpers only add, so off is a removal, not an absence. Present
    # exactly when the option is off -- running it while on would undo it.
    aiMirrorMcpRemovedWhenOff = {
      on = defaultHomeOn.home.activation ? nixarchyAiMirrorMcpRemove;
      off = aiMirrorMcpHome.home.activation ? nixarchyAiMirrorMcpRemove;
    };

    # The binary is on every nixarchy machine (the kill switch runs it), and
    # on none without nixarchy: a standalone home is Mode A's inert state.
    aiMirrorPackage = {
      on = hasAiMirrorPackage defaultHomeOn;
      off = hasAiMirrorPackage defaultHome;
    };

    # #1153: owed, the renderer and the owe CLI, only when the NixOS module
    # turned the option on. Mode A (defaultHome, no osConfig) is the other off.
    owePackage = {
      on = hasOwePackage defaultHomeOn;
      off = hasOwePackage oweOffHome;
    };

    # The user unit that plays video backgrounds and feeds the lock screen.
    oweService = {
      on = defaultHomeOn.systemd.user.services ? owed;
      off = oweOffHome.systemd.user.services ? owed;
    };

    # owed starts the way upstream's unit does (nixos_config#3147): the whole
    # command, so broken quoting fails here, plus KillMode = mixed.
    owedPrepareIntro =
      let
        svc = home: home.systemd.user.services.owed.Service or { };
        matches =
          home:
          builtins.match
            "/nix/store/[^ ]+/bin/bash -c 'exec /nix/store/[^ ]+/bin/owed --prepare-intro \"[$][(]/nix/store/[^ ]+/bin/omarchy-theme-bg-boot-intro --resolve-startup 2>/dev/null[)]\"'"
            (toString ((svc home).ExecStart or "")) != null
          && ((svc home).KillMode or "") == "mixed";
      in
      {
        on = matches defaultHomeOn;
        off = matches oweOffHome;
      };

    # Mode A, not just owe.enable = false: owe.enable defaults to true on its
    # own, so a home reading it without also reading osConfig's
    # programs.nixarchy.enable would turn owed on for a machine where
    # nixarchy's NixOS side never ran at all. fixtureNixarchyOff is exactly
    # that -- osConfig's programs.nixarchy.enable = false, this Home Manager
    # module still on -- and owe.enable's own default is untouched by it.
    oweServiceModeAInert = {
      on = defaultHomeOn.systemd.user.services ? owed;
      off = fixtureNixarchyOff.systemd.user.services ? owed;
    };

    # The theme-set hook that pokes owed to resync on a theme switch.
    oweHook = {
      on = defaultHomeOn.xdg.configFile ? "omarchy/hooks/theme-set.d/10-owe-sync";
      off = oweOffHome.xdg.configFile ? "omarchy/hooks/theme-set.d/10-owe-sync";
    };

    # The NixOS side: the lock screen's LockFeedSurface imports Owe.LockFeed
    # from this path.
    oweQmlPath = {
      on = defaultMachine.environment.sessionVariables ? QML_IMPORT_PATH;
      off = (configWith { owe.enable = false; }).environment.sessionVariables ? QML_IMPORT_PATH;
    };

    # The widget is a default plugin like the others, and turns off the same way.
    aiMirrorWidget = {
      on = defaultHomeOn.programs.nixarchy.plugins ? "olafkfreund.ai-mirror";
      off = noDefaultsHome.programs.nixarchy.plugins ? "olafkfreund.ai-mirror";
    };

    # A user running ai-mirror's own module keeps their plugin: ours steps
    # aside rather than fighting it over the same manifest id.
    aiMirrorWidgetStepsAside = {
      on = defaultHomeOn.programs.nixarchy.plugins ? "olafkfreund.ai-mirror";
      off = aiMirrorMcpHome.programs.nixarchy.plugins ? "olafkfreund.ai-mirror";
    };

    # Session-wide accessibility stays off: ai-mirror switches it on only
    # while control is granted. `off` is a home where the USER set it, which
    # proves the probe can see the variable -- and that theirs is kept.
    aiMirrorLeavesA11yAlone = {
      on = !(forcesA11y defaultHomeOn) && !(forcesA11y aiMirrorMcpHome);
      off =
        !(forcesA11y (homeWith {
          home.sessionVariables.GTK_MODULES = "gail:atk-bridge";
        }));
    };

    # ---- #630: nixd, in the editors the Install menu offers --------------
    nixdPackage = {
      on = hasPackageNamed defaultMachine "nixd";
      off = hasPackageNamed languageServerOff "nixd";
    };

    nixdEditors = {
      on = hasAll everyEditorHome nixdActivationNames;
      off = hasAny (homeOn (everyEditor // { languageServer = false; }) { }) nixdActivationNames;
    };

    # An editor that is not selected gets no configuration file. An orphan
    # settings.json in ~/.config/Cursor is indistinguishable, to whoever finds
    # it, from one they wrote themselves.
    nixdOnlyForSelectedEditors = {
      on = hasAny everyEditorHome nixdActivationNames;
      off = hasAny defaultHomeOn nixdActivationNames;
    };

    # The Neovim spec, which rides on the neovim option rather than on an app
    # row -- Neovim is a runtime dependency of the omarchy package and is
    # never "selected".
    nixdNeovim = {
      on = defaultHomeOn.home.activation ? nixarchyNixdNeovim;
      off = neovimOffHome.home.activation ? nixarchyNixdNeovim;
    };

    # The half that makes nixd worth shipping: it is told which flake and
    # which attribute. Both halves ask the same machine about the same string;
    # what differs is whether the machine has a hostname, which is the branch
    # modules/nixos.nix leaves those expressions out of. Without this pair the
    # empty-hostname branch is the only one every other check ever takes --
    # every nixosTest node has one -- so the branch that does the work would
    # be untested.
    nixdKnowsTheMachine = {
      on = pkgs.lib.hasInfix "nixosConfigurations.testbox.options" (
        builtins.toJSON defaultNamedMachine.programs.nixarchy.nixdSettings
      );
      off = pkgs.lib.hasInfix "nixosConfigurations..options" (
        builtins.toJSON defaultMachine.programs.nixarchy.nixdSettings
      );
    };

    nixdLeavesAdopterAlone = {
      on = hasPackageNamed defaultMachine "nixd";
      off = hasPackageNamed loaderOff "nixd";
    };

    # ---- #656-#659: Neovim that knows it is on NixOS ----------------------
    #
    # The formatter conform runs by bare name, on the same gate as nixd. That
    # it is the tool `nix fmt` runs is asserted in the runCommand below, by
    # running both.
    nixFormatterPackage = {
      on = hasPackageNamed defaultMachine "nixfmt";
      off = hasPackageNamed languageServerOff "nixfmt";
    };

    # What nvim-treesitter compiles the nix grammar with. Neither was on any
    # nixarchy machine before this, so `ensure_installed` failed for EVERY
    # language, silently, with a notification nobody reads.
    nixTreesitterToolchain = {
      on = hasPackageNamed defaultMachine "tree-sitter" && hasPackageNamed defaultMachine "gcc-wrapper";
      off =
        hasPackageNamed languageServerOff "tree-sitter" || hasPackageNamed languageServerOff "gcc-wrapper";
    };

    nixNeovimSpec = {
      on = defaultHomeOn.home.activation ? nixarchyNeovimNix;
      off = neovimOffHome.home.activation ? nixarchyNeovimNix;
    };
    nixNeovimSpecFollowsLanguageServer = {
      on = defaultHomeOn.home.activation ? nixarchyNeovimNix;
      off = (homeOn { languageServer = false; } { }).home.activation ? nixarchyNeovimNix;
    };

    # #658: gated on a declared secret, not on the editor. `off` is the
    # default machine, which declares none -- the same machine the `sops`
    # case below asserts sops-nix is inert on.
    # #660: :DevenvShell, for the half devenv's shell hook cannot reach.
    # Gated on the devenv SERVICE, not the editor -- a machine that never
    # turned devenv on has no project environment for this to enter, and the
    # off state is the one a refactor breaks quietly.
    devenvNeovim = {
      on = (homeOn { services.devenv.enable = true; } { }).home.activation ? nixarchyNeovimDevenv;
      off = defaultHomeOn.home.activation ? nixarchyNeovimDevenv;
    };

    sopsNeovim = {
      on = (homeBeside { sops = sopsDecl; } { }).home.activation ? nixarchyNeovimSops;
      off = defaultHomeOn.home.activation ? nixarchyNeovimSops;
    };
    # And the binary the plugin execs, on the same predicate.
    sopsOnPath = {
      on = hasPname sopsOn "sops";
      off = hasPname sopsOff "sops";
    };

    # #659: one spec per selected agent, and none for an agent that is not.
    aiNeovimClaude = aiCase "claude-code";
    aiNeovimCodex = aiCase "codex";
    aiNeovimGemini = aiCase "gemini-cli";
    aiNeovimOpencode = aiCase "opencode";
    # #1803: T3 Code's theme activation follows the app switch in Mode A.
    t3CodeTheme = t3CodeThemeCase;
    # #2182: the Superwhisper-off activations follow the app and the machine.
    superwhisperOff = superwhisperOffCase;

    aiNeovimLocal = {
      on = (localHome { }).home.activation ? nixarchyNeovimAiLocal;
      off = (localHome { agents = [ "opencode" ]; }).home.activation ? nixarchyNeovimAiLocal;
    };

    # The endpoint, exported once from where it is derived, so a plugin the
    # user declares reads the port the server actually bound.
    ollamaEndpointExported = {
      on =
        (aiPlain.environment.sessionVariables.OLLAMA_ENDPOINT or "")
        == aiPlain.programs.nixarchy.localAi.resolved.endpoint;
      off = defaultMachine.environment.sessionVariables ? OLLAMA_ENDPOINT;
    };

    # The user's own specs, on a standalone home: this option has no NixOS
    # side to read across from and must work without one.
    neovimSpecs = {
      on =
        (homeWith { programs.nixarchy.neovimSpecs.mine = "return {}"; }).home.activation
          ? nixarchyNeovimSpecs;
      off = defaultHome.home.activation ? nixarchyNeovimSpecs;
    };
  };

  casesC = {
    # ---- upstream's /etc overlay, the part of it that is installed ----------
    #
    # kitty's system half: the seeded ~/.config/kitty/kitty.conf is a stub whose
    # own comment sends the reader to /etc/xdg/kitty/kitty.conf.
    etcKitty = etcInstalled "xdg/kitty/kitty.conf";
    # The About screen omarchy-launch-about renders, and the file the OS-line
    # patch in pkgs/omarchy/default.nix is applied to.
    etcFastfetch = etcInstalled "fastfetch/config.jsonc";
    # Negative: nixarchy ships no mise (#1625). `off` is constant, so these say nothing
    # about Mode A, which omarchyRcChain and the etc cases below answer.
    etcMise = {
      on = !(adopter.config.environment.etc ? "mise/conf.d/omarchy.toml");
      off = false;
    };
    etcMiseAccounts = {
      on = !(adopter.config.environment.etc ? "mise/conf.d/omarchy-agent-accounts.toml");
      off = false;
    };
    agentWrappersReshim = {
      on = !(defaultHomeOn.home.activation ? nixarchyAgentWrappers);
      off = false;
    };
    # The dispatch line lives in package files, so it reaches a machine only through
    # this source line. Mode A is asserted here.
    omarchyRcChain = {
      on = pkgs.lib.hasInfix "default/bash/rc" adopter.config.programs.bash.interactiveShellInit;
      off = pkgs.lib.hasInfix "default/bash/rc" loaderOff.programs.bash.interactiveShellInit;
    };
    miseNoticeHook = {
      # .enable, not ?: the entry exists either way, and enable is what writes the file.
      on = defaultHomeOn.xdg.configFile."omarchy/hooks/post-boot.d/mise-notice".enable;
      off = fixtureNixarchyOff.xdg.configFile."omarchy/hooks/post-boot.d/mise-notice".enable;
    };
    userMigrationsHook = {
      # .enable, not ?: the entry exists either way, and enable is what writes the file.
      on = defaultHomeOn.xdg.configFile."omarchy/hooks/post-boot.d/user-migrations".enable;
      off = fixtureNixarchyOff.xdg.configFile."omarchy/hooks/post-boot.d/user-migrations".enable;
    };
    userMigrationsNeovimSetting = {
      on =
        pkgs.lib.hasInfix "export NIXARCHY_NEOVIM=theme-only"
          defaultHomeOn.xdg.configFile."omarchy/hooks/post-boot.d/user-migrations".text;
      off =
        pkgs.lib.hasInfix "export NIXARCHY_NEOVIM=theme-only"
          neovimOffHome.xdg.configFile."omarchy/hooks/post-boot.d/user-migrations".text;
    };
    userMigrationsNeovimOff = {
      on =
        pkgs.lib.hasInfix "export NIXARCHY_NEOVIM=off"
          neovimOffHome.xdg.configFile."omarchy/hooks/post-boot.d/user-migrations".text;
      off =
        pkgs.lib.hasInfix "export NIXARCHY_NEOVIM=off"
          defaultHomeOn.xdg.configFile."omarchy/hooks/post-boot.d/user-migrations".text;
    };

    # ---- upstream's /etc overlay, the rows carried as NixOS options ----
    #
    # Named by value, not read from data/etc-overlay.nix, for the reason the
    # three above are. `off` is Mode A: none of these may reach a machine that
    # imported the module and asked for nothing.
    # #891: avahi-daemon cannot restart onto its own stale pid file, and a
    # nixarchy install rebuilds right after the first boot, which is where it
    # showed up. Asserted by the `+` prefix specifically, because that is the
    # part that was measured rather than guessed -- without it the ExecStartPre
    # fails with Permission denied (ProtectSystem=strict, and no
    # CAP_DAC_OVERRIDE in the bounding set) and the drop-in is a silent no-op.
    # Mode A gains nothing: the machine keeps whatever nixpkgs gives it.
    avahiClearsStalePid = {
      on = pkgs.lib.hasPrefix "+" (
        adopter.config.systemd.services.avahi-daemon.serviceConfig.ExecStartPre or ""
      );
      # Mode A has no avahi-daemon unit at all, so this indexes through `or`
      # rather than into it: a bare access throws "attribute 'avahi-daemon'
      # missing" instead of answering false.
      off = (loaderOff.systemd.services.avahi-daemon.serviceConfig or { }) ? ExecStartPre;
    };
    avahiOffNoUnit =
      let
        avahiDisabled =
          (adopter.extendModules {
            modules = [ { services.avahi.enable = false; } ];
          }).config;
      in
      {
        on = adopter.config.systemd.services ? avahi-daemon;
        off =
          avahiDisabled.systemd.services ? avahi-daemon
          || avahiDisabled.systemd.units ? "avahi-daemon.service";
      };

    # #1285: fprintd is restarted on resume and told to stop in 3s, only where
    # fprintd is on and nixarchy is on. The two machines whose `off` must read
    # false are nixarchy on with fprintd off, and Mode A with fprintd on.
    fprintdResume =
      let
        withFprintd =
          machine: extra:
          (machine.extendModules {
            modules = [ { services.fprintd.enable = true; } ] ++ extra;
          }).config;
        stopTimeout = c: c.systemd.services.fprintd.serviceConfig.TimeoutStopSec or null;
        restarts = c: pkgs.lib.hasInfix "try-restart fprintd.service" c.powerManagement.resumeCommands;
        touched = c: restarts c || stopTimeout c != null;
        on = withFprintd adopter [ ];
      in
      {
        on = restarts on && stopTimeout on == "3s";
        off = touched adopter.config || touched (withFprintd modeAOff [ ]);
      };
    fprintdStopTimeoutUserWins =
      let
        kept =
          (adopter.extendModules {
            modules = [
              {
                services.fprintd.enable = true;
                systemd.services.fprintd.serviceConfig.TimeoutStopSec = "10s";
              }
            ];
          }).config.systemd.services.fprintd.serviceConfig.TimeoutStopSec;
      in
      {
        on = kept == "10s";
        off = kept != "10s";
      };

    # #1624: on a Mode A machine that turns fcitx5 on itself. loaderOff has no input method,
    # so it could not see the entry leave cfg.enable.
    fcitx5ThemesLinked = {
      on = builtins.elem "/share/fcitx5/themes" adopter.config.environment.pathsToLink;
      off =
        builtins.elem "/share/fcitx5/themes"
          (modeAOff.extendModules {
            modules = [
              {
                i18n.inputMethod = {
                  enable = true;
                  type = "fcitx5";
                };
              }
            ];
          }).config.environment.pathsToLink;
    };

    # #1620: deleting prints leaves a machine as one that never enrolled, so a stack with a
    # password must still reach it past pam_fprintd, and the fingerprint one must have none.
    # Auth lines only: pam_unix is in account, password and session whatever auth does.
    fprintdPamFallback =
      let
        withFprintd =
          machine: extra:
          (machine.extendModules {
            modules = [ { services.fprintd.enable = true; } ] ++ extra;
          }).config;
        authLines =
          c: name:
          builtins.filter (pkgs.lib.hasPrefix "auth ") (
            pkgs.lib.splitString "\n" c.security.pam.services.${name}.text
          );
        authOf = c: name: pkgs.lib.concatStringsSep "\n" (authLines c name);
        # sufficient, or no-prints stops there; and pam_unix before pam_deny, or it is never reached.
        fallsBack =
          c: name:
          let
            parts = pkgs.lib.splitString "pam_fprintd" (authOf c name);
          in
          builtins.any (l: pkgs.lib.hasPrefix "auth sufficient " l && pkgs.lib.hasInfix "pam_fprintd" l) (
            authLines c name
          )
          && pkgs.lib.hasInfix "pam_unix" (
            builtins.head (pkgs.lib.splitString "pam_deny" (pkgs.lib.last parts))
          );
        has = c: name: c.security.pam.services ? ${name};
        on = withFprintd adopter [ ];
        modeA = withFprintd modeAOff [ ];
      in
      {
        on =
          builtins.all (fallsBack on) [
            "sudo"
            "polkit-1"
            "login"
            "omarchy-lock-password"
          ]
          && pkgs.lib.hasInfix "pam_fprintd" (authOf on "omarchy-lock-fingerprint")
          && !pkgs.lib.hasInfix "pam_unix" (authOf on "omarchy-lock-fingerprint");
        off =
          has adopter.config "omarchy-lock-fingerprint"
          || has modeA "omarchy-lock-fingerprint"
          || has modeA "omarchy-lock-password";
      };

    etcNativeSwappiness = etcNative (c: c.boot.kernel.sysctl."vm.swappiness" or null) 150;
    etcNativeDirtyBytes = etcNative (c: c.boot.kernel.sysctl."vm.dirty_bytes" or null) 268435456;
    etcNativeMtuProbing = etcNative (c: c.boot.kernel.sysctl."net.ipv4.tcp_mtu_probing" or null) 1;
    etcNativeCongestionControl = etcNative (
      c: c.boot.kernel.sysctl."net.ipv4.tcp_congestion_control" or null
    ) "bbr";
    etcNativeQdisc = etcNative (c: c.boot.kernel.sysctl."net.core.default_qdisc" or null) "fq";
    etcNativeWifiPowersave = etcNative (c: c.networking.networkmanager.wifi.powersave) false;
    # #2150: present exactly when upstream ships it, and never without timesyncd.
    etcNativeResyncTime =
      let
        has =
          c:
          builtins.any (
            s: pkgs.lib.hasSuffix "/90-omarchy-resync-time" (toString s.source)
          ) c.networking.networkmanager.dispatcherScripts;
        ships = builtins.pathExists "${adopter.config.programs.nixarchy.package.src}/etc/NetworkManager/dispatcher.d/90-omarchy-resync-time";
        noTimesyncd = adopter.extendModules { modules = [ { services.timesyncd.enable = false; } ]; };
      in
      {
        on = has adopter.config == ships && !has noTimesyncd.config;
        off = has loaderOff;
      };
    etcNativeUsbAutosuspend = etcNative (
      c: pkgs.lib.hasInfix "options usbcore autosuspend=-1" c.boot.extraModprobeConfig
    ) true;
    etcNativePasswdTries = etcNative (
      c: pkgs.lib.hasInfix "Defaults passwd_tries=10" c.security.sudo.extraConfig
    ) true;
    upstreamSystemBoundaries =
      let
        active =
          c:
          let
            names = [
              "sudoers.d/omarchy-chromium-claude"
              "initcpio/install/omarchy-kms"
              "systemd/user/omarchy-browser-prewarm.service"
            ];
          in
          builtins.any (entry: entry.enable && builtins.elem entry.target names) (
            builtins.attrValues c.environment.etc
          )
          || c.systemd.user.services ? omarchy-browser-prewarm
          || c.systemd.services ? omarchy-browser-prewarm
          || pkgs.lib.hasInfix "omarchy-install-chromium-claude" (
            c.security.sudo.extraConfig + builtins.toJSON c.security.sudo.extraRules
          );
      in
      {
        on = !active adopter.config;
        off = active loaderOff;
      };
    etcNativeRtkit = etcNative (c: c.security.rtkit.enable) true;
    etcNativeRtportal = etcNative (
      c:
      c.services.pipewire.extraConfig.client."50-omarchy-rtkit"."module.rt.args"."rtportal.enabled"
        or null
    ) false;
    etcNativeRtportalJack = etcNative (
      c:
      c.services.pipewire.extraConfig.jack."50-omarchy-rtkit"."module.rt.args"."rtportal.enabled" or null
    ) false;
    etcNativeOomd = etcNative (c: c.systemd.oomd.settings.OOM.DefaultMemoryPressureLimit or null) "60%";
    etcNativeOomdDuration = etcNative (
      c: c.systemd.oomd.settings.OOM.DefaultMemoryPressureDurationSec or null
    ) "10s";
    # #2462
    etcNativeSessionMemory = etcNative (c: c.systemd.user.slices.session.sliceConfig or { }) {
      MemorySwapMax = "0";
      MemoryMin = "12.5%";
      CPUWeight = 500;
    };
    etcNativeSessionMemoryAbove =
      etcNative
        (c: [
          (c.systemd.slices.user.sliceConfig.MemoryMin or null)
          (c.systemd.slices."user-".sliceConfig.MemoryMin or null)
          (c.systemd.services."user@".serviceConfig.MemoryMin or null)
        ])
        [
          "1G"
          "1G"
          "1G"
        ];
    # A user's own value replaces that one and keeps the others.
    sessionMemoryOwn =
      let
        read = c: c.systemd.user.slices.session.sliceConfig;
        want = {
          MemorySwapMax = "0";
          MemoryMin = "256M";
          CPUWeight = 500;
        };
      in
      {
        on =
          read
            (adopter.extendModules {
              modules = [ { systemd.user.slices.session.sliceConfig.MemoryMin = "256M"; } ];
            }).config == want;
        off = read adopter.config == want;
      };
    ntsyncLoaded = etcNative (c: builtins.elem "ntsync" c.boot.kernelModules) true;
    # #2459: only where nixarchy and gvfs are both on; each gate off by itself.
    gvfsSleep =
      let
        withGvfs =
          machine: enable:
          (machine.extendModules {
            modules = [ { services.gvfs.enable = pkgs.lib.mkForce enable; } ];
          }).config;
        has = c: c.systemd.services ? nixarchy-gvfs-sleep;
      in
      {
        on = has adopter.config;
        off = has (withGvfs adopter false) || has (withGvfs modeAOff true);
      };
    etcNativeStopTimeout = etcNative (c: c.systemd.settings.Manager.DefaultTimeoutStopSec or null) "5s";
    etcNativeUserStopTimeout = etcNative (
      c: c.systemd.services."user@".serviceConfig.TimeoutStopSec or null
    ) "5s";
    etcNativeUserNice =
      let
        read = c: c.systemd.services."user@".serviceConfig.LimitNICE or null;
        ships = builtins.pathExists "${adopter.config.programs.nixarchy.package.src}/etc/systemd/system/user@.service.d/28-omarchy-nice.conf";
      in
      {
        on = read adopter.config == (if ships then 20 else null);
        off = read loaderOff != null;
      };
    etcNativeNofile = etcNative (
      c: c.systemd.settings.Manager.DefaultLimitNOFILE or null
    ) "65536:524288";
    etcNativeUserNofile = etcNative (
      c: c.systemd.user.settings.Manager.DefaultLimitNOFILE or null
    ) "65536:524288";
    etcNativeLocateOnAc = etcNative (
      c: c.systemd.services.update-locatedb.unitConfig.ConditionACPower or null
    ) true;
    etcNativeDockerLogs = etcNative (
      c: c.virtualisation.docker.rootless.daemon.settings.log-opts.max-size or null
    ) "10m";

  };

  casesD = {
    homeAppsUserScope = {
      on =
        builtins.any (
          p: pkgs.lib.getName p == "hello"
        ) homeAppsWorking.home-manager.users.alice.home.packages
        && !(builtins.any (
          p: pkgs.lib.getName p == "hello"
        ) homeAppsWorking.home-manager.users.bob.home.packages);
      off = mentions "home.nix" (failedAssertions homeAppsWorking);
    };
    homeAppsNeedsGlobalPkgs = {
      on = mentions "home.nix needs home-manager.useGlobalPkgs = true" (
        failedAssertions (homeAppsConfig {
          useGlobalPkgs = false;
        })
      );
      off = mentions "home.nix needs home-manager.useGlobalPkgs = true" (
        failedAssertions homeAppsWorking
      );
    };
    homeAppsNeedsNormalUser = {
      on = mentions "alice is not a normal user on this machine" (
        failedAssertions (homeAppsConfig {
          aliceUser = false;
        })
      );
      off = mentions "alice is not a normal user on this machine" (failedAssertions homeAppsWorking);
    };
    homeAppsNeedsOwnConfiguration = {
      on = mentions "alice has no Home Manager configuration of their own" (
        failedAssertions (homeAppsConfig {
          aliceHome = false;
        })
      );
      off = mentions "alice has no Home Manager configuration of their own" (
        failedAssertions homeAppsWorking
      );
    };
    homeAppsOtherChannel = {
      on =
        builtins.any (p: pkgs.lib.getName p == "hello")
          (homeAppsConfig { otherChannel = true; }).home-manager.users.alice.home.packages;
      # Unset, the scoped argument is null rather than missing (#1809).
      off = homeAppsWorking.home-manager.users.alice.home.sessionVariables.NIXARCHY_PKGS_OTHER != "null";
    };

    # #2205: the chooser line is set at activation only for a home whose
    # system runs nixarchy; standalone and Mode A homes never call the script.
    fileChooserActivation =
      let
        seed = home: home.home.activation.nixarchySeed.data;
        callsChooser = home: pkgs.lib.hasInfix "file-chooser.sh" (seed home);
      in
      {
        on = callsChooser fixtureHome && pkgs.lib.hasInfix "fixture;gtk" (seed fixtureHome);
        off = callsChooser fixtureStandalone || callsChooser fixtureNixarchyOff;
      };
    # ---- nixi, on for everyone, and provably gone when told ----
    #
    # These are the reverse of every other case in this file, and the header's
    # argument still picks the same half. Elsewhere the default is on and the
    # untested half is "off"; here the default is on TOO -- modules/home.nix
    # sets `services.nixi.enable = lib.mkDefault true` -- so `off` is a state
    # a user has to ask for by hand, and therefore the state nothing else
    # exercises. It is also the state that has to be complete: a machine that
    # says no to the guide must have no timer, no plugin, no assets, no
    # activation step and no package.
    #
    # `defaultHome` is the default machine and `nixiOff` is the refusal, so
    # every pair below reads "the default has it / saying no removes it".
    #
    # The card turned on for you, once (#709): an explicit exception to "installed,
    # not enabled", pinned here by name so a nixi bump that drops it fails this
    # case rather than a user's SUPER+H doing nothing.
    # ---- #766: nixarchy's own plugins, installed and turned on once ----
    #
    # Mode A on the home side, which modeAInert cannot see (it compares NixOS
    # closures): standalone Home Manager, and a home on a machine with nixarchy
    # off, get neither the plugin nor the hook.
    defaultPluginsNeedAnOsConfig = {
      on = installsFixture fixtureHome && hookLists "nixarchy.fixture" fixtureHome;
      off = installsFixture fixtureStandalone || hookLists "nixarchy.fixture" fixtureStandalone;
    };
    defaultPluginsNeedNixarchyOn = {
      on = installsFixture fixtureHome;
      off = installsFixture fixtureNixarchyOff || fixtureNixarchyOff.xdg.configFile ? ${defaultHook};
    };
    # Opting one out removes it from both the install and the hook, and leaves
    # the other where it was: a name set to false is not every name dropped.
    defaultPluginsOptOut =
      let
        h = homeOn { } (fixtureDefaults {
          programs.nixarchy.defaultPlugins.fixture = false;
        });
      in
      {
        on = hookLists "nixarchy.other" h && h.programs.nixarchy.plugins ? "nixarchy.other";
        off = installsFixture h || hookLists "nixarchy.fixture" h;
      };
    # #946: placement "" enables with no section (the clone keeps its
    # source's slot); every other entry still gets `right`.
    defaultPluginsPlacement =
      let
        t = hookText fixtureHome;
      in
      {
        on = pkgs.lib.hasInfix "[nixarchy.clone]=''" t && pkgs.lib.hasInfix "[nixarchy.fixture]=right" t;
        off = pkgs.lib.hasInfix "[nixarchy.clone]=right" t;
      };
    # #946: other clones of the same source are turned off BEFORE the enable;
    # after it, the shell restores the source beside ours.
    defaultPluginsPreDisable =
      let
        # Inside the to-do loop only: the restore pass above it (amendment
        # 1) enables a source before disabling an orphan, which is right there.
        t = pkgs.lib.last (pkgs.lib.splitString ''for id in "''${todo[@]}"'' (hookText fixtureHome));
        at = s: builtins.stringLength (builtins.head (pkgs.lib.splitString s t));
      in
      {
        on =
          pkgs.lib.hasInfix "omarchy-plugin-disable" t
          && at "omarchy-plugin-disable" < at "omarchy-plugin-enable";
        off = at "omarchy-plugin-enable" < at "omarchy-plugin-disable";
      };
    # #946 amendment 1: a dropped clone's source comes back. The marker
    # records the source, and the restore runs before the to-do loop, so a
    # login with nothing new to enable still restores.
    defaultPluginsRestoreSource =
      let
        t = hookText fixtureHome;
        at = s: builtins.stringLength (builtins.head (pkgs.lib.splitString s t));
        loop = ''for id in "''${todo[@]}"'';
      in
      {
        on =
          pkgs.lib.hasInfix ''printf '%s\n' "$src" >"$state/$id"'' t
          && pkgs.lib.hasInfix ''--before "$id"'' t
          && at ''--before "$id"'' < at loop;
        off = at loop < at ''--before "$id"'';
      };
    # #1283 (retargets #1052's menuIsOnByDefault): the real nixarchy-menu entry
    # is installed by default but NOT in the hook's enable-once loop; the
    # `menu.default = "nixarchy"` machine lists it, and `false` declines it.
    # `todoLists` reads that loop's `for id in` line, never the whole hook,
    # because `declared=` names the menu in every state.
    menuInstalledNotOnByDefault = {
      on =
        defaultHomeOn.programs.nixarchy.plugins ? "nixarchy.menu"
        && hookLists "nixarchy.menu" defaultHomeOn
        && !(todoLists "nixarchy.menu" defaultHomeOn)
        && todoLists "nixarchy.menu" menuNixarchyHome;
      off =
        menuOffHome.programs.nixarchy.plugins ? "nixarchy.menu" || hookLists "nixarchy.menu" menuOffHome;
    };
    # Mode A: the option exists with nixarchy off, and neither the hook nor
    # the switch rows appear there. The rows follow defaultPlugins.menu.
    menuDefaultModeA = {
      on =
        modeAOff.config.programs.nixarchy.menu.default == "omarchy"
        && !(defaultHome.xdg.configFile ? ${defaultHook})
        && !(fixtureNixarchyOff.xdg.configFile ? ${defaultHook})
        && menuSpec menuRowsOn ? "setup.default.menu.omarchy"
        && menuSpec menuRowsOn ? "setup.default.menu.nixarchy";
      off =
        modeAOff.config.environment.etc ? "nixarchy/omarchy-menu.jsonc"
        || builtins.any (pkgs.lib.hasPrefix "setup.default.menu") (
          builtins.attrNames (menuSpec menuRowsOff)
        );
    };
    # #1412: the Nixarchy folder and the rows it holds. On: the spec carries
    # the root and every child names it. Off: with nixarchy off there is no
    # generated menu, so no folder. The folder has no state of its own -- its
    # children are always-on rows -- so no fixture can turn every child off,
    # and the "children gone, folder gone" case is not assertable here.
    menuNixarchyFolder = {
      on =
        let
          spec = menuSpec menuRowsOn;
        in
        spec ? nixarchy
        && builtins.all (id: (spec.${id}.parent or null) == "nixarchy") [
          "help"
          "trigger.herdr"
          "trigger.github-actions"
          "trigger.gitlab-pipelines"
        ];
      off = modeAOff.config.environment.etc ? "nixarchy/omarchy-menu.jsonc";
    };
    # A plugin whose feature is off (podman, boxes) is not installed.
    defaultPluginsGate = {
      on = installsFixture fixtureHome;
      off = installsFixture (
        homeOn { } (fixtureDefaults {
          programs.nixarchy.defaultPluginSet.fixture.gate = false;
        })
      );
    };
    # With nothing resolved there is no hook at all. Retargeted in #766 PR B:
    # it read the default home, which was empty only until nixarchy.pkg
    # joined the set -- the property is "nothing resolved, no hook".
    defaultPluginsNoHookWhenEmpty = {
      on = fixtureHome.xdg.configFile ? ${defaultHook};
      off = noDefaultsHome.xdg.configFile ? ${defaultHook};
    };
    # The real package manager panel is a default wherever nixarchy is on, and
    # nowhere else: standalone Home Manager gets nothing (Mode A).
    pkgIsADefault = {
      on =
        defaultHomeOn.programs.nixarchy.plugins ? "nixarchy.pkg" && hookLists "nixarchy.pkg" defaultHomeOn;
      off = defaultHome.programs.nixarchy.plugins ? "nixarchy.pkg";
    };
    # #1238: the Gliff-Manager panel follows gliff itself: on wherever nixarchy
    # preinstalls it, off with gliff excluded, with the default opted out, and
    # in standalone Home Manager or with nixarchy off.
    gliffManagerIsADefault = {
      on =
        defaultHomeOn.programs.nixarchy.plugins ? "nixarchy.gliff-manager"
        && hookLists "nixarchy.gliff-manager" defaultHomeOn;
      off =
        homeNoGliff.programs.nixarchy.plugins ? "nixarchy.gliff-manager"
        || noDefaultsHome.programs.nixarchy.plugins ? "nixarchy.gliff-manager"
        || defaultHome.programs.nixarchy.plugins ? "nixarchy.gliff-manager"
        || fixtureNixarchyOff.programs.nixarchy.plugins ? "nixarchy.gliff-manager";
    };
    # #1023: Nixarchy owns the default plugin files while omatheme owns the
    # runtime daemon and bridges. The two declarations must agree on the
    # manifest without making the standalone module write it twice.
    omathemeIsTheRuntimeDefault = {
      on =
        defaultHomeOn.programs.nixarchy.plugins ? "io.github.nobledoodle.omarchroma"
        && hookLists "io.github.nobledoodle.omarchroma" defaultHomeOn
        && omathemeMachine.programs.nixarchyThemeEngine.enable
        && omathemeMachine.programs.nixarchyThemeEngine.user == "someone"
        && !omathemeMachine.programs.nixarchyThemeEngine.managePlugin;
      off =
        defaultHome.programs.nixarchy.plugins ? "io.github.nobledoodle.omarchroma"
        || noDefaultsHome.programs.nixarchy.plugins ? "io.github.nobledoodle.omarchroma"
        || defaultMachine.programs.nixarchyThemeEngine.enable;
    };
    # #765 PR 5: the rebuild panel, the same way. Ungated -- every nixarchy
    # machine rebuilds -- so "off" is Mode A alone, which is the state a
    # refactor breaks quietly.
    rebuildIsADefault = {
      on =
        defaultHomeOn.programs.nixarchy.plugins ? "nixarchy.rebuild"
        && hookLists "nixarchy.rebuild" defaultHomeOn;
      off = defaultHome.programs.nixarchy.plugins ? "nixarchy.rebuild";
    };
    # #766 PR C: the Podman panel follows podman itself, not nixarchy. "off" is
    # the default machine, where podman is off, plus standalone Home Manager.
    podmanPluginGate = {
      on = installsPodman podmanOnly && hookLists "nixarchy.podman" (homeOfBoxes podmanOnly);
      off =
        defaultHomeOn.programs.nixarchy.plugins ? "nixarchy.podman"
        || defaultHome.programs.nixarchy.plugins ? "nixarchy.podman";
    };
    # Boxes turns podman on, so it brings the panel -- but the gate is podman,
    # not Boxes: Boxes with podman forced back off gets no panel.
    podmanViaBoxes = {
      on = installsPodman boxesOn;
      off = installsPodman boxesNoPodman;
    };
    # The row exists exactly where podman does (Nix-level, like the box rows).
    podmanRow = {
      on = hasPodmanRow boxesOn && hasPodmanRow podmanOnly;
      off = hasPodmanRow boxesOff || hasPodmanRow boxesNoPodman;
    };
    # #770: the GitLab pipelines panel is a default, and opting out removes it.
    gitlabIsADefault = {
      on =
        defaultHomeOn.programs.nixarchy.plugins ? "olafkfreund.gitlab-pipelines"
        && hookLists "olafkfreund.gitlab-pipelines" defaultHomeOn;
      off = noDefaultsHome.programs.nixarchy.plugins ? "olafkfreund.gitlab-pipelines";
    };
    # #772: the GitHub Actions panel is a default wherever nixarchy is on, and
    # nowhere else: opted out, standalone or with nixarchy off, it is gone.
    githubIsADefault = {
      on =
        defaultHomeOn.programs.nixarchy.plugins ? "olafkfreund.github-actions"
        && hookLists "olafkfreund.github-actions" defaultHomeOn;
      off =
        noDefaultsHome.programs.nixarchy.plugins ? "olafkfreund.github-actions"
        || defaultHome.programs.nixarchy.plugins ? "olafkfreund.github-actions"
        || fixtureNixarchyOff.programs.nixarchy.plugins ? "olafkfreund.github-actions";
    };
    # #912: the Flatpak & Snap panel is a default wherever nixarchy is on, and
    # nowhere else: opted out, standalone or with nixarchy off, it is gone.
    flatsnapIsADefault = {
      on =
        defaultHomeOn.programs.nixarchy.plugins ? "nixarchy.flatsnap"
        && hookLists "nixarchy.flatsnap" defaultHomeOn;
      off =
        noDefaultsHome.programs.nixarchy.plugins ? "nixarchy.flatsnap"
        || defaultHome.programs.nixarchy.plugins ? "nixarchy.flatsnap"
        || fixtureNixarchyOff.programs.nixarchy.plugins ? "nixarchy.flatsnap";
    };
    # Its CLI comes with it, and only where it resolves.
    githubPackages = {
      on = hasGh defaultHomeOn;
      off = hasGh noDefaultsHome || hasGh defaultHome;
    };
    # #913: the Plugin Browser is a default wherever nixarchy is on, and
    # nowhere else -- it is what Setup > Plugins > Add Plugin opens.
    pluginBrowserIsADefault = {
      on =
        defaultHomeOn.programs.nixarchy.plugins ? "io.github.olafkfreund.nixarchy-plugin-browser"
        && hookLists "io.github.olafkfreund.nixarchy-plugin-browser" defaultHomeOn;
      off =
        noDefaultsHome.programs.nixarchy.plugins ? "io.github.olafkfreund.nixarchy-plugin-browser"
        || defaultHome.programs.nixarchy.plugins ? "io.github.olafkfreund.nixarchy-plugin-browser"
        || fixtureNixarchyOff.programs.nixarchy.plugins ? "io.github.olafkfreund.nixarchy-plugin-browser";
    };
    # Its audit fails closed without bwrap, so bubblewrap comes with it, and
    # so does its CLI (the audit and the agent hand-off the panel runs).
    pluginBrowserPackages =
      let
        hasBwrap = h: builtins.any (p: (p.pname or "") == "bubblewrap") h.home.packages;
        hasCli =
          h:
          builtins.any (
            p: builtins.match ".*nixarchy-plugin-browser.*" (p.name or "") != null
          ) h.home.packages;
      in
      {
        on = hasBwrap defaultHomeOn && hasCli defaultHomeOn;
        off = hasBwrap noDefaultsHome || hasBwrap defaultHome || hasCli noDefaultsHome;
      };
    # #809: the defaults' runtime tools arrive without being asked for, so they
    # lose to whatever the user installed themselves. Without the priority, a
    # user's own `python3.withPackages` beside a panel's bare python3 is two
    # interpreters in one profile and `home-manager-path` refuses to build --
    # taking the whole closure with it, over `bin/idle3`, naming nothing of
    # ours. `off` is the same predicate on the homes that get no defaults: no
    # tool of ours is in their profile at any priority.
    defaultRuntimeToolsLowPriority =
      let
        # Every runtime tool any defaultPluginSet entry contributes. Spelled
        # out rather than read back from the module: a tool that stops being
        # prioritised should break this, and a list derived from the same
        # expression as the fix could not (AGENTS.md §1).
        toolNames = [
          "gh"
          "glab"
          "python3"
          "xdg-utils"
          "jq"
          "iproute2"
          "herdr"
          "bubblewrap"
          "lua"
        ];
        ours = h: builtins.filter (p: builtins.elem (p.pname or "") toolNames) h.home.packages;
        allLowPrio =
          h:
          let
            ps = ours h;
          in
          ps != [ ] && builtins.all (p: (p.meta.priority or 5) > 5) ps;
      in
      {
        on = allLowPrio defaultHomeOn;
        off = allLowPrio noDefaultsHome || allLowPrio defaultHome;
      };
    # #774: voice is a row in the catalogue, never a default. The closure is
    # 7.2 GiB measured -- whisper and the Piper models -- so a machine that did
    # not ask for it must not carry it, and an off switch would not help
    # because the models are IN the package.
    #
    # `off` is the same predicate on the homes that get no defaults, so this
    # case cannot pass by the module simply being absent: `on` proves the
    # module is imported and inert, and adding voice to defaultPluginSet breaks
    # it.
    voiceIsNotADefault =
      let
        hasVoice =
          h:
          builtins.any (p: (p.pname or "") == "omarchy-voice") h.home.packages
          || (h.systemd.user.services or { }) ? omarchy-voice;
      in
      {
        on = !(hasVoice defaultHomeOn) && defaultHomeOn.programs ? omarchy-voice;
        off = hasVoice noDefaultsHome || hasVoice defaultHome || hasVoice fixtureNixarchyOff;
      };
    # Both wake words on is a choice worth a warning, not an error (#1568).
    # `off` varies each half in turn, so neither alone may trigger it.
    bothVoicesWarn =
      let
        warned = h: builtins.any (w: pkgs.lib.hasInfix "both listening for a wake word" w) h.warnings;
        hm = companion: oma: wake: {
          services.nixi.companion.enable = companion;
          programs.omarchy-voice.enable = oma;
          programs.omarchy-voice.settings.ears.wake_word = wake;
        };
      in
      {
        on = warned (homeOn { } (hm true true "oma"));
        # Oma off with her wake word still set is not two listeners (#1587 review).
        off =
          warned (homeOn { } (hm false true "oma"))
          || warned (homeOn { } (hm true true ""))
          || warned (homeOn { } (hm true false "oma"));
      };
    # #942: dictation installed voxtype and created no daemon, so F9 fired
    # into nothing. Two cases: the daemon exists and its config stays the
    # user's, and the ExecStart is a path that survives an upgrade.
    #
    # `homeOn { dictation.enable = true; }` is the machine switch; the home
    # side reads it through osConfig, the way voice does.
    dictationStartsADaemon =
      let
        # The model-loader unit, NOT `voxtype`, and that is the whole point.
        # Asserting on `voxtype` passed against a deliberate break of the
        # bridge: this module also sets `systemd.user.services.voxtype.Unit.
        # After`, gated on osConfig, so the attribute exists whether or not the
        # daemon is actually configured. The case was measuring our own
        # ordering line. The model loader is produced only by Home Manager's
        # module, and only when it is genuinely enabled.
        unit = h: (h.systemd.user.services or { }) ? voxtype-model-loader;
      in
      {
        # The config assertion rides HERE rather than in a case of its own,
        # and that is the point. Written alone it was
        # `on = !(managed h); off = managed h` -- the same expression on the
        # same home, negated -- which satisfies `on && !off` for any h and can
        # never go red. A case that cannot fail is section 1's whole subject.
        # Carried on the enabled home beside the unit, it varies with the
        # feature and breaks the moment `settings` is set.
        on = unit dictationOnHome && !((dictationOnHome.xdg.configFile or { }) ? "voxtype/config.toml");
        off = unit defaultHomeOn;
      };

    # The ExecStart must be a stable package path. The issue was found after
    # `voxtype setup systemd` wrote one pointing at `.voxtype-wrapped` inside a
    # store path, which breaks at the next upgrade or garbage collection --
    # so a unit that merely EXISTS is not the property worth asserting.
    dictationExecIsStable =
      let
        # toString, because ExecStart is a LIST here and not a string --
        # `[ "/nix/store/...-voxtype-1.0.1/bin/voxtype daemon " ]`. The first
        # version called hasInfix straight on it and died with "cannot coerce a
        # list to a string", caught by a thirty-second evaluation rather than
        # by an eight-minute check run.
        exec = h: toString (h.systemd.user.services.voxtype.Service.ExecStart or "");
      in
      {
        on =
          let
            e = exec dictationOnHome;
          in
          pkgs.lib.hasInfix "/bin/voxtype daemon" e && !(pkgs.lib.hasInfix ".voxtype-wrapped" e);
        off = exec defaultHomeOn != "";
      };

    # #771: the herdr sessions widget is a default wherever nixarchy is on,
    # and nowhere else: opted out, standalone or with nixarchy off, it is gone.
    herdrIsADefault = {
      on =
        defaultHomeOn.programs.nixarchy.plugins ? "nixarchy.herdr"
        && hookLists "nixarchy.herdr" defaultHomeOn;
      off =
        noDefaultsHome.programs.nixarchy.plugins ? "nixarchy.herdr"
        || defaultHome.programs.nixarchy.plugins ? "nixarchy.herdr"
        || fixtureNixarchyOff.programs.nixarchy.plugins ? "nixarchy.herdr";
    };
    # #1059: Hyprforge is on wherever nixarchy is.
    hyprforgeIsADefault = {
      on =
        defaultHomeOn.programs.nixarchy.plugins ? "nixarchy.hyprlandsettings"
        && hookLists "nixarchy.hyprlandsettings" defaultHomeOn
        && hookLists "aziz.hyprforge" defaultHomeOn;
      off =
        noDefaultsHome.programs.nixarchy.plugins ? "nixarchy.hyprlandsettings"
        || defaultHome.programs.nixarchy.plugins ? "nixarchy.hyprlandsettings"
        || fixtureNixarchyOff.programs.nixarchy.plugins ? "nixarchy.hyprlandsettings";
    };
    # #766 PR D: the Distrobox panel follows Boxes, like distrobox itself:
    # on with Boxes, off without them, off standalone and when opted out.
    distroboxIsADefault = {
      on =
        (homeOfBoxes boxesOn).programs.nixarchy.plugins ? "nixarchy.distrobox"
        && hookLists "nixarchy.distrobox" (homeOfBoxes boxesOn);
      off =
        (homeOfBoxes boxesOff).programs.nixarchy.plugins ? "nixarchy.distrobox"
        || fixtureStandalone.programs.nixarchy.plugins ? "nixarchy.distrobox"
        || noDefaultsHome.programs.nixarchy.plugins ? "nixarchy.distrobox";
    };
    # The templates file exists exactly where Boxes are (the panel reads it).
    boxTemplatesIniPresent = {
      on = boxesOn.environment.etc ? "nixarchy/box-templates.ini";
      off = boxesOff.environment.etc ? "nixarchy/box-templates.ini";
    };
    # #766 PR E: the MicroVMs panel is a default wherever nixarchy is on, and
    # nowhere else: opted out, standalone or with nixarchy off, it is gone.
    microvmIsADefault = {
      on =
        defaultHomeOn.programs.nixarchy.plugins ? "nixarchy.microvm"
        && hookLists "nixarchy.microvm" defaultHomeOn;
      off =
        noDefaultsHome.programs.nixarchy.plugins ? "nixarchy.microvm"
        || defaultHome.programs.nixarchy.plugins ? "nixarchy.microvm"
        || fixtureNixarchyOff.programs.nixarchy.plugins ? "nixarchy.microvm";
    };
    # #802: the Dev environments panel follows the devenv service, the way
    # Podman follows podman -- with devenv off there is nothing to list and
    # nothing it could create. Off standalone, off when nixarchy is off, and
    # off when opted out.
    devenvIsADefault = {
      on =
        (homeOfDevenv devenvPanelOn).programs.nixarchy.plugins ? "nixarchy.devenv"
        && hookLists "nixarchy.devenv" (homeOfDevenv devenvPanelOn)
        && hasDevenvCli (homeOfDevenv devenvPanelOn);
      off =
        (homeOfDevenv devenvPanelOff).programs.nixarchy.plugins ? "nixarchy.devenv"
        || hasDevenvCli (homeOfDevenv devenvPanelOff)
        || fixtureStandalone.programs.nixarchy.plugins ? "nixarchy.devenv"
        || noDefaultsHome.programs.nixarchy.plugins ? "nixarchy.devenv"
        || fixtureNixarchyOff.programs.nixarchy.plugins ? "nixarchy.devenv";
    };
    # The Trigger row exists exactly where the panel does.
    # (devenv's LICENSE check runs at build time in options-files below to avoid
    # Import From Derivation during evaluation.)
    devenvRow = {
      on = menuSpec devenvPanelOn ? "trigger.devenv";
      off = menuSpec devenvPanelOff ? "trigger.devenv";
    };
    # The Sandbox group is the panel: no trigger.vm.* child is left (each one
    # called a verb with no name, #781), the parent opens the plugin, and the
    # terminal row stands in while the plugin is off.
    sandboxRowsRetired =
      let
        spec = menuSpec boxesOff;
      in
      {
        on = spec."trigger.vm".action == "nixarchy-plugin nixarchy.microvm" && spec ? "trigger.vm-list";
        off = builtins.any (pkgs.lib.hasPrefix "trigger.vm.") (builtins.attrNames spec);
      };
    # #961: the Nixi row is generated and guarded, and its id is "help" on
    # purpose. nixi's install.py writes a row under exactly that id into
    # ~/.config/omarchy/extensions/omarchy-menu.jsonc, and the user's file
    # overrides this one BY ID -- so sharing the id is what makes two Nixi rows
    # unreachable. A second row under any other id is the regression.
    #
    # `on` reads the `when` STRING rather than the row's presence. The row is
    # unconditional in overrideSpec -- the guard runs when the menu is drawn,
    # not when it is built -- so `spec ? "help"` stays true with the guard
    # deleted, and a case written that way could not go red for the thing it
    # exists to protect. That is the #942 shape: an assertion satisfied by
    # something the module produces anyway.
    #
    # The guard is `command -v nixi`, not `nixarchy-plugin --enabled <id>`:
    # nixi comes from services.nixi.enable, not from programs.nixarchy.plugins,
    # so nixarchy-plugin does not accept its id and checks.menu-verbs refuses
    # the row outright. Found by that check, not by review.
    #
    # `off` is the id decision, not a negation of `on`: no SECOND nixi row.
    nixiRowIsGuardedAndSingle =
      let
        spec = menuSpec defaultMachine;
      in
      {
        on =
          (spec."help".when or "") == "command -v nixi >/dev/null" && (spec."help".action or "") == "nixi";
        off = pkgs.lib.any (n: n != "help" && pkgs.lib.hasInfix "nixi" (pkgs.lib.toLower n)) (
          builtins.attrNames spec
        );
      };

    # #950: /etc/nixarchy/flake answers "which flake does apply rebuild?" for
    # a reader that cannot ask the module system and cannot rely on the session
    # environment -- a systemd unit, a bare sudo, a plugin spawned outside the
    # session. Those all answered /etc/nixos whatever the option said, which is
    # why nixarchy-flatsnap scrapes the value out of nixarchy-apply's source.
    #
    # The assertion reads the TEXT, never `etc ? "nixarchy/flake"`. Presence is
    # free the moment the attribute is written, and would pass with cfg.flake
    # replaced by a hardcoded "/etc/nixos" -- which is the whole bug wearing the
    # fix's clothes.
    flakePathIsReadableFromEtc =
      let
        moved = configWith { flake = "/home/alice/nixos-config"; };
      in
      {
        on = (moved.environment.etc."nixarchy/flake".text or "") == "/home/alice/nixos-config";
        off = (defaultMachine.environment.etc."nixarchy/flake".text or "") != "/etc/nixos";
      };

    # Its permanent-VM features run nixarchy.pkg's script by path
    # (Model.js:988), so wherever the panel is, the package panel is too.
    microvmNeedsPkg = {
      on =
        defaultHomeOn.programs.nixarchy.plugins ? "nixarchy.microvm"
        && defaultHomeOn.programs.nixarchy.plugins ? "nixarchy.pkg";
      off = noDefaultsHome.programs.nixarchy.plugins ? "nixarchy.microvm";
    };
    # #770: a default's runtime tools are installed only where the default
    # resolves -- never standalone, never with nixarchy off (Mode A).
    defaultPluginPackages = {
      on = hasHello fixtureHome;
      off = hasHello fixtureStandalone || hasHello fixtureNixarchyOff;
    };

    nixiEnablesCard = {
      on = defaultHome.home.activation ? nixiEnableCard;
      off = nixiOff.home.activation ? nixiEnableCard;
    };

    # claude's adapter is pinned where this machine USES claude (#731).
    #
    # It keyed on allowUnfree until #731, which put claude-agent-acp and the
    # unfree claude-code -- 651 MiB, 42% of a public 5 GB cache, both FETCHED
    # rather than built -- into every closure CI pushes. Keying on the machine's
    # own recorded choice instead takes them out of the two toplevels while
    # leaving them wherever somebody asked for Claude.
    #
    # homeOn, never homeWith: homeWith passes osConfig = null, so appEnabled and
    # defaultAgent are BOTH inert and every case here would answer
    # [ opencode codex ] whatever the condition said -- a check that cannot vary
    # with the thing it is written for (AGENTS.md 3).
    #
    # The `on` half is the load-bearing one. Asserting only that a default
    # machine has no claude would pass with the condition hard-coded to `false`,
    # which is exactly the bug that would break the people this change exists to
    # protect: whoever picked Claude from the Install menu, whose defaults file
    # names it explicitly and whose nixi therefore will not fall back.
    nixiPinsClaudeWhenTheMachineUsesIt = {
      on = builtins.elem "claude" (homeOn { apps.claude-code.enable = true; } { }).services.nixi.agents;
      off = builtins.elem "claude" defaultHomeOn.services.nixi.agents;
    };

    # And for the user who declared it rather than clicking it: modules/apps.nix
    # installs claude-code for defaultAgent without going through the apps
    # catalogue, so appEnabled alone would miss them.
    nixiPinsClaudeForADeclaredDefaultAgent = {
      on = builtins.elem "claude" (homeOn { defaultAgent = "claude"; } { }).services.nixi.agents;
      off = builtins.elem "claude" defaultHomeOn.services.nixi.agents;
    };

    # The two free adapters are pinned either way: opencode speaks ACP itself
    # and pins nothing, codex is Apache-2.0, so neither depends on the flag.
    nixiPinsTheFreeAgentsRegardless = {
      on = builtins.all (a: builtins.elem a defaultHome.services.nixi.agents) [
        "opencode"
        "codex"
      ];
      off = builtins.elem "claude" defaultHome.services.nixi.agents;
    };

  };

  casesE = {
    # #1681: both spellings select the Antigravity package when this nixpkgs
    # has it; the declared choice remains valid on channels without it.
    defaultAgentAgy = {
      on =
        agyDefault.programs.nixarchy.defaultAgent == "agy"
        && (hasPackageNamed agyDefault "antigravity-cli" == (pkgs ? antigravity-cli));
      off =
        agyDisabled.programs.nixarchy.defaultAgent != "agy"
        || hasPackageNamed agyDisabled "antigravity-cli";
    };
    defaultAgentGemini = {
      on =
        geminiDefault.programs.nixarchy.defaultAgent == "gemini"
        && (hasPackageNamed geminiDefault "antigravity-cli" == (pkgs ? antigravity-cli))
        && !hasPackageNamed geminiDefault "gemini-cli";
      off =
        geminiDisabled.programs.nixarchy.defaultAgent != "gemini"
        || hasPackageNamed geminiDisabled "antigravity-cli";
    };
    defaultAgentGeminiWarning = {
      on = builtins.any (
        w: pkgs.lib.hasInfix ''defaultAgent = "gemini" now selects agy'' w
      ) geminiDefault.warnings;
      off = builtins.any (w: pkgs.lib.hasInfix ''defaultAgent = "gemini" now selects agy'' w) (
        agyDefault.warnings ++ geminiDisabled.warnings
      );
    };
    defaultAgentGeminiWritesAgy = {
      on =
        pkgs.lib.hasInfix "printf '%s\\n' agy "
          (homeOn { defaultAgent = "gemini"; } { }).home.activation.nixarchyDefaultAgent.data;
      off =
        pkgs.lib.hasInfix "printf '%s\\n' gemini "
          (homeOn { defaultAgent = "agy"; } { }).home.activation.nixarchyDefaultAgent.data;
    };
    # ---- the free-space floor is the installer's, never an adopter's ----
    #
    # #583, and the correction that came with it: `programs.nh.clean` ALREADY
    # collected generations here (`--keep-since 14d --keep 5`), so the first
    # attempt added `nix.gc.automatic` on top and nixpkgs warned that the two
    # conflict -- checks.config-warnings caught it, which is what that check
    # is for. Generations were never the gap.
    #
    # The gap was GARBAGE. `nixarchy try` creates no GC root, so an
    # application the user evaluated and rejected is retained forever, and
    # collecting it can never cost a rollback. min-free/max-free is the half
    # nothing was doing.
    #
    # ON is the machine the installer generates; OFF is an adopter who
    # imported nixosModules.nixarchy into a configuration they already run --
    # Mode A -- whose own collection policy this must never overwrite.
    storeGcMinFree = {
      on = inputs.self.nixosConfigurations.vm.config.nix.settings ? min-free;
      off = adopter.config.nix.settings ? min-free;
    };

    # #708: sized for the 32 GiB minimum, and on the Nix that does not crash in
    # an automatic collection mid-switch (NixOS/nix#15614, fixed in 2.35). The
    # installed host only; an adopter keeps nixpkgs' Nix and has no thresholds.
    installedHostDiskPolicy =
      let
        vmCfg = inputs.self.nixosConfigurations.vm.config;
        GiB = 1024 * 1024 * 1024;
      in
      {
        on =
          builtins.compareVersions vmCfg.nix.package.version "2.35" >= 0
          && vmCfg.nix.settings.min-free == 3 * GiB
          && vmCfg.nix.settings.max-free == 8 * GiB;
        # nixpkgs' own nix reached 2.35, so only max-free tells the policy apart.
        off = adopter.config.nix.settings ? max-free;
      };

    # #1131: periodic hard-linking is the installer's disk policy. The two
    # Mode A fixtures must keep nixpkgs' disabled default and no timer.
    storeOptimiseModeAEnabled = {
      on =
        inputs.self.nixosConfigurations.vm.config.nix.optimise.automatic
        && (inputs.self.nixosConfigurations.vm.config.systemd.timers ? nix-optimise);
      off = adopter.config.nix.optimise.automatic || (adopter.config.systemd.timers ? nix-optimise);
    };
    storeOptimiseModeADisabled = {
      on =
        inputs.self.nixosConfigurations.vm.config.nix.optimise.automatic
        && (inputs.self.nixosConfigurations.vm.config.systemd.timers ? nix-optimise);
      off = modeAOff.config.nix.optimise.automatic || (modeAOff.config.systemd.timers ? nix-optimise);
    };

    # The boot menu is capped for the installer's machines only. A cap on the
    # MENU, not on the generations -- nh.clean owns those, and
    # `nixos-rebuild --rollback` still reaches the one before this.
    # #912: nixarchy imports nix-snapd for everyone, and it must stay inert.
    # snapd -- and its setuid snap-confine -- exists only once a snap is
    # declared: the stock vm has neither the daemon nor the reconciler.
    flatsnapSnapd =
      let
        withSnap =
          (inputs.self.nixosConfigurations.vm.extendModules {
            modules = [ { programs.nixarchy.flatsnap.snaps = [ { name = "hello-world"; } ]; } ];
          }).config;
        vmCfg = inputs.self.nixosConfigurations.vm.config;
      in
      {
        on = withSnap.services.snap.enable && withSnap.systemd.services ? nixarchy-flatsnap-snaps;
        off = vmCfg.services.snap.enable || vmCfg.systemd.services ? nixarchy-flatsnap-snaps;
      };

    storeBootLimit = {
      on = inputs.self.nixosConfigurations.vm.config.boot.loader.systemd-boot.configurationLimit != null;
      off = adopter.config.boot.loader.systemd-boot.configurationLimit != null;
    };

    # Everything the guide leaves in a home, in one case, because "off" has to
    # be all of them and a per-trace case would let one survivor hide behind
    # four passes.
    nixiTraces = {
      on = builtins.all (t: t) (nixiTracesIn defaultHome);
      off = builtins.any (t: t) (nixiTracesIn nixiOff);
    };

    # The bar button on its own -- a separate plugin since nixi 0.10 -- which
    # nixarchy deliberately leaves at nixi's own default of on, so on a default
    # machine the snowflake is in the bar. Separate from the traces above so
    # that a nixarchy that re-defaults barWidget fails HERE, with the name of
    # the decision on it, rather than inside a five-way conjunction.
    nixiBarWidget = {
      on = defaultHome.xdg.configFile ? "${nixiPluginDir}-button";
      off = nixiOff.xdg.configFile ? "${nixiPluginDir}-button";
    };

    # And the menu extension, which nixarchy deliberately leaves at nixi's
    # own default of OFF. Inverted on purpose: "on" is the default machine
    # with that file untouched, "off" is what it takes to make Nix own
    # ~/.config/omarchy/extensions/omarchy-menu.jsonc -- the file #210 and
    # #220 are about handing back to the user and to third-party plugins.
    #
    # This is the most load-bearing case of the four now that the guide ships
    # enabled: a nixi that started managing menu rows would be managing them
    # on every nixarchy machine, and it would arrive through a pin bump with
    # nothing else to notice it.
    nixiLeavesMenuAlone = {
      on = !(defaultHome.xdg.configFile ? "omarchy/extensions/omarchy-menu.jsonc");
      off =
        !(
          (homeWith {
            services.nixi = {
              enable = true;
              menuEntry.enable = true;
            };
          }).xdg.configFile
            ? "omarchy/extensions/omarchy-menu.jsonc"
        );
    };

    session = {
      on = hasOmarchySession (configWith {
        session = true;
      });
      off = hasOmarchySession (configWith {
        session = false;
      });
    };

    displayManager = {
      on =
        let
          c = configWith {
            displayManager = true;
            user = "someone";
          };
          hasSddm = builtins.pathExists "${inputs.omarchy}/default/sddm";
          isEdge = pkgs.lib.hasPrefix "edge-" c.programs.nixarchy.package.version;
          greetdDefault = isEdge && !hasSddm;
        in
        c.programs.nixarchy.displayManagerBackend == (if greetdDefault then "greetd" else "sddm")
        && c.services.greetd.enable == greetdDefault
        && c.services.displayManager.sddm.enable == !greetdDefault
        && (c.services.displayManager.sddm.theme == "omarchy") == !greetdDefault
        && !(mentions "Nixarchy greetd requires" (failedAssertions c));
      off =
        let
          c = configWith { displayManager = false; };
        in
        c.services.greetd.enable || c.services.displayManager.sddm.enable;
    };

    displayManagerBackend =
      let
        greetdConfig = settings: configWith ({ displayManagerBackend = "greetd"; } // settings);
        sddm = configWith { displayManagerBackend = "sddm"; };
        greetd = greetdConfig { user = "someone"; };
        off = greetdConfig { displayManager = false; };
        invalid = configBeside {
          programs.nixarchy = {
            displayManagerBackend = "greetd";
            user = "missing";
          };
          home-manager.useUserPackages = true;
        };
        missing = greetdConfig { };
        autoLoginConfig =
          enable: user:
          configBeside {
            programs.nixarchy = {
              displayManagerBackend = "greetd";
              user = "someone";
            };
            services.displayManager.autoLogin = { inherit enable user; };
          };
        auto = autoLoginConfig true "someone";
        noAuto = autoLoginConfig false "someone";
        invalidAuto = autoLoginConfig true "root";
        missingAuto = autoLoginConfig true null;
        pam = greetd.security.pam.services.nixarchy-greetd;
        unixAuth = builtins.filter (
          line: pkgs.lib.hasPrefix "auth " line && pkgs.lib.hasInfix "/pam_unix.so" line
        ) (pkgs.lib.splitString "\n" pam.text);
        marker = c: c.systemd.services.greetd.environment.NIXARCHY_GREETD_AUTOLOGIN_MARKER or null;
        sleepUnits = [
          "systemd-suspend"
          "systemd-hibernate"
          "systemd-hybrid-sleep"
          "systemd-suspend-then-hibernate"
        ];
        resumeHooks =
          c: phase: directive:
          builtins.filter (
            unit:
            builtins.any (pkgs.lib.hasSuffix "-nixarchy-greetd-resume ${phase} ${unit}") (
              pkgs.lib.toList ((c.systemd.services.${unit} or { }).serviceConfig.${directive} or [ ])
            )
          ) sleepUnits;
        noResumeHooks =
          c: resumeHooks c "before" "ExecStartPre" == [ ] && resumeHooks c "after" "ExecStopPost" == [ ];
      in
      {
        on =
          sddm.programs.nixarchy.displayManagerBackend == "sddm"
          && sddm.services.displayManager.sddm.enable
          && sddm.services.displayManager.sddm.theme == "omarchy"
          && !sddm.services.greetd.enable
          && greetd.services.greetd.enable
          && !greetd.services.displayManager.sddm.enable
          && resumeHooks greetd "before" "ExecStartPre" == sleepUnits
          && resumeHooks greetd "after" "ExecStopPost" == sleepUnits
          && noResumeHooks sddm
          && noResumeHooks (greetdConfig {
            enable = false;
          })
          && greetd.services.greetd.settings.default_session.user == "greeter"
          && greetd.services.greetd.settings.terminal.vt == 1
          && greetd.services.greetd.settings.general.service == "nixarchy-greetd"
          && greetd.services.greetd.settings.default_session.service == "nixarchy-greetd-greeter"
          && !pam.allowNullPassword
          && unixAuth != [ ]
          && pkgs.lib.all (line: !(pkgs.lib.hasInfix " nullok" line)) unixAuth
          && !pam.fprintAuth
          && pam.startSession
          && pam.enableGnomeKeyring
          && pam.rules.session.nixarchy-wayland.order < pam.rules.session.systemd.order
          && marker auto == "/run/nixarchy-greetd-autologin"
          && !(mentions "Nixarchy greetd" (failedAssertions auto))
          && pkgs.lib.hasSuffix "-nixarchy-greetd-start" auto.systemd.services.greetd.serviceConfig.ExecStart
          && marker noAuto == null
          && pkgs.lib.hasSuffix "-greetd.toml" noAuto.systemd.services.greetd.serviceConfig.ExecStart
          && !(noAuto.services.greetd.settings ? initial_session)
          && mentions "programs.nixarchy.user to name a declared normal local account" (
            failedAssertions invalid
          )
          && mentions "programs.nixarchy.user to name a declared normal local account" (
            failedAssertions missing
          )
          && mentions "autoLogin.user to name a declared normal local account" (failedAssertions invalidAuto)
          && mentions "autoLogin.user to name a declared normal local account" (failedAssertions missingAuto);
        off =
          off.services.greetd.enable
          || off.services.displayManager.sddm.enable
          || off.security.pam.services ? nixarchy-greetd
          || off.security.pam.services ? nixarchy-greetd-greeter
          || !noResumeHooks off
          || mentions "Nixarchy greetd requires" (failedAssertions off);
      };

    # Quattro's after-sleep SDDM recovery on the four sleep units (#1905). The
    # two configBeside fixtures decouple the gates, which displayManager moves
    # in lockstep: a user's own SDDM, and nixarchy's option with SDDM forced off.
    sddmRecover =
      let
        hasRecovery =
          builtins.pathExists "${inputs.omarchy}/bin/omarchy-system-sddm-recover"
          || builtins.pathExists "${inputs.omarchy}/default/splash/ui/greeter.qml";
        units = [
          "systemd-suspend"
          "systemd-hibernate"
          "systemd-hybrid-sleep"
          "systemd-suspend-then-hibernate"
        ];
        hooked =
          c:
          builtins.filter (
            u:
            builtins.any (pkgs.lib.hasInfix "omarchy-sddm-recover") (
              pkgs.lib.toList ((c.systemd.services.${u} or { }).serviceConfig.ExecStopPost or [ ])
            )
          ) units;
      in
      {
        on =
          hooked (configWith {
            displayManagerBackend = "sddm";
          }) == (if hasRecovery then units else [ ])
          &&
            hooked (configBeside {
              programs.nixarchy.displayManager = false;
              services.displayManager.sddm.enable = true;
            }) == [ ]
          &&
            hooked (configBeside {
              programs.nixarchy.displayManagerBackend = "sddm";
              services.displayManager.sddm.enable = pkgs.lib.mkForce false;
            }) == [ ]
          &&
            hooked (configWith {
              displayManagerBackend = "greetd";
              user = "someone";
            }) == [ ];
        off =
          hooked (configWith {
            displayManager = false;
          }) != [ ];
      };

    # #1927: the publisher, its path unit and account exist only with a user
    # and a display manager; off covers both ways of not having them.
    greeterTheme =
      let
        has =
          c:
          c.systemd.services ? nixarchy-greeter-publish
          || c.systemd.paths ? nixarchy-greeter-publish
          || c.users.users ? nixarchy-greeter;
        all =
          c:
          c.systemd.services ? nixarchy-greeter-publish
          && c.systemd.paths ? nixarchy-greeter-publish
          && c.users.users ? nixarchy-greeter;
      in
      {
        on = all (configWith {
          displayManager = true;
          greeterThemeUser = "someone";
        });
        off =
          has (configWith {
            displayManager = true;
          })
          || has (configWith {
            displayManager = false;
            greeterThemeUser = "someone";
          });
      };

    binaryCaches = {
      on =
        builtins.elem "https://nixarchy.cachix.org"
          (configWith { binaryCaches = true; }).nix.settings.substituters;
      off =
        builtins.elem "https://nixarchy.cachix.org"
          (configWith { binaryCaches = false; }).nix.settings.substituters;
    };

    preinstalls = {
      # By pname: GNOME Disks, which both pins install. Pinta was the probe until
      # quattro 882c109 dropped it (#2281).
      on =
        builtins.any (p: (p.pname or "") == "gnome-disk-utility")
          (configWith { preinstalls = true; }).environment.systemPackages;
      off =
        builtins.any (p: (p.pname or "") == "gnome-disk-utility")
          (configWith { preinstalls = false; }).environment.systemPackages;
    };

    # Pinta ("Pinta", capitalised pname) is preinstalled exactly where the pin's base list has it (#2281).
    preinstallsPinta =
      let
        cfgOn = configWith { preinstalls = true; };
        present = builtins.any (p: (p.pname or "") == "Pinta") cfgOn.environment.systemPackages;
        listed = builtins.elem "pinta" cfgOn.programs.nixarchy.package.passthru.basePackages;
      in
      {
        on = present == listed;
        off = present != listed;
      };

    # ---- #1572: Omarchy 4.5's default apps are one switch ----
    # All seven default rows, by pname. A dropped row fails on; off uses
    # preinstalls = false. The titlebars plugin rides on the session.
    omarchyApps = {
      on =
        builtins.all (hasPname defaultMachine) omarchyAppPnames
        && !builtins.any (hasPname defaultMachine) [
          "obs-studio"
          "kdenlive"
          "xournalpp"
          "omarchy-local-ai"
        ];
      off = builtins.any (hasPname (configWith {
        preinstalls = false;
      })) omarchyAppPnames;
    };
    omarchyAppsInertWhenDisabled = {
      on = builtins.any (hasPname defaultMachine) omarchyAppPnames;
      off = builtins.any (hasPname (configWith {
        enable = false;
      })) omarchyAppPnames;
    };
    # The keyring patch is nixarchy's one global overlay; disabled, none (#2319).
    gnomeKeyringOverlayOnlyWhenEnabled = {
      on = defaultMachine.nixpkgs.overlays != [ ];
      off = nixarchyOffMachine.nixpkgs.overlays != [ ];
    };
    omarchyAppOptOut = {
      on = hasPname defaultMachine "hype";
      off = hasPname (configWith { apps.hype.enable = false; }) "hype";
    };

    titlebarsPluginFollowsTheSession = {
      on = hasPname (configWith { session = true; }) "omarchy-hyprland-titlebars";
      off = hasPname (configWith { session = false; }) "omarchy-hyprland-titlebars";
    };

    # ---- #566: the loader set, probed by entries nixpkgs' base list ----
    # lacks. nss and alsa-lib are ours alone, so a refactor that dropped the
    # deliberate list while leaving nix-ld enabled fails here -- against the
    # base set alone both probes are false. "off" is the Mode A machine,
    # where nix-ld is off and the list is empty.
    nixLdLibraries = {
      on =
        hasNixLdLib defaultMachine "nss"
        && hasNixLdLib defaultMachine "alsa-lib"
        && defaultMachine.programs.nix-ld.enable;
      off = hasNixLdLib loaderOff "nss" || loaderOff.programs.nix-ld.enable;
    };

    # envfs mounts a PATH-derived view over /bin and /usr/bin -- exactly the
    # kind of thing a Mode A machine must never grow unasked.
    envfs = {
      on = defaultMachine.services.envfs.enable;
      off = loaderOff.services.envfs.enable;
    };

    # Both halves of AppImage support: without binfmt the package is a
    # wrapper nobody knows to call, so double-clickability is the property.
    appimage = {
      on = defaultMachine.programs.appimage.enable && defaultMachine.programs.appimage.binfmt;
      off = loaderOff.programs.appimage.enable || loaderOff.programs.appimage.binfmt;
    };

    # hypr-rdp was removed in #1462. A host that still sets it must be told so
    # at evaluation, with the migration text, and a host that never set it must
    # see nothing (Mode A). Without the "off" half an assertion that always
    # fires would pass.
    hyprRdpRemoved = {
      # nixpkgs' wording and ours: an empty replacement text would still
      # pass the first.
      on =
        let
          failed = failedAssertions (configBeside {
            programs.nixarchy.services.hypr-rdp.enable = true;
          });
        in
        mentions "no longer has any effect" failed && mentions "#1462" failed;
      off = mentions "no longer has any effect" (failedAssertions defaultMachine);
    };

  };

  casesF = {
    vmPrebuild = {
      on =
        let
          cfg = configWith { vm.prebuild = [ "shell" ]; };
          cli = pkgs.lib.findFirst (
            p: (p.name or "") == "nixarchy-vm"
          ) (throw "no nixarchy-vm in systemPackages") cfg.environment.systemPackages;
          runner = inputs.self.packages.${system}.microvm-shell;
          references =
            package: text:
            let
              context = builtins.getContext text;
              drv = builtins.unsafeDiscardStringContext package.drvPath;
            in
            builtins.elem package.outputName (context.${drv}.outputs or [ ])
            && pkgs.lib.hasInfix (builtins.unsafeDiscardStringContext (toString package)) text;
        in
        cfg.programs.nixarchy.vm.prebuild == [ "shell" ]
        # Follow both store references in the scripts without building the runner.
        && references cli.prebuiltDir cli.text
        && references runner cli.prebuiltDir.buildCommand;
      off = mvOff.programs.nixarchy.vm.prebuild != [ ];
    };
    # The unfree runner exists only on a host that allows unfree (#2088).
    vmPrebuildUnfree =
      let
        inherit (pkgs) lib;
        command =
          settings:
          let
            cli = lib.findFirst (
              p: (p.name or "") == "nixarchy-vm"
            ) (throw "no nixarchy-vm") (configWith settings).environment.systemPackages;
          in
          builtins.unsafeDiscardStringContext cli.prebuiltDir.buildCommand;
        unfreeLine = settings: lib.hasInfix "/unfree/" (command settings);
        # How many different runners the plain and unfree entries of one template name.
        runners =
          template:
          lib.length (
            lib.unique (
              map (line: lib.head (lib.splitString " > " line)) (
                lib.filter (lib.hasPrefix "printf ") (
                  map lib.trim (
                    lib.splitString "\n" (command {
                      vm.prebuild = [ template ];
                    })
                  )
                )
              )
            )
          );
      in
      {
        # Only a template that probes for unfree packages has a second runner (#2387).
        # Not `shell`: both of its runners were one store path before that change too.
        on =
          unfreeLine { vm.prebuild = [ "nixarchy-desktop" ]; }
          && runners "nixarchy-desktop" == 1
          && runners "agent-claude" == 2;
        off = unfreeLine {
          vm.prebuild = [ "shell" ];
          allowUnfree = false;
        };
      };
    vmPrebuildInvalid = {
      on =
        !(builtins.tryEval (
          builtins.head
            (configWith {
              vm.prebuild = [ "not-a-real-template" ];
            }).programs.nixarchy.vm.prebuild
        )).success;
      off = false;
    };

    # ---- microvm: #221's inertness table, each row with a real off state --
    #
    # This is the check the PR body's "break it, watch it fail" argument is
    # built on. Deleting the `microvm.host.enable` line in
    # modules/services/microvm.nix (leaving the import) makes every case in
    # this group fail at once, because every one of them is a consequence of
    # that single gate rather than of anything they individually configure.
    microvmProfiles =
      let
        file = "nixarchy/microvm-profiles.json";
      in
      {
        on =
          mvPolicyOnly.environment.etc.${file}.text == builtins.toJSON { dev.tcg = pkgs.hello; }
          && !mvPolicyOnly.microvm.host.enable;
        off = mvOff.environment.etc ? ${file} || mvPolicyDisabled.environment.etc ? ${file};
      };
    microvmSecretProviders = {
      on =
        let
          policy = mvPolicyOnly.environment.etc."nixarchy/microvm-secret-providers.json";
        in
        policy.mode == "0444"
        && builtins.fromJSON policy.text == mvProviderPolicy
        && !mvPolicyOnly.microvm.host.enable;
      off =
        (mvOff.environment.etc ? "nixarchy/microvm-secret-providers.json")
        || (mvPolicyDisabled.environment.etc ? "nixarchy/microvm-secret-providers.json");
    };

    microvmHostUser = {
      on = mvOn.users.users ? microvm;
      off = mvOff.users.users ? microvm;
    };

    microvmStateDir = {
      on = mvOn.systemd.tmpfiles.settings ? "10-microvm";
      off = mvOff.systemd.tmpfiles.settings ? "10-microvm";
    };

    microvmUnits =
      let
        has =
          cfg:
          cfg.systemd.services ? "microvm-tap-interfaces@"
          && cfg.systemd.services ? "microvm-virtiofsd@"
          && cfg.systemd.targets ? microvms;
      in
      {
        on = has mvOn;
        off = has mvOff;
      };

    microvmCommand =
      let
        has = cfg: builtins.any (p: pkgs.lib.getName p == "microvm") cfg.environment.systemPackages;
      in
      {
        on = has mvOn;
        off = has mvOff;
      };

    # kvm is not in extraGroups today (modules/nixos.nix grants input and,
    # conditionally, docker -- never kvm), so this is a real pair: the group
    # is a capability nobody asked for on a machine that never declared a
    # sandbox, the same argument modules/nixos.nix already makes for docker.
    microvmKvmGroup = {
      on = builtins.elem "kvm" (mvOn.users.users.someone.extraGroups or [ ]);
      off = builtins.elem "kvm" (mvOff.users.users.someone.extraGroups or [ ]);
    };

    # Every field below compares the "sandbox" machine, which set the field
    # explicitly, against "plain", which left it at its default -- both from
    # the SAME evaluation of mvOn, so what is measured is that the value
    # actually follows what was declared rather than a hardcoded default
    # that happens to read true once.
    microvmAutostart = {
      on = mvOn.microvm.vms.sandbox.autostart == false;
      off = mvOn.microvm.vms.plain.autostart == false;
    };

    microvmMemory = {
      on = (mvVm mvOn "sandbox").microvm.mem == 4096;
      off = (mvVm mvOn "plain").microvm.mem == 4096;
    };

    microvmCores = {
      on = (mvVm mvOn "sandbox").microvm.vcpu == 3;
      off = (mvVm mvOn "plain").microvm.vcpu == 3;
    };

    microvmShare = {
      on = builtins.elem "extra" (map (s: s.tag) (mvVm mvOn "sandbox").microvm.shares);
      off = builtins.elem "extra" (map (s: s.tag) (mvVm mvOn "plain").microvm.shares);
    };

    # A typo in `template` has to fail the rebuild, not produce a machine
    # that never boots -- data/microvm-templates.nix's own catalogue is
    # exactly the enum modules/services/microvm.nix draws from.
    microvmTemplate = {
      on = mvTemplateOk.success;
      off = mvTemplateBad.success;
    };

    # #1083: a Mode A user's own microvm.vms keep upstream's host on, whatever
    # nixarchy's service says; with no vms at all it stays off.
    microvmModeAKeepsHost = {
      on =
        (modeAOff.extendModules { modules = [ { microvm.vms.mine = { }; } ]; }).config.microvm.host.enable;
      off = modeAOff.config.microvm.host.enable;
    };

    # #1083: nixarchy off defines no programs.hyprland.package, so it sits at
    # nixpkgs' option default (priority 1500), not hyprwm's mkDefault (1000).
    hyprlandModeAUntouched = {
      on = modeAOff.options.programs.hyprland.package.highestPrio >= 1500;
      off = adopter.options.programs.hyprland.package.highestPrio >= 1500;
    };

    # #1083: a machine's own services.openssh.enable evaluates and wins; plain
    # assignment used to make it a conflicting-definition error.
    microvmSshYields =
      let
        r = builtins.tryEval (mvVm mvOn "ownssh").services.openssh.enable;
      in
      {
        on = r.success && r.value;
        off = (mvVm mvOn "plain").services.openssh.enable;
      };

    # preinstallsExclude is the per-application half of preinstalls, and the
    # only removal path for an app the selection does not carry. Both ways:
    # GNOME Disks is there by default and gone when named.
    preinstallsExclude = {
      on =
        !(builtins.any (p: (p.pname or "") == "gnome-disk-utility")
          (configWith { preinstallsExclude = [ "gnome-disk-utility" ]; }).environment.systemPackages
        );
      off =
        !(builtins.any (p: (p.pname or "") == "gnome-disk-utility")
          (configWith { preinstallsExclude = [ ]; }).environment.systemPackages
        );
    };

    # bootSplash, which is three-valued rather than a switch. The half that
    # matters is `force`: it has to beat a theme set at normal priority, which
    # is what stylix does and what sends people reaching for mkForce on
    # boot.plymouth.theme alone -- a build failure, because themePackages then
    # does not contain what the name points at.
    bootSplash = {
      on = (configWith { bootSplash = "force"; }).boot.plymouth.theme == "omarchy";
      off = (configWith { bootSplash = "off"; }).boot.plymouth.theme == "omarchy";
    };

    # The input method, which is not an option of ours but a default we set on
    # someone else's. GNOME's desktop-manager module sets the same option to
    # "ibus" at mkDefault; when this module matched that priority the two tied
    # and a host running both failed to evaluate at all -- not a wrong value, no
    # value. So the assertion is that another module's mkDefault wins outright,
    # and that fcitx5 still lands on a host with no other opinion.
    inputMethod = {
      on = defaultMachine.i18n.inputMethod.type == "fcitx5";
      off =
        (configBeside {
          i18n.inputMethod.type = pkgs.lib.mkDefault "ibus";
        }).i18n.inputMethod.type == "fcitx5";
    };

    # Mode A: the addon list is ours only while nixarchy is on.
    inputMethodAddons = {
      on =
        let
          addonNames = builtins.listToAttrs (
            map (p: {
              name = p.pname or "";
              value = true;
            }) defaultMachine.i18n.inputMethod.fcitx5.addons
          );
        in
        pkgs.lib.all (n: addonNames ? ${n}) [
          "fcitx5-mozc"
          "fcitx5-hangul"
          "fcitx5-chewing"
          "fcitx5-table-extra"
          "fcitx5-chinese-addons"
        ];
      off = nixarchyOffMachine.i18n.inputMethod.fcitx5.addons != [ ];
    };

    # nixarchy allows unfree because most of the Install menu is unfree. The
    # half worth testing is the other one: a user who wants nixpkgs' own policy
    # back must be able to have it.
    #
    # This case exists because the first attempt did not work at all. mkDefault
    # on nixpkgs.config.allowUnfree never resolves -- nixpkgs.config is a
    # free-form attribute set, so the override attrset is stored verbatim and
    # nixpkgs receives a set where it wants a bool. Nothing else would have
    # caught that; the module still evaluated.
    allowUnfree = {
      on = defaultMachine.nixpkgs.config.allowUnfree or false;
      off = (configWith { allowUnfree = false; }).nixpkgs.config.allowUnfree or false;
    };

    viCommand =
      let
        hasVi = c: pkgs.lib.any (p: (p.name or "") == "vi") c.environment.systemPackages;
      in
      {
        on = hasVi defaultMachine;
        off = hasVi (configWith {
          enable = false;
        });
      };

    browserThemeUser = {
      # null is the default, so this one reads the other way round: the rules
      # appear when a user is named.
      on =
        builtins.any (r: pkgs.lib.hasInfix "chromium/policies" r)
          (configWith { browserThemeUser = "someone"; }).systemd.tmpfiles.rules;
      off =
        builtins.any (r: pkgs.lib.hasInfix "chromium/policies" r)
          (configWith { browserThemeUser = null; }).systemd.tmpfiles.rules;
    };

  };

  casesG = {
    chromiumRuntimeCleanup =
      let
        rules = [
          "x /tmp/org.chromium.Chromium.*"
          "x /tmp/.com.google.Chrome.*"
          "x /tmp/com.google.Chrome.*"
        ];
      in
      {
        on = builtins.all (rule: builtins.elem rule defaultMachine.systemd.tmpfiles.rules) rules;
        off = builtins.any (rule: builtins.elem rule modeAOff.config.systemd.tmpfiles.rules) rules;
      };

    # ---- #1577: Omarchy's local model runner, both ways ----
    agentLocalGroups = {
      on = agentLocalGroups agentLocalAmd;
      off = agentLocalGroups agentLocalOff;
    };
    agentLocalMemlockLogin = {
      on = agentLocalMemlock agentLocalAmd;
      off = agentLocalMemlock agentLocalOff;
    };
    agentLocalEngine = {
      on = hasPname agentLocalAmd "omarchy-local-ai";
      off = hasPname agentLocalOff "omarchy-local-ai";
    };
    agentLocalVerifyMarker = {
      on = agentLocalAmd.environment.etc ? "nixarchy/agent-local";
      off = agentLocalOff.environment.etc ? "nixarchy/agent-local";
    };
    agentLocalPodman = {
      on = agentLocalAmd.virtualisation.podman.enable;
      off = agentLocalOff.virtualisation.podman.enable;
    };
    # No NVIDIA driver declared (amdgpu): no CDI generator, which nixpkgs would assert on.
    agentLocalToolkitOnNvidia = {
      on = agentLocalNvidia.hardware.nvidia-container-toolkit.enable;
      off = agentLocalAmd.hardware.nvidia-container-toolkit.enable;
    };
    agentLocalToolkitOnDatacenter = {
      on = agentLocalDatacenter.hardware.nvidia-container-toolkit.enable;
      off = agentLocalOff.hardware.nvidia-container-toolkit.enable;
    };
    # The user's own `false` wins over our mkDefault, and says so.
    agentLocalToolkitTheirs = {
      on =
        !agentLocalToolkitOff.hardware.nvidia-container-toolkit.enable
        && agentLocalWarned agentLocalToolkitOff;
      off = agentLocalWarned agentLocalNvidia || agentLocalWarned agentLocalAmd;
    };
    # ---- #622: the cache appears on the NVIDIA path and nowhere else ----
    cudaCacheSubstituter = {
      on = builtins.elem cudaUrl nvidiaHost.nix.settings.substituters;
      # A machine with no NVIDIA card declared. Same option, same default --
      # the gate is the hardware the configuration claims.
      off = builtins.elem cudaUrl defaultMachine.nix.settings.substituters;
    };
    cudaCacheKey = {
      on = builtins.elem cudaKey nvidiaHost.nix.settings.trusted-public-keys;
      off = builtins.elem cudaKey nvidiaDeclined.nix.settings.trusted-public-keys;
    };
    # binaryCaches = false has to take this one with it, or "trust neither"
    # quietly became "trust one of the three".
    cudaCacheFollowsBinaryCaches = {
      on = builtins.elem cudaUrl nvidiaHost.nix.settings.substituters;
      off = builtins.elem cudaUrl cachesDeclined.nix.settings.substituters;
    };

    # ---- #624: the weights move, and everything that has to move with them --
    ollamaModelsDir = {
      on = aiModels.services.ollama.modelsDir == "/mnt/big/ollama/models";
      off = aiPlain.services.ollama.modelsDir == "/mnt/big/ollama/models";
    };
    # The variable the server actually reads, derived by the NixOS module from
    # the option above. Asserted separately because "the option is set" and
    # "the process is told" are two claims, and the rename shim between
    # `models` and `modelsDir` is exactly where they came apart for people.
    ollamaModelsEnv = {
      on = (aiModels.systemd.services.ollama.environment.OLLAMA_MODELS or "") == "/mnt/big/ollama/models";
      off = (aiPlain.systemd.services.ollama.environment.OLLAMA_MODELS or "") == "/mnt/big/ollama/models";
    };
    # Without this the unit does not start: ReadWritePaths on a path that does
    # not exist fails the mount namespace, and the journal blames a path the
    # configuration plainly names.
    ollamaModelsDirCreated = {
      on = hasModelsRule aiModels;
      off = hasModelsRule aiPlain;
    };
    # And the rule needs an owner that exists. A DynamicUser's uid is
    # allocated at start, so a directory outside the StateDirectory cannot
    # belong to it.
    ollamaStaticUser = {
      on = aiModels.services.ollama.user != null;
      off = aiPlain.services.ollama.user != null;
    };
    hfHomeSessionVar = {
      on = (aiModels.environment.sessionVariables.HF_HOME or "") == "/mnt/big/huggingface";
      off = aiPlain.environment.sessionVariables ? HF_HOME;
    };

    # ---- #625: Open WebUI, opt-in, and inert until it is asked for ----
    webuiUnit = {
      on = webuiOn.systemd.services ? open-webui;
      off = webuiOff.systemd.services ? open-webui;
    };
    # Upstream keeps its telemetry-off settings in the option DEFAULT of
    # `environment`, and an option default is replaced wholesale the moment
    # anything defines the option. So a module that adds one variable there
    # turns analytics back on unless it restates them -- silently, which is
    # why this is a case rather than a comment.
    webuiTelemetryOff = {
      on = (webuiOn.services.open-webui.environment.ANONYMIZED_TELEMETRY or "") == "False";
      off = webuiOff.services.open-webui.environment ? OLLAMA_API_BASE_URL;
    };
    webuiBeside = {
      on = webuiBeside.on == "http://remote:11434";
      off = webuiBeside.off == "http://remote:11434";
    };
    tailscaleTrust = {
      on = builtins.elem "ts0" tailscaleTrustIface.on;
      off = builtins.elem "ts0" tailscaleTrustIface.off;
    };
    opensshPasswordsOff = {
      on = !opensshMenu.PasswordAuthentication && !opensshMenu.KbdInteractiveAuthentication;
      off =
        !(opensshPlain.PasswordAuthentication && opensshPlain.KbdInteractiveAuthentication)
        || !(opensshModeA.PasswordAuthentication && opensshModeA.KbdInteractiveAuthentication);
    };
    fleetDelayBeside = {
      on = fleet.delayTheirs == "10min";
      off = fleet.on.system.autoUpgrade.randomizedDelaySec == "10min";
    };

    # sops-nix is imported by every nixarchy machine and must do nothing
    # until a secret is declared. See sopsOff/sopsOn below for why this is
    # asserted rather than assumed.
    sops = {
      on = hasSops sopsOn;
      off = hasSops sopsOff;
    };

    dockerProfileDefaultWins =
      let
        c =
          (adopter.extendModules {
            modules = [ { virtualisation.docker.enable = pkgs.lib.mkDefault true; } ];
          }).config;
        tried = builtins.tryEval (
          c.virtualisation.docker.enable && !c.virtualisation.docker.rootless.enable
        );
      in
      {
        on = tried.success && tried.value;
        off = defaultMachine.virtualisation.docker.enable;
      };

    themeEngineUser =
      let
        tried = builtins.tryEval defaultMachine.programs.nixarchyThemeEngine.user;
        targets = omathemeMachine.programs.nixarchyThemeEngine.targets;
        editor = omathemeMachine.home-manager.users.someone.xdg.dataFile;
        explicit = configBeside {
          programs.nixarchy.user = "someone";
          programs.nixarchyThemeEngine.targets = {
            thunderbird = true;
            vesktop = true;
            bash = false;
            zsh = false;
            fish = false;
            starship = false;
          };
          home-manager.users.someone.home.sessionVariables.STARSHIP_CONFIG =
            "/home/someone/custom-starship.toml";
        };
        chosen = explicit.programs.nixarchyThemeEngine.targets;
        user = explicit.home-manager.users.someone;
        hasThemeHook = pkgs.lib.hasInfix "_hyprchroma_shell_refresh";
      in
      {
        on =
          tried.success
          && tried.value == "omarchy"
          && omathemeMachine.programs.nixarchyThemeEngine.user == "someone"
          && !targets.thunderbird
          && !targets.vesktop
          && !targets.qtKde
          && !editor."nvim/site/plugin/nixarchy-theme.lua".force
          && !editor."nvim/site/colors/omarchy.lua".force
          && chosen.thunderbird
          && chosen.vesktop
          && !chosen.starship
          && !(hasThemeHook user.programs.bash.bashrcExtra)
          && !(hasThemeHook user.programs.zsh.initContent)
          && !(hasThemeHook user.programs.fish.interactiveShellInit)
          && !(user.home.activation ? nixarchyThemeEngineShell);
        off = defaultMachine.programs.nixarchyThemeEngine.enable;
      };

    omarchyUserUnitConditions =
      let
        units = [
          "omarchy-sleep-lock"
          "omarchy-crash-watch"
          "omarchy-recover-internal-monitor"
          "omarchy-fcitx5"
        ];
        svcs = defaultMachine.systemd.user.services;
      in
      {
        # The pre-session unit runs before the compositor exists, so it must
        # carry NO session-variable gate: one would skip it at every login.
        on = builtins.all (
          u:
          (svcs.${u}.unitConfig.ConditionEnvironment or "")
          == (if u == "omarchy-recover-internal-monitor" then "" else "HYPRLAND_INSTANCE_SIGNATURE")
          && (svcs.${u}.unitConfig.ConditionUser or "") == "!@system"
        ) units;
        off = builtins.any (
          u:
          (svcs.${u}.unitConfig.ConditionEnvironment or "") == "WAYLAND_DISPLAY"
          || loaderOff.systemd.user.services ? ${u}
        ) units;
      };

    flakeSafeDirectoryUsesGitConfig =
      let
        script = defaultMachine.system.activationScripts.nixarchyFlakeSafeDirectory;
      in
      {
        on =
          pkgs.lib.hasInfix "# Written by programs.nixarchy. Do not edit; see modules/nixos.nix." script
          && pkgs.lib.hasInfix "git config --file /var/lib/nixarchy/gitconfig-flake.tmp safe.directory" script;
        off =
          pkgs.lib.hasInfix "directory = $nixarchy_flake_resolved" script
          || loaderOff.system.activationScripts ? nixarchyFlakeSafeDirectory;
      };
  };

  # Every Install row upstream offers, checked against what the selection
  # covers -- so a row added by an Omarchy bump cannot quietly go unmapped.
  #
  # The exceptions are listed rather than counted, because "how many are
  # unmapped" is a number that drifts silently and "which ones, and why" is
  # a decision someone made. Each of these is either not an application at
  # all, or a known gap the README names.
  # The menu file. Parsed in the builder rather than here: stripping JSONC
  # comments with string functions in Nix got the indented ones wrong and fed
  # builtins.fromJSON something that was still commented. Python has a parser;
  # this file does not need a second one.
  menuFile = "${nixarchyPkgs.omarchy}/share/omarchy/default/omarchy/omarchy-menu.jsonc";

  # An upstream Install row is "mapped" if data/apps.nix answers for it OR
  # data/services.nix does. Both are now real answers: tailscale moved from
  # one to the other when it gained a module, and the row went with it. A
  # check that knew only about apps would have called that unmapped and been
  # wrong -- the row is wired, just not by the file it used to be wired by.
  # A row marked edge = "only"/"absent" exists in one Omarchy pin's menu only (#1752).
  inactiveEdge =
    if import ../pkgs/omarchy/is-quattro.nix pkgs.lib nixarchyPkgs.omarchy.version then
      "absent"
    else
      "only";
  activeRow =
    r:
    let
      edge = if builtins.isAttrs r then r.edge or null else null;
    in
    assert pkgs.lib.assertMsg (builtins.elem edge [
      null
      "only"
      "absent"
    ]) "a menu row's edge marker must be \"only\" or \"absent\", not ${builtins.toJSON edge}";
    edge != inactiveEdge;

  mappedRows =
    pkgs.lib.mapAttrsToList (_: a: a.menuId) (
      pkgs.lib.filterAttrs (_: a: a ? menuId && activeRow a) (import ../data/apps.nix)
    )
    ++ pkgs.lib.mapAttrsToList (_: s: s.menuId) (pkgs.lib.filterAttrs (_: s: s ? menuId) services);

  # menuId=binary=id, for every `ours` app with an Install row. The binary is
  # read off the flake's own package -- meta.mainProgram, falling back to the
  # app id the way modules/apps.nix does -- so this is ground truth for the
  # row's "already installed" dim probe: the command the package actually
  # puts on PATH, not whatever a lookup in plain nixpkgs answers. Plain
  # nixpkgs cannot answer for these at all (the module's pkgs carries no
  # nixarchy overlay), which is exactly the bug this feeds coverage.py to
  # catch: a probe that falls back to `command -v zen` for a package whose
  # only binary is zen-beta, so the row never dims on a machine that has it.
  oursBinaries =
    pkgs.lib.mapAttrsToList
      (
        name: app:
        let
          probe = builtins.tryEval (inputs.self.packages.${system}.${app.attr}.meta.mainProgram or name);
        in
        "${app.menuId}=${if probe.success then probe.value else name}=${name}"
      )
      (
        pkgs.lib.filterAttrs (_: a: (a.ours or false) && a ? menuId && a ? attr) (import ../data/apps.nix)
      );

  # Rows that are actions rather than applications, plus the gaps the README
  # names. Fonts go through omarchy-install-font and the Arch-name map; the
  # four gaming rows and three frameworks are documented as needing a hand.
  # Rows that are actions rather than applications, and the gaps the README
  # names.
  #
  # data/menu-exceptions.nix, not a list here, because
  # .github/scripts/check-menu-mapping.py asks the same question and this file
  # used to carry its own copy of the answer. Recording a decision then
  # satisfied one gate and left the other red on the same row -- which is what
  # the Omarchy 4.0.3 bump ran into, and it read as two problems when it was
  # one. One file, two readers.
  #
  # The reason strings are not used here; this check only needs the set. They
  # are read by a human at review time, and the mapping script refuses an
  # exception that carries none.
  notApps = builtins.attrNames (
    pkgs.lib.filterAttrs (_: activeRow) (import ../data/menu-exceptions.nix)
  );

  # The built reference machine, for the things that are facts about a system
  # rather than about an option.
  vm = inputs.self.nixosConfigurations.vm.config.system.build.toplevel;

  # Mode A, as a machine rather than as an argument: nixosModules.nixarchy
  # imported into a configuration somebody already runs, with nothing of
  # installer/host.nix in it. The minimum that evaluates -- a root filesystem
  # and a stateVersion -- because everything else would be this test asserting
  # its own fixture. #583 uses it for the half that matters: what an adopter
  # does NOT get.
  adopter = inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    modules = [
      inputs.self.nixosModules.nixarchy
      {
        programs.nixarchy.enable = true;
        boot.loader.grub.enable = false;
        fileSystems."/" = {
          device = "/dev/null";
          fsType = "ext4";
        };
        system.stateVersion = "25.05";
      }
    ];
  };

  # Mode A with nixarchy switched OFF: the module imported into somebody's own
  # configuration and nothing enabled. What that must leave alone (#1083).
  modeAOff = inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    modules = [
      inputs.self.nixosModules.nixarchy
      {
        boot.loader.grub.enable = false;
        fileSystems."/" = {
          device = "/dev/null";
          fsType = "ext4";
        };
        system.stateVersion = "25.05";
      }
    ];
  };

  # ---- the boot splash is ours ------------------------------------------
  #
  # #46's acceptance, in the one place that can hold it: "no Omarchy artwork
  # is reachable from the ISO or the installed boot splash". That issue was
  # closed once on the strength of a claim that it was not, while five
  # upstream assets still were -- so this reads the built theme directory
  # rather than the source that produces it.
  #
  # Two directories, because they are two code paths and the acceptance names
  # both: modules/nixos.nix puts the omarchy package in
  # boot.plymouth.themePackages, installer/cd.nix puts nixarchy-plymouth
  # there. Each is resolved through the plymouth module's own themesEnv --
  # environment.etc."plymouth/themes" is the same buildEnv the initrd theme
  # directory is copied out of, so this is what boots, not what was asked for.
  #
  # pkgs/omarchy/default.nix already fails the BUILD if a branded asset comes
  # out byte-identical to upstream's. This is the other half of the same
  # promise and it cannot be answered there: a theme whose every file is ours
  # proves nothing if the machine is pointed at a different theme, and the ISO
  # spent this entire issue pointed at no theme at all.
  #
  # Guarded on `enable`, because environment.etc."plymouth/themes" does not
  # exist when the plymouth module is off -- and a splash that is off is
  # exactly the state this issue sat in for the live image, so it has to reach
  # the message below rather than die in evaluation with a missing attribute.
  splashPaths =
    cfg:
    if cfg.boot.plymouth.enable then
      "${cfg.environment.etc."plymouth/themes".source}/${cfg.boot.plymouth.theme}"
    else
      "/plymouth-is-not-enabled";

  installedSplash = defaultMachine;
  isoSplash = inputs.self.nixosConfigurations.iso-net.config;

  legacyIso =
    offline:
    inputs.self.lib.mkUserIso {
      flake = inputs.self;
      host = "reference";
      inherit offline;
    };

  # ---- nixarchy does not delete software somebody installed ----
  #
  # uninstallUnmanaged removes every Flatpak the configuration does not
  # declare, including ones installed by hand. It is a real thing to want and
  # it must never arrive by accident, so the default is asserted rather than
  # trusted: this is precisely the kind of default that gets flipped later by
  # someone tidying up who does not know what it costs.
  #
  # Both ends. The nixarchy option is what a person sets; the upstream option
  # is what actually decides, and a passthrough that silently stopped passing
  # would leave the first reading false while the second did the deleting.
  flatpakDefaults = {
    ours = defaultMachine.programs.nixarchy.flatpaks.uninstallUnmanaged;
    theirs = defaultMachine.services.flatpak.uninstallUnmanaged;
    # And that asking for it works, or the option is decoration.
    onWhenAsked =
      (configWith { flatpaks.uninstallUnmanaged = true; }).services.flatpak.uninstallUnmanaged;
  };

  # ---- the reference account can actually be logged into ----------------
  #
  # nixosConfigurations.reference is the machine the ISO seeds and the one an
  # offline install copies (#436). Its account had NO password of any kind --
  # hashedPassword, hashedPasswordFile and initialPassword all null -- which is
  # harmless while every install evaluates the user's own configuration.nix,
  # and a LOCKOUT the moment one installs the reference closure instead.
  #
  # A machine that boots to a login prompt nobody can answer is the worst
  # outcome an installer has, so it is asserted rather than remembered.
  referencePassword =
    inputs.self.nixosConfigurations.reference.config.users.users.omarchy.hashedPasswordFile or null;

  # ---- the fleet option, both ways --------------------------------------
  #
  # Both ends again. What a person sets is programs.nixarchy.fleet; what
  # decides is system.autoUpgrade, and a passthrough that quietly stopped
  # passing would leave a fleet that reads as enabled and never pulls.
  #
  # The off case is the one that matters most here: this is the only option in
  # nixarchy that can revert somebody's unpushed work, so a machine that did
  # not ask for it must not acquire a timer.
  fleet = rec {
    offByDefault = defaultMachine.system.autoUpgrade.enable;
    on = configWith {
      fleet = {
        enable = true;
        url = "github:me/config";
      };
    };
    beside = configBeside {
      programs.nixarchy.fleet = {
        enable = true;
        url = "github:me/config";
      };
      system.autoUpgrade.randomizedDelaySec = "10min";
    };
    onWhenAsked = on.system.autoUpgrade.enable;
    url = on.system.autoUpgrade.flake;
    # A laptop asleep at 03:00 never catches up without this.
    persistent = on.system.autoUpgrade.persistent;
    # The whole reason the option exists rather than raw autoUpgrade: an
    # upgrade that starts failing must leave a mark, or the fleet stops
    # converging and looks exactly like a fleet that is up to date.
    onFailure = on.systemd.services.nixos-upgrade.unitConfig.OnFailure or "";
    delayTheirs = beside.system.autoUpgrade.randomizedDelaySec;
    # No url at all must reach fleet's own assertion, not nix's "used but not
    # defined" (#1274). Forcing the assertions is what throws without a default.
    noUrlRefused =
      builtins.any (a: !a.assertion && pkgs.lib.hasInfix "fleet.url is empty" a.message)
        (configWith { fleet.enable = true; }).assertions;
  };

  # ---- the single-machine unattended update, both ways -------------------
  #
  # fleet's sibling and the mirror of its risk. fleet reverts unpushed work;
  # this one DEPLOYS it -- /etc/nixos is a git repository somebody edits by
  # hand, so an unattended rebuild of a dirty tree ships whatever was
  # half-finished when they walked away, at 03:00, with nobody watching.
  #
  # So the off case is again the one that matters, and the dirty guard is
  # asserted by its presence in the script: a refactor that dropped it would
  # leave a module that still works, still updates, and quietly acquires the
  # one behaviour it was written to prevent.
  autoUpdate = rec {
    offByDefault = defaultMachine.systemd.timers ? nixarchy-auto-update;
    on = configWith {
      autoUpdate = {
        enable = true;
        dates = "Sun 04:00";
      };
    };
    onWhenAsked = on.systemd.timers ? nixarchy-auto-update;
    dates = on.systemd.timers.nixarchy-auto-update.timerConfig.OnCalendar or "";
    persistent = on.systemd.timers.nixarchy-auto-update.timerConfig.Persistent or false;
    script = on.systemd.services.nixarchy-auto-update.script or "";
    onFailure = on.systemd.services.nixarchy-auto-update.unitConfig.OnFailure or "";
  };

  # ---- devenv, both halves --------------------------------------------
  #
  # The half that breaks quietly is "off". devenv is a package plus a line in
  # three shell rcs plus a substituter, and each of those three arrives through
  # a different mechanism -- so "it did not turn on" is loud, and "it turned on
  # for someone who never asked" is silent. Mode A is the case: importing
  # nixosModules.nixarchy must add no devenv, no hook line in any shell, and
  # above all no substituter, because a substituter is trust granted without a
  # conflict to warn anyone.
  #
  # zsh and fish are enabled explicitly here because the module gates their
  # hooks on the shell actually existing. Without that, the on case would read
  # the same as the off case for two of the three shells and prove nothing.
  devenvOff = defaultMachine;

  devenvOn = configBeside {
    programs = {
      nixarchy.services.devenv.enable = true;
      zsh.enable = true;
      fish.enable = true;
    };
  };

  # The cache is a separate decision from the package. Someone who set
  # binaryCaches = false said something about whose builds they run, and
  # enabling devenv must not walk that back.
  devenvNoCache = configBeside {
    programs.nixarchy = {
      binaryCaches = false;
      services.devenv.enable = true;
    };
  };

  hasDevenv = cfg: builtins.any (p: (p.pname or "") == "devenv") cfg.environment.systemPackages;
  hasCache = cfg: builtins.elem "https://devenv.cachix.org" cfg.nix.settings.substituters;
  hookIn = text: pkgs.lib.hasInfix "devenv hook" text;

  # ---- boxes, both halves (#257) --------------------------------------
  #
  # More reaches across than devenv does: turning services.boxes.enable on
  # crosses into Home Manager, which nothing else in this file evaluates.
  # Every effect the option has, measured both ways -- the shape #221 set
  # for microvm.host.enable:
  #
  #   | | enable = false | enable = true, one machine |
  #   |---|---|---|
  #   | virtualisation.podman.enable | false | true |
  #   | programs.distrobox.containers | { } | populated |
  #   | distrobox-home-manager systemd unit | absent | absent (forced off) |
  #   | distrobox in environment.systemPackages | absent | present |
  #   | distrobox in home.packages | absent | absent (package = null) |
  #
  # The systemd-unit row is the one that matters most: Home Manager's own
  # default for enableSystemdUnit is `containers != { } && package != null`,
  # which is true the moment a machine is declared -- so "on" has to prove
  # the unit is STILL absent, not just that "off" is quiet.
  boxesUser = "tester";

  # `extra` is one more NixOS module, for #766 PR C's podman machines: they need
  # `virtualisation.podman`, which configNamed cannot set, and this builder
  # already nests Home Manager the way a real machine does.
  boxesConfig = boxesConfigWith { };
  boxesConfigWith =
    extra: enable:
    (inputs.nixpkgs.lib.nixosSystem {
      inherit system;
      modules = [
        inputs.self.nixosModules.nixarchy
        inputs.home-manager.nixosModules.home-manager
        {
          programs.nixarchy = {
            enable = true;
            services.boxes = {
              inherit enable;
            }
            // pkgs.lib.optionalAttrs enable {
              machines.dev.image = "archlinux:latest";
            };
          };
          users.users.${boxesUser}.isNormalUser = true;
          home-manager.users.${boxesUser} = {
            imports = [ inputs.self.homeManagerModules.nixarchy ];
            home.stateVersion = "25.05";
            programs.nixarchy.enable = true;
          };
        }
        {
          boot.loader.grub.device = "/dev/sda";
          fileSystems."/" = {
            device = "/dev/sda1";
            fsType = "ext4";
          };
          system.stateVersion = "25.05";
        }
        extra
      ];
    }).config;

  boxesOff = boxesConfig false;
  boxesOn = boxesConfig true;

  # #802: the Dev environments panel follows the devenv service, so the pair
  # that proves it needs a home-manager user on both sides. Bound once each
  # (#747): every machine here is a full NixOS evaluation.
  devenvPanelUser = "devtester";
  devenvPanelConfig =
    enable:
    (inputs.nixpkgs.lib.nixosSystem {
      inherit system;
      modules = [
        inputs.self.nixosModules.nixarchy
        inputs.home-manager.nixosModules.home-manager
        {
          programs.nixarchy = {
            enable = true;
            services.devenv.enable = enable;
          };
          users.users.${devenvPanelUser}.isNormalUser = true;
          home-manager.users.${devenvPanelUser} = {
            imports = [ inputs.self.homeManagerModules.nixarchy ];
            home.stateVersion = "25.05";
            programs.nixarchy.enable = true;
          };
        }
        {
          boot.loader.grub.device = "/dev/sda";
          fileSystems."/" = {
            device = "/dev/sda1";
            fsType = "ext4";
          };
          system.stateVersion = "25.05";
        }
      ];
    }).config;

  devenvPanelOff = devenvPanelConfig false;
  devenvPanelOn = devenvPanelConfig true;
  homeOfDevenv = cfg: cfg.home-manager.users.${devenvPanelUser};
  # The CLI `nixarchy dev` dispatches to, on the session PATH exactly where
  # the panel is.
  hasDevenvCli = h: builtins.any (p: (p.pname or p.name or "") == "nixarchy-devenv") h.home.packages;
  # #766 PR C: the two machines podman adds, bound once each (#747 -- every
  # machine here is a full NixOS eval inside the 11.5 GB check). Podman on by
  # itself, and Boxes on with podman forced back off.
  podmanOnly = boxesConfigWith { virtualisation.podman.enable = true; } false;
  boxesNoPodman = boxesConfigWith { virtualisation.podman.enable = pkgs.lib.mkForce false; } true;
  installsPodman = cfg: (homeOfBoxes cfg).programs.nixarchy.plugins ? "nixarchy.podman";
  hasPodmanRow =
    cfg:
    builtins.fromJSON cfg.environment.etc."nixarchy/omarchy-menu.jsonc".source.overrideSpec.text
      ? "trigger.podman";

  menuSpec =
    cfg: builtins.fromJSON cfg.environment.etc."nixarchy/omarchy-menu.jsonc".source.overrideSpec.text;
  homeOfBoxes = cfg: cfg.home-manager.users.${boxesUser};
  hasDistrobox = list: builtins.any (p: (p.pname or "") == "distrobox") list;

  # ---- sops-nix, imported by everyone and doing nothing --------------
  #
  # #155 adopted a declarative secrets mechanism (hypr-rdp, its first user,
  # was removed in #1462; sops-nix stays, for nixarchy-secret). That decision
  # put an upstream module into EVERY nixarchy machine, including every
  # Mode A machine that will never declare a secret -- so what has to
  # be asserted is that the module is inert, not that it works.
  #
  # Inertness here is upstream's promise, not ours: sops-nix gates both
  # halves of its config on `sops.secrets != {}` and `sops.templates != {}`.
  # A promise made by someone else's module is exactly the kind a version
  # bump can withdraw quietly, and the failure would be silent -- an
  # activation script and a systemd unit appearing on machines that never
  # asked for secrets. Nothing else in this repo would notice.
  sopsOff = defaultMachine;

  # The other half, so that the case above measures inertness rather than an
  # import that never worked. validateSopsFiles is off because there is no
  # encrypted file here to validate, and a key source is named so this reads
  # as a machine someone actually configured.
  sopsDecl = {
    validateSopsFiles = false;
    age.keyFile = "/var/lib/sops-nix/key.txt";
    defaultSopsFile = ./options.nix;
    secrets.a-secret = { };
  };
  sopsOn = configBeside { sops = sopsDecl; };

  # Which of the two activation paths upstream picks depends on whether the
  # machine uses systemd-sysusers or userborn, so asking for one of them by
  # name would assert the wrong thing on the other kind of machine.
  hasSops =
    cfg: (cfg.systemd.services ? sops-install-secrets) || (cfg.system.activationScripts ? setupSecrets);

  failedAssertions = cfg: map (a: a.message) (builtins.filter (a: !a.assertion) cfg.assertions);

  mentions = needle: msgs: builtins.any (m: pkgs.lib.hasInfix needle m) msgs;

  homeAppsText = defaultMachine.environment.etc."nixarchy/home-apps-template.nix".text;
  homeAppsFile =
    homeFile:
    builtins.toFile "nixarchy-apps.nix" (
      # Both files are created by toFile now; its text cannot carry a store reference.
      pkgs.lib.replaceStrings
        [ "@USER@" "@IMPORTS@" "./nixarchy/home.nix" ]
        [ "alice" "" (builtins.unsafeDiscardStringContext (toString homeFile)) ]
        homeAppsText
    );
  helloHome = builtins.toFile "home-hello.nix" ''
    { pkgs, pkgsOther, ... }: {
      home.packages = [ pkgs.hello ];
      # Records what the scoped argument was, so the null case is read, not assumed.
      home.sessionVariables.NIXARCHY_PKGS_OTHER = if pkgsOther == null then "null" else "set";
    }
  '';
  otherHelloHome = builtins.toFile "home-other-hello.nix" ''
    { pkgs, pkgsOther, ... }: { home.packages = [ pkgsOther.hello ]; }
  '';
  homeAppsConfig =
    {
      useGlobalPkgs ? true,
      aliceUser ? true,
      aliceHome ? true,
      otherChannel ? false,
    }:
    (inputs.nixpkgs.lib.nixosSystem {
      inherit system;
      modules = [
        inputs.self.nixosModules.nixarchy
        inputs.home-manager.nixosModules.home-manager
        (homeAppsFile (if otherChannel then otherHelloHome else helloHome))
        {
          programs.nixarchy.enable = true;
          programs.nixarchy.otherChannel.flake = if otherChannel then inputs.nixpkgs.outPath else null;
          home-manager = {
            inherit useGlobalPkgs;
            # A shared module supplies stateVersion, so a user with no configuration
            # of their own still evaluates and only configuredElsewhere refuses.
            sharedModules = pkgs.lib.optional (!aliceHome) { home.stateVersion = "25.05"; };
            users = {
              bob.home.stateVersion = "25.05";
            }
            // pkgs.lib.optionalAttrs aliceHome {
              alice.home.stateVersion = "25.05";
            };
          };
          users.users = {
            bob = {
              isNormalUser = true;
              home = "/home/bob";
            };
            # Not a normal user: a system account, so Home Manager's own user
            # lookup still resolves and nixarchy's isNormalUser assertion fires.
            alice =
              if aliceUser then
                {
                  isNormalUser = true;
                  home = "/home/alice";
                }
              else
                {
                  isSystemUser = true;
                  group = "alice";
                  home = "/home/alice";
                };
          };
          users.groups = pkgs.lib.optionalAttrs (!aliceUser) { alice = { }; };
          boot.loader.grub.device = "/dev/sda";
          fileSystems."/" = {
            device = "/dev/sda1";
            fsType = "ext4";
          };
          system.stateVersion = "25.05";
        }
      ];
    }).config;
  homeAppsWorking = homeAppsConfig { };

  # ---- microvm, whose whole promise is that "off" leaves nothing --------
  #
  # #221 measured `inputs.microvm.nixosModules.host` against `main` before
  # designing anything: `microvm.host.enable = true` the instant it is
  # imported, and with it a system user, memlock limits, the tap/vhost_net
  # kernel modules, a setuid qemu-bridge-helper, KSM and a `microvm` CLI that
  # drags Nix into the closure. modules/services/default.nix imports it
  # unconditionally (the same way sops-nix is always present and inert), so
  # every one of those has to come from `machines != {}` alone.
  #
  # mvOff never enables the service at all -- the state most nixarchy
  # machines are actually in, and where every row of #221's table must read
  # "false".
  mvOff = configWith { user = "someone"; };

  # mvOn declares two machines rather than one, so the per-machine cases
  # below can prove a passthrough varies with its input instead of merely
  # being present: "sandbox" sets every field explicitly, "plain" leaves
  # them at their defaults, and "off" for those cases is the plain machine
  # reading back the default rather than a second full evaluation.
  mvProviderPolicy = {
    opExecutable = "/example/bin/op";
    opFields.demo = [ "op://vault/item/field" ];
    agenixRoots = [ "/run/agenix" ];
  };
  mvPolicyOnly = configWith {
    services.microvm.secretProviders = mvProviderPolicy;
    services.microvm.profiles.dev.tcg = pkgs.hello;
  };
  mvPolicyDisabled = configWith {
    enable = false;
    services.microvm.secretProviders = mvProviderPolicy;
    services.microvm.profiles.dev.tcg = pkgs.hello;
  };
  mvOn = configWith {
    user = "someone";
    services.microvm = {
      enable = true;
      machines = {
        sandbox = {
          template = "shell";
          autostart = false;
          memory = 4096;
          cores = 3;
          sshPort = 2222;
          shares = [
            {
              source = "/tmp/nixarchy-options-test-share";
              mountPoint = "/mnt/extra";
              tag = "extra";
            }
          ];
        };
        plain = {
          template = "shell";
        };
        # #1083: the agent template's rules and groups, from a real guest eval.
        agent = {
          template = "agent";
        };
        agentCustom = {
          template = "agent";
          memory = 4096;
          modules = [ { microvm.mem = 2048; } ];
        };
        # #1083: a machine's own sshd wins over the sshPort-derived default.
        ownssh = {
          template = "shell";
          modules = [ { services.openssh.enable = true; } ];
        };
      };
    };
  };

  mvVm = cfg: name: cfg.microvm.vms.${name}.config.config;

  # The disposable flake path imports these guest modules directly, without
  # the declarative service's default. The pinned microvm.nix default is 512.
  mvDisposableShell =
    (inputs.nixpkgs.lib.nixosSystem {
      inherit system;
      modules = [
        inputs.microvm.nixosModules.microvm
        ../modules/microvm/guest.nix
        ../modules/microvm/templates/shell.nix
      ];
    }).config;

  # The enum in modules/services/microvm.nix's `template` option is the
  # whole claim that a typo fails at evaluation rather than at boot. Forcing
  # the guest's own toplevel is what actually walks through
  # `templates.${m.template}.module`, so a name the catalogue does not have
  # throws here rather than merely constructing a lazy, never-forced value.
  mvTemplateOk =
    builtins.tryEval
      (mvVm (configWith {
        services.microvm.enable = true;
        services.microvm.machines.x.template = "shell";
      }) "x").system.build.toplevel.outPath;
  mvTemplateBad =
    builtins.tryEval
      (mvVm (configWith {
        services.microvm.enable = true;
        services.microvm.machines.x.template = "not-a-real-template";
      }) "x").system.build.toplevel.outPath;

  # The cache promise, stated where it can be measured (#221): the guest
  # closure served to `microvm -c <name>` has to be the same closure CI
  # already pushed, or "the first launch is a download" is hopeful rather
  # than true. Same NAME and template in both evaluations -- upstream's own
  # eval-config sets `networking.hostName = lib.mkDefault name;`
  # (nixos-modules/host/options.nix in the pinned commit), and that name
  # becomes part of `system.build.toplevel`'s own derivation name, so two
  # DIFFERENTLY-named machines would never share an outPath regardless of
  # this invariant -- that would be measuring the name, not the promise.
  # What varies here is deliberately only memory, cores and share SOURCE --
  # same share tag and mount point, since varying those would be a genuine
  # guest config change (nixos-modules/microvm/mounts.nix keys the generated
  # mount unit on `tag`, never on `source`).
  mvInvariantOf =
    memCfg:
    mvVm (configWith {
      services.microvm.enable = true;
      services.microvm.machines.vm = {
        template = "shell";
      }
      // memCfg;
    }) "vm";

  mvInvariantSmall = mvInvariantOf {
    memory = 512;
    cores = 1;
    shares = [
      {
        source = "/tmp/nixarchy-options-invariant-a";
        mountPoint = "/mnt/extra";
        tag = "extra";
      }
    ];
  };

  mvInvariantBig = mvInvariantOf {
    memory = 8192;
    cores = 8;
    shares = [
      {
        source = "/tmp/nixarchy-options-invariant-b-a-very-different-path";
        mountPoint = "/mnt/extra";
        tag = "extra";
      }
    ];
  };

  microvmProblems =
    pkgs.lib.optional
      (mvInvariantSmall.system.build.toplevel.outPath != mvInvariantBig.system.build.toplevel.outPath)
      ''
        the guest toplevel changed with memory, cores or share source:
          small (512MiB, 1 core): ${mvInvariantSmall.system.build.toplevel.outPath}
          big (8192MiB, 8 cores): ${mvInvariantBig.system.build.toplevel.outPath}
        the cache promise ("the first launch is a download") does not hold.''
    ++ pkgs.lib.optional mvInvariantSmall.microvm.storeOnDisk "microvm.vms.vm.config.microvm.storeOnDisk is true at 512MiB; the host's /nix/store share should make an image build unnecessary."
    ++ pkgs.lib.optional mvInvariantBig.microvm.storeOnDisk "microvm.vms.vm.config.microvm.storeOnDisk is true at 8192MiB; the host's /nix/store share should make an image build unnecessary."
    ++ (
      let
        sd = mvOn.microvm.stateDir;
        plain = mvVm mvOn "plain";
        agent = mvVm mvOn "agent";
        agentCustom = mvVm mvOn "agentCustom";
        # nft comments start with # too, and one explains this very rule in
        # the words it forbids ("a bare `dport 67`") -- so a comment line has
        # to be dropped before the scan below reads prose as a rule.
        rules = builtins.filter (l: builtins.match "[ \t]*#.*" l == null) (
          pkgs.lib.splitString "\n" agent.networking.nftables.ruleset
        );
        rule = mvOn.systemd.tmpfiles.settings."09-nixarchy-microvm"."${sd}/plain/share".d or null;
        policyRule = mvOn.systemd.tmpfiles.settings."09-nixarchy-microvm"."${sd}/agent/policy".d or null;
      in
      pkgs.lib.optional (builtins.any
        (
          s:
          builtins.elem s.source [
            "."
            "${sd}/plain"
          ]
        )
        plain.microvm.shares
      ) "#1076: a guest share is the VM's own directory, which holds the `current` the host executes."
      ++
        pkgs.lib.optional
          (rule == null || rule.user != "microvm" || rule.group != "kvm" || rule.mode != "0770")
          "#1076: no tmpfiles rule makes ${sd}/plain/share microvm:kvm 0770, so /mnt/host has nothing to mount."
      ++ pkgs.lib.optional (
        policyRule == null
        || policyRule.user != "microvm"
        || policyRule.group != "kvm"
        || policyRule.mode != "0750"
      ) "#1100: no tmpfiles rule makes ${sd}/agent/policy microvm:kvm 0750 for the read-only agent share."
      ++ pkgs.lib.optional (
        agent.microvm.mem != 2560
      ) "#1100: the declarative agent default is not 2560 MiB."
      ++ pkgs.lib.optional (
        agentCustom.microvm.mem != 4096
      ) "#1100: explicit agent memory did not override the template."
      ++ pkgs.lib.optional (
        plain.microvm.mem != 1024
      ) "#1100: the declarative shell default is not 1024 MiB."
      ++ pkgs.lib.optional (
        mvDisposableShell.microvm.mem != 512
      ) "#1100: disposable shell lost the pinned 512 MiB default."
      ++ pkgs.lib.optional (builtins.elem "wheel" agent.users.users.dev.extraGroups) "#1083: the agent template's dev is in wheel, so sudo can flush the egress ruleset."
      ++ pkgs.lib.optional (builtins.any (
        l: pkgs.lib.hasInfix "dport 67" l && !(pkgs.lib.hasInfix "daddr" l)
      ) rules) "#1083: the agent template accepts udp dport 67 to any address."
    );

  # ---- a bundled service yields to a user who already configured it ----
  #
  # This is the Mode A hazard in one assertion. Someone adds nixarchy to a
  # machine they already run and already configure; if a module here sets a
  # scalar at plain priority, they get "conflicting definition values" and
  # their only escape is mkForce on their OWN configuration -- the burden
  # backwards, and exactly what disko #441 and home-manager #5870 are.
  #
  # Evaluating at all is most of the proof: a priority clash is an evaluation
  # error, so a regression here does not produce a wrong value, it produces a
  # configuration that will not build. Reading the value back checks the other
  # half, that ours yielded rather than merely tying.
  syncthingBeside = configBeside {
    programs.nixarchy = {
      user = "someone";
      services.syncthing.enable = true;
    };
    # What the user already had, at ordinary priority.
    services.syncthing.dataDir = "/srv/sync";
  };
  syncthingCustomHome = configBeside {
    programs.nixarchy = {
      user = "someone";
      services.syncthing.enable = true;
    };
    users.users.someone.home = pkgs.lib.mkForce "/srv/someone";
  };
  syncthingOff = defaultMachine.services.syncthing.enable;
  syncthingGenerated = configBeside {
    programs.nixarchy.services.syncthing = {
      enable = true;
      user = "syncthing";
    };
  };
  syncthingGeneratedRejected = pkgs.lib.any (
    a: !a.assertion && pkgs.lib.hasInfix "must name a user with a home directory" a.message
  ) syncthingGenerated.assertions;

  # The same hazard for the module that bundles Ollama (#96). Worth its own
  # case rather than trusting the syncthing one: local-ai sets four upstream
  # scalars, and the two options it deliberately leaves at plain priority --
  # loadModels and environmentVariables -- merge, so a well-meant mkDefault
  # there would drop our contribution the moment the user names one of their
  # own. Reading the port back proves the scalars yield; reading the resolved
  # endpoint proves the agents follow the server to the port that won, rather
  # than dialling the one we asked for and nobody is listening on.
  ollamaBeside = configBeside {
    programs.nixarchy.localAi = {
      enable = true;
      allowCpu = true;
    };
    # What the user already had, at ordinary priority.
    services.ollama.port = 21434;
  };

  # ---- the CUDA cache, and the two things that must stay tied (#622) ----
  #
  # `cache.nixos.org` carries no cudaSupport build, so a machine that turns
  # CUDA on compiles PyTorch. The community cache fixes that and must appear
  # ONLY where it was asked for: substituters are a merging list, so a cache
  # that leaks onto every machine leaks silently.
  #
  # The NVIDIA signal is `services.xserver.videoDrivers`, because
  # `hardware.nvidia.enabled` is readOnly and computed from exactly that --
  # which is also the line the local-ai assertion tells a user to write, so
  # this asserts the same shape a real machine has.
  cudaUrl = "https://cache.nixos-cuda.org";
  cudaKey = "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M=";
  nvidiaHost = configBeside { services.xserver.videoDrivers = [ "nvidia" ]; };
  nvidiaDeclined = configBeside {
    services.xserver.videoDrivers = [ "nvidia" ];
    programs.nixarchy.cudaCache = false;
  };
  # Somebody who declined every cache: cudaCache follows binaryCaches, so this
  # is the state where a second option would have had to be found and turned
  # off by hand for the promise to hold.
  cachesDeclined = configBeside {
    services.xserver.videoDrivers = [ "nvidia" ];
    programs.nixarchy.binaryCaches = false;
  };

  # ---- agent-local: Omarchy's local model runner (#1577) ----
  #
  # One machine per row of the plan. The user is set because every grant names
  # one; the NVIDIA rows differ only in how the driver is declared.
  agentLocalWith =
    extra:
    configBeside {
      imports = [
        {
          programs.nixarchy = {
            user = "someone";
            services.agent-local.enable = true;
          };
        }
        extra
      ];
    };
  agentLocalOff = configBeside { programs.nixarchy.user = "someone"; };
  agentLocalAmd = agentLocalWith { services.xserver.videoDrivers = [ "amdgpu" ]; };
  agentLocalNvidia = agentLocalWith { services.xserver.videoDrivers = [ "nvidia" ]; };
  agentLocalDatacenter = agentLocalWith { hardware.nvidia.datacenter.enable = true; };
  agentLocalToolkitOff = agentLocalWith {
    services.xserver.videoDrivers = [ "nvidia" ];
    hardware.nvidia-container-toolkit.enable = false;
  };
  agentLocalMemlock =
    cfg:
    builtins.any (
      l: l.domain == "someone" && l.item == "memlock" && l.type == "-" && l.value == "unlimited"
    ) cfg.security.pam.loginLimits;
  agentLocalGroups =
    cfg:
    builtins.all (g: builtins.elem g cfg.users.users.someone.extraGroups) [
      "render"
      "video"
    ];
  agentLocalWarned =
    cfg: builtins.any (w: pkgs.lib.hasInfix "NVIDIA models cannot start" w) cfg.warnings;

  # ---- models off the root filesystem (#624) ----
  #
  # The failure this prevents is a full `/`, which on NixOS is also a machine
  # that cannot rebuild its way out. Four mechanisms, because relocating the
  # weights takes all four and three of them are invisible: the option
  # upstream renamed (`modelsDir`, not `models`), the OLLAMA_MODELS the unit
  # derives from it, the tmpfiles rule without which the unit cannot start at
  # all, and the static user without which that rule has no owner to name.
  aiModels = configWith {
    localAi = {
      enable = true;
      allowCpu = true;
      modelsDir = "/mnt/big/ollama/models";
      hfHome = "/mnt/big/huggingface";
    };
  };
  aiPlain = configWith {
    localAi = {
      enable = true;
      allowCpu = true;
    };
  };
  # Mode A: a host that had already moved its own models keeps them. modelsDir
  # is a scalar, so ours is mkDefault and theirs must win.
  aiModelsBeside = configBeside {
    programs.nixarchy.localAi = {
      enable = true;
      allowCpu = true;
      modelsDir = "/mnt/big/ollama/models";
    };
    services.ollama.modelsDir = "/srv/models";
  };
  hasModelsRule =
    cfg: builtins.any (r: pkgs.lib.hasInfix "/mnt/big/ollama/models" r) cfg.systemd.tmpfiles.rules;

  # ---- Open WebUI over the Ollama that is actually running (#625) ----
  #
  # The port is moved on purpose. Open WebUI's own default base URL is
  # localhost:11434 and this machine's Ollama is not there, which is the whole
  # reason the row is "bundled" -- the symptom otherwise is a working UI with
  # an empty model list and nothing on screen about why.
  webuiOn = configBeside {
    programs.nixarchy = {
      localAi = {
        enable = true;
        allowCpu = true;
      };
      services.open-webui.enable = true;
    };
    services.ollama.port = 21434;
  };
  webuiOff = defaultMachine;
  webuiIpv6 = configBeside {
    programs.nixarchy.services.open-webui.enable = true;
    services.ollama = {
      enable = true;
      host = "::1";
    };
  };
  webuiBeside = {
    on =
      (configBeside {
        programs.nixarchy = {
          localAi = {
            enable = true;
            allowCpu = true;
          };
          services.open-webui.enable = true;
        };
        services.open-webui.environment.OLLAMA_API_BASE_URL = "http://remote:11434";
      }).services.open-webui.environment.OLLAMA_API_BASE_URL or "";
    off = webuiOn.services.open-webui.environment.OLLAMA_API_BASE_URL or "";
  };
  tailscaleTrustIface = {
    on =
      (configBeside {
        programs.nixarchy.services.tailscale.enable = true;
        services.tailscale.interfaceName = "ts0";
      }).networking.firewall.trustedInterfaces;
    off = defaultMachine.networking.firewall.trustedInterfaces;
  };
  opensshMenu =
    (configBeside { programs.nixarchy.services.openssh.enable = true; }).services.openssh.settings;
  opensshPlain = (configBeside { services.openssh.enable = true; }).services.openssh.settings;
  # programs.nixarchy.enable off: the option alone must change nothing (Mode A).
  opensshModeA =
    (modeAOff.extendModules {
      modules = [
        {
          programs.nixarchy.services.openssh.enable = true;
          services.openssh.enable = true;
        }
      ];
    }).config.services.openssh.settings;
  localAiIpv6 = configBeside {
    programs.nixarchy.localAi = {
      enable = true;
      allowCpu = true;
    };
    services.ollama.host = "::1";
  };

  # And the group the desktop user gets. This check used to assert the user WAS
  # in `docker`, which was right while the rooted daemon was the default: the
  # group was the only way `docker ps` worked without sudo. The default is now
  # rootless, so the property flipped -- the group is passwordless root, and
  # nothing should be handing it out by default. Both states, because the off
  # state is the one a refactor breaks quietly: somebody who turns the rooted
  # daemon back on must still get the group, or Docker is enabled and unusable.
  dockerDefault = configBeside { programs.nixarchy.user = "someone"; };
  dockerRooted = configBeside {
    programs.nixarchy.user = "someone";
    virtualisation.docker.enable = true;
  };
  dockerGroups = dockerDefault.users.users.someone.extraGroups;
  dockerRootedGroups = dockerRooted.users.users.someone.extraGroups;
  dockerRootlessDefault = dockerDefault.virtualisation.docker.rootless.enable;
  dockerRootlessRooted = dockerRooted.virtualisation.docker.rootless.enable;

  # The rootless daemon is a systemd USER unit, `wantedBy = default.target`,
  # so systemd starts it for every user session that has one -- the display
  # manager's included. nixpkgs guards it with `ConditionUser = "!root"`, and
  # root was never the problem: `sddm` is uid 175, is not root, and has no
  # subuid range, so rootlesskit fails to build a uid map and the unit dies at
  # every boot. Nothing a user runs depends on sddm having a Docker daemon,
  # which is why it would have stayed red and unnoticed.
  dockerRootlessCondition =
    dockerDefault.systemd.user.services.docker.unitConfig.ConditionUser or "unset";

  # ---- "nixarchy wrote this machine", both ways -------------------------
  #
  # The armed commands -- nixarchy-config-repo, and the post-boot hook that
  # offers it -- commit a configuration, choose whether it is public and push
  # it somewhere. On a machine nixarchy built that is the whole point. On a
  # machine where somebody imported nixosModules.nixarchy into a configuration
  # of their own, it is nixarchy publishing a repository it does not own.
  #
  # The predicate is /etc/nixarchy/managed, written only where
  # programs.nixarchy.installerManaged is set, which is only in
  # installer/host.nix. So the off case is a plain nixosSystem importing the
  # module -- Mode A, exactly the machine that must not get it -- and the on
  # case is the reference host, which imports that file.
  #
  # The off case is the one that breaks quietly: a marker that arrives for
  # everybody makes every gate below it read as passing, and nothing says so.
  managedModeA = defaultMachine.environment.etc ? "nixarchy/managed";

  # ---- and the factory-reset unit, the same question in its sharpest form ---
  #
  # nixarchy-factory-reset.service renames a person's entire home directory.
  # It lives in installer/factory-reset.nix rather than in the module precisely so that
  # a Mode A machine cannot have it -- there is no @factory on a disk nixarchy
  # did not lay out, and a unit that goes looking for one on somebody else's
  # filesystem is the worst thing in this repository to get wrong.
  #
  # Structural, not conditional: the off case here is not "the option is
  # false", it is "the module does not define the unit at all". That is what
  # this asserts, because a later refactor that moved the unit into
  # modules/nixos.nix behind an `installerManaged` mkIf would still read as
  # correct in review and would be one typo away from arming every machine.
  factoryUnitModeA = defaultMachine.systemd.services ? nixarchy-factory-reset;

  # ---- enabling a custom remote must not remove Flathub ----
  #
  # nix-flatpak's `remotes` defaults to a list holding only Flathub, and it is
  # a plain default: setting it REPLACES that list rather than adding to it.
  # GeForce NOW comes from NVIDIA's own repository, so enabling it sets the
  # option -- and a module that wrote `remotes = [ nvidia ]` would take
  # Flathub off the machine.
  #
  # Nothing would say so. Flatpaks already installed from Flathub keep
  # working, and the next one simply cannot be found. That is why this is a
  # check and not a comment.
  flatpakRemotes =
    let
      c = configWith { flatpaks.apps.geforce-now.enable = true; };
    in
    map (r: r.name) c.services.flatpak.remotes;
  flatpakDisabled = configBeside {
    programs.nixarchy.flatpaks.apps.geforce-now.enable = true;
    services.flatpak.enable = false;
  };

  # ---- the flatpak catalogue, same discipline ----
  flatpaks = import ../data/flatpaks.nix;

  flatpakProblems = pkgs.lib.flatten (
    pkgs.lib.mapAttrsToList (
      id: fp:
      let
        need = field: cond: pkgs.lib.optional (!cond) "  ${id}: ${field}";
      in
      [
        (need "no label" (fp ? label && fp.label != ""))
        (need "no category" (fp ? category && fp.category != ""))
        (need "no appId" (fp ? appId && fp.appId != ""))
        # The predictable mistake is writing a package name where an
        # application id belongs -- `bottles` instead of
        # `com.usebottles.bottles`. It fails at install time on the user's
        # machine, which is the wrong place to find out, and the shape is
        # cheap to check: Flathub ids are reverse-DNS and always contain a dot.
        (need "appId is not reverse-DNS (needs at least two dots)" (
          (fp.appId or "") == "" || builtins.length (pkgs.lib.splitString "." (fp.appId or "")) >= 3
        ))
        # Every entry has to answer "why can nixpkgs not carry this", because
        # that question is the whole reason the file exists. An entry without
        # a note has not been asked it.
        (need "no note saying why nixpkgs cannot carry it" (fp ? note && fp.note != ""))
        # A remote is a name AND a location. Half of one silently means the
        # app is looked for on Flathub, which for an entry that named a remote
        # is exactly where it is not -- and the failure lands on the user's
        # machine at install time rather than here.
        (need "remote needs both name and location" (
          !(fp ? remote) || ((fp.remote ? name) && (fp.remote ? location))
        ))
        (need "remote location must be a .flatpakrepo URL" (
          !(fp ? remote)
          || (
            pkgs.lib.hasPrefix "https://" (fp.remote.location or "")
            && pkgs.lib.hasSuffix ".flatpakrepo" (fp.remote.location or "")
          )
        ))
      ]
    ) flatpaks
  );

  # ---- the services catalogue is shaped the way the generator expects ----
  #
  # data/apps.nix has no schema check at all: it is read with `app ? field`
  # and a missing field simply produces a row nobody notices is wrong. That is
  # tolerable for a file one person edits rarely and not for a catalogue meant
  # to grow, so this one is checked.
  #
  # What is NOT checked here: that a bundled entry has a module in
  # modules/services/. Those modules do not exist yet, and an assertion that
  # fails until they do would mean this file cannot land before them.
  services = import ../data/services.nix;

  serviceProblems = pkgs.lib.flatten (
    pkgs.lib.mapAttrsToList (
      id: svc:
      let
        need = field: cond: pkgs.lib.optional (!cond) "  ${id}: ${field}";
      in
      [
        (need "no label" (svc ? label && svc.label != ""))
        (need "no category" (svc ? category && svc.category != ""))
        (need "kind must be \"plain\" or \"bundled\"" (
          svc ? kind
          && builtins.elem svc.kind [
            "plain"
            "bundled"
          ]
        ))
        # A plain entry IS its option path -- the whole point is that the real
        # upstream line lands in the user's file rather than an alias. Without
        # the path there is no line to write.
        (need "kind=plain needs an option path" (
          (svc.kind or "") != "plain" || (svc ? option && svc.option != [ ])
        ))
        # And a bundled entry must not carry one, because its module decides
        # what to set. A stray path here reads as though it were honoured.
        (need "kind=bundled must not set option; its module decides" (
          (svc.kind or "") != "bundled" || !(svc ? option)
        ))
        # The note is where the teaching happens. An entry without one is a
        # row that says what a thing is called and nothing about what turning
        # it on costs.
        (need "no note" (svc ? note && svc.note != ""))
        # #91 could not assert this: modules/services/ did not exist. It does
        # now, and without this a bundled entry generates a template line for
        # an option nobody declared -- which fails only when a user uncomments
        # it, which is the worst moment to find out.
        (need "kind=bundled needs modules/services/${id}.nix" (
          (svc.kind or "") != "bundled" || builtins.pathExists ../modules/services/${id}.nix
        ))
      ]
    ) services
  );

  # #497 both ways: nixarchy-pkg-add bakes this generation's licence policy
  # in as a constant (`allowunfree=...`), because the script and the system
  # it queues packages for are the same generation. The on state (the
  # default) is asserted against $vm's built script below; this is the off
  # half, which no built VM covers -- exactly the half a refactor breaks
  # quietly.
  pkgAddTextWith =
    settings:
    (pkgs.lib.findFirst (
      p: (p.name or "") == "nixarchy-pkg-add"
    ) (throw "no nixarchy-pkg-add in systemPackages") (configWith settings).environment.systemPackages)
    .text;
  pkgAddUnfreeOffBaked = pkgs.lib.hasInfix "allowunfree=false" (pkgAddTextWith {
    allowUnfree = false;
  });
  defaultInstallTextWith =
    settings:
    (pkgs.lib.findFirst (p: (p.name or "") == "nixarchy-default-install")
      (throw "no nixarchy-default-install in systemPackages")
      (configWith settings).environment.systemPackages
    ).text;
  defaultInstallUnfreeOffBaked = pkgs.lib.hasInfix "allowunfree=false" (defaultInstallTextWith {
    allowUnfree = false;
  });

  # otherChannel.config's DEFAULT, every value forced, on the usual machine:
  # allowUnfree and no predicate. `inherit (pkgs.config) allowUnfreePredicate`
  # threw there, and tryEval cannot catch a missing attribute, so the release
  # notes for v4.0.3-2 could not be derived. An eval error here is the failure.
  otherChannelConfigKeys =
    let
      c = inputs.self.nixosConfigurations.vm.config.programs.nixarchy.otherChannel.config;
    in
    pkgs.lib.concatStringsSep " " (map (n: builtins.seq c.${n} n) (builtins.attrNames c));

  # The seven case regions above, cut at their section headers so that each
  # fixture family is forced by one shard only (#1463). A case is in exactly
  # one region and each region in exactly one shard; checks.options-shards
  # fails otherwise, and deadnix fails a region listed nowhere.
  caseRegions = [
    casesA
    casesB
    casesC
    casesD
    casesE
    casesF
    casesG
  ];
  shardRegions = {
    system = [
      casesA
      casesC
      casesE
      casesG
    ];
    home = [
      casesB
      casesD
    ];
    microvm = [ casesF ];
  };

  mkCases = pkgs.lib.mergeAttrsList;
  brokenOf = cs: pkgs.lib.filterAttrs (_: c: !(c.on && !c.off)) (mkCases cs);
  reportOf =
    cs:
    pkgs.lib.concatStringsSep "\n" (
      pkgs.lib.mapAttrsToList (
        name: c: "  ${name}: on=${builtins.toString c.on} off=${builtins.toString c.off}"
      ) (mkCases cs)
    );

  # One case shard: prints its own report, and fails if one of its options
  # does not take effect both ways, or if a gate that lives with its fixtures
  # (`problems`) is not empty.
  mkShard =
    name: cs: problems:
    pkgs.runCommand "nixarchy-options-${name}"
      {
        report = reportOf cs;
        problems = pkgs.lib.concatStringsSep "\n" problems;
      }
      (
        if problems != [ ] then
          ''
            echo "a ${name} invariant does not hold:" >&2
            echo "$problems" >&2
            exit 1
          ''
        else if brokenOf cs == { } then
          ''
            echo "$report"
            touch $out
          ''
        else
          ''
            echo "$report"
            echo "these options do not take effect both ways: ${pkgs.lib.concatStringsSep " " (builtins.attrNames (brokenOf cs))}" >&2
            echo "an option that cannot be turned off is not an option." >&2
            exit 1
          ''
      );

  overlaySemantics = import ./overlay-semantics.nix { inherit inputs system; };

  shardSystem =
    assert overlaySemantics.systemProof;
    assert pkgs.lib.assertMsg (
      let
        etc = defaultMachine.environment.etc;
        edge = defaultMachine.programs.nixarchy.package.passthru.chromeExtensionsPolicy or false;
      in
      (etc ? "opt/chrome/policies/managed/omarchy.json") == edge
      && (etc ? "opt/chrome/policies/managed/omarchy-extensions.json") == edge
    ) "Chrome policy entries must exist on edge and be absent on v4.5.0";
    assert pkgs.lib.assertMsg (
      pkgs.lib.hasInfix (pkgs.lib.escapeShellArg unitLinkNormalHome) unitLinkActivation
      && !(pkgs.lib.hasInfix unitLinkSystemHome unitLinkActivation)
      && builtins.elem "graphical-session.target" defaultMachine.systemd.user.services.omarchy-sleep-lock.wantedBy
    ) "user unit cleanup missed an escaped normal home, included a system home, or lost wantedBy";
    mkShard "system" shardRegions.system [ ];
  shardHome =
    assert overlaySemantics.homeProof;
    mkShard "home" shardRegions.home [ ];
  shardMicrovm = mkShard "microvm" shardRegions.microvm microvmProblems;

  # Names only: no case is evaluated, so this is seconds. Every case must be
  # in exactly one shard, or a shard split silently drops or doubles coverage.
  guard =
    let
      inherit (pkgs) lib;
      names = rs: builtins.sort builtins.lessThan (builtins.concatMap builtins.attrNames rs);
      defined = names caseRegions;
      assigned = names (lib.concatLists (builtins.attrValues shardRegions));
      toSet =
        ns:
        builtins.listToAttrs (
          map (n: {
            name = n;
            value = true;
          }) ns
        );
      definedSet = toSet defined;
      assignedSet = toSet assigned;
      # `ns` is already sorted, so duplicates are adjacent.
      twice =
        ns:
        let
          n = builtins.length ns;
        in
        lib.unique (
          builtins.concatLists (
            builtins.genList (
              i:
              let
                cur = builtins.elemAt ns i;
              in
              lib.optional (cur == builtins.elemAt ns (i + 1)) cur
            ) (if n > 1 then n - 1 else 0)
          )
        );
      missingFromShards = builtins.filter (n: !(assignedSet ? ${n})) defined;
      missingFromRegions = builtins.filter (n: !(definedSet ? ${n})) assigned;
      dups = lib.unique (twice defined ++ twice assigned);
      list = ns: lib.concatStringsSep " " ns;
      problems =
        lib.optional (missingFromShards != [ ]) "cases in no shard: ${list missingFromShards}"
        ++ lib.optional (
          missingFromRegions != [ ]
        ) "cases in a shard but in no region: ${list missingFromRegions}"
        ++ lib.optional (dups != [ ]) "cases in two shards: ${list dups}";
    in
    pkgs.runCommand "nixarchy-options-shards" { problems = lib.concatStringsSep "\n" problems; } (
      if problems == [ ] then
        ''
          echo "${toString (builtins.length defined)} cases, each in exactly one shard"
          touch $out
        ''
      else
        ''
          echo "the options shards do not partition the cases:" >&2
          echo "$problems" >&2
          exit 1
        ''
    );
in
# files: everything that is not a case. The case shards are passthru.optionShards
# (system, home, microvm, guard) so this expression keeps its indentation.

pkgs.runCommand "nixarchy-options-files"
  {
    inherit menuFile vm;
    # #766: the helper rows and binds call, run for real below.
    pluginHelper = pkgs.callPackage ../pkgs/nixarchy-plugin.nix {
      inherit (nixarchyPkgs) omarchy;
    };
    # #770: the source nixarchy installs for the panel carries the sentinel
    # that tells its menu.py nixarchy owns the rows, and the MIT notice.
    gitlabSrc =
      (defaultHomeOn.programs.nixarchy.defaultPluginSet.gitlab or { src = "/nonexistent"; }).src;
    # #772: the same, for the GitHub Actions panel.
    githubSrc =
      (defaultHomeOn.programs.nixarchy.defaultPluginSet.github or { src = "/nonexistent"; }).src;
    # #802: the devenv plugin package carries LICENSE (checked at build time
    # rather than via builtins.pathExists to avoid IFD during evaluation).
    devenvPluginSrc = inputs.nixarchy-devenv.packages.${system}.plugin;
    # #766 PR D: the Distrobox panel nixarchy installs, and the templates file
    # boxes.nix writes for it, both from the Boxes-on machine.
    distroboxSrc = (homeOfBoxes boxesOn).programs.nixarchy.defaultPluginSet.distrobox.src;
    boxTemplatesIni =
      pkgs.writeText "box-templates.ini"
        boxesOn.environment.etc."nixarchy/box-templates.ini".text;
    boxTemplateCount = builtins.length (builtins.attrNames (import ../data/box-templates.nix));
    modeAVconsole = modeAKeyboard.environment.etc."vconsole.conf".source;
    # #912: the menu the session reads, to find nixarchy's own row in it.
    flatsnapMenu =
      inputs.self.nixosConfigurations.vm.config.environment.etc."nixarchy/omarchy-menu.jsonc".source;
    # #946: the real nixarchy-menu through the plugin validator, and the
    # enable-once hook as rendered with it on, for shellcheck.
    menuValidated = defaultHomeOn.programs.nixarchy.pluginChecks."nixarchy.menu";
    # #1053: the source it installs, whose bar button must wear the snowflake.
    menuSrc = defaultHomeOn.programs.nixarchy.plugins."nixarchy.menu".src;
    defaultHookScript = pkgs.writeText "default-plugins-hook" (hookText defaultHomeOn);
    # #771: the herdr widget nixarchy installs, whose scripts run by path.
    herdrSrc =
      (defaultHomeOn.programs.nixarchy.defaultPluginSet.herdr or { src = "/nonexistent"; }).src;
    # #1059: the Hyprforge plugin nixarchy installs, packaged from the fork.
    hyprforgeSrc =
      (defaultHomeOn.programs.nixarchy.defaultPluginSet.hyprforge or { src = "/nonexistent"; }).src;
    # A default whose pinned manifest renamed its id must fail its build.
    renamedDefault =
      pkgs.testers.testBuildFailure
        (homeOn { } {
          programs.nixarchy.defaultPluginSet.fixture = {
            id = "nixarchy.fixture";
            src = fixturePlugin "nixarchy.renamed";
          };
        }).programs.nixarchy.pluginChecks."nixarchy.fixture";
    omarchyPath = "${nixarchyPkgs.omarchy}/share/omarchy";
    # The menu the shell actually renders on this machine, which is NOT the
    # package's own: modules/apps.nix rewrites the rows that would run pacman
    # and points OMARCHY_PATH at a mirrored tree carrying the result (#210).
    # Every row nixarchy adds -- Search, Roll back, Back up configuration, the
    # two home-backup rows, App removal -- exists only in this file, so a
    # command check pointed at the package's menu could never see one of them.
    treeMenu = "${inputs.self.nixosConfigurations.vm.config.programs.nixarchy.tree}/default/omarchy/omarchy-menu.jsonc";
    mapped = pkgs.lib.concatStringsSep " " mappedRows;
    # #1896: an edge-only row an older edge pin (a fallback build) may not ship yet.
    edgeOnly = pkgs.lib.concatStringsSep " " (
      pkgs.lib.mapAttrsToList (_: a: a.menuId) (
        pkgs.lib.filterAttrs (_: a: a ? menuId && (a.edge or null) == "only" && activeRow a) (
          import ../data/apps.nix
        )
      )
      ++ builtins.attrNames (
        pkgs.lib.filterAttrs (_: e: builtins.isAttrs e && (e.edge or null) == "only" && activeRow e) (
          import ../data/menu-exceptions.nix
        )
      )
    );
    oursBinaries = pkgs.lib.concatStringsSep " " oursBinaries;
    serviceProblems = pkgs.lib.concatStringsSep "\n" serviceProblems;
    flatpakProblems = pkgs.lib.concatStringsSep "\n" flatpakProblems;
    flatpakCount = builtins.toString (builtins.length (builtins.attrNames flatpaks));
    flatpakRemotes = pkgs.lib.concatStringsSep " " flatpakRemotes;
    flatpakExplicitDisable = pkgs.lib.boolToString flatpakDisabled.services.flatpak.enable;
    pkgAddUnfreeOff = pkgs.lib.boolToString pkgAddUnfreeOffBaked;
    defaultInstallUnfreeOff = pkgs.lib.boolToString defaultInstallUnfreeOffBaked;
    inherit otherChannelConfigKeys;
    fleetOff = pkgs.lib.boolToString fleet.offByDefault;
    fleetOn = pkgs.lib.boolToString fleet.onWhenAsked;
    fleetUrl = fleet.url;
    fleetPersistent = pkgs.lib.boolToString fleet.persistent;
    fleetOnFailure = fleet.onFailure;
    fleetDelayTheirs = fleet.delayTheirs;
    fleetNoUrlRefused = pkgs.lib.boolToString fleet.noUrlRefused;
    referencePassword = if referencePassword == null then "" else referencePassword;
    autoUpdateOff = pkgs.lib.boolToString autoUpdate.offByDefault;
    autoUpdateOn = pkgs.lib.boolToString autoUpdate.onWhenAsked;
    autoUpdateDates = autoUpdate.dates;
    autoUpdatePersistent = pkgs.lib.boolToString autoUpdate.persistent;
    autoUpdateScript = autoUpdate.script;
    autoUpdateOnFailure = autoUpdate.onFailure;
    flatpakOurs = pkgs.lib.boolToString flatpakDefaults.ours;
    flatpakTheirs = pkgs.lib.boolToString flatpakDefaults.theirs;
    flatpakOn = pkgs.lib.boolToString flatpakDefaults.onWhenAsked;
    # #623 and #630, as the activation scripts that would run on a real home.
    # Both carry store-path context -- the generated MCP configs and the
    # editor settings are derivations named inside them -- so naming them
    # here is what makes those files exist in the store while this check runs,
    # which is what lets the script below grep the files rather than the
    # expression that produced them.
    mcpActivations = pkgs.lib.concatStringsSep "\n" (
      map (n: defaultHomeOn.home.activation.${n}.data) mcpActivationNames
    );
    vmMcpOn = vmScripts piMcpNewPiHome;
    vmMcpOff = vmScripts mcpOffHome;
    vmMcpProfile = piMcpNewPiHome.home.profileDirectory;
    vmMcpLaunchers = pkgs.lib.concatStringsSep " " (
      map
        (
          p: toString (p.override { cli = "${inputs.self.packages.${system}.nixarchy-vm}/bin/nixarchy-vm"; })
        )
        (
          builtins.filter (
            p: pkgs.lib.hasPrefix "nixarchy-vm-mcp-" (p.name or "")
          ) piMcpNewPiHome.home.packages
        )
    );
    vmMcpSkills = "${nixarchyPkgs.omarchy}/share/omarchy/default/agents/skills";
    vmMcpRelink = "${pkgs.callPackage ../pkgs/skills-relink.nix { }}/bin/nixarchy-skills-relink";
    nixdActivationScripts = pkgs.lib.concatStringsSep "\n" (
      map (n: everyEditorHome.home.activation.${n}.data) nixdActivationNames
    );
    # #656-#659, the same way: the generated Lua files are named in these
    # scripts, so the check can grep the files rather than the expression.
    neovimSpecScripts = pkgs.lib.concatStringsSep "\n" (
      map (n: neovimHome.home.activation.${n}.data) neovimSpecNames
    );
    neovimSpecCount = builtins.toString (builtins.length neovimSpecNames);
    # The two formatters #657 is about: the one the editor is pointed at
    # (the LSP's, which conform's is read from) and the one `nix fmt` runs.
    editorFormatter = builtins.head defaultMachine.programs.nixarchy.nixdSettings.formatting.command;
    flakeFormatter = pkgs.lib.getExe inputs.self.formatter.${system};
    syncthingDataDir = syncthingBeside.services.syncthing.dataDir;
    syncthingCustomDataDir = syncthingCustomHome.services.syncthing.dataDir;
    syncthingCustomConfigDir = syncthingCustomHome.services.syncthing.configDir;
    syncthingDefaultOff = pkgs.lib.boolToString syncthingOff;
    syncthingSystemUserRejected = pkgs.lib.boolToString syncthingGeneratedRejected;
    ollamaPort = builtins.toString ollamaBeside.services.ollama.port;
    ollamaEndpoint = ollamaBeside.programs.nixarchy.localAi.resolved.endpoint;
    # The two halves of trusting a cache, counted rather than spot-checked: a
    # machine that trusts a cache it cannot reach still works, and one that
    # reaches a cache it does not trust builds everything and says nothing.
    cudaSubstituters = pkgs.lib.concatStringsSep " " nvidiaHost.nix.settings.substituters;
    cudaKeys = pkgs.lib.concatStringsSep " " nvidiaHost.nix.settings.trusted-public-keys;
    cudaKeyWanted = cudaKey;
    # A machine with no NVIDIA card, whose keys nothing else reads. The
    # substituter half of this is a case above; the KEY half is only visible
    # here, and it is the quieter failure -- a trusted key for a cache you
    # never reach changes nothing you can see, and is still this machine
    # trusting a third party nobody asked it to trust.
    plainSubstituters = pkgs.lib.concatStringsSep " " defaultMachine.nix.settings.substituters;
    plainKeys = pkgs.lib.concatStringsSep " " defaultMachine.nix.settings.trusted-public-keys;
    # The other two caches must survive the change that added a third.
    modelsDirMine = aiModels.services.ollama.modelsDir;
    modelsDirTheirs = aiModelsBeside.services.ollama.modelsDir;
    modelsRule = pkgs.lib.concatStringsSep " | " aiModels.systemd.tmpfiles.rules;
    modelsOwner = aiModels.services.ollama.user;
    webuiBaseUrl = webuiOn.services.open-webui.environment.OLLAMA_API_BASE_URL or "";
    webuiBaseUrlTheirs = webuiBeside.on;
    webuiIpv6BaseUrl = webuiIpv6.services.open-webui.environment.OLLAMA_API_BASE_URL or "";
    localAiIpv6Endpoint = localAiIpv6.programs.nixarchy.localAi.resolved.endpoint;
    webuiDefaultOff = pkgs.lib.boolToString webuiOff.services.open-webui.enable;
    tailscaleTrustedInterfaces = pkgs.lib.concatStringsSep " " tailscaleTrustIface.on;
    dockerGroups = pkgs.lib.concatStringsSep " " dockerGroups;
    dockerRootedGroups = pkgs.lib.concatStringsSep " " dockerRootedGroups;
    dockerRootlessDefault = pkgs.lib.boolToString dockerRootlessDefault;
    inherit dockerRootlessCondition;
    dockerRootlessRooted = pkgs.lib.boolToString dockerRootlessRooted;
    managedModeA = pkgs.lib.boolToString managedModeA;
    factoryUnitModeA = pkgs.lib.boolToString factoryUnitModeA;
    # The factory-reset script, run rather than read. Every branch of it is
    # reachable from here -- see the block that uses it for why that needed a
    # fake `btrfs` and what it buys.
    factoryReset = "${nixarchyPkgs.omarchy}/bin/omarchy-system-factory-reset";
    devenvOffPackage = pkgs.lib.boolToString (hasDevenv devenvOff);
    devenvOffBash = pkgs.lib.boolToString (hookIn devenvOff.programs.bash.interactiveShellInit);
    devenvOffZsh = pkgs.lib.boolToString (hookIn devenvOff.programs.zsh.interactiveShellInit);
    devenvOffFish = pkgs.lib.boolToString (hookIn devenvOff.programs.fish.interactiveShellInit);
    devenvOffCache = pkgs.lib.boolToString (hasCache devenvOff);
    devenvOnPackage = pkgs.lib.boolToString (hasDevenv devenvOn);
    devenvOnBash = pkgs.lib.boolToString (hookIn devenvOn.programs.bash.interactiveShellInit);
    devenvOnZsh = pkgs.lib.boolToString (hookIn devenvOn.programs.zsh.interactiveShellInit);
    devenvOnFish = pkgs.lib.boolToString (hookIn devenvOn.programs.fish.interactiveShellInit);
    devenvOnCache = pkgs.lib.boolToString (hasCache devenvOn);
    devenvOnKey = pkgs.lib.boolToString (
      builtins.elem "devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw=" devenvOn.nix.settings.trusted-public-keys
    );
    # The Omarchy rc chain still has to be there beside ours -- programs.bash
    # .interactiveShellInit is a merging type, and a mkDefault on it would drop
    # one of the two silently.
    devenvOnOmarchyChain = pkgs.lib.boolToString (
      pkgs.lib.hasInfix "default/bash/rc" devenvOn.programs.bash.interactiveShellInit
    );
    sopsOffUnit = pkgs.lib.boolToString (sopsOff.systemd.services ? sops-install-secrets);
    sopsOffActivation = pkgs.lib.boolToString (sopsOff.system.activationScripts ? setupSecrets);
    sopsOffSecrets = pkgs.lib.boolToString (sopsOff.sops.secrets == { });
    sopsOffTemplates = pkgs.lib.boolToString (sopsOff.sops.templates == { });
    sopsOnActive = pkgs.lib.boolToString (hasSops sopsOn);
    modeAInert = pkgs.lib.boolToString (
      loaderOff.system.build.toplevel.drvPath == notImported.system.build.toplevel.drvPath
    );
    # #765: the rebuild elevates through pkexec, so the wrapper has to exist, the
    # keep-rule has to be there, and neither may reach a Mode A machine.
    pkexecWrapperOn = pkgs.lib.boolToString defaultMachine.security.polkit.enablePkexecWrapper;
    pkexecWrapperModeA = pkgs.lib.boolToString loaderOff.security.polkit.enablePkexecWrapper;
    pkexecKeepRule = pkgs.lib.boolToString (
      pkgs.lib.hasInfix "org.freedesktop.policykit.exec" defaultMachine.security.polkit.extraConfig
    );
    # The home seed's copy function, run below against a directory it cannot write.
    seedActivation = defaultHome.home.activation.nixarchySeed.data;
    devenvNoCacheCache = pkgs.lib.boolToString (hasCache devenvNoCache);
    devenvNoCachePackage = pkgs.lib.boolToString (hasDevenv devenvNoCache);
    boxesOffPodman = pkgs.lib.boolToString boxesOff.virtualisation.podman.enable;
    boxesOffContainers = pkgs.lib.boolToString (
      (homeOfBoxes boxesOff).programs.distrobox.containers == { }
    );
    boxesOffUnit = pkgs.lib.boolToString (
      (homeOfBoxes boxesOff).systemd.user.services ? distrobox-home-manager
    );
    boxesOffSystemPkg = pkgs.lib.boolToString (hasDistrobox boxesOff.environment.systemPackages);
    boxesOffHomePkg = pkgs.lib.boolToString (hasDistrobox (homeOfBoxes boxesOff).home.packages);
    boxesOnPodman = pkgs.lib.boolToString boxesOn.virtualisation.podman.enable;
    boxesOnContainers = pkgs.lib.boolToString (
      (homeOfBoxes boxesOn).programs.distrobox.containers ? dev
    );
    boxesOnImage = (homeOfBoxes boxesOn).programs.distrobox.containers.dev.image or "";
    boxesOnUnit = pkgs.lib.boolToString (
      (homeOfBoxes boxesOn).systemd.user.services ? distrobox-home-manager
    );
    boxesOnSystemPkg = pkgs.lib.boolToString (hasDistrobox boxesOn.environment.systemPackages);
    boxesOnHomePkg = pkgs.lib.boolToString (hasDistrobox (homeOfBoxes boxesOn).home.packages);
    # The home-backup script, run rather than read. Its gate and its allowlist
    # are the two things this issue actually promises, and both are answerable
    # by executing it -- --check and --list exist partly for that reason and
    # partly because the menu rows' `when:` calls the first of them.
    homeBackup = "${nixarchyPkgs.omarchy}/bin/nixarchy-home-backup";
    splashInstalledDir = splashPaths installedSplash;
    splashInstalledOn = pkgs.lib.boolToString installedSplash.boot.plymouth.enable;
    splashInstalledTheme = installedSplash.boot.plymouth.theme;
    splashIsoDir = splashPaths isoSplash;
    splashIsoOn = pkgs.lib.boolToString isoSplash.boot.plymouth.enable;
    splashIsoTheme = isoSplash.boot.plymouth.theme;
    # A personal image differs from the published one by design (#1649): it
    # carries its host. The old `offline` argument must still change nothing.
    legacyIsoSame = pkgs.lib.boolToString (
      (legacyIso true).drvPath == (legacyIso false).drvPath
      && pkgs.lib.hasInfix "-net-" (legacyIso true).name
    );
    # What the assets are measured against. The vendored tree, at the version
    # this flake pins -- so a bump that changes an asset changes what "still
    # upstream's" means, which is the point.
    splashUpstream = "${nixarchyPkgs.omarchy.src}/default/plymouth";
    serviceCount = builtins.toString (builtins.length (builtins.attrNames services));
    notApps = pkgs.lib.concatStringsSep " " notApps;
    passthru.optionShards = {
      system = shardSystem;
      home = shardHome;
      microvm = shardMicrovm;
      inherit guard;
    };
    nativeBuildInputs = [
      pkgs.python3
      # For the secrets round-trip below. A throwaway identity is generated
      # inside the check: NOTHING encrypted with a real key is committed as a
      # fixture, even though an encrypted fixture looks harmless.
      pkgs.sops
      pkgs.age
      pkgs.git
    ];
  }
  (
    if flatpakProblems != [ ] then
      ''
        echo "data/flatpaks.nix has entries the generator cannot use:" >&2
        echo "$flatpakProblems" >&2
        exit 1
      ''
    else if serviceProblems != [ ] then
      ''
        echo "data/services.nix has entries the generator cannot use:" >&2
        echo "$serviceProblems" >&2
        exit 1
      ''
    else
      ''
          echo "the services catalogue is well formed ($serviceCount entries)"
          echo "the flatpak catalogue is well formed ($flatpakCount entries)"

          if grep -q '^XKBLAYOUT=' "$modeAVconsole"; then
            echo "Mode A wrote XKBLAYOUT to vconsole.conf" >&2
            exit 1
          fi

          # ---- Flathub survives a custom remote ---------------------------
          case " $flatpakRemotes " in
            *" flathub "*) ;;
            *) echo "enabling a flatpak from another remote removed flathub:" >&2
               echo "  remotes = $flatpakRemotes" >&2
               echo "nix-flatpak's remotes option replaces rather than appends." >&2
               exit 1 ;;
          esac
          case " $flatpakRemotes " in
            *" GeForceNOW "*) ;;
            *) echo "the entry's own remote was not declared: $flatpakRemotes" >&2
               exit 1 ;;
          esac
          echo "a flatpak from another remote keeps flathub ($flatpakRemotes)"
          [ "$flatpakExplicitDisable" = false ] || {
            echo "an explicit services.flatpak.enable = false did not win" >&2
            exit 1
          }
          echo "an explicitly disabled Flatpak service stays disabled"

          # ---- flatpaks are not removed unless asked ---------------------
          if [ "$flatpakOurs" != "false" ] || [ "$flatpakTheirs" != "false" ]; then
            echo "uninstallUnmanaged defaults to on." >&2
            echo "  programs.nixarchy.flatpaks.uninstallUnmanaged = $flatpakOurs" >&2
            echo "  services.flatpak.uninstallUnmanaged          = $flatpakTheirs" >&2
            echo "That deletes Flatpaks a person installed themselves." >&2
            exit 1
          fi
          [ "$flatpakOn" = "true" ] || {
            echo "asking for uninstallUnmanaged does not turn it on" >&2
            exit 1
          }
          echo "flatpaks are left alone unless the machine's owner asks"

          # ---- composition: the user's definition wins -------------------
          [ "$syncthingDataDir" = "/srv/sync" ] || {
            echo "a bundled service overrode a value the user had already set:" >&2
            echo "  services.syncthing.dataDir is $syncthingDataDir, not /srv/sync" >&2
            echo "every scalar a service module sets must be lib.mkDefault." >&2
            exit 1
          }
          echo "a bundled service yields to configuration the user already had"
          [ "$syncthingCustomDataDir" = /srv/someone ] &&
            [ "$syncthingCustomConfigDir" = /srv/someone/.config/syncthing ] &&
            [ "$syncthingDefaultOff" = false ] &&
            [ "$syncthingSystemUserRejected" = true ] || {
            echo "Syncthing did not follow a normal user's home, reject its generated system user, or stay off by default" >&2
            exit 1
          }
          echo "Syncthing follows a nonstandard user home and stays off by default"

          [ "$ollamaPort" = "21434" ] || {
            echo "local-ai overrode a port the user had already set:" >&2
            echo "  services.ollama.port is $ollamaPort, not 21434" >&2
            echo "enable, package, host and port must all be lib.mkDefault." >&2
            exit 1
          }
          [ "$ollamaEndpoint" = "http://127.0.0.1:21434/v1" ] || {
            echo "the agents were pointed somewhere the server is not:" >&2
            echo "  endpoint is $ollamaEndpoint, not http://127.0.0.1:21434/v1" >&2
            exit 1
          }
          echo "local-ai yields the Ollama port and the agents follow it"

          # ---- the CUDA cache: substituter and key, or neither -----------
          case " $cudaSubstituters " in
            *" https://nixarchy.cachix.org "*) ;;
            *) echo "adding the CUDA cache dropped the ones that were there:" >&2
               echo "  substituters = $cudaSubstituters" >&2
               exit 1 ;;
          esac
          case " $cudaKeys " in
            *" $cudaKeyWanted "*) ;;
            *) echo "the CUDA substituter is trusted by no key:" >&2
               echo "  keys = $cudaKeys" >&2
               echo "an untrusted substituter is silently skipped, so this is" >&2
               echo "a machine that compiles CUDA while looking configured." >&2
               exit 1 ;;
          esac
          echo "the CUDA cache arrives with its key and beside the other two"

          case " $plainSubstituters $plainKeys " in
            *cache.nixos-cuda.org*)
               echo "a machine with no NVIDIA card was given the CUDA cache:" >&2
               echo "  substituters = $plainSubstituters" >&2
               echo "  keys         = $plainKeys" >&2
               echo "substituters and keys are merging lists, so this arrives" >&2
               echo "with no conflict and nothing on screen to say it did." >&2
               exit 1 ;;
          esac
          echo "a machine with no NVIDIA card is given neither half of it"

          # ---- the weights, where they were asked for --------------------
          [ "$modelsDirMine" = "/mnt/big/ollama/models" ] || {
            echo "modelsDir did not reach services.ollama: $modelsDirMine" >&2
            exit 1
          }
          [ "$modelsDirTheirs" = "/srv/models" ] || {
            echo "local-ai overrode a models directory the user had set:" >&2
            echo "  services.ollama.modelsDir is $modelsDirTheirs, not /srv/models" >&2
            echo "modelsDir is a scalar and must be lib.mkDefault." >&2
            exit 1
          }
          case "$modelsRule" in
            *"d /mnt/big/ollama/models "*"$modelsOwner"*) ;;
            *) echo "the models directory is created for nobody in particular:" >&2
               echo "  rules = $modelsRule" >&2
               echo "  ollama runs as $modelsOwner" >&2
               exit 1 ;;
          esac
          echo "the models directory is relocated, created, and owned by the server"

          # ---- Open WebUI dials the Ollama that is actually running ------
          [ "$webuiBaseUrl" = "http://127.0.0.1:21434" ] || {
            echo "Open WebUI was pointed somewhere Ollama is not:" >&2
            echo "  OLLAMA_API_BASE_URL is $webuiBaseUrl, not http://127.0.0.1:21434" >&2
            echo "its own default is localhost:11434, which is why this module" >&2
            echo "exists: the symptom otherwise is an empty model list." >&2
            exit 1
          }
          echo "Open WebUI follows the Ollama port the machine actually uses"
          [ "$webuiIpv6BaseUrl" = 'http://[::1]:11434' ] &&
            [ "$localAiIpv6Endpoint" = 'http://[::1]:11434/v1' ] &&
            [ "$webuiDefaultOff" = false ] || {
            echo "Open WebUI or local AI did not bracket bare IPv6, or WebUI did not stay off by default: $webuiIpv6BaseUrl / $localAiIpv6Endpoint" >&2
            exit 1
          }
          [ "$webuiBaseUrlTheirs" = "http://remote:11434" ] || {
            echo "Open WebUI overrode a base URL the user had already set: $webuiBaseUrlTheirs" >&2
            exit 1
          }
          case " $tailscaleTrustedInterfaces " in
            *" ts0 "*) ;;
            *)
              echo "tailscale trustInterface did not follow services.tailscale.interfaceName: $tailscaleTrustedInterfaces" >&2
              exit 1
              ;;
          esac
          echo "Open WebUI brackets IPv6, yields OLLAMA_API_BASE_URL, and stays off by default"

          case " $dockerGroups " in
            *" docker "*)
               echo "the default machine puts the desktop user in the docker group," >&2
               echo "which is passwordless root: groups: $dockerGroups" >&2
               exit 1 ;;
            *) echo "no docker group by default" ;;
          esac
          # Not merely "is it set" -- the value nixpkgs ships passes that and
          # still starts the unit for sddm. This asserts system accounts are
          # excluded, which is the property, and it fails on upstream's own
          # default rather than only on an empty one.
          case "$dockerRootlessCondition" in
            *"@system"*) echo "the rootless daemon skips system accounts" ;;
            *) echo "rootless docker starts for system users too:" >&2
               echo "  ConditionUser is '$dockerRootlessCondition', which does not exclude @system." >&2
               echo "  sddm is uid 175 with no subuid range -- the unit dies at every boot." >&2
               exit 1 ;;
          esac

          [ "$dockerRootlessDefault" = "true" ] || {
            echo "no docker group AND no rootless daemon: docker is simply gone" >&2
            exit 1
          }
          echo "rootless docker is what gives the default machine containers"

          # The other state. Turning the rooted daemon back on has to restore
          # the group, or docker is enabled and every command wants sudo -- and
          # rootless must go, so DOCKER_HOST is not pointed at a second daemon.
          case " $dockerRootedGroups " in
            *" docker "*) echo "opting back in to the rooted daemon restores the group" ;;
            *) echo "rooted docker is enabled but the user is not in its group" >&2
               echo "groups: $dockerRootedGroups" >&2
               exit 1 ;;
          esac
          [ "$dockerRootlessRooted" = "false" ] || {
            echo "rooted docker is on and rootless came with it" >&2
            exit 1
          }

          # ---- no Omarchy artwork on either boot splash -------------------
          #
          # The list of images is read out of omarchy.script rather than
          # written down here. What the acceptance is about is what is DRAWN,
          # and a written list cannot notice an upstream bump that starts
          # drawing a sixth file -- which is precisely how this regresses,
          # since every branded asset is a copy of a file upstream also ships.
          #
          # logos/oma.png is the one file left as upstream's, because nothing
          # draws it. That is not asserted separately: if a bump ever draws it,
          # it joins this list and fails here.
          splash_is_ours() {
            where=$1
            dir=$2
            enabled=$3
            theme=$4

            [ "$enabled" = "true" ] || {
              echo "$where: boot.plymouth.enable is $enabled" >&2
              echo "  the splash this issue is about is not on." >&2
              exit 1
            }
            [ "$theme" = "omarchy" ] || {
              echo "$where: boot.plymouth.theme is '$theme', not omarchy" >&2
              echo "  the machine boots a theme this repo does not draw." >&2
              exit 1
            }
            grep -qx 'Name=nixarchy' "$dir/omarchy.plymouth" || {
              echo "$where: the theme still calls itself:" >&2
              grep -h '^Name=' "$dir/omarchy.plymouth" >&2
              echo "  plymouth-set-default-theme --list and omarchy-plymouth-current" >&2
              echo "  both report this name." >&2
              exit 1
            }

            drawn=$(sed -n 's/.*Image("\([^"]*\)").*/\1/p' "$dir/omarchy.script" | sort -u)
            [ -n "$drawn" ] || {
              echo "$where: omarchy.script draws no images at all" >&2
              echo "  either the script changed shape or this check stopped" >&2
              echo "  being able to see what it draws -- which is worse." >&2
              exit 1
            }

            n=0
            for img in $drawn; do
              n=$((n + 1))
              test -e "$dir/$img" || {
                echo "$where: the splash draws $img and the theme has no such file" >&2
                exit 1
              }
              if cmp -s "$dir/$img" "$splashUpstream/$img"; then
                echo "$where: $img is byte-for-byte upstream's file" >&2
                echo "  #46's acceptance is that no Omarchy artwork is reachable" >&2
                echo "  from the ISO or the installed boot splash. This is." >&2
                echo "  It is drawn by $dir/omarchy.script." >&2
                exit 1
              fi
            done
            # The animation is invisible to the scrape above: the script names
            # its frames by building the string, Image("frame-" + i + ".png"),
            # so sed sees nothing to pull out and 31 files could go missing
            # without a word. What the script declares and what the theme ships
            # are checked against each other instead.
            frames=$(sed -n 's/^global\.frame_count = \([0-9]*\);.*/\1/p' \
              "$dir/omarchy.script")
            case "$frames" in
              "" | 0)
                echo "$where: the splash script declares no animation frames" >&2
                echo "  global.frame_count is what it plays; without it the" >&2
                echo "  wordmark is a still again." >&2
                exit 1
                ;;
            esac
            # ls rather than find: $dir is a symlink into the theme package, and
            # find does not descend one unless told to.
            shipped=$(ls "$dir"/frame-*.png 2>/dev/null | wc -l)
            [ "$shipped" = "$frames" ] || {
              echo "$where: the script plays $frames frames, the theme ships $shipped" >&2
              echo "  a missing frame is a blank sprite mid-animation." >&2
              exit 1
            }

            echo "$where: splash is nixarchy's, all $n images it draws are ours,"
            echo "$where: and its $frames animation frames are all present"
          }

          splash_is_ours installed "$splashInstalledDir" \
            "$splashInstalledOn" "$splashInstalledTheme"

          # The ISO is asserted the other way round, and the reversal is the
          # point of #383 rather than an exemption from this check.
          #
          # What the original issue was about is upstream Omarchy artwork
          # appearing on a nixarchy boot. The live image now draws NO splash at
          # all -- stock NixOS's installation image runs no plymouth either,
          # and on real hardware plymouth takes over KMS before the root
          # filesystem exists, which is where a ThinkPad E15 stopped with
          # nothing on screen while every VM here booted fine.
          #
          # So the older promise is kept, more strongly than before: a splash
          # that does not exist cannot draw somebody else's artwork. What has
          # to be defended now is the opposite regression -- somebody turning
          # plymouth back on for the boot medium, which is exactly the tidy-up
          # that would undo #383 without anyone noticing.
          [ "$splashIsoOn" = "false" ] || {
            echo "iso: boot.plymouth.enable is $splashIsoOn on the BOOT MEDIUM" >&2
            echo "  #383 turned it off there: plymouth grabs KMS before the" >&2
            echo "  root filesystem exists, and on hardware that hand-off can" >&2
            echo "  hang with nothing printed. Stock NixOS ships its installer" >&2
            echo "  without plymouth for the same reason." >&2
            echo "  The INSTALLED machine keeps its splash -- that is the" >&2
            echo "  assertion above, and it is untouched." >&2
            exit 1
          }
          echo "iso: the boot medium runs no plymouth, as NixOS's own does not"

          # ---- nixarchy only commits a configuration it wrote --------------
          #
          # Three assertions, and the first is the one that matters. A Mode A
          # machine -- somebody's own configuration, with nixosModules.nixarchy
          # imported into it -- must not carry the marker, because everything
          # downstream reads its presence as permission to commit and push
          # /etc/nixos to a remote of nixarchy's choosing.
          [ "$managedModeA" = "false" ] || {
            echo "importing nixosModules.nixarchy wrote /etc/nixarchy/managed." >&2
            echo "  That file means 'nixarchy wrote this machine', and it is what" >&2
            echo "  nixarchy-config-repo and the post-boot nudge gate on. On a" >&2
            echo "  configuration somebody else wrote, it makes nixarchy offer to" >&2
            echo "  commit and push a repository that is not its to publish." >&2
            echo "  Only installer/host.nix may set programs.nixarchy.installerManaged." >&2
            exit 1
          }

          # And the other way: the reference host imports installer/host.nix,
          # so it must. A gate nothing ever passes is a command nobody can run.
          test -e "$vm/etc/nixarchy/managed" || {
            echo "the installed reference host has no /etc/nixarchy/managed" >&2
            echo "  installer/host.nix sets programs.nixarchy.installerManaged;" >&2
            echo "  without the file every armed command refuses the machines" >&2
            echo "  nixarchy itself built." >&2
            exit 1
          }
          echo "the ownership marker reaches the installed host and no one else"

          # The coupling, which neither of the above can see: the marker could
          # be perfect and the command could still never look at it. Both the
          # refusal and the --check the post-boot hook calls are in this one
          # script, so this is where a missing gate would show.
          #
          # Comments stripped first. The path is named in the prose above the
          # gate as well as in the gate, and a check that a file mentions
          # something in a comment is not a check.
          repo_code=$(grep -v '^[[:space:]]*#' "$vm/sw/bin/nixarchy-config-repo" || true)
          [[ $repo_code == *'/etc/nixarchy/managed'* ]] || {
            echo "nixarchy-config-repo does not consult /etc/nixarchy/managed" >&2
            echo "  Its only gate would then be consent, not ownership." >&2
            exit 1
          }

          # Run it. The build sandbox has no /etc/nixarchy/managed, which makes
          # it exactly the unowned machine, and the refusal has to be an exit
          # code as well as a paragraph -- the post-boot hook reads --check's
          # status and nothing else.
          if "$vm/sw/bin/nixarchy-config-repo" >refusal 2>&1; then
            echo "nixarchy-config-repo succeeded on a machine nixarchy did not write:" >&2
            cat refusal >&2
            exit 1
          fi
          grep -qi "not one Nixarchy wrote" refusal || {
            echo "the refusal does not say why it refused:" >&2
            cat refusal >&2
            exit 1
          }
          grep -q "nixos-config-repo" refusal || {
            echo "the refusal names no way for the user to do it themselves" >&2
            cat refusal >&2
            exit 1
          }
          if "$vm/sw/bin/nixarchy-config-repo" --check >check 2>&1; then
            echo "--check asked for a nudge on a machine nixarchy did not write" >&2
            cat check >&2
            exit 1
          fi
          test ! -s check || {
            echo "--check is documented as printing nothing; it printed:" >&2
            cat check >&2
            exit 1
          }
          echo "on an unowned machine it refuses, says why, and nudges nobody"

          # ---- and a way to reach it that is not a notification ------------
          #
          # The command was reachable by nudge or by knowing its name, which
          # makes "I changed things, is that backed up?" a question with no
          # answer in the interface. The row is also the drift path's front
          # door: running it on an armed repository is what commits and pushes
          # what has piled up since.
          row=$(sed -n '/"system.recovery.backup"/,/^  }/p' "$vm/etc/nixarchy/omarchy-menu.jsonc")
          test -n "$row" || {
            echo "the menu has no System > Back up configuration row" >&2
            echo "  nixarchy-config-repo is then reachable only by acting on a" >&2
            echo "  notification, or by knowing the command's name." >&2
            exit 1
          }
          case "$row" in
            *nixarchy-config-repo*) ;;
            *) echo "the backup row does not call nixarchy-config-repo:" >&2
               echo "$row" >&2; exit 1 ;;
          esac
          # Same predicate as the command's own, or the row draws on machines
          # where choosing it can only produce the refusal above.
          case "$row" in
            */etc/nixarchy/managed*) ;;
            *) echo "the backup row is not gated on ownership:" >&2
               echo "$row" >&2
               echo "  on a machine nixarchy did not write it would render, and" >&2
               echo "  clicking it would only ever print a refusal." >&2
               exit 1 ;;
          esac
          echo "the menu reaches it, on the machines where it can work"

          # ---- devenv: nothing at all until it is asked for ---------------
          for pair in "package:$devenvOffPackage" "bash hook:$devenvOffBash" \
            "zsh hook:$devenvOffZsh" "fish hook:$devenvOffFish" \
            "substituter:$devenvOffCache"; do
            if [ "''${pair#*:}" != "false" ]; then
              echo "devenv is off, but its ''${pair%%:*} is on the machine anyway." >&2
              echo "A configuration that never selects devenv must gain nothing." >&2
              exit 1
            fi
          done
          echo "devenv adds no package, no hook and no substituter until selected"

          # ---- and everything once it is ----------------------------------
          for pair in "package:$devenvOnPackage" "bash hook:$devenvOnBash" \
            "zsh hook:$devenvOnZsh" "fish hook:$devenvOnFish" \
            "substituter:$devenvOnCache" "public key:$devenvOnKey"; do
            if [ "''${pair#*:}" != "true" ]; then
              echo "devenv is enabled but its ''${pair%%:*} is missing." >&2
              exit 1
            fi
          done
          echo "devenv installs, hooks bash, zsh and fish, and trusts its cache"

          # A merging type, so ours composes rather than replaces. If this
          # fails the machine lost Omarchy's aliases and functions the moment
          # devenv was selected, and nothing else would have said so.
          [ "$devenvOnOmarchyChain" = "true" ] || {
            echo "selecting devenv displaced Omarchy's bash chain from /etc/bashrc" >&2
            exit 1
          }
          echo "the devenv hook composes with the shell chain rather than replacing it"

          # ---- declining caches is not undone by selecting devenv ---------
          [ "$devenvNoCacheCache" = "false" ] || {
            echo "binaryCaches = false, yet devenv added devenv.cachix.org." >&2
            echo "A substituter is trust, and it merges into the list with no" >&2
            echo "conflict and no warning -- which is why it must be asked for." >&2
            exit 1
          }
          [ "$devenvNoCachePackage" = "true" ] || {
            echo "declining the cache also removed devenv itself" >&2
            exit 1
          }
          echo "devenv respects binaryCaches = false and still installs"

          # ---- boxes: off adds nothing, anywhere ---------------------------
          for pair in "podman:$boxesOffPodman" "distrobox containers:$boxesOffContainers" \
            "distrobox unit:$boxesOffUnit" "distrobox in systemPackages:$boxesOffSystemPkg" \
            "distrobox in home.packages:$boxesOffHomePkg"; do
            case "''${pair%%:*}" in
              "distrobox containers") want=true ;;
              *) want=false ;;
            esac
            if [ "''${pair#*:}" != "$want" ]; then
              echo "services.boxes is off, but its ''${pair%%:*} says otherwise on the machine anyway." >&2
              echo "A configuration that never selects boxes must gain nothing -- neither on the" >&2
              echo "NixOS side (podman, distrobox in systemPackages) nor across into Home Manager" >&2
              echo "(distrobox.containers, its systemd unit, or a second copy in home.packages)." >&2
              exit 1
            fi
          done
          echo "boxes adds no podman, no distrobox and nothing in Home Manager until selected"

          # ---- boxes: on reaches Home Manager, and still refuses the unit --
          for pair in "podman:$boxesOnPodman" "distrobox containers:$boxesOnContainers" \
            "distrobox in systemPackages:$boxesOnSystemPkg"; do
            if [ "''${pair#*:}" != "true" ]; then
              echo "services.boxes is enabled with a machine declared, but its ''${pair%%:*} is missing." >&2
              exit 1
            fi
          done
          [ "$boxesOnImage" = "archlinux:latest" ] || {
            echo "the declared machine's image did not reach programs.distrobox.containers.dev:" >&2
            echo "got '$boxesOnImage'" >&2
            exit 1
          }
          echo "boxes on with one machine: podman, the package, and the container all land"

          # This is the row that matters most. Home Manager's OWN default for
          # enableSystemdUnit is `containers != { } && package != null` -- true
          # the instant a machine is declared -- so this has to prove the unit
          # is STILL absent, not merely that "off" produced nothing. Its
          # ExecStart bakes a literal /nix/store/... path
          # (the distrobox package's own /bin/distrobox-assemble) straight
          # into the unit file, the same
          # GC-survival hazard nixpkgs#478154 describes and modules/services/
          # boxes.nix already refuses for distrobox itself.
          for pair in "distrobox unit:$boxesOnUnit" "distrobox in home.packages:$boxesOnHomePkg"; do
            if [ "''${pair#*:}" != "false" ]; then
              echo "services.boxes is enabled, but its ''${pair%%:*} is present anyway." >&2
              echo "enableSystemdUnit must stay refused: its ExecStart bakes a literal" >&2
              echo "/nix/store/... path into the unit, the same hazard distrobox itself is" >&2
              echo "never allowed to be reached through (nixpkgs#478154)." >&2
              exit 1
            fi
          done
          echo "boxes on still refuses Home Manager's own systemd unit, and installs distrobox once"

          # ---- sops-nix: imported by everyone, inert until asked --------
          for pair in "systemd unit:$sopsOffUnit" "activation script:$sopsOffActivation"; do
            if [ "''${pair#*:}" != "false" ]; then
              echo "no secret is declared, yet sops-nix put a ''${pair%%:*} on the machine." >&2
              echo "Importing the module must cost a Mode A machine nothing. If an" >&2
              echo "upstream bump stopped gating on sops.secrets/sops.templates, this" >&2
              echo "is where that shows up -- do not fix it by removing the check." >&2
              exit 1
            fi
          done
          [ "$sopsOffSecrets" = "true" ] && [ "$sopsOffTemplates" = "true" ] || {
            echo "nixarchy declared a sops secret or template of its own." >&2
            echo "It must declare neither: the mechanism exists for the modules" >&2
            echo "that opt into it, not for every machine that imports nixarchy." >&2
            exit 1
          }
          [ "$sopsOnActive" = "true" ] || {
            echo "declaring a sops secret produced no activation path at all," >&2
            echo "so the inertness checked above is an import that never worked." >&2
            exit 1
          }
          echo "sops-nix is imported, declares nothing, and works when asked"

          echo "every option adds what it should and removes it again"

          python3 ${./coverage.py}

        # ---- the lock screen has a PAM stack ------------------------------
        # Omarchy 4.x's lock screen is quickshell-native and reads
        # /etc/pam.d/omarchy-lock-password. This module used to declare
        # security.pam.services.hyprlock instead -- PAM for a program the
        # desktop no longer runs -- so `omarchy-shell lock lock` answered
        # "missing-pam" and the screen stayed unlocked, on a real laptop,
        # through the keybinding, the menu, idle, lid close and suspend.
        test -e "$vm/etc/pam.d/omarchy-lock-password" || {
          echo "no /etc/pam.d/omarchy-lock-password: the lock screen cannot authenticate" >&2
          exit 1
        }
        grep -q 'pam_unix.so' "$vm/etc/pam.d/omarchy-lock-password" || {
          echo "the lock PAM stack has no pam_unix auth" >&2; exit 1; }
        # #1492: autologin leaves the login keyring locked; the lock screen opens it.
        grep -q 'pam_gnome_keyring.so' "$vm/etc/pam.d/omarchy-lock-password" || {
          echo "the lock PAM stack does not unlock the login keyring" >&2; exit 1; }
        if [ -e "$vm/etc/pam.d/hyprlock" ]; then
          echo "still declaring PAM for hyprlock, which Omarchy 4 does not run" >&2
          exit 1
        fi
        echo "the lock screen has a PAM stack"

        # ---- printing is on, cups-browsed is not --------------------------
        # 4.0.2 dropped cups-browsed from base.packages and from the services
        # it enables -- "Harden CUPS printer discovery and administration".
        # NixOS defaults services.printing.browsed.enable to
        # services.avahi.enable, which this module sets, so the daemon
        # upstream removed kept running here by inheritance: as root, with no
        # hardening, creating queues from mDNS announcements. Asserted rather
        # than trusted, because the coupling lives in nixpkgs and a bump can
        # bring it back without touching a line of this repo.
        if [ -e "$vm/etc/systemd/system/cups-browsed.service" ]; then
          echo "cups-browsed is on the machine again -- upstream removed it in 4.0.2." >&2
          echo "It comes back through services.printing.browsed.enable, which" >&2
          echo "nixpkgs defaults to services.avahi.enable." >&2
          exit 1
        fi
        test -e "$vm/etc/systemd/system/cups.service" || {
          echo "printing is off entirely: browsed was meant to go, not CUPS" >&2
          exit 1
        }
        echo "printing is on and cups-browsed is not"

        # ---- the remaining user units exist and name store paths ----------
        # Upstream ships these under default/systemd/user, which is not a
        # systemd search path, so nothing ever loaded them: no lock before
        # suspend, no crash watcher. Their
        # ExecStart lines are all /usr/bin/..., so declaring them is only half
        # the job -- the paths have to be real too.
        for unit in omarchy-sleep-lock omarchy-crash-watch \
          omarchy-recover-internal-monitor omarchy-fcitx5; do
          test -e "$vm/etc/systemd/user/$unit.service" || {
            echo "$unit.service is not installed where systemd looks" >&2; exit 1; }
          # #1276: only in a Hyprland session, never in a system user manager
          # (the SDDM greeter), and the pre-session unit gated on nothing.
          if [ "$unit" = omarchy-recover-internal-monitor ]; then
            ! grep -q '^ConditionEnvironment=' "$vm/etc/systemd/user/$unit.service" || {
              echo "$unit is gated on a session variable it runs too early to see" >&2; exit 1; }
          else
            grep -qx 'ConditionEnvironment=HYPRLAND_INSTANCE_SIGNATURE' "$vm/etc/systemd/user/$unit.service" || {
              echo "$unit missing ConditionEnvironment=HYPRLAND_INSTANCE_SIGNATURE" >&2; exit 1; }
          fi
          grep -qx 'ConditionUser=!@system' "$vm/etc/systemd/user/$unit.service" || {
            echo "$unit would start in a system user manager (no ConditionUser=!@system)" >&2; exit 1; }
        done
        if test -e "$vm/etc/systemd/user/bt-agent.service" || \
          test -L "$vm/etc/systemd/user/bt-agent.service"; then
          echo "bt-agent.service must not be installed permanently" >&2
          exit 1
        fi
        if grep -rl '/usr/bin/' "$vm/etc/systemd/user/"*.service >/dev/null 2>&1; then
          echo "a user unit still points at /usr/bin, which does not exist here:" >&2
          grep -rl '/usr/bin/' "$vm/etc/systemd/user/"*.service >&2
          exit 1
        fi
        test -e "$vm/etc/systemd/user/graphical-session.target.wants/omarchy-sleep-lock.service" || {
          echo "omarchy-sleep-lock is installed but never started" >&2; exit 1; }
        echo "the remaining user units are installed, wanted, and name store paths"

        # ---- logind gives sleep-lock time to work -------------------------
        grep -q 'HandlePowerKey=ignore' "$vm/etc/systemd/logind.conf" || {
          echo "the power button still hard-poweroffs instead of opening the menu" >&2
          exit 1
        }
        grep -q 'InhibitDelayMaxSec=15' "$vm/etc/systemd/logind.conf" || {
          echo "no inhibit delay: sleep-lock may not secure the screen before suspend" >&2
          exit 1
        }
        echo "logind defers the power key and allows an inhibit delay"

        # ---- fonts resolve to Omarchy's, not nixpkgs' ---------------------
        grep -q 'JetBrainsMono Nerd Font' "$vm/etc/fonts/conf.d/50-omarchy.conf" 2>/dev/null || {
          echo "fontconfig does not pin Omarchy's monospace; fc-match answers Adwaita Mono" >&2
          exit 1
        }
        echo "fontconfig pins Omarchy's font choices"

        # ---- the network image has a stable name and label -----------------
        #
        # Interpolated rather than grepped, because reading these forces the
        # ISO configurations to evaluate -- which is what makes the volumeID
        # assertions in installer/cd.nix fire at PR time. Nothing else here
        # evaluates them, and a release build finding it is a release too
        # late.
        #
        isoName=${inputs.self.nixosConfigurations.iso-net.config.image.baseName}
        isoLabel=${inputs.self.nixosConfigurations.iso-net.config.isoImage.volumeID}
        case "$isoName" in
          *${inputs.self.packages.${system}.omarchy.version}*) ;;
          *) echo "the ISO filename does not carry the version: $isoName" >&2; exit 1 ;;
        esac
        case "$isoLabel" in
          NIXARCHY_*) ;;
          *) echo "the ISO volume label is unexpected: $isoLabel" >&2; exit 1 ;;
        esac
        test "$legacyIsoSame" = true || {
          echo "mkUserIso's old outputs do not both give the network image" >&2
          exit 1
        }
        echo "the network image has a versioned name and label; old output arguments agree"

        # ---- a flatpak is pickable, by the tooling that already exists ------
        #
        # The whole reason flatpaks went into services.nix rather than a fourth
        # file is that nixarchy-service-enable then handles them unchanged --
        # same #@ markers, and its "is the marked line live?" test is the one
        # that works for a line not beginning with the id.
        #
        # That makes two things silently coupled: the row has to be IN the
        # services template, and the menu row has to call service-enable. Move
        # flatpaks to their own file and the menu still renders, still looks
        # right, and answers "no service 'geforce-now'" when clicked. So assert
        # the coupling rather than trusting it.
        for id in ${toString (builtins.attrNames (import ../data/flatpaks.nix))}; do
          grep -qE "#@ $id([[:space:]]|$)" "$vm/etc/nixarchy/services-template.nix" || {
            echo "flatpak '$id' has no marked row in the services template:" >&2
            echo "  nixarchy-service-enable $id will fail, and the menu row calls exactly that" >&2
            exit 1
          }
          # And commented out to begin with -- a catalogue that installs itself
          # is not a catalogue.
          grep -qE "^[[:space:]]*#.*#@ $id([[:space:]]|$)" "$vm/etc/nixarchy/services-template.nix" || {
            echo "flatpak '$id' is live in the template: it would install unasked" >&2
            exit 1
          }
        done
        echo "every flatpak has a commented, marked row the existing tooling can enable"

        # ---- the picker's flatpak rows are ONE line each ---------------------
        #
        # The index is tab-separated, six fields, one row per line. The preview
        # field is prose and carries its newlines escaped for exactly that
        # reason. Write a real newline into it and the row silently becomes
        # several rows -- which the picker renders without complaint, as
        # unselectable nonsense between the real entries. That shipped once
        # during development and nothing but reading the file caught it.
        rows=$(sed -n 's/.*flatpakrows=\(\/nix\/store[^ ]*\).*/\1/p' "$vm/sw/bin/nixarchy-search" | head -1)
        test -n "$rows" || { echo "nixarchy-search names no flatpak rows file" >&2; exit 1; }
        bad=$(awk -F'\t' 'NF != 6 {print NR": "NF" fields"}' "$rows")
        if [ -n "$bad" ]; then
          echo "the picker's flatpak rows are not all six tab-separated fields:" >&2
          echo "$bad" >&2
          echo "  a real newline in the preview field splits one row into several" >&2
          exit 1
        fi
        awk -F'\t' '$1 != "flatpak" {print; exit 1}' "$rows" >/dev/null || {
          echo "a flatpak row does not carry the flatpak kind, so routing will miss it" >&2
          exit 1
        }
        echo "the picker's flatpak rows are $(wc -l < "$rows") well-formed lines"

        # ---- the picker's try key is real, and routed -----------------------
        #
        # The pkg and app previews advertise ctrl-t. A footer that names a key
        # fzf does not intercept is a promise the picker cannot keep, and a key
        # fzf intercepts but nothing routes is a silent no-op -- both read as
        # "try is broken" to the person in the picker. So the built script must
        # carry both halves: the --expect that intercepts the key, and the
        # `nixarchy try` call the footer is selling.
        grep -q -- '--expect=ctrl-t' "$vm/sw/bin/nixarchy-search" || {
          echo "nixarchy-search advertises ctrl-t but fzf does not intercept it" >&2
          echo "  the preview footers promise a try key; --expect=ctrl-t is what honours it" >&2
          exit 1
        }
        grep -q 'nixarchy try ' "$vm/sw/bin/nixarchy-search" || {
          echo "nixarchy-search intercepts ctrl-t but routes it to nothing:" >&2
          echo "  no 'nixarchy try' call in the built script" >&2
          exit 1
        }
        echo "the picker's try key is intercepted and routes to nixarchy try"

        # And that `nixarchy try` REACHES something. The assertion above is
        # about the call site; this is about the route, and the difference is
        # not academic -- both halves of #498 shipped green with no `try` row
        # in the dispatcher, so ctrl-t ran `nixarchy try foo`, fell through to
        # `exec omarchy try foo`, and died as "Unknown Omarchy command".
        # omarchy's dispatcher discovers only omarchy-* siblings, and
        # nixarchy-try is not one.
        #
        # Every subcommand the dispatcher advertises, checked the same way: a
        # usage line promising a command that routes nowhere is the same
        # defect, and this is the file that would otherwise let the next one
        # through.
        #
        # These five have no file of their own -- nixarchy-search and
        # nixarchy-apply are built by writeShellApplication in
        # modules/apps.nix rather than shipped in nix-bin -- so they cannot be
        # derived below and are named here.
        for verb in try search apply vm box secret; do
          grep -qE "^ *$verb\)" "$vm/sw/bin/nixarchy" || {
            echo "the nixarchy dispatcher has no route for '$verb':" >&2
            echo "  it falls through to \`exec omarchy $verb\`, which knows only" >&2
            echo "  omarchy-* siblings, so the command dies as 'Unknown Omarchy" >&2
            echo "  command' -- with nothing naming the real cause." >&2
            exit 1
          }
        done

        # ---- and every command that SAYS it is a verb (#538) ---------------
        #
        # The list above is hand-written, under a comment promising it was
        # "the file that would otherwise let the next one through". It let ten
        # through: `try` was found by hand and fixed alone, nothing
        # generalised the fix, and android, ask, channel, config repo, home
        # backup, local-ai, preview, reinstall iso, rollback and unfreeze were
        # all shipped, documented, and dead on arrival.
        #
        # So this half is DERIVED. Each command's header names the verb it
        # answers to:
        #
        #   # omarchy:examples=nixarchy channel stable
        #
        # and the FILE NAME says where the verb ends: the shortest run of
        # leading words whose `-`-join equals the file's stem is the verb
        # path, and whatever follows is arguments. `nixarchy config repo` is
        # two words because the file is nixarchy-config-repo; `nixarchy
        # channel stable` is one because the file is nixarchy-channel.
        #
        # That distinction is precisely what a `^ *$verb\)` grep cannot make,
        # and why the two-word commands were invisible to the loop above.
        binDir=$omarchyPath/bin
        derived=0
        for f in "$binDir"/nixarchy-*; do
          [ -f "$f" ] || continue
          stem=$(basename "$f"); stem=''${stem#nixarchy-}

          ex=$(grep -m1 '^# omarchy:examples=nixarchy ' "$f" || true)
          # A command that never claims to be a verb is not one. Several are
          # reached only from the menu or by another script, and this check
          # has no opinion about those -- it checks the promise, not the file.
          [ -n "$ex" ] || continue

          joined=""; verbpath=""
          for w in ''${ex#\# omarchy:examples=nixarchy }; do
            if [ -z "$joined" ]; then joined="$w"; verbpath="$w";
            else joined="$joined-$w"; verbpath="$verbpath $w"; fi
            [ "$joined" = "$stem" ] && break
          done

          [ "$joined" = "$stem" ] || {
            echo "::error::nixarchy-$stem's example does not name a verb path" >&2
            echo "  matching its file name:" >&2
            echo "    $ex" >&2
            echo "  Either the example or the file name is wrong; this check" >&2
            echo "  cannot tell which and will not guess." >&2
            exit 1
          }
          derived=$((derived + 1))

          first=''${verbpath%% *}
          second=""
          case "$verbpath" in *" "*) second=''${verbpath#* } ;; esac

          grep -qE "^ *$first\)" "$vm/sw/bin/nixarchy" || {
            echo "::error::nixarchy-$stem says it answers to '$verbpath'," >&2
            echo "  and the dispatcher has no '$first)' row. It falls through" >&2
            echo "  to \`exec omarchy $verbpath\`, and omarchy builds" >&2
            echo "  omarchy-<words> and globs omarchy-* only -- so it dies as" >&2
            echo "  'Unknown Omarchy command'. Shipped, documented, dead." >&2
            exit 1
          }

          if [ -n "$second" ]; then
            grep -qE "^ *$second\) *shift 2; exec nixarchy-$stem" "$vm/sw/bin/nixarchy" || {
              echo "::error::nixarchy-$stem says it answers to '$verbpath'." >&2
              echo "  The outer '$first)' row exists and nothing inside it" >&2
              echo "  routes '$second' to nixarchy-$stem." >&2
              exit 1
            }
          fi
        done

        # And each of those answers --help with its usage rather than running.
        # nixarchy-unfreeze went straight to its rewrite prompt, and
        # nixarchy-local-ai ran the whole setup.
        for f in "$binDir"/nixarchy-*; do
          grep -q '^# omarchy:examples=nixarchy ' "$f" || continue
          helpout=$(HOME=$PWD/help-home NIXARCHY_FLAKE=$PWD/no-flake timeout 20 "$f" --help </dev/null 2>&1) || {
            echo "::error::$(basename "$f") --help exited nonzero:" >&2
            printf '%s\n' "$helpout" | tail -5 >&2
            exit 1
          }
          grep -qi 'usage' <<<"$helpout" || {
            echo "::error::$(basename "$f") --help printed no usage:" >&2
            printf '%s\n' "$helpout" | head -5 >&2
            exit 1
          }
        done
        echo "every routed nixarchy command answers --help with its usage"

        # Rollback moves the system and leaves the flake describing the newer
        # one, so the next apply or update rebuilds what it left. Run for real
        # with the switch stubbed, and it must say so after switching.
        mkdir -p rb-stubs
        echo '[{"generation":1,"date":"d","nixosVersion":"v","kernelVersion":"6.1","current":false},{"generation":2,"date":"d","nixosVersion":"v","kernelVersion":"6.1","current":true}]' > rb-gens.json
        printf '#!/bin/sh\ncat %s/rb-gens.json\n' "$PWD" > rb-stubs/nixos-rebuild
        printf '#!/bin/sh\ncase "$1" in choose) head -1 ;; confirm) exit 0 ;; esac\n' > rb-stubs/gum
        printf '#!/bin/sh\necho 6.1.0\n' > rb-stubs/uname
        printf '#!/bin/sh\nexit 0\n' > rb-stubs/sudo
        chmod +x rb-stubs/*
        rbout=$(PATH="$PWD/rb-stubs:$vm/sw/bin:$PATH" "$omarchyPath/bin/nixarchy-rollback" </dev/null 2>&1) || {
          echo "nixarchy-rollback failed against stubbed generations:" >&2
          printf '%s\n' "$rbout" | tail -8 >&2
          exit 1
        }
        grep -q 'Now on generation 1' <<<"$rbout" || {
          echo "the stubbed rollback never reached the switch:" >&2
          printf '%s\n' "$rbout" | tail -8 >&2
          exit 1
        }
        grep -q 'still describes the generation you left' <<<"$rbout" || {
          echo "nixarchy-rollback does not warn that the next apply rebuilds what it left" >&2
          exit 1
        }
        echo "rollback warns that the configuration still describes the newer system"

        # The search index is rebuilt when what it is built from changes, not
        # after every apply. Keyed on the system generation, each rebuild cost
        # a minute of reindexing an unchanged nixpkgs on the next search. The
        # built script's own functions and variables, run against a cache.
        search="$vm/sw/bin/nixarchy-search"
        {
          grep -E '^[[:space:]]*(nixpkgs|walk|optionsjson|appindex|apptable|flatpakrows|pkgnewrow)=/nix/store' "$search"
          sed -n '/^[[:space:]]*stamp_key() {/,/^[[:space:]]*}$/p; /^[[:space:]]*index_stale() {/,/^[[:space:]]*}$/p' "$search"
        } > stale.sh
        grep -q 'index_stale()' stale.sh || { echo "nixarchy-search has no index_stale: what decides a reindex moved" >&2; exit 1; }
        mkdir -p search-cache
        (
          . ./stale.sh
          index=search-cache/index.tsv; stamp=search-cache/stamp
          echo row > "$index"; stamp_key > "$stamp"
          if index_stale; then echo "an index built from these exact inputs reads as stale" >&2; exit 1; fi
          nixpkgs=/nix/store/another-nixpkgs
          index_stale || { echo "a different nixpkgs did not make the index stale" >&2; exit 1; }
        ) || exit 1
        echo "the search index is rebuilt when nixpkgs changes, not after every apply"

        # The floor this repository keeps arriving at: a loop that iterated
        # nothing satisfies every assertion above while proving nothing -- and
        # this check exists because that exact silence shipped ten broken
        # commands.
        if [ "$derived" -lt 8 ]; then
          echo "::error::only $derived commands declared a verb, which is too" >&2
          echo "  few to be real -- this check is not reading the headers." >&2
          exit 1
        fi
        echo "every advertised nixarchy subcommand has a route ($derived derived)"

        # ---- a package miss opens the picker, not a URL (#492) --------------
        #
        # Grepped from the built script text, like the flatpak rows above:
        # these names are load-bearing, and renaming one is a deliberate CI
        # trip-wire rather than an accident.
        pkgadd="$vm/sw/bin/nixarchy-pkg-add"
        search="$vm/sw/bin/nixarchy-search"
        grep -q 'nixarchy-search' "$pkgadd" || {
          echo "nixarchy-pkg-add never reaches for the picker: a miss is a dead end again" >&2
          exit 1
        }
        if grep -q 'search\.nixos\.org' "$pkgadd"; then
          echo "nixarchy-pkg-add answers a miss with a URL again -- that is the homework #492 removed" >&2
          exit 1
        fi
        # Both halves of the recursion guard: the picker declares itself, and
        # the writer checks. Lose either and a bad index row opens pickers
        # inside pickers forever.
        grep -q 'NIXARCHY_IN_PICKER' "$pkgadd" || {
          echo "nixarchy-pkg-add lost the in-picker guard: a miss inside the picker recurses" >&2
          exit 1
        }
        grep -q 'export NIXARCHY_IN_PICKER=1' "$search" || {
          echo "nixarchy-search no longer declares itself to its writers (NIXARCHY_IN_PICKER)" >&2
          exit 1
        }
        echo "a package miss opens the picker, with the recursion guard in place"

        # ---- the index carries meta, and the picker carries status (#493) ---
        walkfile=$(sed -n 's/.*walk=\(\/nix\/store[^ ]*\).*/\1/p' "$search" | head -1)
        test -n "$walkfile" || {
          echo "nixarchy-search names no meta-walk file: the indexer lost its package source" >&2
          exit 1
        }
        for field in homepage license unfree broken recurseForDerivations; do
          grep -q "$field" "$walkfile" || {
            echo "the index walk ($walkfile) no longer carries '$field'" >&2
            echo "  nix search --json has only pname/version/description; the walk exists" >&2
            echo "  precisely to carry the rest (#493)" >&2
            exit 1
          }
        done
        grep -q 'mark_live' "$search" || {
          echo "nixarchy-search lost its status pass: rows no longer say enabled/queued" >&2
          exit 1
        }
        # The baked licence-policy constant, in its default (allow) state.
        grep -q 'allowunfree=true' "$search" || {
          echo "nixarchy-search does not carry allowunfree=true on a default config" >&2
          exit 1
        }
        echo "the picker's index carries meta and its rows carry status"

        # ---- unfree help is the narrow grant (#497) --------------------------
        grep -q 'allowUnfreePredicate' "$pkgadd" || {
          echo "nixarchy-pkg-add no longer offers allowUnfreePredicate for a disallowed unfree package" >&2
          exit 1
        }
        grep -q '#@unfree-allow' "$pkgadd" || {
          echo "the unfree grant lost its #@unfree-allow marker, so a second add would scaffold a" >&2
          echo "  second predicate -- and nixpkgs.config keys do not merge" >&2
          exit 1
        }
        test "$pkgAddUnfreeOff" = true || {
          echo "with allowUnfree = false the built nixarchy-pkg-add does not carry allowunfree=false:" >&2
          echo "  the baked policy constant no longer follows the option, so the unfree help" >&2
          echo "  fires never or always" >&2
          exit 1
        }
        test "$defaultInstallUnfreeOff" = true || {
          echo "with allowUnfree = false the built nixarchy-default-install does not carry allowunfree=false:" >&2
          echo "  the baked policy constant no longer follows the option, so the unfree refusal" >&2
          echo "  fires never or always" >&2
          exit 1
        }
        echo "unfree help scaffolds the narrow grant, and the baked policy follows the option"

        # Evaluating the default at all is the assertion; this pins what it carries.
        test "$otherChannelConfigKeys" = allowUnfree || {
          echo "otherChannel.config's default on vm carries '$otherChannelConfigKeys', expected 'allowUnfree'" >&2
          exit 1
        }
        echo "otherChannel.config's default evaluates, and carries this machine's unfree answer"

        # ---- machines pull only when asked ---------------------------------
        test "$fleetOff" = false || {
          echo "system.autoUpgrade is on without programs.nixarchy.fleet.enable" >&2
          echo "  a machine that did not ask for a fleet must not acquire a timer:" >&2
          echo "  the next pull reverts anything under /etc/nixos that was not pushed" >&2
          exit 1
        }
        test "$fleetOn" = true || {
          echo "fleet.enable does not reach system.autoUpgrade; nothing would pull" >&2; exit 1; }
        test "$fleetUrl" = "github:me/config" || {
          echo "fleet.url did not reach system.autoUpgrade.flake: got '$fleetUrl'" >&2; exit 1; }
        test "$fleetPersistent" = true || {
          echo "the upgrade timer is not persistent; a laptop asleep at the hour never catches up" >&2
          exit 1
        }
        test "$fleetNoUrlRefused" = true || {
          echo "fleet.enable with no url did not reach fleet's own assertion" >&2
          exit 1
        }
        test "$fleetDelayTheirs" = "10min" || {
          echo "fleet overrode a randomizedDelaySec the user had already set: got '$fleetDelayTheirs'" >&2
          exit 1
        }
        case "$fleetOnFailure" in
          *nixarchy-upgrade-failed*) ;;
          *)
            echo "nixos-upgrade has no OnFailure hook (got '$fleetOnFailure')" >&2
            echo "  an upgrade that starts failing stops delivering configuration and" >&2
            echo "  says nothing -- which is what this option exists to survive" >&2
            exit 1
            ;;
        esac

        # ---- and the reference account is not locked out -------------------
        test -n "$referencePassword" || {
          echo "the reference machine's account has no password at all" >&2
          echo "  installer/host.nix must set hashedPasswordFile: the installer" >&2
          echo "  writes /var/lib/nixarchy/password.hash and the system reads it" >&2
          echo "  at runtime, so the value never enters a derivation. Without it" >&2
          echo "  an offline install of the reference closure (#436) boots to a" >&2
          echo "  login prompt nobody can answer." >&2
          exit 1
        }
        case "$referencePassword" in
          /var/lib/nixarchy/*) ;;
          *)
            echo "the reference password comes from '$referencePassword'," >&2
            echo "  not the file the installer writes" >&2
            exit 1
            ;;
        esac

        # ---- and a single machine updates only when asked ------------------
        test "$autoUpdateOff" = false || {
          echo "an unattended update timer exists without autoUpdate.enable" >&2
          echo "  a machine nobody asked must not rebuild itself at 03:00" >&2
          exit 1
        }
        test "$autoUpdateOn" = true || {
          echo "autoUpdate.enable produced no timer; nothing would ever run" >&2; exit 1; }
        test "$autoUpdateDates" = "Sun 04:00" || {
          echo "autoUpdate.dates did not reach the timer: got '$autoUpdateDates'" >&2; exit 1; }
        test "$autoUpdatePersistent" = true || {
          echo "the update timer is not persistent; a laptop asleep at the hour never catches up" >&2
          exit 1
        }
        # ONE input. A bare `nix flake update` moves nixarchy too, which would
        # change somebody's desktop overnight -- the decision this module
        # deliberately does not make, and a one-word regression away.
        case "$autoUpdateScript" in
          *"flake update nixpkgs"*) ;;
          *)
            echo "the unattended update does not move nixpkgs specifically" >&2
            echo "  a bare 'nix flake update' moves nixarchy too and changes the" >&2
            echo "  desktop under someone who asked only for security updates" >&2
            exit 1
            ;;
        esac
        case "$autoUpdateScript" in
          *"uncommitted changes"*) ;;
          *)
            echo "the dirty-tree guard is gone from the unattended update" >&2
            echo "  /etc/nixos is edited by hand; rebuilding it unattended would" >&2
            echo "  deploy whatever was half-finished, unwatched, at 03:00" >&2
            exit 1
            ;;
        esac
        case "$autoUpdateOnFailure" in
          *nixarchy-upgrade-failed*) ;;
          *)
            echo "the unattended update has no OnFailure hook" >&2
            echo "  one that starts failing stops delivering security updates and" >&2
            echo "  looks exactly like a machine that is up to date" >&2
            exit 1
            ;;
        esac
        echo "the fleet timer is off unless asked, and leaves a mark when it fails"

        # ---- the home half is backed up by an allowlist, and only on our own
        #      machines -------------------------------------------------------
        #
        # Everything a person customises about this desktop -- the bar layout,
        # the keybindings, the themes they made -- is seeded with `cp -rn` and
        # therefore lives outside every generation, outside Home Manager's
        # rollback and outside /etc/nixos. nixarchy-home-backup is the only
        # thing on the machine that gets it off the disk.

        test -e "$vm/sw/bin/nixarchy-home-backup" || {
          echo "nixarchy-home-backup is not on PATH; the menu rows call a command that is not there" >&2
          exit 1
        }

        # `cmp` decides, on restore, whether a file differs from the backup and
        # therefore whether the user's version is saved alongside. It comes
        # from diffutils, which is NOT in the omarchy package's runtimeDeps --
        # it is on PATH only because NixOS puts it in requiredPackages. Assert
        # that rather than trust it: without cmp every restore reports every
        # file as changed and litters $HOME with .bak copies of files that
        # never differed.
        test -e "$vm/sw/bin/cmp" || {
          echo "no cmp on the system path: nixarchy-home-backup restore cannot tell a changed file from an identical one" >&2
          exit 1
        }

        # ---- the ownership gate, both ways --------------------------------
        #
        # The epic's third done-criterion: every command refuses on a machine
        # nixarchy did not install. .nixarchy-url is written by
        # installer/mkFlake.nix and by nothing else, so its absence is
        # "somebody imported nixosModules.nixarchy into a config they own".
        gateHome=$TMPDIR/gate-home
        gateFlake=$TMPDIR/gate-flake
        mkdir -p "$gateHome" "$gateFlake"

        if HOME=$gateHome NIXARCHY_FLAKE=$gateFlake "$homeBackup" --check; then
          echo "nixarchy-home-backup --check passes with no .nixarchy-url in the flake" >&2
          echo "  the menu rows would appear, and the command would run, on a machine" >&2
          echo "  whose owner never asked nixarchy to manage their home directory" >&2
          exit 1
        fi
        if HOME=$gateHome NIXARCHY_FLAKE=$gateFlake "$homeBackup" >/dev/null 2>&1; then
          echo "nixarchy-home-backup ran on a machine with no ownership marker" >&2
          exit 1
        fi

        touch "$gateFlake/.nixarchy-url"
        HOME=$gateHome NIXARCHY_FLAKE=$gateFlake "$homeBackup" --check || {
          echo "nixarchy-home-backup --check refuses on a machine nixarchy DID install" >&2
          echo "  both menu rows would be permanently hidden" >&2
          exit 1
        }
        echo "nixarchy-home-backup refuses without the ownership marker, and runs with it"

        # ---- the allowlist is an allowlist ---------------------------------
        #
        # ~/.config holds gh's token, the agent credential files
        # nixarchy-config-repo's own agent_ready enumerates, and live browser
        # sessions. The entire design is "never ~/.config wholesale", and that
        # is one line away from being untrue at any time.
        allowlist=$(HOME=$gateHome NIXARCHY_FLAKE=$gateFlake "$homeBackup" --list)

        for want in .config/omarchy/shell.json .config/hypr/ \
          .config/omarchy/themes/ .local/state/omarchy/ \
          .config/omarchy/backup.list; do
          <<<"$allowlist" grep -qxF "$want" || {
            echo "the shipped allowlist no longer covers $want" >&2
            echo "$allowlist" >&2
            exit 1
          }
        done

        wholesale=$(echo "$allowlist" | grep -xE '\.|\.config/?|\.local/?|\.local/share/?|\.local/state/?' || true)
        if [ -n "$wholesale" ]; then
          echo "the allowlist has grown a wholesale home-directory entry:" >&2
          echo "$wholesale" >&2
          echo "  that is where the tokens are. The allowlist exists to not do this." >&2
          exit 1
        fi

        # The things inside an allowlisted directory that must not
        # travel. clipboard-history.json is the sharpest: password managers
        # paste through the clipboard, and it sits inside
        # ~/.local/state/omarchy, which the epic asks for by name.
        for never in .local/state/omarchy/clipboard-history.json \
          .local/state/omarchy/current/theme/ \
          .local/state/omarchy/done/ \
          .local/state/omarchy/notifications/; do
          <<<"$allowlist" grep -qxF "!$never" || {
            echo "the allowlist no longer excludes $never" >&2
            exit 1
          }
        done
        echo "the allowlist names $(echo "$allowlist" | grep -cv '^!') paths and excludes $(echo "$allowlist" | grep -c '^!')"

        # ---- the menu rows exist, and are gated the same way ----------------
        #
        # A row whose `when` does not match the script's own gate is a row that
        # appears on a machine where clicking it prints a refusal.

        # ---- the factory baseline, and the reset that returns to it --------
        #
        # #172. The destructive half is a systemd unit that renames @home
        # before /home is mounted. Everything about it that can be established
        # without a btrfs filesystem is established here; that the restore
        # actually restores is proven in checks.install, on a real disk.

        # The ownership question, in its sharpest form. A Mode A machine must
        # not carry the unit AT ALL -- not disabled, not conditioned, absent.
        [ "$factoryUnitModeA" = "false" ] || {
          echo "importing nixosModules.nixarchy defined nixarchy-factory-reset.service." >&2
          echo "  That unit renames the whole of @home. A machine nixarchy did not" >&2
          echo "  install has no @factory to return to and no business carrying a" >&2
          echo "  unit that goes looking for one on somebody else's filesystem." >&2
          echo "  It belongs in installer/factory-reset.nix, which only generated flakes import." >&2
          exit 1
        }

        # And the other way: the reference host imports installer/factory-reset.nix, so
        # it must have it. Without the unit the reset stages a request file
        # nothing ever reads and reboots into an unchanged machine -- which
        # looks exactly like a reset that decided not to.
        unit=$vm/etc/systemd/system/nixarchy-factory-reset.service
        test -e "$unit" || {
          echo "the installed reference host has no nixarchy-factory-reset.service" >&2
          exit 1
        }

        # The two lines the whole design rests on.
        #
        # ConditionPathExists is the only thing between a booting machine and
        # a home-directory rename: without it the unit runs on every boot.
        grep -qx 'ConditionPathExists=/var/lib/nixarchy/factory-reset.request' "$unit" || {
          echo "nixarchy-factory-reset.service is not gated on the request file:" >&2
          grep -n 'Condition' "$unit" >&2 || echo "  (no Condition= at all)" >&2
          exit 1
        }

        # Before=home.mount BY NAME. Ordering against local-fs.target is not
        # enough and looks identical in review: home.mount is itself before
        # that target, and systemd leaves the order between two units that are
        # both Before= the same target unspecified. A restore that lands after
        # the mount renames a subvolume the kernel already holds open -- the
        # rename succeeds, the boot keeps showing the old /home, and the user
        # sees a reset that did nothing.
        sed -n 's/^Before=//p' "$unit" | tr ' ' '\n' | grep -qxF 'home.mount' || {
          echo "nixarchy-factory-reset.service is not ordered before home.mount:" >&2
          grep -n '^Before=' "$unit" >&2 || echo "  (no Before= at all)" >&2
          echo "  Before=local-fs.target is NOT the same claim." >&2
          exit 1
        }

        # The script asks `btrfs subvolume list -r` whether there is a
        # baseline. With no btrfs on PATH that question answers "no" on every
        # machine, including the ones that do have one -- a refusal that reads
        # exactly like the honest pre-#172 refusal and is a lie.
        test -e "$vm/sw/bin/btrfs" || {
          echo "no btrfs on the system path: omarchy-system-factory-reset cannot" >&2
          echo "  tell a machine with a baseline from one without, and answers" >&2
          echo "  'there is no factory snapshot' to both." >&2
          exit 1
        }

        # ---- every branch of the script, run --------------------------------
        #
        # The seam is NIXARCHY_BTRFS, which says which binary to ask. That is
        # a seam and not a test-only code path: the parsing, the requirement
        # that BOTH subvolumes are present, and the requirement that they are
        # read-only (the real script passes -r, and the fake only ever prints
        # what -r would) are the shipped ones. The alternative is a btrfs
        # filesystem, which means a VM, which means this could only be asked
        # in the 25-minute install check and only in the single state that
        # machine happens to be in.
        fr=$TMPDIR/factory
        mkdir -p "$fr/bin" "$fr/var"
        printf '#!/bin/sh\ncat "$FAKE_SUBVOLUMES"\n' >"$fr/bin/btrfs"
        chmod +x "$fr/bin/btrfs"

        marker=$fr/managed
        request=$fr/var/factory-reset.request
        subvols=$fr/subvols
        : >"$subvols"

        # 1. No ownership marker: refuse, whatever is on the disk.
        printf 'ID 256 gen 9 top level 5 path @factory\nID 257 gen 9 top level 5 path @factory-home\n' >"$subvols"
        if reset_out=$(env NIXARCHY_MANAGED_MARKER="$fr/absent" NIXARCHY_FACTORY_REQUEST="$request" \
                     NIXARCHY_BTRFS="$fr/bin/btrfs" FAKE_SUBVOLUMES="$subvols" \
                     "$factoryReset" --force 2>&1); then
          echo "omarchy-system-factory-reset ran on a machine with no ownership marker" >&2
          echo "  A full baseline was on the disk, which is exactly the case where" >&2
          echo "  forgetting the gate does something rather than nothing." >&2
          exit 1
        fi
        case "$reset_out" in
          *"was not written by nixarchy"*) ;;
          *) echo "the unowned refusal does not say why:" >&2; echo "$reset_out" >&2; exit 1 ;;
        esac
        test ! -e "$request" || { echo "a reset was staged on an unowned machine" >&2; exit 1; }

        touch "$marker"

        # 2. Ours, but no baseline: every machine installed before #172.
        : >"$subvols"
        if reset_out=$(env NIXARCHY_MANAGED_MARKER="$marker" NIXARCHY_FACTORY_REQUEST="$request" \
                     NIXARCHY_BTRFS="$fr/bin/btrfs" FAKE_SUBVOLUMES="$subvols" \
                     "$factoryReset" --force 2>&1); then
          echo "a factory reset was staged on a machine with no factory baseline" >&2
          exit 1
        fi
        case "$reset_out" in
          *"no factory snapshot on this machine"*) ;;
          *) echo "the no-baseline refusal lost its explanation:" >&2; echo "$reset_out" >&2; exit 1 ;;
        esac
        test ! -e "$request" || { echo "a reset was staged with no baseline to restore" >&2; exit 1; }

        # 3. Half a baseline is not a baseline. This is the #171 shape and the
        #    installer deletes the survivor rather than leave it -- but if it
        #    ever did not, restoring /home from @factory-home while /var/lib
        #    had nothing to come from would be worse than refusing.
        printf 'ID 256 gen 9 top level 5 path @factory-home\n' >"$subvols"
        if env NIXARCHY_MANAGED_MARKER="$marker" NIXARCHY_FACTORY_REQUEST="$request" \
               NIXARCHY_BTRFS="$fr/bin/btrfs" FAKE_SUBVOLUMES="$subvols" \
               "$factoryReset" --force >/dev/null 2>&1; then
          echo "half a baseline (@factory-home alone) was accepted as a baseline" >&2
          exit 1
        fi
        test ! -e "$request" || { echo "a reset was staged from half a baseline" >&2; exit 1; }

        # 4. Both, read-only: staged, and staged is ALL it does. Nothing this
        #    script runs may touch the disk -- the request file is the entire
        #    output, and the unit above is what acts on it.
        printf 'ID 256 gen 9 top level 5 path @factory\nID 257 gen 9 top level 5 path @factory-home\n' >"$subvols"
        env NIXARCHY_MANAGED_MARKER="$marker" NIXARCHY_FACTORY_REQUEST="$request" \
            NIXARCHY_BTRFS="$fr/bin/btrfs" FAKE_SUBVOLUMES="$subvols" \
            "$factoryReset" --force >/dev/null 2>&1 || {
          echo "the reset refused a machine that has a complete, read-only baseline" >&2
          exit 1
        }
        test -e "$request" || {
          echo "the reset reported success and staged nothing: the request file" >&2
          echo "  is what nixarchy-factory-reset.service conditions on, so the" >&2
          echo "  next boot would do nothing at all." >&2
          exit 1
        }

        # 5. --check answers the same question, silently -- it is what a menu
        #    row would gate on, and a row that disagrees with the command
        #    behind it is a row that prints a refusal when clicked. Exit 1 is
        #    "no"; exit 3 is "could not ask" (checked below).
        env NIXARCHY_MANAGED_MARKER="$marker" NIXARCHY_BTRFS="$fr/bin/btrfs" \
            FAKE_SUBVOLUMES="$subvols" "$factoryReset" --check || {
          echo "--check refuses a machine that has a baseline" >&2
          exit 1
        }
        check_rc=0
        env NIXARCHY_MANAGED_MARKER="$fr/absent" NIXARCHY_BTRFS="$fr/bin/btrfs" \
            FAKE_SUBVOLUMES="$subvols" "$factoryReset" --check || check_rc=$?
        test "$check_rc" -eq 1 || {
          echo "--check on a machine nixarchy did not install exited $check_rc, want 1 (3 is 'could not ask')" >&2
          exit 1
        }
        : >"$subvols"
        check_rc=0
        env NIXARCHY_MANAGED_MARKER="$marker" NIXARCHY_BTRFS="$fr/bin/btrfs" \
            FAKE_SUBVOLUMES="$subvols" "$factoryReset" --check || check_rc=$?
        test "$check_rc" -eq 1 || {
          echo "--check with no baseline exited $check_rc, want 1 (3 is 'could not ask')" >&2
          exit 1
        }

        # 6. "Could not ask" is not "no": an unprivileged btrfs failure exits 3
        #    under --check and elevates through sudo otherwise, without printing
        #    the false no-snapshot refusal or adding --force (#1621).
        rm -f "$request"
        printf '#!/bin/sh\necho "ERROR: cannot list subvolumes: Operation not permitted" >&2\nexit 1\n' >"$fr/bin/btrfs-refuse"
        printf '#!/bin/sh\nfor a in "$@"; do echo "$a"; done >"$FAKE_SUDO_ARGS"\n' >"$fr/bin/sudo"
        chmod +x "$fr/bin/btrfs-refuse" "$fr/bin/sudo"
        sudo_args=$fr/sudo-args

        check_rc=0
        check_out=$(env PATH="$fr/bin:$PATH" NIXARCHY_MANAGED_MARKER="$marker" \
                    NIXARCHY_FACTORY_REQUEST="$request" NIXARCHY_BTRFS="$fr/bin/btrfs-refuse" \
                    FAKE_SUDO_ARGS="$sudo_args" "$factoryReset" --check 2>&1) || check_rc=$?
        test "$check_rc" -eq 3 || {
          echo "--check exited $check_rc when btrfs could not ask; want 3" >&2
          exit 1
        }
        test -z "$check_out" || {
          echo "--check was not silent when btrfs could not ask: $check_out" >&2
          exit 1
        }
        test ! -e "$sudo_args" || { echo "--check elevated through sudo" >&2; exit 1; }
        test ! -e "$request" || { echo "--check staged a reset" >&2; exit 1; }

        reset_out=$(env PATH="$fr/bin:$PATH" NIXARCHY_MANAGED_MARKER="$marker" \
                    NIXARCHY_FACTORY_REQUEST="$request" NIXARCHY_BTRFS="$fr/bin/btrfs-refuse" \
                    FAKE_SUDO_ARGS="$sudo_args" "$factoryReset" 2>&1) || {
          echo "omarchy-system-factory-reset failed instead of elevating through sudo:" >&2
          echo "$reset_out" >&2
          exit 1
        }
        case "$reset_out" in
          *"no factory snapshot"*)
            echo "an unprivileged run printed the false 'no factory snapshot' refusal:" >&2
            echo "$reset_out" >&2
            exit 1
            ;;
        esac
        test -s "$sudo_args" || {
          echo "omarchy-system-factory-reset did not exec sudo when btrfs refused" >&2
          exit 1
        }
        case "$(head -n1 "$sudo_args")" in
          /nix/store/*/omarchy-system-factory-reset) ;;
          *)
            echo "sudo was not given a /nix/store/ path to omarchy-system-factory-reset:" >&2
            cat "$sudo_args" >&2
            exit 1
            ;;
        esac
        test "$(wc -l <"$sudo_args")" -eq 1 || {
          echo "sudo received arguments none were given (must not add --force):" >&2
          cat "$sudo_args" >&2
          exit 1
        }
        test ! -e "$request" || { echo "elevating staged a reset before root ran" >&2; exit 1; }

        rm -f "$sudo_args"
        env PATH="$fr/bin:$PATH" NIXARCHY_MANAGED_MARKER="$marker" \
            NIXARCHY_FACTORY_REQUEST="$request" NIXARCHY_BTRFS="$fr/bin/btrfs-refuse" \
            FAKE_SUDO_ARGS="$sudo_args" "$factoryReset" --force >/dev/null 2>&1 || {
          echo "omarchy-system-factory-reset --force failed instead of elevating through sudo" >&2
          exit 1
        }
        case "$(head -n1 "$sudo_args")" in
          /nix/store/*/omarchy-system-factory-reset) ;;
          *)
            echo "sudo with --force was not given a /nix/store/ path:" >&2
            cat "$sudo_args" >&2
            exit 1
            ;;
        esac
        test "$(wc -l <"$sudo_args")" -eq 2 && test "$(sed -n '2p' "$sudo_args")" = "--force" || {
          echo "sudo did not receive --force unchanged:" >&2
          cat "$sudo_args" >&2
          exit 1
        }
        test ! -e "$request" || { echo "elevating with --force staged a reset before root ran" >&2; exit 1; }
        echo "the factory reset refuses without ownership, without a baseline and on half of one"

        python3 ${./home-backup-menu.py} "$vm/etc/nixarchy/omarchy-menu.jsonc"

        # ---- screen recording has the capability it cannot work without ----
        #
        # gpu-screen-recorder is in omarchy's runtime PATH, which installs the
        # package; recording additionally needs gsr-kms-server to hold
        # cap_sys_admin, and on NixOS only programs.gpu-screen-recorder.enable
        # produces that setcap wrapper. Without it recording dies with "kms
        # server died or never started, exit code: 127", and pkexec cannot
        # rescue it because NixOS ships no setuid pkexec. A tester hit this.
        #
        # Asserted on the built system rather than on the option being set,
        # because the option is a means: what has to be true is that a wrapper
        # for gsr-kms-server, carrying that capability, exists in the unit that
        # creates the wrappers. Setting the option and having the capability
        # not arrive is a distinct failure, and the one that would actually
        # reach a user.
        wrapperUnit="$vm/etc/systemd/system/suid-sgid-wrappers.service"
        test -e "$wrapperUnit" || {
          echo "no suid-sgid-wrappers unit: security.wrappers produced nothing" >&2
          exit 1
        }
        wrapperScript=$(grep -oE 'ExecStart=[^ ]+' "$wrapperUnit" | head -1 | cut -d= -f2-)
        test -n "$wrapperScript" && test -e "$wrapperScript" || {
          echo "could not follow the wrappers unit to its script" >&2
          exit 1
        }
        grep -q 'gsr-kms-server' "$wrapperScript" || {
          echo "gsr-kms-server has no setcap wrapper: screen recording will fail with" >&2
          echo "  kms server died or never started, exit code: 127" >&2
          echo "set programs.gpu-screen-recorder.enable -- the package alone is not enough" >&2
          exit 1
        }
        grep -q 'cap_sys_admin' "$wrapperScript" || {
          echo "the gsr-kms-server wrapper exists but grants no cap_sys_admin" >&2
          exit 1
        }
        echo "gsr-kms-server has its cap_sys_admin wrapper, so recording can start"

        # ---- Remove can un-write everything Install writes (#494, #522) ----
        #
        # The Install picker writes three kinds of thing: `id.enable` lines
        # (nixarchy-app-enable), `#@pkg` markers (nixarchy-pkg-add) and
        # `#@opt` markers (add_option in nixarchy-search). For months only the
        # first could be un-written -- nixarchy-app-remove greps `.enable`
        # lines, so the other two were invisible to it, not merely unrouted.
        #
        # SYMMETRY, not existence: each kind is added by the real writer and
        # removed by the real remover, and the file must come back
        # byte-for-byte. A check that only asserts "remove deleted a line"
        # passes while the other two kinds stay stuck, which was exactly the
        # shipped state.
        export NIX_STATE_DIR=$PWD/nix-state NIX_LOG_DIR=$PWD/nix-state
        mkdir -p nix-state
        rmhome=$PWD/remove-home
        mkdir -p "$rmhome/.config/nixarchy"
        cp "$vm/etc/nixarchy/apps-template.nix" "$rmhome/.config/nixarchy/apps.nix"
        appfile=$rmhome/.config/nixarchy/apps.nix
        chmod u+w "$appfile"
        run() { HOME=$rmhome XDG_CONFIG_HOME=$rmhome/.config PATH="$vm/sw/bin:$PATH" "$@"; }

        printf '%s\n' \
          '{ pkgs, pkgsOther, ... }:' \
          '{' \
          '  home.packages = with pkgs; [  #@pkgs-begin' \
          '  ];  #@pkgs-end' \
          '}' > home-template.expected
        cmp -s home-template.expected "$vm/etc/nixarchy/home-template.nix" || {
          echo "home-template.nix differs from the approved byte format" >&2
          exit 1
        }
        echo "home-template.nix has the approved byte format"

        # An app: enable uncomments the marked row, disable re-comments it.
        appid=$(grep -oE '#@ [a-z0-9_-]+$' "$appfile" | head -1 | cut -d' ' -f2)
        test -n "$appid" || { echo "the apps template has no plain #@ marker to test with" >&2; exit 1; }
        before=$(cksum < "$appfile")
        run nixarchy-app-enable "$appid" >/dev/null
        grep -q "^[[:space:]]*$appid\.enable" "$appfile" || {
          echo "nixarchy-app-enable $appid wrote no .enable line" >&2; exit 1; }
        run nixarchy-app-disable "$appid" >/dev/null
        [ "$before" = "$(cksum < "$appfile")" ] || {
          echo "app add/remove is not symmetric: enable then disable changed the file" >&2
          exit 1
        }
        echo "an enabled app can be un-enabled, byte for byte"

        # A package. The first add also creates the systemPackages block,
        # which remove deliberately leaves in place (the user may keep their
        # own unmarked lines in it) -- so the baseline is taken after the
        # block exists, and remove must be the exact inverse of add from
        # there.
        run nixarchy-pkg-add hello >/dev/null
        grep -q '#@pkg hello$' "$appfile" || {
          echo "nixarchy-pkg-add hello wrote no marked line" >&2; exit 1; }
        withblock=$(cksum < "$appfile")
        run nixarchy-pkg-add cowsay >/dev/null
        grep -q '#@pkg cowsay$' "$appfile" || {
          echo "nixarchy-pkg-add cowsay wrote no marked line" >&2; exit 1; }
        run nixarchy-pkg-remove cowsay >/dev/null
        [ "$withblock" = "$(cksum < "$appfile")" ] || {
          echo "pkg add/remove is not symmetric: adding then removing cowsay changed the file" >&2
          exit 1
        }
        run nixarchy-pkg-remove hello >/dev/null
        if grep -q '#@pkg ' "$appfile"; then
          echo "removing the last package left a #@pkg marker behind" >&2; exit 1
        fi
        echo "an added package can be removed, byte for byte"

        cp "$vm/etc/nixarchy/home-template.nix" "$rmhome/.config/nixarchy/home.nix"
        homefile=$rmhome/.config/nixarchy/home.nix
        chmod u+w "$homefile"
        cp "$homefile" home.before
        cp "$appfile" apps.before
        run nixarchy-pkg-add --home hello >/dev/null
        grep -q '#@pkg hello$' "$homefile" && cmp -s apps.before "$appfile" || {
          echo "pkg-add --home did not write only to home.nix" >&2; exit 1
        }
        run nixarchy-pkg-remove --home hello >/dev/null
        cmp -s home.before "$homefile" && cmp -s apps.before "$appfile" || {
          echo "pkg add/remove --home is not symmetric, or changed apps.nix" >&2; exit 1
        }
        echo "a home package can be removed, byte for byte, without changing apps.nix"

        # A batch with a bad name in it (#496). The names resolve in ONE
        # nixpkgs evaluation, and the property that makes that acceptable is
        # that one unresolvable name neither dies alone nor takes the others
        # with it. The miss comes FIRST because the old per-attr loop exited
        # on it before ever reaching the names behind it -- this ordering is
        # what varies. No tty here, so the miss cannot escape into the picker:
        # the command must report it per name and exit nonzero.
        if batchout=$(run nixarchy-pkg-add no-such-package-496 hello cowsay 2>&1); then
          echo "pkg-add exited 0 with an unresolvable name in the batch" >&2
          exit 1
        fi
        grep -q '#@pkg hello$' "$appfile" && grep -q '#@pkg cowsay$' "$appfile" || {
          echo "a bad name ahead of the batch lost the good names behind it (#496):" >&2
          printf '%s\n' "$batchout" >&2
          exit 1
        }
        grep -q 'no-such-package-496' <<<"$batchout" || {
          echo "the per-attr report does not name the miss -- a user adding five" >&2
          echo "packages learns about none of their typos (#496)" >&2
          exit 1
        }
        run nixarchy-pkg-remove hello cowsay >/dev/null
        echo "one bad name in a batch is reported without sinking the rest"

        # ---- Mode A: imported and not enabled is the same system ----
        [ "$modeAInert" = true ] || {
          echo "importing nixosModules.nixarchy without enabling it changes the system:" >&2
          echo "  its toplevel drvPath differs from a machine that never imported it." >&2
          echo "  Something is set outside a cfg.enable guard (Mode A, AGENTS.md section 7)." >&2
          exit 1
        }
        echo "importing the module and enabling nothing builds the same system"

        # ---- #765: the rebuild asks through the Omarchy polkit dialog ----
        [ "$pkexecWrapperOn" = true ] || {
          echo "security.polkit.enablePkexecWrapper is off on an enabled machine:" >&2
          echo "  the rebuild's NH_ELEVATION_STRATEGY points at /run/wrappers/bin/pkexec," >&2
          echo "  so nh falls back to sudo in a terminal and the dialog never appears (#765)" >&2
          exit 1
        }
        [ "$pkexecKeepRule" = true ] || {
          echo "no polkit rule for org.freedesktop.policykit.exec: every switch asks" >&2
          echo "  for the password three times, once per elevated step nh runs (#765)" >&2
          exit 1
        }
        [ "$pkexecWrapperModeA" = false ] || {
          echo "the pkexec wrapper reaches a Mode A machine -- a setuid binary added to" >&2
          echo "  a configuration that only imported the module (#765, AGENTS.md section 7)" >&2
          exit 1
        }
        for script in nixarchy-apply omarchy-update; do
          grep -q 'NH_ELEVATION_STRATEGY' "$vm/sw/bin/$script" || {
            echo "$script runs the switch without NH_ELEVATION_STRATEGY:" >&2
            echo "  nh auto-selects sudo, which asks in the terminal, not the dialog (#765)" >&2
            exit 1
          }
        done
        echo "the rebuild elevates through pkexec, once per switch, and not in Mode A"

        # ---- services: enable then disable is byte-identical ----
        # nixarchy-service-disable had no test of any kind.
        svcfile=$rmhome/.config/nixarchy/services.nix
        cp "$vm/etc/nixarchy/services-template.nix" "$svcfile"
        chmod u+w "$svcfile"
        svcid=$(grep -oE '#@ [a-z0-9_-]+' "$svcfile" | head -1 | cut -d' ' -f2)
        test -n "$svcid" || { echo "the services template has no #@ marker to test with" >&2; exit 1; }
        svcbefore=$(cksum < "$svcfile")
        run nixarchy-service-enable "$svcid" >/dev/null
        grep -qE "^[[:space:]]*[^#[:space:]].*#@ $svcid([[:space:]]|\$)" "$svcfile" || {
          echo "nixarchy-service-enable $svcid left its line commented" >&2; exit 1; }
        run nixarchy-service-disable "$svcid" >/dev/null
        [ "$svcbefore" = "$(cksum < "$svcfile")" ] || {
          echo "service enable then disable changed services.nix" >&2; exit 1; }
        rm -f "$svcfile"
        echo "a service can be enabled and disabled, byte for byte"

        # ---- services: a row an older services.nix lacks is added on enable (#843) ----
        # services.nix is written once, so a file that predates a row could
        # not enable it: service-enable found no marker and gave up.
        tpldir="$vm/etc/nixarchy"
        cp "$tpldir/services-template.nix" "$svcfile"
        chmod u+w "$svcfile"
        sed -i -E "/#@ $svcid([[:space:]]|\$)/d" "$svcfile"
        svcout=$(NIXARCHY_TEMPLATES="$tpldir" run nixarchy-service-enable "$svcid") || {
          echo "nixarchy-service-enable $svcid failed on a file without its row (#843)" >&2; exit 1; }
        [[ $svcout == *"added the $svcid row"* ]] || {
          echo "nixarchy-service-enable did not say it added the row: $svcout" >&2; exit 1; }
        grep -qE "^[[:space:]]*[^#[:space:]].*#@ $svcid([[:space:]]|\$)" "$svcfile" || {
          echo "the added $svcid row was not enabled" >&2; exit 1; }
        rowline=$(grep -nE "#@ $svcid([[:space:]]|\$)" "$svcfile" | cut -d: -f1)
        closeline=$(grep -n "^}" "$svcfile" | tail -1 | cut -d: -f1)
        [ "$rowline" -lt "$closeline" ] || {
          echo "the added row landed after the closing brace, outside the attrset" >&2; exit 1; }
        # Nothing else moved: without that row, its heading and blank lines,
        # the file is the template without that row.
        diff <(grep -vE "#@ $svcid([[:space:]]|\$)|Added by nixarchy-catalogue-diff|^[[:space:]]*\$" "$svcfile") \
             <(grep -vE "#@ $svcid([[:space:]]|\$)|^[[:space:]]*\$" "$tpldir/services-template.nix") >/dev/null || {
          echo "adding the $svcid row changed other lines of services.nix" >&2; exit 1; }
        helpout=$(run nixarchy-service-enable --help) || {
          echo "nixarchy-service-enable --help did not exit 0" >&2; exit 1; }
        { grep -q '^usage: nixarchy-service-enable' <<<"$helpout" &&
          grep -qi 'missing' <<<"$helpout"; } || {
          echo "--help does not say usage and that a missing row is added: $helpout" >&2; exit 1; }
        svcsum=$(cksum < "$svcfile")
        rc=0; NIXARCHY_TEMPLATES="$tpldir" run nixarchy-catalogue-diff --add-one services definitely-not-a-row >/dev/null 2>&1 || rc=$?
        [ "$rc" = 1 ] && [ "$svcsum" = "$(cksum < "$svcfile")" ] || {
          echo "--add-one of a row the template lacks: exit $rc, or the file changed" >&2; exit 1; }
        rc=0; NIXARCHY_TEMPLATES="$tpldir" run nixarchy-catalogue-diff --add-one bogus x >/dev/null 2>&1 || rc=$?
        [ "$rc" = 2 ] || { echo "--add-one with a bad part exited $rc, not 2" >&2; exit 1; }
        NIXARCHY_TEMPLATES="$tpldir" run nixarchy-catalogue-diff --add-one services "$svcid" >/dev/null || {
          echo "--add-one of a row already present failed" >&2; exit 1; }
        [ "$svcsum" = "$(cksum < "$svcfile")" ] || {
          echo "--add-one of a row already present changed the file" >&2; exit 1; }
        rm -f "$svcfile"
        echo "an older services.nix gets a missing row on enable, and nothing else"

        # ---- catalogue-diff finds a missing row and --add restores it ----
        # nixarchy-catalogue-diff had no test of any kind either.
        cp "$appfile" "$rmhome/apps.before-diff"
        sed -i -E "/#@ $appid([[:space:]]|\$)/d" "$appfile"
        cdout=$(NIXARCHY_TEMPLATES="$vm/etc/nixarchy" run nixarchy-catalogue-diff 2>&1) || true
        grep -q "$appid" <<<"$cdout" || {
          echo "nixarchy-catalogue-diff does not name the row missing from apps.nix:" >&2
          printf '%s\n' "$cdout" >&2
          exit 1
        }
        cdout=$(NIXARCHY_TEMPLATES="$vm/etc/nixarchy" run nixarchy-catalogue-diff --add 2>&1) || true
        grep -qE "#@ $appid([[:space:]]|\$)" "$appfile" || {
          echo "nixarchy-catalogue-diff --add did not put $appid's row back:" >&2
          printf '%s\n' "$cdout" >&2
          exit 1
        }
        run nix-instantiate --parse "$appfile" >/dev/null || {
          echo "catalogue-diff --add left apps.nix unparseable" >&2; exit 1; }
        cp "$rmhome/apps.before-diff" "$appfile"
        echo "catalogue-diff names a missing row and --add restores it"

        # ---- auto-update's dirty guard, run rather than read ----
        #
        # The installer stages the flake and never commits it, and the guard
        # used `git diff HEAD`, which exits 128 with no HEAD -- so every
        # installed machine that turned auto-update on refused every run. Its
        # own `nix flake update` then dirtied flake.lock for the next day.
        # nix and nixos-rebuild are stubs; git and the script are real.
        export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
        mkdir -p au-stubs au-state
        printf '#!/bin/sh\n[ "$1 $2" = "flake update" ] && echo "#" >> "$5/flake.lock"\nexit 0\n' > au-stubs/nix
        printf '#!/bin/sh\necho rebuilt >> "%s/au-state/rebuilt"\n' "$PWD" > au-stubs/nixos-rebuild
        chmod +x au-stubs/*
        au() {
          rm -f au-state/rebuilt
          sed -e "s|/var/lib/nixarchy|$PWD/au-state|g" -e "s|^\([[:space:]]*\)flake=.*|\1flake=$1|" \
            <<<"$autoUpdateScript" > au-run.sh
          HOME=$PWD PATH="$PWD/au-stubs:$PATH" bash au-run.sh >au.out 2>&1
        }
        aurepo() {
          rm -rf "$1"; mkdir -p "$1"
          echo '{ }' > "$1/flake.nix"; echo '{ }' > "$1/flake.lock"
          git -C "$1" init -q && git -C "$1" add -A
        }
        aurepo au-installed
        au "$PWD/au-installed" || { echo "auto-update refused the installer's staged, never-committed flake:" >&2; cat au.out >&2; exit 1; }
        [ -f au-state/rebuilt ] || { echo "auto-update exited 0 without rebuilding" >&2; exit 1; }
        au "$PWD/au-installed" || { echo "auto-update refused its own flake.lock edit on the next run:" >&2; cat au.out >&2; exit 1; }
        echo '{ edited = true; }' > au-installed/flake.nix
        if au "$PWD/au-installed"; then echo "auto-update rebuilt a never-committed flake with an unstaged edit" >&2; exit 1; fi
        aurepo au-committed
        git -C au-committed commit -qm base
        echo '#' >> au-committed/flake.lock
        au "$PWD/au-committed" || { echo "auto-update refused a committed flake whose only change is flake.lock:" >&2; cat au.out >&2; exit 1; }
        echo '{ edited = true; }' > au-committed/flake.nix
        if au "$PWD/au-committed"; then echo "auto-update rebuilt a committed flake with an uncommitted edit" >&2; exit 1; fi
        # A linked worktree's .git is a FILE, and a `-d` test skipped the whole
        # dirty-tree guard there (#1274).
        git -C au-committed checkout -q -- flake.nix
        git -C au-committed worktree add -q "$PWD/au-linked" 2>/dev/null
        [ -f au-linked/.git ] || { echo "the fixture worktree has no .git file" >&2; exit 1; }
        echo '{ edited = true; }' > au-linked/flake.nix
        if au "$PWD/au-linked"; then echo "auto-update rebuilt a linked worktree with an uncommitted edit" >&2; exit 1; fi
        echo "auto-update rebuilds an installed flake and its own lock edit, and refuses real edits"

        # ---- the home seed keeps edits and reports failures ----
        #
        # seed_dir copied with `cp -rn ... 2>/dev/null || true`, so a seed that
        # failed (a full disk, a directory the user cannot write) said nothing
        # and left a desktop missing its config. The real function, extracted.
        sed -n '/^[[:space:]]*seed_dir() {/,/^[[:space:]]*}$/p' <<<"$seedActivation" > seed.sh
        grep -q 'seed_dir()' seed.sh || { echo "seed_dir is gone from the home activation" >&2; exit 1; }
        mkdir -p seed-src/a seed-dst/a
        echo shipped > seed-src/a/f; echo mine > seed-dst/a/f; echo new > seed-src/g
        (
          run() { "$@"; }
          . ./seed.sh
          seed_dir "$PWD/seed-src" "$PWD/seed-dst"
        ) 2>seed.err || true
        [ "$(cat seed-dst/a/f)" = mine ] || { echo "the seed overwrote a file the user edited" >&2; exit 1; }
        [ -f seed-dst/g ] || { echo "the seed did not copy a file the user did not have" >&2; exit 1; }
        mkdir -p seed-ro; echo x > seed-src/h; chmod 500 seed-ro
        (
          run() { "$@"; }
          . ./seed.sh
          seed_dir "$PWD/seed-src" "$PWD/seed-ro"
        ) 2>seed.err || true
        chmod 700 seed-ro
        grep -q 'could not seed' seed.err || {
          echo "a seed into a directory it cannot write reported nothing:" >&2
          cat seed.err >&2
          exit 1
        }
        echo "the home seed keeps edited files and reports a copy it could not make"

        # A name that exists but is not a package. tryEval does not catch the
        # missing `name` it has, so the whole batch evaluation used to abort
        # and every good name beside it was reported as "no match".
        run nixarchy-pkg-add python3Packages hello >/dev/null 2>&1 || true
        grep -q '#@pkg hello$' "$appfile" || {
          echo "a non-package name (python3Packages) sank the good name beside it" >&2
          exit 1
        }
        run nixarchy-pkg-remove hello >/dev/null
        echo "a non-package name in a batch does not sink the rest"

        # Remove must not report a prefix as removed: `rip` is not `ripgrep`.
        run nixarchy-pkg-add cowsay >/dev/null
        if prefixout=$(run nixarchy-pkg-remove cow 2>&1); then
          echo "nixarchy-pkg-remove cow exited 0 with only cowsay selected:" >&2
          printf '%s\n' "$prefixout" >&2
          exit 1
        fi
        grep -q '#@pkg cowsay$' "$appfile" || {
          echo "nixarchy-pkg-remove cow removed cowsay" >&2; exit 1; }
        run nixarchy-pkg-remove cowsay >/dev/null
        echo "a prefix of a selected package is refused, not reported removed"

        # A package from the other channel is a package: removable, listed, and
        # not written twice.
        run nixarchy-pkg-add --unstable hello >/dev/null 2>&1
        run nixarchy-pkg-add --unstable hello >/dev/null 2>&1
        othercount=$(grep -c '#@pkg-other hello$' "$appfile" || true)
        [ "$othercount" = 1 ] || {
          echo "adding --unstable hello twice wrote $othercount lines" >&2; exit 1; }
        run nixarchy-pkg-remove hello >/dev/null || {
          echo "nixarchy-pkg-remove cannot remove a --unstable package" >&2; exit 1; }
        if grep -q '#@pkg-other hello$' "$appfile"; then
          echo "nixarchy-pkg-remove hello left the #@pkg-other line" >&2; exit 1
        fi
        echo "a package from the other channel can be removed, once"

        # An app added to the catalogue after apps.nix was seeded has no row
        # in the user's file. A menu pick of it must add the row, not fail
        # silently.
        cp "$appfile" "$rmhome/apps.before-missing"
        sed -i -E "/#@ $appid([[:space:]]|\$)/d" "$appfile"
        if grep -qE "#@ $appid([[:space:]]|\$)" "$appfile"; then
          echo "could not delete $appid's row to simulate an older apps.nix" >&2; exit 1
        fi
        NIXARCHY_TEMPLATES="$vm/etc/nixarchy" \
          run nixarchy-app-enable "$appid" >/dev/null 2>&1 || {
          echo "nixarchy-app-enable $appid failed when apps.nix predates the app" >&2; exit 1; }
        grep -q "^[[:space:]]*$appid\.enable" "$appfile" || {
          echo "nixarchy-app-enable $appid did not enable a row missing from apps.nix" >&2; exit 1; }
        run nix-instantiate --parse "$appfile" >/dev/null || {
          echo "the row app-enable added leaves apps.nix unparseable" >&2; exit 1; }
        cp "$rmhome/apps.before-missing" "$appfile"
        echo "picking an app newer than apps.nix adds its row and enables it"

        # ---- apply keeps a hand edit, sees through a commented import, and
        # says what to do when the rebuild fails ----
        apflake=$PWD/apply-flake
        mkdir -p "$apflake"
        printf '{\n  # imports = [ ./nixarchy-apps.nix ];\n}\n' > "$apflake/configuration.nix"
        aprun() {
          printf '%s' "$1" | HOME=$rmhome XDG_CONFIG_HOME=$rmhome/.config XDG_STATE_HOME=$PWD/apply-state \
            NIXARCHY_FLAKE=$apflake PATH="$vm/sw/bin:$PATH" timeout 120 nixarchy-apply 2>&1
        }
        ap=$(aprun $'n\nn\n') || true
        grep -q 'WARNING: nothing in' <<<"$ap" || {
          echo "a commented-out import silenced apply's 'nothing imports it' warning:" >&2
          printf '%s\n' "$ap" | tail -5 >&2
          exit 1
        }
        cp "$appfile" "$rmhome/apps.before-apply"
        echo '# edited in the flake' >> "$apflake/nixarchy/apps.nix"
        echo '# a new pick' >> "$appfile"
        ap=$(aprun $'n\nn\n') || true
        grep -q 'was edited in the flake since the last apply' <<<"$ap" || {
          echo "apply overwrote a copy edited in the flake without keeping it:" >&2
          printf '%s\n' "$ap" | tail -5 >&2
          exit 1
        }
        grep -rqs '# edited in the flake' "$PWD/apply-state/nixarchy/applied" || {
          echo "apply said it kept the flake edit, and nothing holds it" >&2; exit 1; }
        cp "$rmhome/apps.before-apply" "$appfile"
        ap=$(aprun $'n\ny\n') && aprc=0 || aprc=$?
        [ "$aprc" -ne 0 ] || { echo "apply exited 0 when the rebuild could not run" >&2; exit 1; }
        grep -q 'The rebuild failed' <<<"$ap" || {
          echo "a failed rebuild from apply ends without saying what to do:" >&2
          printf '%s\n' "$ap" | tail -5 >&2
          exit 1
        }
        echo "apply keeps flake edits, sees through a commented import, and explains a failed rebuild"

        # A draft (#581). nixarchy-pkg-new needs a network to run for real,
        # so the add is simulated with the writer's own byte shape -- and the
        # grep below pins the WRITER's format string, so if pkg-new changes
        # what it writes, this goes red here rather than drifting apart
        # silently. Undraft must be the exact inverse, and must also take the
        # line after the user uncommented it: the marker is the anchor, not
        # the comment.
        grep -qF -- '  #@draft $name' "$vm/sw/bin/nixarchy-pkg-new" || {
          echo "nixarchy-pkg-new no longer writes '...  #@draft <name>'" >&2
          echo "  update the simulated draft add below to the new shape" >&2
          exit 1
        }
        simulate_draft() {
          tmp2=$(mktemp)
          awk -v line="$1" '
            /#@pkgs-end/ && !done { print line; done = 1 }
            { print }
          ' "$appfile" > "$tmp2"
          mv "$tmp2" "$appfile"
        }
        draftbase=$(cksum < "$appfile")
        simulate_draft '    # (callPackage ./packages/tool.nix { })  #@draft tool'
        run nixarchy-pkg-undraft tool >/dev/null
        [ "$draftbase" = "$(cksum < "$appfile")" ] || {
          echo "draft add/undraft is not symmetric for the commented line pkg-new writes" >&2
          exit 1
        }
        simulate_draft '    (callPackage ./packages/tool.nix { })  #@draft tool'
        run nixarchy-pkg-undraft tool >/dev/null
        [ "$draftbase" = "$(cksum < "$appfile")" ] || {
          echo "draft add/undraft is not symmetric for a line the user uncommented" >&2
          exit 1
        }
        # A name that is not there must change nothing and say so.
        if run nixarchy-pkg-undraft no-such-draft >/dev/null 2>&1; then
          echo "nixarchy-pkg-undraft succeeded on a draft that is not in the file" >&2
          exit 1
        fi
        [ "$draftbase" = "$(cksum < "$appfile")" ] || {
          echo "a refused undraft still changed the file" >&2; exit 1; }
        echo "a drafted line can be un-drafted, byte for byte, commented or live"

        # An option. add_option lives inside nixarchy-search's fzf loop and
        # cannot be driven without a tty, so the add is simulated with the
        # writer's own byte shapes -- and those two greps below pin the
        # WRITER's format strings, so if add_option changes what it writes,
        # this goes red here rather than drifting apart silently. Match the
        # call, not prose: these are the printf/insert_line arguments.
        grep -qF ' = $value;  #@opt $path' "$vm/sw/bin/nixarchy-search" || {
          echo "add_option no longer writes '\$path = \$value;  #@opt \$path'" >&2
          echo "  update the simulated add below to the new shape" >&2
          exit 1
        }
        grep -qF "printf '  # %s = ;  #@opt %s" "$vm/sw/bin/nixarchy-search" || {
          echo "add_option no longer scaffolds '  # <path> = ;  #@opt <path>'" >&2
          echo "  update the simulated scaffold below to the new shape" >&2
          exit 1
        }
        # insert_line, byte for byte: payload before the closing brace, with
        # awk -v doing the \n expansion, exactly as nixarchy-search does it.
        simulate_add() {
          tmp2=$(mktemp)
          awk -v payload="$1" '
            !ins && /^}[[:space:]]*$/ { printf "%s", payload; ins = 1 }
            { print }
          ' "$appfile" > "$tmp2"
          mv "$tmp2" "$appfile"
        }

        optbase=$(cksum < "$appfile")
        simulate_add '\n  services.demo.enable = true;  #@opt services.demo.enable\n'
        run nixarchy-opt-remove services.demo.enable >/dev/null
        [ "$optbase" = "$(cksum < "$appfile")" ] || {
          echo "opt add/remove is not symmetric for a value the picker set" >&2
          exit 1
        }
        # And the scaffold shape: blank line, doc comments, marked line --
        # one unit in, one unit out.
        simulate_add '\n  # NIXOS OPTION  services.demo.port\n  # \n  # type:     int\n  # services.demo.port = ;  #@opt services.demo.port\n'
        run nixarchy-opt-remove services.demo.port >/dev/null
        [ "$optbase" = "$(cksum < "$appfile")" ] || {
          echo "opt add/remove is not symmetric for a commented scaffold" >&2
          exit 1
        }
        # A path that is not there must change nothing and say so.
        if run nixarchy-opt-remove no.such.option >/dev/null 2>&1; then
          echo "nixarchy-opt-remove succeeded on an option that is not in the file" >&2
          exit 1
        fi
        [ "$optbase" = "$(cksum < "$appfile")" ] || {
          echo "a refused opt removal still changed the file" >&2; exit 1; }
        # A SEEDED scaffold (#581): the doc block now carries a starting
        # shape from the option's example (or default), as comment lines
        # above the marked line. The removal walk keys on the marked line's
        # exact bare shape, so the seed must ride in the comment block --
        # this pins that arrangement: one unit in, one unit out, seed
        # included. Two writer pins first, matching the calls, not prose.
        grep -qF '"  #   " $0' "$vm/sw/bin/nixarchy-search" || {
          echo "add_option no longer writes seed lines as '  #   ' comments" >&2
          echo "  an uncommented seed breaks nixarchy-opt-remove's comment walk" >&2
          exit 1
        }
        grep -qF "a starting shape, from the option's %s" "$vm/sw/bin/nixarchy-search" || {
          echo "add_option no longer announces the seed's source (example/default)" >&2
          echo "  update the simulated seeded scaffold below to the new shape" >&2
          exit 1
        }
        simulate_add '\n  # NIXOS OPTION  services.demo.settings\n  #\n  # type:     attribute set\n  #\n  # a starting shape, from the option'"'"'s example -- yours to edit:\n  #   services.demo.settings = { port = 8080; }\n  # services.demo.settings = ;  #@opt services.demo.settings\n'
        run nixarchy-opt-remove services.demo.settings >/dev/null
        [ "$optbase" = "$(cksum < "$appfile")" ] || {
          echo "opt add/remove is not symmetric for a seeded scaffold" >&2
          exit 1
        }
        echo "a picker-written option can be removed, byte for byte, scaffold included"

        # The Remove picker must SEE all three kinds -- being removable from
        # the command line while invisible in the menu is the bug in a
        # different coat. Comments stripped first; match the greps and the
        # dispatch, not prose.
        appremove=$(grep -v '^[[:space:]]*#' "$vm/sw/bin/nixarchy-app-remove")
        for needle in '#@pkg(-other)? ' '#@opt ' '#@draft ' nixarchy-pkg-remove nixarchy-opt-remove nixarchy-pkg-undraft; do
          <<<"$appremove" grep -qF -- "$needle" || {
            echo "nixarchy-app-remove does not handle $needle:" >&2
            echo "  the Remove menu is then blind to a kind the Install picker writes" >&2
            exit 1
          }
        done
        echo "the Remove picker lists apps, packages and options"

        # ---- pkg new is findable where nixpkgs misses (#581) ----
        #
        # The Search picker is one fzf call: a miss exits before any script
        # runs, so no empty-result hook can name `nixarchy pkg new`. What CAN
        # is asserted here instead: pkg-add's miss message (the moment a user
        # has proved nixpkgs lacks a name), the line printed before the
        # picker takes over, and the picker's own static row with its
        # dispatch. Match the calls and the command name, not prose.
        for pair in \
          "nixarchy-pkg-add:nixarchy pkg new" \
          "nixarchy-search:pkgnewrow=" \
          "nixarchy-search:nixarchy-pkg-new \"\$url\""; do
          bin=''${pair%%:*}
          needle=''${pair#*:}
          grep -qF -- "$needle" "$vm/sw/bin/$bin" || {
            echo "$bin no longer carries '$needle':" >&2
            echo "  the route from 'nixpkgs does not have it' to 'nixarchy pkg new' is broken" >&2
            exit 1
          }
        done
        echo "a nixpkgs miss names nixarchy pkg new, and the picker's row dispatches to it"

        # ---- a prompt inside the picker reads the TERMINAL, not the loop ----
        #
        # #596: `flathub_search`'s `read` had no redirect, and the picker
        # dispatches through `done <<< "$selection"`. So stdin was the
        # herestring the loop had already consumed: the read hit EOF,
        # `|| return 0` fired, and "Search all of Flathub" -- the row whose own
        # comment calls it "precisely the row someone needs when the other
        # three sources have failed them" -- silently did NOTHING.
        #
        # It failed QUIETLY, which is why it survived. That is the shape this
        # asserts: every prompt reachable from the dispatch loop names a tty.
        # The prompts in nixarchy-pkg-add and nixarchy-apply are deliberately
        # NOT here -- they run at top level with a real terminal, and adding a
        # redirect they do not need would make this check about style.
        while IFS= read -r prompt; do
          case "$prompt" in
            *"/dev/tty"*) ;;
            *)
              echo "a prompt in the picker's dispatch does not read /dev/tty:" >&2
              echo "  $prompt" >&2
              echo "  stdin there is the selection herestring, so it reads EOF and no-ops (#596)" >&2
              exit 1
              ;;
          esac
        done < <(grep -E 'read -r -p' "$vm/sw/bin/nixarchy-search" "$vm/sw/bin/nixarchy-secret")
        echo "every prompt in the pickers reads the terminal, not the loop"

        # And the loop has to have READ something. Greping two files for a
        # pattern neither contains satisfies every case above in silence --
        # the floor this repository keeps arriving at (#538, #596). Both
        # pickers prompt, so both must contribute.
        for picker in nixarchy-search nixarchy-secret; do
          grep -qE 'read -r -p' "$vm/sw/bin/$picker" || {
            echo "$picker has no 'read -r -p' at all, so the tty check above" >&2
            echo "  read nothing for it and proved nothing." >&2
            exit 1
          }
        done

        # And the ROUTE, not just the call site: #498 shipped `nixarchy try`
        # advertised and unreachable, because nothing asserted the dispatcher
        # had a row for it. Run the dispatcher itself; a missing route falls
        # through to `exec omarchy ...` and dies as an unknown Omarchy
        # command instead of reaching nixarchy-pkg-remove's own refusal.
        grep -q 'nixarchy pkg remove' "$vm/sw/bin/nixarchy" || {
          echo "the dispatcher's usage does not advertise 'nixarchy pkg remove'" >&2
          exit 1
        }
        if r=$(run "$vm/sw/bin/nixarchy" pkg remove nosuchattr 2>&1); then
          echo "nixarchy pkg remove succeeded on a package that is not in the file:" >&2
          printf '%s\n' "$r" >&2
          exit 1
        fi
        case "$r" in
          *"no package 'nosuchattr'"*) ;;
          *)
            echo "nixarchy pkg remove did not reach nixarchy-pkg-remove; it said:" >&2
            printf '%s\n' "$r" >&2
            exit 1
            ;;
        esac
        echo "nixarchy pkg remove routes to nixarchy-pkg-remove"

        # ---- #802: `nixarchy dev` routes to the plugin's CLI, and says what
        # to enable when it is absent.
        #
        # The route is what #498 taught: a verb advertised and unreachable
        # ships green. This one has a second half the others do not -- the
        # command it routes to is installed only where the devenv service is,
        # so the branch a machine without devenv takes has to be an answer
        # rather than "command not found", which is what nixarchy-dev-init
        # printed before the plugin replaced it.
        grep -q 'nixarchy dev init' "$vm/sw/bin/nixarchy" || {
          echo "the dispatcher's usage does not advertise 'nixarchy dev init'" >&2
          exit 1
        }

        mkdir -p devstub
        # printf rather than a heredoc: a heredoc body has to start at column
        # zero, which lowers this whole string's common indentation and makes
        # the formatter reindent the file around it.
        printf '%s\n' '#!/bin/sh' 'echo "stub got: $*"' >devstub/nixarchy-devenv
        chmod +x devstub/nixarchy-devenv
        if ! r=$(PATH="$PWD/devstub:$vm/sw/bin:$PATH" HOME=$rmhome "$vm/sw/bin/nixarchy" dev init ml 2>&1); then
          echo "nixarchy dev init failed with the CLI on PATH:" >&2
          printf '%s\n' "$r" >&2
          exit 1
        fi
        case "$r" in
          *"stub got: init ml"*) ;;
          *)
            echo "nixarchy dev did not forward its arguments to nixarchy-devenv; it said:" >&2
            printf '%s\n' "$r" >&2
            exit 1
            ;;
        esac
        echo "nixarchy dev routes to nixarchy-devenv, arguments and all"

        # Without it: a paragraph naming the switch, and a non-zero status.
        if r=$(env PATH="$vm/sw/bin" HOME=$rmhome "$vm/sw/bin/nixarchy" dev init ml 2>&1); then
          echo "nixarchy dev init succeeded on a machine with no nixarchy-devenv:" >&2
          printf '%s\n' "$r" >&2
          exit 1
        fi
        case "$r" in
          *"services.devenv.enable"*) ;;
          *)
            echo "nixarchy dev does not name the switch that installs devenv; it said:" >&2
            printf '%s\n' "$r" >&2
            exit 1
            ;;
        esac
        echo "nixarchy dev without the CLI names services.devenv.enable"

        # Same shape for `pkg new` (#581): advertised in the usage, routed by
        # the dispatcher, and the route proven by reaching the command's own
        # refusal -- its URL check needs no network and touches no file.
        grep -q 'nixarchy pkg new' "$vm/sw/bin/nixarchy" || {
          echo "the dispatcher's usage does not advertise 'nixarchy pkg new'" >&2
          exit 1
        }
        if r=$(run "$vm/sw/bin/nixarchy" pkg new not-a-url 2>&1); then
          echo "nixarchy pkg new accepted something that is not a URL:" >&2
          printf '%s\n' "$r" >&2
          exit 1
        fi
        case "$r" in
          *"does not look like a URL"*) ;;
          *)
            echo "nixarchy pkg new did not reach nixarchy-pkg-new; it said:" >&2
            printf '%s\n' "$r" >&2
            exit 1
            ;;
        esac
        echo "nixarchy pkg new routes to nixarchy-pkg-new"

        # And `pkg undraft`, in the same shape: advertised, routed, and the
        # route proven by reaching the command's own refusal.
        grep -q 'nixarchy pkg undraft' "$vm/sw/bin/nixarchy" || {
          echo "the dispatcher's usage does not advertise 'nixarchy pkg undraft'" >&2
          exit 1
        }
        if r=$(run "$vm/sw/bin/nixarchy" pkg undraft nosuchdraft 2>&1); then
          echo "nixarchy pkg undraft succeeded on a draft that is not in the file:" >&2
          printf '%s\n' "$r" >&2
          exit 1
        fi
        case "$r" in
          *"no draft 'nosuchdraft'"*) ;;
          *)
            echo "nixarchy pkg undraft did not reach nixarchy-pkg-undraft; it said:" >&2
            printf '%s\n' "$r" >&2
            exit 1
            ;;
        esac
        echo "nixarchy pkg undraft routes to nixarchy-pkg-undraft"

        # ---- nixarchy secret (#611, #612, #613, #614, #615) -----------------
        #
        # The three properties this command cannot be allowed to lose. Each is
        # a security property rather than a feature, so each is asserted
        # against the BUILT script rather than trusted to a comment.
        secretbin="$vm/sw/bin/nixarchy-secret"
        test -x "$secretbin" || {
          echo "nixarchy-secret is not on the system, so every row and route" >&2
          echo "  below points at nothing." >&2
          exit 1
        }

        # 1. The host's age identity never leaves root. Converting the SSH
        #    host key to an age identity has to happen INSIDE a process that
        #    is already root -- pkgs/secret.nix does it in a wrapper reached
        #    only through sudo. The way to get this wrong is
        #    `sudo env SOPS_AGE_KEY="$(sudo ssh-to-age -private-key ...)"`,
        #    which puts the machine's private identity in argv, where
        #    /proc/*/cmdline makes it readable by every process on the box.
        if grep -q 'ssh-to-age -private-key' "$secretbin"; then
          echo "::error::nixarchy-secret derives the host's age identity in its" >&2
          echo "  own (unprivileged) process. That value must only ever exist" >&2
          echo "  inside the root-side wrapper -- see rule 2 in pkgs/secret.nix." >&2
          exit 1
        fi
        hostsops=$(sed -n 's/^HOST_SOPS=//p' "$secretbin")
        test -n "$hostsops" || { echo "nixarchy-secret names no root-side sops wrapper" >&2; exit 1; }
        grep -q 'ssh-to-age -private-key' "$hostsops" || {
          echo "the root-side wrapper no longer derives the identity from the host key" >&2
          exit 1
        }
        # The USES, which are spelled "$HOST_SOPS" -- not the store path. The
        # first version of this loop greped for the store path, which appears
        # on exactly one line (the assignment), so it iterated once, matched
        # the *HOST_SOPS=* arm and passed with the sudo deleted from every
        # call. A loop that reads the wrong lines is a green light (§1).
        uses=0
        while IFS= read -r line; do
          case "$line" in
            *HOST_SOPS=*) continue ;;
          esac
          uses=$((uses + 1))
          case "$line" in
            *sudo*'"$HOST_SOPS"'*) ;;
            *)
              echo "::error::nixarchy-secret reaches the root-side sops wrapper" >&2
              echo "  without sudo. That wrapper reads /etc/ssh/ssh_host_ed25519_key," >&2
              echo "  so unprivileged it fails at runtime -- and the temptation" >&2
              echo "  then is to derive the identity on the user side instead," >&2
              echo "  which is the leak rule 2 in pkgs/secret.nix exists to stop:" >&2
              echo "  $line" >&2
              exit 1
              ;;
          esac
        done < <(grep -F -- '"$HOST_SOPS"' "$secretbin")
        test "$uses" -ge 3 || {
          echo "::error::only $uses calls reach the root-side wrapper; the loop" >&2
          echo "  above is not reading the lines it thinks it is." >&2
          exit 1
        }
        echo "the host's age identity is derived only inside the root-side wrapper"

        # 2. A decrypted value reaches the clipboard through a PIPE and is
        #    never captured. `v=$(sops -d ...)` would put plaintext in a shell
        #    variable, which `set -x`, a core dump or an exported environment
        #    can all expose, and which outlives the call.
        #    Written as "a decrypting line must not contain a command
        #    substitution at all", not as "must not start with $(sops": the
        #    first version of this check matched `$(` immediately followed by
        #    sops, and a break that put an environment assignment in between
        #    -- `v=$(SOPS_AGE_KEY_FILE=... sops -d ...)`, the exact bug --
        #    walked straight past it. Proving the check fails is what found
        #    that; §1 is not a formality.
        if grep -n -- '-d --extract' "$secretbin" | grep -F -- '$('; then
          echo "::error::nixarchy-secret captures a decrypted value in a" >&2
          echo "  command substitution. It must be piped straight to wl-copy:" >&2
          echo "  plaintext never touches disk and never outlives the pipe," >&2
          echo "  where set -x, a core dump and an exported environment cannot" >&2
          echo "  reach it (#613)." >&2
          exit 1
        fi
        # ...and each decrypting call is the head of a pipe into the clipboard.
        # `-d --extract`, not `sops -d --extract`: the system path calls the
        # root-side WRAPPER, whose store path ends in ...host-sops" -- so the
        # obvious spelling matched the user path only, and reported one call
        # where there are two. Found by breaking the sudo on the other path
        # and watching the wrong assertion fire.
        deccalls=$(grep -c -- '-d --extract' "$secretbin")
        test "$deccalls" -eq 2 || {
          echo "::error::nixarchy-secret has $deccalls decrypting calls, not the" >&2
          echo "  two (system, user) this check knows how to reason about." >&2
          exit 1
        }
        pipes=$(grep -c 'wl-copy --paste-once' "$secretbin")
        test "$pipes" -ge 2 || {
          echo "::error::nixarchy-secret has $pipes clipboard writes; both the" >&2
          echo "  system and the user path must pipe to wl-copy." >&2
          exit 1
        }
        echo "a decrypted value is piped to the clipboard and never captured ($pipes paths)"

        # 3. The declaration goes in hosts/<host>/configuration.nix, and the
        #    command says so. nixarchy-apply copies ~/.config/nixarchy/*.nix
        #    into hosts/<host>/nixarchy/ and `git add -A`s them, so a
        #    `./secrets.yaml` written there resolves one directory too deep --
        #    a failure whose message names a missing path and not the cause.
        for needle in 'configuration.nix' 'sops.secrets.$name.sopsFile = ./secrets.yaml;' \
                      'one directory too deep' 'services.openssh.enable = true;'; do
          grep -qF -- "$needle" "$secretbin" || {
            echo "::error::nixarchy-secret no longer says '$needle'." >&2
            echo "  Every one of these is a trap a user meets as an unexplained" >&2
            echo "  build error if the command stops naming it (#612)." >&2
            exit 1
          }
        done
        echo "the command names the file the declaration goes in, and the sshd prerequisite"

        # ---- and it works, on a store this check encrypts itself ------------
        #
        # NO REAL SECRET AS A FIXTURE, encrypted or otherwise. The identity is
        # made here, used here, and thrown away with the build directory.
        #
        # What this proves is the property `nixarchy secret list` rests on:
        # sops encrypts VALUES and leaves the keys in plaintext, so the names
        # of a machine's secrets can be read with no identity at all. If that
        # ever stopped being true, list would silently report nothing.
        secretwork=$PWD/secret-roundtrip
        mkdir -p "$secretwork/hosts/$(cat /proc/sys/kernel/hostname)"
        age-keygen -o "$secretwork/id.txt" 2>/dev/null
        recipient=$(age-keygen -y "$secretwork/id.txt")
        printf 'demo-token: not-a-real-value-0123456789\n' > "$secretwork/plain.yaml"
        sops --age "$recipient" --encrypt --input-type yaml --output-type yaml \
          "$secretwork/plain.yaml" \
          > "$secretwork/hosts/$(cat /proc/sys/kernel/hostname)/secrets.yaml"

        store="$secretwork/hosts/$(cat /proc/sys/kernel/hostname)/secrets.yaml"
        grep -q '^demo-token:' "$store" || {
          echo "::error::sops no longer leaves the key names in plaintext." >&2
          echo "  \`nixarchy secret list\` reads them without an identity and" >&2
          echo "  would now report an empty machine." >&2
          exit 1
        }
        if grep -q 'not-a-real-value-0123456789' "$store"; then
          echo "::error::the value survived encryption in plaintext." >&2
          exit 1
        fi

        # The real command, against that store. `nix` is not in this sandbox,
        # so declared_json returns empty and the fallback path runs -- which
        # is the path a machine whose flake will not evaluate takes, and the
        # one whose message must not claim the machine has no secrets.
        listout=$(NIXARCHY_FLAKE=$secretwork run "$secretbin" list 2>&1)
        case "$listout" in
          *demo-token*) ;;
          *)
            echo "::error::nixarchy secret list did not name the secret in the store:" >&2
            printf '%s\n' "$listout" >&2
            exit 1
            ;;
        esac
        case "$listout" in
          *"could not evaluate"*) ;;
          *)
            echo "::error::list reported no evaluation problem on a tree it cannot" >&2
            echo "  evaluate. 'could not evaluate' and 'no secrets declared' are" >&2
            echo "  different answers and must not be reported as the same one." >&2
            printf '%s\n' "$listout" >&2
            exit 1
            ;;
        esac
        echo "nixarchy secret list reads a store it has no identity for, and says so"

        # ---- and the config repo still refuses to publish a plaintext one ---
        #
        # nixarchy-config-repo's secret_scan reads *.nix, and a secret store is
        # YAML -- so `nixarchy secret` opens a path the existing scan cannot
        # see. The guard checks every value for sops' own ENC[ prefix (#1268), and THAT
        # is the half worth checking rather than asserting: if sops ever
        # changed how it wraps a value, the guard would quietly pass every
        # encrypted file AND every plaintext one. The store encrypted above is
        # real sops output, so this varies with the thing it is about.
        repobin="$vm/sw/bin/nixarchy-config-repo"
        grep -qF '!~ /^ENC\[/' "$repobin" || {
          echo "::error::nixarchy-config-repo no longer looks for an unencrypted" >&2
          echo "  secret store, so 'nixarchy config repo' would commit and push" >&2
          echo "  a plaintext secrets.yaml (#611 added the path; the *.nix grep" >&2
          echo "  cannot see it)." >&2
          exit 1
        }
        grep -qF 'ENC[AES256_GCM' "$store" || {
          echo "::error::sops no longer writes ENC[AES256_GCM into an encrypted" >&2
          echo "  file. nixarchy-config-repo's plaintext-store guard keys on that" >&2
          echo "  marker and would now pass a plaintext store as encrypted." >&2
          exit 1
        }
        grep -qF 'ENC[AES256_GCM' "$secretwork/plain.yaml" && {
          echo "::error::the plaintext fixture carries the encrypted marker, so" >&2
          echo "  the guard above cannot tell the two apart." >&2
          exit 1
        }
        echo "the marker config-repo's plaintext-store guard keys on is the one sops writes"
        # ---- #628: the command-not-found answer, RUN ----------------------
        #
        # Not grepped. The handler is a writeShellApplication with a strict
        # PATH, which is what makes it safe at runtime and awkward here --
        # nix-locate is baked in and cannot be replaced by putting a stub
        # first on PATH. So the script is copied and its one `export PATH`
        # line is rewritten to put a stub directory in front, which is the
        # only edit made to it.
        cnf="$vm/sw/bin/nixarchy-command-not-found"
        [ -x "$cnf" ] || {
          echo "no nixarchy-command-not-found on the machine's PATH:" >&2
          echo "  the shell hook names it, so the hook would be a function that fails" >&2
          exit 1
        }

        mkdir -p stub hit miss
        sed "s#^export PATH=\"#export PATH=\"$PWD/stub:#" "$cnf" > stub-cnf
        chmod +x stub-cnf
        grep -q "^export PATH=\"$PWD/stub:" stub-cnf || {
          echo "the handler has no 'export PATH=' line to shadow:" >&2
          echo "  writeShellApplication changed shape, and this stub reaches nothing" >&2
          exit 1
        }

        # printf rather than a heredoc: this whole script is an indented Nix
        # string, so every heredoc line would carry its indentation into the
        # stub -- and a shebang with leading spaces is not a shebang.
        printf '#!/bin/sh\necho ripgrep\necho rustPackages.rg\n' > stub/nix-locate
        chmod +x stub/nix-locate

        set +e
        got=$(./stub-cnf rg 2>&1)
        rc=$?
        set -e

        [ "$rc" = 127 ] || {
          echo "the handler exited $rc, not 127:" >&2
          echo "  127 is what a shell reports for a command it could not find, and" >&2
          echo "  the hook returns whatever this returns" >&2
          exit 1
        }

        for needle in "ripgrep" ", rg" "nixarchy pkg add ripgrep" "nixarchy apply"; do
          case "$got" in
            *"$needle"*) ;;
            *)
              echo "the command-not-found answer does not contain '$needle':" >&2
              printf '%s\n' "$got" >&2
              echo "  #628 is about the two sentences a stuck beginner needs -- run it" >&2
              echo "  once, and write it down -- not about naming a package" >&2
              exit 1
              ;;
          esac
        done
        echo "command-not-found names the package, the one-shot, and the permanent form"

        # And the other branch, which is the one a bad --whole-name would make
        # universal: nothing in nixpkgs provides it. It must not offer to add
        # a package it did not find.
        printf '#!/bin/sh\nexit 0\n' > stub/nix-locate
        chmod +x stub/nix-locate

        set +e
        got=$(./stub-cnf nosuchcommand 2>&1)
        rc=$?
        set -e

        [ "$rc" = 127 ] || {
          echo "the empty-result branch exited $rc, not 127" >&2
          exit 1
        }
        case "$got" in
          *"nixarchy pkg add"*)
            echo "the handler offered 'nixarchy pkg add' for a command nothing provides:" >&2
            printf '%s\n' "$got" >&2
            exit 1
            ;;
        esac
        case "$got" in
          *"nothing in nixpkgs provides"*) ;;
          *)
            echo "the empty-result branch says nothing useful:" >&2
            printf '%s\n' "$got" >&2
            exit 1
            ;;
        esac
        echo "a command nothing provides gets a different answer, not a wrong one"

        # ---- the doctor stops naming a tool the machine does not have ----
        #
        # #628 in its smallest form. pkgs/doctor.sh told the user to run
        # `nix-locate` at the exact moment they were already stuck, and
        # nothing installed it. The advice is only worth keeping if the
        # command is there, so this asserts the pair rather than either half
        # -- the same shape as pkgs/omarchy's runtime list (AGENTS.md §2).
        if grep -q 'nix-locate' "$vm/sw/bin/nixarchy-doctor"; then
          [ -x "$vm/sw/bin/nix-locate" ] || {
            echo "nixarchy-doctor names nix-locate and the machine does not have it:" >&2
            echo "  that is advice a stuck user cannot act on -- #628" >&2
            exit 1
          }
          echo "the doctor names nix-locate, and nix-locate is on the machine"
        else
          echo "nixarchy-doctor no longer names nix-locate; nothing to pair"
        fi

        python3 -IB ${./home-vm-mcp.py}

        # ---- #623: what actually lands in each agent's file --------------
        #
        # The generated configs, greped as files. Each is a store path named
        # inside an activation script, and $mcpActivations carries them here
        # as build inputs -- so these are the bytes a real activation would
        # merge in, not a restatement of the expression that made them.
        claude=$(printf '%s' "$mcpActivations" |
          grep -o '/nix/store/[0-9a-z]*-nixarchy-mcp-claude.json' | head -n 1)
        codex=$(printf '%s' "$mcpActivations" |
          grep -o '/nix/store/[0-9a-z]*-nixarchy-mcp-codex.toml' | head -n 1)
        opencode=$(printf '%s' "$mcpActivations" |
          grep -o '/nix/store/[0-9a-z]*-nixarchy-mcp-opencode.json' | head -n 1)

        for pair in "$claude:claude" "$codex:codex" "$opencode:opencode"; do
          f=''${pair%:*}
          who=''${pair#*:}
          [ -n "$f" ] && [ -e "$f" ] || {
            echo "no generated MCP config reached the $who activation" >&2
            exit 1
          }
          grep -q 'mcp-nixarchy' "$f" || {
            echo "the $who MCP config does not name mcp-nixarchy:" >&2
            cat "$f" >&2
            echo "  an empty server block is what a misspelled package attribute" >&2
            echo "  produces, and it fails silently inside the agent" >&2
            exit 1
          }
        done

        # The three KEYS, which are the whole reason mcp-servers-nix is an
        # input rather than three toJSON calls. Claude Code reads mcpServers,
        # Codex reads mcp_servers, opencode reads mcp with the command as an
        # array -- a config written in one agent's shape is invisible in the
        # other two, with no error anywhere.
        grep -q '"mcpServers"' "$claude" || {
          echo "the Claude Code config has no mcpServers key:" >&2
          cat "$claude" >&2
          exit 1
        }
        grep -q '^\[mcp_servers\.nixos\]' "$codex" || {
          echo "the Codex config has no [mcp_servers.nixos] table:" >&2
          cat "$codex" >&2
          exit 1
        }
        grep -q '"mcp"' "$opencode" || {
          echo "the opencode config has no mcp key:" >&2
          cat "$opencode" >&2
          exit 1
        }
        echo "each agent gets the server in the shape that agent reads"

        # ---- #630: what nixd is told, in each editor's own file ----------
        zedjson=$(printf '%s' "$nixdActivationScripts" |
          grep -o '/nix/store/[0-9a-z]*-nixarchy-zed-nixd.json' | head -n 1)
        helixtoml=$(printf '%s' "$nixdActivationScripts" |
          grep -o '/nix/store/[0-9a-z]*-nixarchy-helix-nixd.toml' | head -n 1)
        vscodejson=$(printf '%s' "$nixdActivationScripts" |
          grep -o '/nix/store/[0-9a-z]*-nixarchy-vscode-nixd.json' | head -n 1)

        for f in "$zedjson" "$helixtoml" "$vscodejson"; do
          [ -n "$f" ] && [ -e "$f" ] || {
            echo "an editor's nixd configuration did not reach its activation" >&2
            exit 1
          }
          # The one thing that makes this a distro feature rather than a
          # snippet: the file names THIS machine's flake and THIS machine's
          # attribute. A nixd told neither completes nothing that matters.
          grep -q 'nixosConfigurations.testbox.options' "$f" || {
            echo "$f does not tell nixd which configuration to evaluate:" >&2
            cat "$f" >&2
            echo "  without it nixd completes nixpkgs and no NixOS option at all" >&2
            exit 1
          }
          grep -q 'home-manager.users.type.getSubOptions' "$f" || {
            echo "$f does not reach home-manager's options:" >&2
            cat "$f" >&2
            exit 1
          }
        done

        # And each editor's own spelling, which is where this silently does
        # nothing if it is wrong. Zed wants initialization_options and a
        # languages entry, Helix wants a [[language]] row pointing at the
        # server it just defined, and VSCode's nix.* keys belong to the Nix
        # IDE extension rather than to the editor.
        grep -q 'initialization_options' "$zedjson" || {
          echo "the Zed config does not use initialization_options:" >&2
          cat "$zedjson" >&2
          exit 1
        }
        grep -q '"Nix"' "$zedjson" || {
          echo "the Zed config never points the Nix language at nixd:" >&2
          cat "$zedjson" >&2
          exit 1
        }
        grep -q '^\[\[language\]\]' "$helixtoml" || {
          echo "the Helix config defines a server and never uses it:" >&2
          cat "$helixtoml" >&2
          exit 1
        }
        grep -q 'nix.serverPath' "$vscodejson" || {
          echo "the VSCode config has no nix.serverPath:" >&2
          cat "$vscodejson" >&2
          exit 1
        }
        grep -q '/bin/nixd' "$vscodejson" || {
          echo "the VSCode config's serverPath is not a nixd:" >&2
          cat "$vscodejson" >&2
          echo "  the extension spawns the server itself and does not read the" >&2
          echo "  login shell's PATH, so a bare name would find nothing" >&2
          exit 1
        }
        echo "every editor is told where the flake is, in its own spelling"

        # ---- #656-#659: the Neovim specs, and what each one names --------
        #
        # A floor on how many specs the home above produced, because a loop
        # over zero files passes every assertion below in silence.
        [ "$neovimSpecCount" -ge 7 ] || {
          echo "expected at least 7 Neovim spec activations, found $neovimSpecCount" >&2
          exit 1
        }
        nvimspec() {
          printf '%s' "$neovimSpecScripts" |
            grep -o "/nix/store/[0-9a-z]*-nixarchy-nvim-$1" | head -n 1
        }
        need() {
          local f="$1" pat="$2" why="$3"
          grep -qF -- "$pat" "$f" || {
            echo "$f does not say $pat:" >&2
            cat "$f" >&2
            echo "  $why" >&2
            exit 1
          }
        }

        # #656: the grammar, by name, where LazyVim's opts_extend picks it up.
        nixlua=$(nvimspec nixarchy-nix.lua)
        [ -n "$nixlua" ] && [ -e "$nixlua" ] || {
          echo "the nix spec did not reach its activation" >&2
          exit 1
        }
        need "$nixlua" 'ensure_installed = { "nix" }' \
          "without it a .nix buffer gets regex highlighting and no text objects"

        # #657, the name half: conform is pointed at the LSP's formatter.
        editor=$(basename "$editorFormatter")
        need "$nixlua" "nix = { \"$editor\" }" \
          "conform and nixd would format with two different tools"
        need "$nixlua" 'optional = true' \
          "without it removing conform from LazyVim would re-add it"

        # #657, the property: the editor's formatter and nix fmt produce the
        # same file. Run, not compared by name -- a name is what someone
        # changes on one side and forgets on the other.
        d=$(mktemp -d)
        export HOME="$d" XDG_CACHE_HOME="$d/cache"
        printf '%s\n' '{ a = 1; b = [ 1 2 ]; c = {x=1;}; }' > "$d/sample.nix"
        cp "$d/sample.nix" "$d/editor.nix"
        "$editorFormatter" "$d/editor.nix"
        case "$(basename "$flakeFormatter")" in
          treefmt)
            "$flakeFormatter" --tree-root "$d" --walk filesystem --no-cache -C "$d" sample.nix >/dev/null
            ;;
          *)
            "$flakeFormatter" "$d/sample.nix"
            ;;
        esac
        grep -q '^  a = 1;' "$d/sample.nix" || {
          echo "nix fmt left the sample untouched, so the comparison below proves nothing:" >&2
          cat "$d/sample.nix" >&2
          exit 1
        }
        diff -u "$d/sample.nix" "$d/editor.nix" || {
          echo "the editor's formatter ($editor) and the flake's ($(basename "$flakeFormatter")) disagree" >&2
          echo "  every save in Neovim would produce a diff nix fmt -- --ci rejects" >&2
          exit 1
        }
        echo "the editor formats Nix exactly as nix fmt does"

        # #658: the plugin, its commands, and the identity nixarchy secret made.
        sopslua=$(nvimspec nixarchy-sops.lua)
        [ -n "$sopslua" ] && [ -e "$sopslua" ] || {
          echo "the sops spec did not reach its activation" >&2
          exit 1
        }
        need "$sopslua" 'nvim-sops' "no plugin, no :SopsDecrypt"
        need "$sopslua" 'SopsDecrypt' "the command is the whole point"
        need "$sopslua" 'nixarchy/secrets/identity.txt' \
          "without the user identity a --user secret cannot be decrypted from the editor"

        # #659: each agent's spec names its own tool and turns NES off --
        # NES needs the Copilot language server, which is not on this machine,
        # and left on it reports a missing LSP in every buffer.
        for app in claude-code codex gemini-cli opencode; do
          case "$app" in
            claude-code) tool=claude ;;
            gemini-cli) tool=gemini ;;
            *) tool=$app ;;
          esac
          f=$(nvimspec "nixarchy-ai-$app.lua")
          [ -n "$f" ] && [ -e "$f" ] || {
            echo "the $app spec did not reach its activation" >&2
            exit 1
          }
          need "$f" 'extras.ai.sidekick' "LazyVim's own extra is what drives the agent"
          need "$f" "name = \"$tool\"" "the key would open whichever tool sidekick picked"
          need "$f" 'nes = { enabled = false }' "NES wants copilot-language-server, which is not here"
        done
        locallua=$(nvimspec nixarchy-ai-local.lua)
        [ -n "$locallua" ] && [ -e "$locallua" ] || {
          echo "the local-model spec did not reach its activation" >&2
          exit 1
        }
        need "$locallua" 'name = "pi"' "pi is the agent pointed at the local model"
        need "$locallua" '<leader>o' "the local model is <leader>o, cloud is <leader>a"
        echo "every Neovim spec names what it is for, and nothing it cannot have"

        # ---- #766: nixarchy-plugin --enabled reads shell.json like the shell --
        mkdir -p cfg/omarchy
        shelljson=cfg/omarchy/shell.json
        enabled() { XDG_CONFIG_HOME=$PWD/cfg "$pluginHelper/bin/nixarchy-plugin" --enabled "$1"; }
        echo '{"bar":{"layout":{"right":[{"id":"nixarchy.fixture"}]}}}' > $shelljson
        enabled nixarchy.fixture || { echo "nixarchy-plugin: a widget on the bar reads as off" >&2; exit 1; }
        echo '{"plugins":[{"id":"nixarchy.fixture"}],"disabledPlugins":["nixarchy.fixture"]}' > $shelljson
        ! enabled nixarchy.fixture || { echo "nixarchy-plugin: a disabled plugin reads as on" >&2; exit 1; }
        echo '{"plugins":[{"id":"nixarchy.other"}]}' > $shelljson
        ! enabled nixarchy.fixture || { echo "nixarchy-plugin: an absent plugin reads as on" >&2; exit 1; }
        # A gated default that is not installed here says so, rather than sending
        # the user to `omarchy plugin enable`, which would fail (#766 PR C). The
        # notifier is an exported function: writeShellApplication puts its own
        # runtimeInputs first on PATH, so a stub file there would never be reached.
        omarchy-notification-send() { printf '%s\n' "$*" >> notes; }
        export -f omarchy-notification-send
        ! XDG_CONFIG_HOME=$PWD/cfg "$pluginHelper/bin/nixarchy-plugin" nixarchy.fixture 2>/dev/null
        grep -q "is not installed on this machine" notes || {
          echo "nixarchy-plugin: a plugin that is not installed is not reported as such:" >&2
          cat notes >&2 || true
          exit 1
        }
        grep -q "now says id 'nixarchy.renamed'" $renamedDefault/testBuildFailure.log || {
          echo "a default plugin whose manifest renamed its id did not fail for that reason:" >&2
          cat $renamedDefault/testBuildFailure.log >&2
          exit 1
        }
        echo "default plugins: the helper reads shell.json as the shell does, and a renamed id fails the build"

        # ---- #770: gitlabMenuManaged ----
        for f in menu.managed LICENSE; do
          [ -f "$gitlabSrc/$f" ] || {
            echo "gitlabMenuManaged: the GitLab panel nixarchy installs has no $f ($gitlabSrc)" >&2
            exit 1
          }
        done
        echo "the GitLab panel carries menu.managed and its licence"

        # ---- #772: githubMenuManaged ----
        for f in menu.managed LICENSE; do
          [ -f "$githubSrc/$f" ] || {
            echo "githubMenuManaged: the GitHub panel nixarchy installs has no $f ($githubSrc)" >&2
            exit 1
          }
        done
        echo "the GitHub panel carries menu.managed and its licence"

        # ---- #802: devenvLicence (checked at build time to avoid IFD) ----
        [ -f "$devenvPluginSrc/LICENSE" ] || {
          echo "devenvLicence: devenv plugin package has no LICENSE ($devenvPluginSrc)" >&2
          exit 1
        }
        [ ! -e "$devenvPluginSrc/COPYING" ] || {
          echo "devenvLicence: unexpected COPYING in devenv plugin package ($devenvPluginSrc)" >&2
          exit 1
        }
        echo "the devenv plugin carries LICENSE and not COPYING"

        # ---- #766 PR D: distroboxTemplatesFile, boxTemplatesIni ----
        # The panel's default templates file is the one boxes.nix writes, and a
        # user's own path in Setup > Plugins still overrides it (a default only).
        grep -q '"templatesFile": *"/etc/nixarchy/box-templates.ini"' "$distroboxSrc/manifest.json" || {
          echo "distroboxTemplatesFile: the Distrobox panel does not default to /etc/nixarchy/box-templates.ini ($distroboxSrc)" >&2
          exit 1
        }
        # One section per template, and every key one the pinned plugin's parser
        # accepts -- read from its own Model.js, so a key it drops fails here.
        sections=$(grep -c '^\[' "$boxTemplatesIni")
        [ "$sections" = "$boxTemplateCount" ] || {
          echo "boxTemplatesIni: $sections sections for $boxTemplateCount templates" >&2
          exit 1
        }
        sed -n '/^var ASSEMBLE_\(BOOLS\|SINGLE\|CUMULATIVE\) *=/,/\]/p' "$distroboxSrc/Model.js" \
          | grep -oE '"[a-z_]+"' | tr -d '"' | sort -u > accepted-keys
        [ "$(wc -l < accepted-keys)" -ge 10 ] || {
          echo "boxTemplatesIni: read only $(wc -l < accepted-keys) accepted keys from the plugin's Model.js" >&2
          exit 1
        }
        while read -r key; do
          grep -qx -- "$key" accepted-keys || {
            echo "boxTemplatesIni: a template sets '$key', which the Distrobox panel refuses" >&2
            exit 1
          }
        done < <(grep -oE '^[a-z_]+=' "$boxTemplatesIni" | tr -d = | sort -u)
        echo "the Distrobox panel reads nixarchy's templates: $sections sections, every key accepted"

        # ---- #771: herdrPackaged ----
        # Its scripts are run by path, and upstream's `#!/bin/bash` only works
        # through envfs; the notice names two holders, and both must travel.
        for f in bin/herdr-sessions bin/herdr-menu-keys; do
          head -1 "$herdrSrc/$f" | grep -q '^#!/nix/store/' || {
            echo "herdrPackaged: $f in the herdr widget nixarchy installs has no store shebang ($herdrSrc)" >&2
            exit 1
          }
        done
        for holder in "Jankees van Woezik" "olafkfreund"; do
          grep -q "$holder" "$herdrSrc/LICENSE" 2>/dev/null || {
            echo "herdrPackaged: the herdr widget's LICENSE does not name $holder ($herdrSrc)" >&2
            exit 1
          }
        done
        echo "the herdr widget has store shebangs and both copyright holders"

        # ---- #1059: hyprforgePackaged ----
        # MIT: the notice travels with the code. Upstream's node tests are not
        # shipped, and the id is the one the hook and the docs name.
        grep -q "Copyright (c) 2026 Aziz" "$hyprforgeSrc/LICENSE" 2>/dev/null || {
          echo "hyprforgePackaged: Hyprforge's LICENSE does not name its holder ($hyprforgeSrc)" >&2
          exit 1
        }
        for f in test .github flake.nix AGENTS.md; do
          [ ! -e "$hyprforgeSrc/$f" ] || {
            echo "hyprforgePackaged: Hyprforge ships its $f ($hyprforgeSrc)" >&2
            exit 1
          }
        done
        grep -Eq '"id": *"nixarchy[.]hyprlandsettings"' "$hyprforgeSrc/manifest.json" || {
          echo "hyprforgePackaged: Hyprforge's manifest id is not nixarchy.hyprlandsettings ($hyprforgeSrc)" >&2
          exit 1
        }
        echo "Hyprforge keeps its notice, drops its tests, and is nixarchy.hyprlandsettings"

        # ---- #912: the Flatpak & Snap row ----
        # nixarchy's own row, in the menu the session actually reads.
        grep -q '"install.flatsnap"' "$flatsnapMenu" &&
          grep -q 'nixarchy-plugin nixarchy.flatsnap' "$flatsnapMenu" || {
          echo "flatsnapRow: Install -> Flatpak & Snap is not in the generated menu ($flatsnapMenu)" >&2
          exit 1
        }
        echo "the generated menu has Install -> Flatpak & Snap"

        # ---- #946: nixarchy-menu ----
        [ "$(cat "$menuValidated/id")" = nixarchy.menu ] || {
          echo "menuValidated: the pinned nixarchy-menu does not validate as nixarchy.menu ($menuValidated)" >&2
          exit 1
        }
        ${pkgs.shellcheck}/bin/shellcheck -s bash -S warning "$defaultHookScript" || {
          echo "defaultHookScript: the enable-once hook fails shellcheck ($defaultHookScript)" >&2
          exit 1
        }
        echo "nixarchy-menu validates, and the enable-once hook passes shellcheck"
        grep -q nix-snowflake.png "$menuSrc/BarWidget.qml" && grep -q 'labelVisible: false' "$menuSrc/BarWidget.qml" || {
          echo "menuSrc: nixarchy-menu's bar button does not wear the snowflake (#1053, $menuSrc)" >&2
          exit 1
        }
        echo "nixarchy-menu's bar button wears the snowflake"

          touch $out
      ''
  )
