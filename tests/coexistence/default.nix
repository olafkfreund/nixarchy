{ pkgs, reference }:
# A user's own config, beside nixarchy's: tests/coexistence/fixtures.nix
# names what a user commonly sets, and this checks nixarchy still produces a
# working machine. AGENTS.md#14 is the rule this check exists to enforce.
#
# Two failure modes, two kinds of assertion (spec: 2026-10-02-1164):
# - graphics: hardware.graphics' merged envs (nixos/modules/hardware/
#   graphics.nix) use buildEnv with no ignoreCollisions -- a clash fails the
#   BUILD, and any nixarchy assertion firing on one of these fixtures is
#   itself a failure here: these are configurations we promise work.
# - hyprland-own-package: the titlebars plugin follows programs.hyprland.package.
# - podman-own-config, nvidia-ctk-own: agent-local yields to the user's podman
#   and toolkit settings (#1577).
# - agent-remote-own-linger: the user's lingering, own service and changed settings stand (#2467).
# - sysctl-razer, sysctl-own-mkdefault, sysctl-own-plain: the user's kernel
#   tuning evaluates and keeps its values beside nixarchy's defaults.
# - oomd-own: the user's memory-pressure limits stand (#2460).
# - a11y-default, a11y-own-off: apps may publish their controls, unless the user turns that off.
# - devenv: a pkgs.devenv from the user's own overlay is used as it is (#2446).
# - openssh: the bundled option hardens sshd, while the user's settings win (#1611).
# - systempkg-own-ffmpeg: environment.systemPackages' buildEnv sets
#   ignoreCollisions = true, so a clash resolves silently by meta.priority
#   then order. The user's own ffmpeg-full must win over nixarchy's ffmpeg.
# - systempkg-own-vi, neovim-vialias: a user's vi wins; otherwise nixarchy's
#   wrapper reaches nvim from PATH.
# - systemd-once: the profile holds one systemd, NixOS's own (#1937).
# - hyprland-own-uwsm, user units: omarchy's app-graphical.slice yields to
#   the host's uwsm as a drop-in, and never collides with it (#2272).
let
  inherit (pkgs) lib;

  fixtures = import ./fixtures.nix;

  configOf = fixture: (reference.extendModules { modules = [ fixture ]; }).config;

  ownBoot = configOf fixtures.boot-and-btop;
  bootChoicesSurvive =
    !ownBoot.boot.loader.systemd-boot.enable
    && ownBoot.boot.loader.grub.enable
    && ownBoot.boot.kernelPackages.kernel.drvPath == pkgs.linuxPackages_6_12.kernel.drvPath
    &&
      ownBoot.hardware.nvidia.package.drvPath
      == ownBoot.boot.kernelPackages.nvidiaPackages.legacy_580.drvPath
    &&
      toString ownBoot.home-manager.users.omarchy.xdg.configFile."btop/btop.conf".source
      == builtins.toFile "own-btop.conf" ''shown_gpus = "nvidia"'';

  homeFile = builtins.toFile "coexist-home.nix" ''
    { pkgs, pkgsOther, ... }: {
      home.packages = [ pkgs.hello ];
      home.sessionVariables.NIXARCHY_PKGS_OTHER = if pkgsOther == null then "null" else "set";
    }
  '';
  homeAppsFile = builtins.toFile "coexist-apps.nix" (
    lib.replaceStrings
      [ "@USER@" "@IMPORTS@" "./nixarchy/home.nix" ]
      [ "omarchy" "" (builtins.unsafeDiscardStringContext (toString homeFile)) ]
      reference.config.environment.etc."nixarchy/home-apps-template.nix".text
  );
  homeImportConfigOf =
    fixture:
    (reference.extendModules {
      modules = [
        fixture
        homeAppsFile
      ];
    }).config;
  homeConflict = builtins.tryEval (homeImportConfigOf fixtures.home-pkgs-other-conflict)
    .home-manager.users.omarchy.home.sessionVariables.NIXARCHY_PKGS_OTHER;
  homeConflictCheck =
    (configOf fixtures.home-pkgs-other-conflict)
    .home-manager.users.omarchy.home.sessionVariables.NIXARCHY_OWN_PKGS_OTHER == "user-choice"
    && !homeConflict.success;
  homeExtraSpecialArgs = homeImportConfigOf fixtures.home-extra-special-args;
  homeExtraSpecialArgsCheck =
    # extraSpecialArgs holds functions (nixosConfig), so compare its keys and the
    # user's own value rather than the whole set.
    builtins.attrNames homeExtraSpecialArgs.home-manager.extraSpecialArgs
    == builtins.attrNames (configOf fixtures.home-extra-special-args).home-manager.extraSpecialArgs
    && homeExtraSpecialArgs.home-manager.extraSpecialArgs.foo == 1
    && !(homeExtraSpecialArgs.home-manager.extraSpecialArgs ? pkgsOther)
    &&
      homeExtraSpecialArgs.home-manager.users.omarchy.home.sessionVariables.NIXARCHY_PKGS_OTHER == "null";

  graphicsNames = [
    "graphics-own-mesa"
    "graphics-32bit"
    "graphics-own-package"
    "graphics-opencl"
  ];

  # "/run/opengl-driver"."L+".argument carries toString of the buildEnv
  # derivation with its store-path context intact, so interpolating it below
  # forces that exact derivation to build -- the same one systemd.tmpfiles
  # would link into place on a real machine.
  driverArgOf =
    c: path:
    let
      settings = c.systemd.tmpfiles.settings.graphics-driver;
      entry = settings.${path}."L+" or null;
    in
    if entry == null then null else entry.argument;

  checkGraphics =
    name:
    let
      c = configOf fixtures.${name};
      failing = builtins.filter (a: !a.assertion) c.assertions;
      env = driverArgOf c "/run/opengl-driver";
      env32 = if c.hardware.graphics.enable32Bit then driverArgOf c "/run/opengl-driver-32" else null;
    in
    {
      inherit name env env32;
      failingMessages = map (a: a.message) failing;
    };

  graphicsChecks = map checkGraphics graphicsNames;

  ffmpegCheck =
    let
      c = configOf fixtures.systempkg-own-ffmpeg;
      failing = builtins.filter (a: !a.assertion) c.assertions;
    in
    {
      name = "systempkg-own-ffmpeg";
      path = c.system.path;
      ffmpegFull = pkgs.ffmpeg-full;
      failingMessages = map (a: a.message) failing;
    };

  # The profile's own priorities, over only the packages that share names (#2351).
  # Empty on a pin without Phone, where the app installs nothing.
  phoneProfile =
    let
      c = configOf fixtures.phone-own-scrcpy;
    in
    lib.optionalString c.programs.nixarchy.package.hasPhone "${pkgs.buildEnv {
      name = "phone-own-scrcpy";
      paths = builtins.filter (
        p:
        builtins.elem (p.pname or p.name or "") [
          "scrcpy"
          "android-tools"
          "omarchy-phone"
        ]
      ) c.environment.systemPackages;
      ignoreCollisions = true;
    }}";

  miseOwnCheck =
    let
      c = configOf fixtures.mise-own;
      failing = builtins.filter (a: !a.assertion) c.assertions;
    in
    failing == [ ]
    && builtins.any (p: (p.pname or "") == "mise-coexist") c.environment.systemPackages
    && !builtins.any (p: (p.pname or "") == "mise") c.environment.systemPackages
    && c.environment.etc."mise/conf.d/omarchy.toml".text == "# theirs\n";

  # One systemd in the profile, and it is NixOS's (#1937). Compared by drvPath
  # with the context discarded, so the check builds neither.
  systemdOnceCheck =
    let
      c = reference.config;
      drv = p: builtins.unsafeDiscardStringContext (p.drvPath or "");
      ours = builtins.filter (p: (p.pname or "") == "systemd") c.environment.systemPackages;
    in
    map drv ours == [ (drv c.systemd.package) ];

  # The plugin must be built against the user's Hyprland. Compared by drvPath
  # with the context discarded: this check must not build either Hyprland.
  hyprlandCheck =
    let
      c = configOf fixtures.hyprland-own-package;
      plugin = lib.findFirst (
        p: (p.pname or "") == "omarchy-hyprland-titlebars"
      ) null c.environment.systemPackages;
      theirs = builtins.unsafeDiscardStringContext c.programs.hyprland.package.drvPath;
    in
    plugin != null
    && lib.any (p: builtins.unsafeDiscardStringContext (p.drvPath or "") == theirs) plugin.buildInputs;

  nmConnectivity =
    (configOf fixtures.nm-connectivity-own).networking.networkmanager.settings.connectivity;

  keyboardOwnXkb = configOf fixtures.keyboard-own-xkb;
  keyboardOwnOptions = configOf fixtures.keyboard-own-options;
  keyboardOwnVconsole = configOf fixtures.keyboard-own-vconsole;
  keyboardXkbConsole = configOf fixtures.keyboard-xkb-console;
  keyboardImperative = configOf fixtures.keyboard-imperative;
  keyboardKwinGreeter = configOf fixtures.keyboard-kwin-greeter;

  # ppd/tlp/assertions-hold, for the nixos-hardware laptop fixtures and the mkDefault trade-off (#2253).
  laptopPower =
    name:
    let
      c = configOf fixtures.${name};
    in
    "${lib.boolToString c.services.power-profiles-daemon.enable}/${lib.boolToString c.services.tlp.enable}/${
      lib.boolToString (lib.all (a: a.assertion) c.assertions)
    }";
  laptopScripts =
    lib.mapAttrsToList
      (name: want: ''
        if [ "${laptopPower name}" != "${want}" ]; then
          echo '${name}: FAIL ppd/tlp/assertions is ${laptopPower name}, want ${want}' >&2
          fail=1
        fi
      '')
      {
        nixos-hardware-laptop = "true/false/true";
        nixos-hardware-laptop-tlp = "false/true/true";
        nixos-hardware-laptop-noppd = "false/true/true";
        tlp-mkdefault = "true/true/false";
      };
  # The one failing assertion in tlp-mkdefault is NixOS's daemon conflict, not something unrelated.
  tlpMkdefaultConflict =
    let
      failing = map (a: a.message) (
        builtins.filter (a: !a.assertion) (configOf fixtures.tlp-mkdefault).assertions
      );
    in
    builtins.length failing == 1
    && lib.hasInfix "power-profiles-daemon" (builtins.head failing)
    && lib.hasInfix "tlp" (builtins.head failing);

  vconsoleOf = c: c.environment.etc."vconsole.conf".source;
  # The command ends in `-c <ini>`. Not appendContext: it requires the .drv already in the store,
  # which holds here and not on a fresh runner.
  westonIniOf =
    c: lib.last (lib.splitString " " c.services.displayManager.sddm.wayland.compositorCommand);
  keyboardCheck = name: condition: ''
    if ${condition}
    then
      echo "${name}: ok"
    else
      echo "${name}: FAIL keyboard setting did not stand" >&2
      fail=1
    fi
  '';
  keyboardScripts = [
    (keyboardCheck "keyboard-own-xkb" ''
      grep -Fxq 'XKBLAYOUT=fr' ${shQuote (vconsoleOf keyboardOwnXkb)} &&
      grep -Fxq 'keymap_layout=fr' ${shQuote (westonIniOf keyboardOwnXkb)}
    '')
    (keyboardCheck "keyboard-own-options" ''
      grep -Fxq 'keymap_options=grp:caps_toggle' ${shQuote (westonIniOf keyboardOwnOptions)}
    '')
    (keyboardCheck "keyboard-own-vconsole" ''
      grep -Fxq 'KEYMAP=own' ${shQuote (vconsoleOf keyboardOwnVconsole)}
    '')
    (keyboardCheck "keyboard-xkb-console" ''
      grep -Eq '^KEYMAP=.*xkb-console-keymap' ${shQuote (vconsoleOf keyboardXkbConsole)} &&
      grep -Fxq 'XKBLAYOUT=de' ${shQuote (vconsoleOf keyboardXkbConsole)}
    '')
    (keyboardCheck "keyboard-imperative" (
      if keyboardImperative.environment.etc ? "vconsole.conf" then "false" else "true"
    ))
    (keyboardCheck "keyboard-kwin-greeter" (
      (
        if
          lib.hasInfix "kwin" (
            builtins.unsafeDiscardStringContext keyboardKwinGreeter.services.displayManager.sddm.wayland.compositorCommand
          )
        then
          "true"
        else
          "false"
      )
      + "&& grep -Fxq 'XKBLAYOUT=de' ${shQuote (vconsoleOf keyboardKwinGreeter)}"
    ))
  ];

  stockConfigOf =
    fixture:
    (import (reference.pkgs.path + "/nixos/lib/eval-config.nix") {
      inherit (reference.pkgs.stdenv.hostPlatform) system;
      modules = [ fixture ];
    }).config;
  sddmChoices =
    c:
    let
      sddm = c.services.displayManager.sddm;
    in
    {
      inherit (sddm) enable theme;
      inherit (sddm.wayland) compositor;
      wayland = sddm.wayland.enable;
    };
  sddmCheck =
    name: holds: message:
    if holds then
      ''
        echo ${shQuote "${name}: ok"}
      ''
    else
      ''
        echo ${shQuote "${name}: FAIL ${message}"} >&2
        fail=1
      '';
  sddmOptOutCheck =
    name: stockHolds:
    let
      stock = sddmChoices (stockConfigOf fixtures.${name});
      optedOut = configOf {
        imports = [ fixtures.${name} ];
        programs.nixarchy.displayManager = false;
      };
    in
    sddmCheck name (
      stock.enable
      && stockHolds stock
      && sddmChoices optedOut == stock
      && lib.any (
        p: builtins.elem "omarchy" (p.passthru.providedSessions or [ ])
      ) optedOut.services.displayManager.sessionPackages
    ) "expected stock SDDM settings and the omarchy session";
  managedSddm = configOf { programs.nixarchy.displayManagerBackend = "sddm"; };
  sddmScripts = [
    (sddmOptOutCheck "sddm-own-plasma" (stock: stock.theme == "breeze"))
    (sddmOptOutCheck "sddm-own-plain" (stock: !stock.wayland))
    (sddmCheck "sddm-own-omarchy-theme" (
      let
        warned =
          (configOf {
            imports = [ fixtures.sddm-own-omarchy-theme ];
            programs.nixarchy.displayManager = false;
          }).warnings;
      in
      lib.any (lib.hasInfix ''sddm.theme = "omarchy" needs the login screen nixarchy manages'') warned
      && !lib.any (lib.hasInfix "needs the login screen nixarchy manages") managedSddm.warnings
    ) "expected a warning for the Omarchy theme on an unmanaged SDDM, and none on the managed one")
    (sddmCheck "sddm-managed" (
      let
        managed = sddmChoices managedSddm;
      in
      managed.enable && managed.wayland && managed.theme == "omarchy"
    ) "expected SDDM on Wayland with the Omarchy theme")
  ];

  chromiumConfig = configOf fixtures.chromium-own-policy;
  chromiumEtc = chromiumConfig.environment.etc;
  # Every key but the one the user sets must survive; the file differs per pin (#1764).
  upstreamBrowserPolicy = "${chromiumConfig.programs.nixarchy.package}/share/omarchy/default/chromium/policies/omarchy.json";
  chromePolicyOnEdge =
    chromiumConfig.programs.nixarchy.package.passthru.chromeExtensionsPolicy or false;
  chromeManagedFiles = [
    "opt/chrome/policies/managed/default.json"
    "opt/chrome/policies/managed/extra.json"
    "opt/chrome/policies/managed/omarchy.json"
    "opt/chrome/policies/managed/omarchy-extensions.json"
  ];
  chromiumScript =
    if
      !(
        chromiumEtc ? "chromium/policies/managed/extra.json"
        && chromiumEtc ? "chromium/policies/managed/omarchy.json"
      )
    then
      ''
        echo "chromium-own-policy: FAIL extra.json and omarchy.json are not both in etc" >&2
        fail=1
      ''
    else if chromePolicyOnEdge && !lib.all (f: chromiumEtc ? ${f}) chromeManagedFiles then
      ''
        echo "chromium-own-policy: FAIL not all four opt/chrome/policies/managed/*.json files are in etc" >&2
        fail=1
      ''
    else if
      !chromePolicyOnEdge
      && (
        chromiumEtc ? "opt/chrome/policies/managed/omarchy.json"
        || chromiumEtc ? "opt/chrome/policies/managed/omarchy-extensions.json"
      )
    then
      ''
        echo "chromium-own-policy: FAIL Chrome omarchy policy files exist on non-edge" >&2
        fail=1
      ''
    else
      ''
        chromium_ok=1
        if ! ${pkgs.jq}/bin/jq -e --slurpfile want ${shQuote upstreamBrowserPolicy} '. == ($want[0] | del(.DefaultBrowserSettingEnabled))' ${
          shQuote chromiumEtc."chromium/policies/managed/omarchy.json".source
        } >/dev/null; then
          echo "chromium-own-policy: FAIL chromium omarchy.json is not upstream's policy minus the user's DefaultBrowserSettingEnabled" >&2
          chromium_ok=0
          fail=1
        fi
        ${lib.optionalString chromePolicyOnEdge ''
          if ! ${pkgs.jq}/bin/jq -e --slurpfile want ${shQuote upstreamBrowserPolicy} '. == ($want[0] | del(.DefaultBrowserSettingEnabled))' ${
            shQuote chromiumEtc."opt/chrome/policies/managed/omarchy.json".source
          } >/dev/null; then
            echo "chromium-own-policy: FAIL chrome omarchy.json is not upstream's policy minus the user's DefaultBrowserSettingEnabled" >&2
            chromium_ok=0
            fail=1
          fi
          if ! ${pkgs.jq}/bin/jq -e '.ExtensionSettings | type == "object" and length > 0' ${
            shQuote chromiumEtc."opt/chrome/policies/managed/omarchy-extensions.json".source
          } >/dev/null; then
            echo "chromium-own-policy: FAIL chrome omarchy-extensions.json has no ExtensionSettings" >&2
            chromium_ok=0
            fail=1
          fi
        ''}
        if [ "$chromium_ok" = 1 ]; then
          echo "chromium-own-policy: ok"
        fi
      '';

  chromiumDisabledEtc = (configOf fixtures.chromium-policy-disabled).environment.etc;
  chromiumDisabledScript =
    if !(chromiumDisabledEtc ? "chromium/policies/managed/omarchy.json") then
      ''
        echo "chromium-policy-disabled: FAIL omarchy.json is absent from etc" >&2
        fail=1
      ''
    else if chromiumDisabledEtc ? "chromium/policies/managed/extra.json" then
      ''
        echo "chromium-policy-disabled: FAIL extra.json exists in etc" >&2
        fail=1
      ''
    else
      ''
        if ${pkgs.jq}/bin/jq -e 'has("DefaultBrowserSettingEnabled")' ${
          shQuote chromiumDisabledEtc."chromium/policies/managed/omarchy.json".source
        } >/dev/null; then
          echo "chromium-policy-disabled: ok"
        else
          echo "chromium-policy-disabled: FAIL omarchy.json lost DefaultBrowserSettingEnabled" >&2
          fail=1
        fi
      '';

  # agent-local (#1577): their podman and their toolkit choice stand, and no
  # nixarchy assertion fires on either machine.
  agentLocalCheck =
    name: holds:
    let
      c = configOf fixtures.${name};
      failing = builtins.filter (a: !a.assertion) c.assertions;
    in
    if failing != [ ] then
      ''
        echo ${shQuote "${name}: FAIL nixarchy assertion fired: ${lib.concatStringsSep "; " (map (a: a.message) failing)}"} >&2
        fail=1
      ''
    else if holds c then
      ''
        echo ${shQuote "${name}: ok"}
      ''
    else
      ''
        echo ${shQuote "${name}: FAIL the user's own setting did not stand"} >&2
        fail=1
      '';
  inputAddonPnames = [
    "fcitx5-mozc"
    "fcitx5-hangul"
    "fcitx5-chewing"
    "fcitx5-table-extra"
    "fcitx5-chinese-addons"
  ];
  greetdScripts = [
    (agentLocalCheck "greetd-own" (
      c:
      c.services.greetd.enable
      && !c.services.displayManager.sddm.enable
      && c.services.greetd.settings.default_session.command == "own-greeter"
      && c.security.pam.services.greetd.text == "# own-pam\n"
      && !(c.security.pam.services ? nixarchy-greetd)
      && !(c.security.pam.services ? nixarchy-greetd-greeter)
    ))
    (agentLocalCheck "greetd-nixarchy" (
      c:
      c.services.greetd.enable
      && !c.services.displayManager.sddm.enable
      && !(c.services.greetd.settings ? initial_session)
      && !(c.systemd.services.greetd.environment ? NIXARCHY_GREETD_AUTOLOGIN_MARKER)
      && c.systemd.services.greetd.aliases == [ "display-manager.service" ]
      && builtins.elem "plymouth-quit-wait.service" c.systemd.services.greetd.unitConfig.After
      && lib.hasSuffix " /var/lib/nixarchy-greeter/out/current/greetd-colors.conf de nodeadkeys" c.services.greetd.settings.default_session.command
    ))
  ];

  ibusHolds =
    c:
    c.i18n.inputMethod.fcitx5.addons == [ ]
    && lib.hasPrefix "ibus" (lib.getName c.i18n.inputMethod.package)
    && !(c.systemd.user.services ? omarchy-fcitx5)
    && !(builtins.elem "/share/fcitx5/themes" c.environment.pathsToLink);

  superwhisperHm = c: c.home-manager.users.omarchy;
  speechPackages =
    c:
    builtins.filter (
      n:
      builtins.elem n [
        "offline-voice"
        "omarchy-dictation"
        "hex-dictation"
      ]
    ) (map lib.getName c.environment.systemPackages);
  unfreeOff = configOf fixtures.superwhisper-unfree-off;
  forcedOn = configOf fixtures.superwhisper-forced-on;
  forcedPackage = lib.findFirst (
    p: lib.getName p == "superwhisper"
  ) null forcedOn.environment.systemPackages;
  keyHarness = pkgs.writeText "dictation-keys.lua" ''
    local backend, missing = arg[1], arg[2] == "missing"
    local binds = {}
    -- The 4.5 tag asks a command for the backend; rc1 reads defaults/dictation
    -- under config_home through two modules of its own. Answer both ways.
    io.popen = function()
      return { read = function() return backend end, close = function() end }
    end
    local config = os.getenv("TMPDIR") .. "/dictation-config"
    os.execute("mkdir -p " .. config .. "/omarchy/defaults")
    local f = assert(io.open(config .. "/omarchy/defaults/dictation", "w"))
    f:write(backend, "\n")
    f:close()
    package.loaded["default.hypr.paths"] = { config_home = config }
    package.loaded["default.hypr.keyboard"] = { altgr = function() return false end }
    o = {
      tiny = function() return false end, -- omarchy.lua loads the Tiny helper before normal dictation bindings.
      cmd_missing = function() return missing end,
      bind = function(key, _, command) binds[key] = command end,
      bind_hold = function(key) binds[key] = "hold" end,
    }
    dofile(arg[3])
    if missing then
      assert(next(binds) == nil, "superwhisper-dictation-selection: FAIL a missing backend took a dictation key")
    else
      assert(binds["ALT + SPACE"] == "omarchy-dictation toggle", "superwhisper-unfree-off: FAIL Alt+Space does not toggle Voxtype")
    end
  '';

  agentLocalScripts = [
    (agentLocalCheck "podman-own-config" (
      c: c.virtualisation.podman.enable && c.virtualisation.podman.dockerCompat
    ))
    (agentLocalCheck "agent-remote-own-linger" (
      c:
      c.users.users.omarchy.linger
      && c.systemd.user.services ? own-agent
      && c.systemd.services.nixarchy-agent-codex.description == "My Codex"
      && c.systemd.services.nixarchy-agent-codex.serviceConfig.WorkingDirectory == "/srv/work"
    ))
    (agentLocalCheck "nvidia-ctk-own" (c: !c.hardware.nvidia-container-toolkit.enable))
    (agentLocalCheck "input-own-ibus" ibusHolds)
    (agentLocalCheck "input-default-ibus" ibusHolds)
    (agentLocalCheck "input-disabled" (
      c:
      c.i18n.inputMethod.fcitx5.addons == [ ]
      && !(c.systemd.user.services ? omarchy-fcitx5)
      && !(builtins.elem "/share/fcitx5/themes" c.environment.pathsToLink)
    ))
    (agentLocalCheck "input-own-addon" (
      c:
      let
        pnames = map (p: p.pname or "") c.i18n.inputMethod.fcitx5.addons;
      in
      lib.all (n: builtins.elem n pnames) ([ "fcitx5-rime" ] ++ inputAddonPnames)
    ))
    (agentLocalCheck "input-no-addons" (c: c.i18n.inputMethod.fcitx5.addons == [ ]))
    (agentLocalCheck "input-own-profile" (
      c: !(c.systemd.user.services.omarchy-fcitx5.serviceConfig ? ExecStartPre)
    ))
    (agentLocalCheck "preinstalls-exclude-retired" (_: true))
    # Both patches reach the daemon, and the user's keeps its flags (#2319).
    (agentLocalCheck "keyring-own-patch" (
      c:
      let
        k = lib.findFirst (p: (p.pname or "") == "gnome-keyring") null c.environment.systemPackages;
      in
      builtins.any (p: lib.hasSuffix "own-keyring.patch" (toString p)) k.patches
      && k.patchFlags == [ "-p0" ]
      && lib.hasInfix "gnome-keyring-property-race.patch" k.postPatch
    ))
    (agentLocalCheck "xdg-mime-own-pdf" (
      c: c.xdg.mime.defaultApplications."application/pdf" == "own.desktop"
    ))
    (agentLocalCheck "xdg-mime-own-files-editor" (
      c:
      c.xdg.mime.defaultApplications."inode/directory" == "thunar.desktop"
      && c.xdg.mime.defaultApplications."text/plain" == "org.gnome.TextEditor.desktop"
    ))
    # #1613. Each reads what nixarchy would add if it touched the thing the
    # person owns; the fixtures' comments say which.
    (agentLocalCheck "voice-older-app" (c: c.programs.nixarchy.voice.enable && speechPackages c == [ ]))
    (agentLocalCheck "voice-both-apps" (
      # A pin without the voice code installs nothing for it, as on main's (#2468).
      c:
      c.programs.nixarchy.voice.enable
      && speechPackages c == lib.optional c.programs.nixarchy.package.hasOfflineVoice "offline-voice"
    ))
    (agentLocalCheck "superwhisper-own-copy" (
      c:
      !c.programs.nixarchy.apps.superwhisper.enable
      && !(superwhisperHm c).systemd.user.services ? superwhisper
      &&
        map lib.getName (builtins.filter (p: lib.getName p == "superwhisper") c.environment.systemPackages)
        == [ "superwhisper" ]
    ))
    (agentLocalCheck "superwhisper-own-alt-space" (
      c:
      let
        hypr = lib.filterAttrs (n: _: lib.hasPrefix "hypr/" n) (superwhisperHm c).xdg.configFile;
        binders = lib.attrNames (lib.filterAttrs (_: v: lib.hasInfix "ALT + SPACE" (v.text or "")) hypr);
      in
      binders == [ "hypr/bindings.lua" ]
    ))
    (agentLocalCheck "superwhisper-dictation-selection" (
      c:
      let
        hm = superwhisperHm c;
      in
      c.programs.nixarchy.dictation.enable
      && (hm.services.voxtype.enable or false)
      && !c.programs.nixarchy.apps.superwhisper.enable
      && !hm.xdg.configFile ? "omarchy/defaults/dictation"
      && !hm.home.file ? ".config/omarchy/defaults/dictation"
      && !hm.home.activation ? nixarchyDictationSelection
    ))
    (agentLocalCheck "superwhisper-own-scheme" (
      c:
      c.xdg.mime.defaultApplications."x-scheme-handler/superwhisper" == "own-superwhisper.desktop"
      && !((superwhisperHm c).xdg.mimeApps.defaultApplications ? "x-scheme-handler/superwhisper")
    ))
  ];
  devenvScripts = [
    (agentLocalCheck "devenv-own-wrapper" (
      c: c.programs.nixarchy.services.devenv.package.name == "own-devenv"
    ))
  ];
  opensshScripts = [
    (agentLocalCheck "openssh-on-reference" (
      c:
      !c.services.openssh.settings.PasswordAuthentication
      && !c.services.openssh.settings.KbdInteractiveAuthentication
      && !c.security.pam.services.sshd.unixAuth
    ))
    (agentLocalCheck "openssh-own-passwords" (
      c:
      c.services.openssh.settings.PasswordAuthentication
      && !c.services.openssh.settings.KbdInteractiveAuthentication
    ))
    (agentLocalCheck "openssh-own-null" (c: c.services.openssh.settings.PasswordAuthentication == null))
    (agentLocalCheck "openssh-plain-line" (
      c:
      c.services.openssh.settings.PasswordAuthentication
      && c.services.openssh.settings.KbdInteractiveAuthentication
    ))
  ];

  oomdOwn = agentLocalCheck "oomd-own" (
    c:
    let
      o = c.systemd.oomd.settings.OOM;
    in
    o.DefaultMemoryPressureLimit == "80%" && o.DefaultMemoryPressureDurationSec == "45s"
  );

  # The two variables NixOS sets for the whole session when the service is off.
  a11yOff = c: (c.environment.sessionVariables.GTK_A11Y or "") == "none";
  a11yScripts = [
    (agentLocalCheck "a11y-default" (c: c.services.gnome.at-spi2-core.enable && !a11yOff c))
    (agentLocalCheck "a11y-own-off" (c: !c.services.gnome.at-spi2-core.enable && a11yOff c))
  ];

  opensshMkDefault =
    let
      r = builtins.tryEval (configOf fixtures.openssh-own-mkdefault)
        .services.openssh.settings.PasswordAuthentication;
    in
    if r.success then
      ''
        echo "openssh-own-mkdefault: FAIL expected the mkDefault conflict: the module's priority changed" >&2
        fail=1
      ''
    else
      ''
        echo "openssh-own-mkdefault: ok, a loud evaluation error"
      '';

  # boot.kernel.sysctl merges through mergeOneOption, so a tie is a throw. Forced
  # to a bool inside tryEval, so it names the fixture and doesn't abort the check.
  sysctlCheck =
    name: want:
    let
      sysctl = (configOf fixtures.${name}).boot.kernel.sysctl;
      got = builtins.tryEval (lib.all (k: sysctl.${k} == want.${k}) (builtins.attrNames want));
    in
    if !got.success then
      ''
        echo ${shQuote "${name}: FAIL did not evaluate: two definitions tie at one priority"} >&2
        fail=1
      ''
    else if got.value then
      ''
        echo ${shQuote "${name}: ok"}
      ''
    else
      ''
        echo ${shQuote "${name}: FAIL the user's own value did not stand"} >&2
        fail=1
      '';
  sysctlScripts = [
    (sysctlCheck "sysctl-razer" {
      "net.core.default_qdisc" = "fq";
      "net.ipv4.tcp_congestion_control" = "bbr";
      "net.ipv4.tcp_notsent_lowat" = 16384;
      "net.ipv4.tcp_mtu_probing" = 1;
      "net.ipv4.tcp_fastopen" = 3;
    })
    (sysctlCheck "sysctl-own-mkdefault" {
      "net.core.default_qdisc" = "fq_codel";
      "net.ipv4.tcp_congestion_control" = "cubic";
      "vm.swappiness" = 10;
    })
    (sysctlCheck "sysctl-own-plain" {
      "net.core.default_qdisc" = "cake";
      "net.ipv4.tcp_congestion_control" = "cubic";
    })
  ];

  shQuote = lib.escapeShellArg;

  hyprlandScript =
    if hyprlandCheck then
      ''
        echo "hyprland-own-package: ok"
      ''
    else
      ''
        echo "hyprland-own-package: FAIL omarchy-hyprland-titlebars is not built against the user's programs.hyprland.package" >&2
        fail=1
      '';

  graphicsScriptOf =
    gc:
    let
      failBody =
        if gc.failingMessages != [ ] then
          ''
            echo ${shQuote "${gc.name}: FAIL nixarchy assertion fired: ${lib.concatStringsSep "; " gc.failingMessages}"} >&2
            fail=1
          ''
        else
          ''
            ok=1
            for env in ${shQuote gc.env} ${if gc.env32 == null then "" else shQuote gc.env32}; do
              if [ -n "$env" ]; then
                if ! ls "$env"/share/glvnd/egl_vendor.d/*mesa*.json >/dev/null 2>&1; then
                  echo ${shQuote "${gc.name}: FAIL no mesa egl_vendor.d json under $env"} >&2
                  ok=0
                fi
              fi
            done
            if [ "$ok" = 1 ]; then
              echo ${shQuote "${gc.name}: ok"}
            else
              fail=1
            fi
          '';
    in
    failBody;

  ffmpegScript =
    if ffmpegCheck.failingMessages != [ ] then
      ''
        echo ${shQuote "systempkg-own-ffmpeg: FAIL nixarchy assertion fired: ${lib.concatStringsSep "; " ffmpegCheck.failingMessages}"} >&2
        fail=1
      ''
    else
      ''
        target=$(readlink -f "${ffmpegCheck.path}/bin/ffmpeg")
        case "$target" in
          ${ffmpegCheck.ffmpegFull}/*|${ffmpegCheck.ffmpegFull})
            echo "systempkg-own-ffmpeg: ok"
            ;;
          *)
            echo "systempkg-own-ffmpeg: FAIL bin/ffmpeg resolved to $target, not the user's ffmpeg-full" >&2
            fail=1
            ;;
        esac
      '';

  systemdOnceScript =
    if systemdOnceCheck then
      ''
        echo "systemd-once: ok"
      ''
    else
      ''
        echo "systemd-once: FAIL environment.systemPackages holds a systemd other than config.systemd.package" >&2
        fail=1
      '';

  miseOwnScript =
    if miseOwnCheck then
      ''
        echo "mise-own: ok"
      ''
    else
      ''
        echo "mise-own: FAIL the user's mise package or etc file did not stand" >&2
        fail=1
      '';
  viScript =
    name: c: needle: present:
    let
      failing = builtins.filter (a: !a.assertion) c.assertions;
    in
    if failing != [ ] then
      ''
        echo ${shQuote "${name}: FAIL nixarchy assertion fired: ${lib.concatStringsSep "; " (map (a: a.message) failing)}"} >&2
        fail=1
      ''
    else
      ''
        if ${if present then "" else "!"} grep -qF ${shQuote needle} "${c.system.path}/bin/vi"; then
          echo ${shQuote "${name}: ok"}
        else
          echo ${shQuote "${name}: FAIL bin/vi has the wrong content"} >&2
          fail=1
        fi
      '';
  viScripts = [
    (viScript "systempkg-own-vi" (configOf fixtures.systempkg-own-vi) "own-vi-marker" true)
    (viScript "neovim-vialias" (configOf fixtures.neovim-vialias) "exec nvim" false)
    (viScript "reference-vi" reference.config "exec nvim" true)
  ];

  ownFileManager = configOf fixtures.file-manager-own;
  fileManagerScript =
    let
      cfg = ownFileManager.programs.nixarchy;
      inherit (cfg) tree;
      profile = ownFileManager.system.path;
      upstreamMenu = "${cfg.package}/share/omarchy/bin/omarchy-menu";
      # Quattro's native session launches through omarchy-launch-app (#2258).
      launcher =
        if builtins.pathExists "${cfg.package.src}/bin/omarchy-system-session" then
          "omarchy-launch-app"
        else
          "uwsm-app";
    in
    ''
      # One provider only: the bus keeps whichever duplicate it reads first, and
      # Folio's own file is org.omarchy.folio.FileManager1.service.
      providers=$(grep -lFx 'Name=org.freedesktop.FileManager1' "${profile}"/share/dbus-1/services/*.service | wc -l)
      if [ "$providers" = 1 ]; then
        echo 'file-manager-own: one FileManager1 provider on the system path'
      else
        echo "file-manager-own: FAIL $providers FileManager1 providers on the system path:" >&2
        grep -lFx 'Name=org.freedesktop.FileManager1' "${profile}"/share/dbus-1/services/*.service >&2
        fail=1
      fi
      if cmp -s "${profile}/share/dbus-1/services/org.freedesktop.FileManager1.service" \
          "${cfg.fileManager.service}/share/dbus-1/services/org.example.StandinFm.FileManager1.service"; then
        echo 'file-manager-own: profile FileManager1 service is the stand-in'
      else
        echo 'file-manager-own: FAIL profile FileManager1 service differs from the stand-in' >&2
        fail=1
      fi
      if grep -Fxq 'exec setsid ${launcher} -- standin-fm' "${tree}/bin/omarchy-launch-files" &&
         grep -Fxq 'exec setsid ${launcher} -- standin-fm "$(omarchy-cmd-terminal-cwd)"' "${tree}/bin/omarchy-launch-files-cwd" &&
         [ -x "${tree}/bin/omarchy-menu" ] &&
         [ "$(readlink -f "${tree}/bin/omarchy-menu")" = "$(readlink -f "${upstreamMenu}")" ] &&
         [ "$(readlink -f "${profile}/bin/omarchy-launch-files")" = "$(readlink -f "${tree}/bin/omarchy-launch-files")" ]; then
        echo 'file-manager-own: tree and profile launchers are the stand-in'
      else
        echo 'file-manager-own: FAIL launcher or upstream menu link in the tree or profile' >&2
        fail=1
      fi
    '';

  fileManagerNearMissScript =
    let
      c = configOf (
        { pkgs, ... }:
        {
          programs.nixarchy.fileManager.service =
            (import ../file-manager-standin.nix { inherit pkgs; }).nearMiss;
        }
      );
      copy =
        lib.findFirst (p: (p.name or "") == "nixarchy-file-manager-service")
          (throw "file-manager-near-miss: missing nixarchy-file-manager-service")
          c.environment.systemPackages;
      # Run the module's builder without making its failing output a dependency.
      script = pkgs.writeText "file-manager-service-copy.sh" copy.buildCommand;
    in
    ''
      status=0
      source=${shQuote copy.source} out="$(mktemp -d)" ${pkgs.bash}/bin/bash -e ${script} \
        > file-manager-near-miss.log 2>&1 || status=$?
      if [ "$status" = 1 ] && grep -Fxq ${shQuote "programs.nixarchy.fileManager.service: ${copy.source} must provide exactly one .service file with Name=org.freedesktop.FileManager1 (found 0)."} file-manager-near-miss.log; then
        echo 'file-manager-near-miss: refused the near-miss service'
      else
        echo "file-manager-near-miss: FAIL expected the named refusal and exit 1, got exit $status" >&2
        cat file-manager-near-miss.log >&2
        fail=1
      fi
    '';

  ownHypeScript =
    let
      c = configOf fixtures.systempkg-own-hype;
      failing = builtins.filter (a: !a.assertion) c.assertions;
    in
    if failing != [ ] then
      ''
        echo ${shQuote "systempkg-own-hype: FAIL nixarchy assertion fired: ${lib.concatStringsSep "; " (map (a: a.message) failing)}"} >&2
        fail=1
      ''
    else
      ''
        if grep -q own-hype-marker "${c.system.path}/bin/hype"; then
          echo "systempkg-own-hype: ok"
        else
          echo "systempkg-own-hype: FAIL user's hype binary did not win" >&2
          fail=1
        fi
      '';

  qtPluginPaths =
    (configOf fixtures.qt-own-platform-theme)
    .environment.profileRelativeSessionVariables.QT_PLUGIN_PATH;
  # The user's own entry always counts; the second is nixarchy's, present only when the pin ships qtengine.
  qtExpected = if pkgs.omarchy.hasQtengine then 2 else 1;
  qtScript =
    if lib.count (p: p == "/lib/qt-6/plugins") qtPluginPaths == qtExpected then
      ''
        echo "qt-own-platform-theme: ok"
      ''
    else
      ''
        echo ${shQuote "qt-own-platform-theme: FAIL /lib/qt-6/plugins should appear exactly ${toString qtExpected} time(s) (hasQtengine = ${lib.boolToString pkgs.omarchy.hasQtengine}): ${builtins.toJSON qtPluginPaths}"} >&2
        fail=1
      '';

  voiceOn = configOf fixtures.voice-on;
  voiceHm = voiceOn.home-manager.users.omarchy;
  voicePkg = voiceHm.programs.omarchy-voice.package;
  voiceTreeOmarchy = lib.findFirst (
    p: (p.name or "") == voiceOn.programs.nixarchy.package.name
  ) null voiceHm.home.packages;
  voiceScript =
    if
      voiceTreeOmarchy != null
      && builtins.elem voicePkg.outPath (map (p: p.outPath) voiceHm.home.packages)
      && (voiceTreeOmarchy.meta.priority or 5) > (voicePkg.meta.priority or 5)
    then
      ''
        echo "voice-on: ok, nixarchy-voice's omarchy-voice wins"
        # Only a pin whose menu ships these rows has them to neutralise (the 4.6.0 tag does not).
        for row in appearance.voice-effect setup.default.voice setup.default.voice.man setup.default.voice.woman; do
          python3 - ${voiceOn.programs.nixarchy.package}/share/omarchy/default/omarchy/omarchy-menu.jsonc \
            ${voiceOn.programs.nixarchy.tree}/default/omarchy/omarchy-menu.jsonc "$row" <<'PY' || fail=1
        import json, re, sys
        load = lambda f: json.loads(re.sub(r",(\s*[}\]])", r"\1", re.sub(r"^\s*//.*$", "", open(f).read(), flags=re.M)))
        upstream, ours, row = load(sys.argv[1]), load(sys.argv[2]), sys.argv[3]
        if row in upstream:
            r = ours.get(row, {})
            bad = [k for k in ("checked", "action") if "omarchy-voice" in str(r.get(k, ""))]
            if r.get("when") != "false" or bad:
                sys.exit(f"voice-on: FAIL menu row {row} still runs quattro's omarchy-voice ({bad or 'shown'})")
        PY
        done
      ''
    else
      ''
        echo "voice-on: FAIL nixarchy-voice's omarchy-voice is not installed or does not outrank quattro's" >&2
        fail=1
      '';

  nmScript =
    if nmConnectivity.uri == "http://example.invalid/check" && nmConnectivity.enabled == false then
      ''
        echo "nm-connectivity-own: ok"
      ''
    else
      ''
        echo ${shQuote "nm-connectivity-own: FAIL the user's connectivity setting lost: ${builtins.toJSON nmConnectivity}"} >&2
        fail=1
      '';

  # #2272: interpolating the merged user-unit directory makes it a build input,
  # so two packages shipping one unit name fail this check's build.
  uwsmHost = configOf fixtures.hyprland-own-uwsm;
  refHost = reference.config;
  nativeSession = builtins.pathExists "${refHost.programs.nixarchy.package.src}/bin/omarchy-system-session";
  upSlice = "${refHost.programs.nixarchy.package}/share/omarchy/etc/systemd/user/app-graphical.slice";
  userUnitsOf = c: c.environment.etc."systemd/user".source;
  sliceIsUwsm = name: dir: ''
    case $(readlink -f ${dir}/app-graphical.slice) in
      *-uwsm-*) ;;
      *)
        echo "user-units-${name}: FAIL app-graphical.slice is not uwsm's: $(readlink -f ${dir}/app-graphical.slice)" >&2
        fail=1
        ;;
    esac
  '';
  noDropin = name: dir: ''
    if [ -e ${dir}/app-graphical.slice.d ]; then
      echo "user-units-${name}: FAIL app-graphical.slice.d exists" >&2
      fail=1
    fi
  '';
  isUpstream = name: f: ''
    if [ -L ${f} ] && cmp -s ${f} ${upSlice}; then
      echo "user-units-${name}: ok, ${baseNameOf f} is upstream's slice"
    else
      echo "user-units-${name}: FAIL ${f} is not a link to upstream's slice" >&2
      fail=1
    fi
  '';
  # The property, not just upstream's bytes: the drop-in stops the slice at omarchy's logout (O2).
  stopsAtOmarchyLogout = name: f: ''
    for key in Conflicts Before; do
      if ! grep -Eq "^$key=(.*[[:space:]])?omarchy-session-shutdown\.target([[:space:]]|$)" ${f}; then
        echo "user-units-${name}: FAIL ${baseNameOf f} has no $key=omarchy-session-shutdown.target" >&2
        fail=1
      fi
    done
  '';
  userUnitsScript =
    let
      u = userUnitsOf uwsmHost;
      r = userUnitsOf refHost;
    in
    if nativeSession then
      sliceIsUwsm "uwsm" u
      + isUpstream "uwsm" "${u}/app-graphical.slice.d/10-omarchy.conf"
      + stopsAtOmarchyLogout "uwsm" "${u}/app-graphical.slice.d/10-omarchy.conf"
      + isUpstream "reference" "${r}/app-graphical.slice"
      + noDropin "reference" r
    else
      sliceIsUwsm "uwsm" u
      + noDropin "uwsm" u
      + sliceIsUwsm "reference" r
      + noDropin "reference" r
      + ''
        echo "user-units: ok, uwsm's slice and no omarchy drop-in on the tag pin"
      '';
in
assert lib.assertMsg bootChoicesSurvive
  "boot-and-btop: bootloader, kernel, driver or btop source changed";
assert lib.assertMsg (
  ownFileManager.xdg.mime.defaultApplications."inode/directory" == "standin-fm.desktop"
) "file-manager-own: the user's inode/directory association did not stand";
# On the native-session pin nixarchy needs no uwsm, so a host's own uwsm session must still merge (#2258).
assert lib.assertMsg (configOf fixtures.hyprland-own-uwsm).programs.hyprland.withUWSM
  "hyprland-own-uwsm: the host's own withUWSM = true did not stand";
# Omarchy is the default session only on the greeter nixarchy runs (#2258).
assert lib.assertMsg (
  (configOf fixtures.greetd-own).services.displayManager.defaultSession == null
) "greetd-own: nixarchy set the default session on a display manager it does not run";
pkgs.runCommand "nixarchy-coexistence"
  {
    nativeBuildInputs = [
      pkgs.lua5_4
      pkgs.python3
    ];
    # Named so the drivers env derivations and system.path are build inputs,
    # not just strings -- see driverArgOf's comment.
    passthru.fixtures = fixtures;
  }
  ''
    fail=0
    ${lib.concatMapStringsSep "\n" graphicsScriptOf graphicsChecks}
    ${ffmpegScript}
    ${miseOwnScript}
    ${lib.concatStrings viScripts}
    ${fileManagerScript}
    ${fileManagerNearMissScript}
    ${ownHypeScript}
    ${nmScript}
    ${qtScript}
    ${voiceScript}
    ${userUnitsScript}
    ${
      if homeConflictCheck then
        ''
          echo 'home-pkgs-other-conflict: ok, a loud evaluation error'
        ''
      else
        ''
          echo 'home-pkgs-other-conflict: FAIL the user definition alone or the generated conflict' >&2
          fail=1
        ''
    }
    ${
      if homeExtraSpecialArgsCheck then
        ''
          echo 'home-extra-special-args: ok'
        ''
      else
        ''
          echo 'home-extra-special-args: FAIL generated import changed extraSpecialArgs' >&2
          fail=1
        ''
    }
    ${hyprlandScript}
    ${systemdOnceScript}
    ${chromiumScript}
    ${chromiumDisabledScript}
    ${lib.concatStrings agentLocalScripts}
    ${lib.concatStrings greetdScripts}
    if [ "${
      if
        unfreeOff.programs.nixarchy.dictation.enable
        && (superwhisperHm unfreeOff).services.voxtype.enable
        && (superwhisperHm unfreeOff).home.activation ? nixarchyDictationSelection
      then
        "yes"
      else
        "no"
    }" != yes ]; then
      echo 'superwhisper-unfree-off: FAIL Voxtype did not remain enabled for dictation' >&2
      fail=1
    fi
    if [ "${
      if
        builtins.elem "nixarchySeed" (superwhisperHm unfreeOff)
        .home.activation.nixarchyDictationSelection.after
      then
        "yes"
      else
        "no"
    }" != yes ]; then
      echo 'superwhisper-unfree-off: FAIL the fallback can run before the seed writes the selection' >&2
      fail=1
    fi
    if [ "${
      if
        lib.hasInfix "! -L" (superwhisperHm unfreeOff).home.activation.nixarchyDictationSelection.data
      then
        "yes"
      else
        "no"
    }" != yes ]; then
      echo 'superwhisper-unfree-off: FAIL the fallback would write through a managed symlink' >&2
      fail=1
    fi
    if [ "${
      if
        lib.hasPrefix "${forcedOn.programs.nixarchy.apps.superwhisper.package}/" (
          builtins.head (superwhisperHm forcedOn).systemd.user.services.superwhisper.Service.ExecStart
        )
      then
        "yes"
      else
        "no"
    }" != yes ]; then
      echo 'superwhisper-forced-on: FAIL the unit starts a package other than the one the app option selects' >&2
      fail=1
    fi
    if [ "${
      if forcedOn.programs.nixarchy.apps.superwhisper.enable && forcedPackage != null then "yes" else "no"
    }" != yes ]; then
      echo 'superwhisper-forced-on: FAIL the selected app is absent from the reference system' >&2
      fail=1
    fi
    lua ${keyHarness} voxtype installed '${reference.config.programs.nixarchy.package}/share/omarchy/default/hypr/bindings/dictation.lua' || fail=1
    lua ${keyHarness} superwhisper missing '${reference.config.programs.nixarchy.package}/share/omarchy/default/hypr/bindings/dictation.lua' || fail=1
    ${lib.concatStrings sysctlScripts}
    ${oomdOwn}
    ${lib.concatStrings a11yScripts}
    ${lib.concatStrings devenvScripts}
    ${lib.concatStrings opensshScripts}
    ${opensshMkDefault}
    ${lib.concatStrings keyboardScripts}
    ${lib.concatStrings sddmScripts}
    ${lib.concatStrings laptopScripts}
    ${lib.optionalString (phoneProfile != "") ''
      if ! grep -qx 'Exec=omarchy-launch-phone' ${phoneProfile}/share/applications/scrcpy.desktop \
        || ! [ -x ${phoneProfile}/bin/fastboot ]; then
        echo 'phone-own-scrcpy: FAIL plain scrcpy hides the Phone launcher, or android-tools lost its other programs' >&2
        fail=1
      fi
    ''}
    ${lib.optionalString (!tlpMkdefaultConflict) ''
      echo 'tlp-mkdefault: FAIL want exactly one failing assertion, naming power-profiles-daemon and tlp' >&2
      fail=1
    ''}
    if [ "$fail" = 1 ]; then
      exit 1
    fi
    touch $out
  ''
