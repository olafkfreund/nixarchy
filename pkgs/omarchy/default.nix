{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
  src,
  version,
  # Runtime dependencies, derived by grepping every script in upstream `bin/`
  # for the commands it shells out to. Regenerate with:
  #   nix run .#deps-report
  bash,
  perl,
  coreutils,
  iw,
  diffutils,
  util-linux,
  findutils,
  gnused,
  gnugrep,
  gawk,
  jq,
  gum,
  adwaita-icon-theme,
  cairo,
  gdk-pixbuf,
  qt6,
  curl,
  socat,
  systemd,
  glib,
  shared-mime-info,
  dbus,
  xdg-utils,
  libnotify,
  # Wayland / Hyprland session
  hyprland,
  # nixpkgs-unstable has it; stable does not, and then the herdr plugin is the route.
  herdr ? null,
  hyprpicker,
  hyprsunset,
  hyprlock,
  quickshell,
  wl-clipboard,
  xrandr,
  wtype,
  grim,
  slurp,
  # Media / capture
  imagemagick,
  ffmpeg,
  librsvg,
  gpu-screen-recorder,
  mpv,
  yt-dlp,
  tesseract,
  zbar,
  qrencode,
  # Hardware controls
  pciutils,
  brightnessctl,
  ddcutil,
  pulseaudio,
  # provides `pactl`
  wireplumber,
  # provides `wpctl`
  playerctl,
  procps,
  bluez,
  bluez-tools,
  # provides `bluetoothctl`
  networkmanager,
  # provides `nmcli`
  # Shell tooling the CLI assumes is present
  fastfetch,
  btop,
  ripgrep,
  fd,
  disktree,
  bat,
  fzf,
  tmux,
  inotify-tools,
  python3,
  # Application tier. These are commands the bins invoke directly, not
  # libraries: omarchy-launch-terminal execs `uwsm-app -- xdg-terminal-exec`,
  # theme-set retints whichever terminals are present, and the menus launch
  # the file manager, browser and editor by name.
  xdg-terminal-exec,
  uwsm,
  foot,
  chromium,
  nodejs,
  playwright-driver,
  nautilus,
  folio,
  omaview,
  plain,
  neovim,
  lazygit,
  lazydocker,
  eza,
  zoxide,
  starship,
  gtk3,
  udiskie,
  git,
  desktop-file-utils,
  less,
  man-db,
  unzip,
  pamixer,
  alsa-utils,
  imv,
  evince,
  papers,
  libretro-core-info,
  localsend,
  runCommand,
  writeShellScript,
  writeShellScriptBin,
  writeText,
  fontconfig,
  tldr,
  inxi,
  ffmpegthumbnailer,
  vips,
  file,
  libxkbcommon,
  at-spi2-core,
  tzdata,
  gobject-introspection,
  xdg-user-dirs,
  satty,
  omasnap,
  wl-screenrec,
  ttfx,
  omarchy-android-control,
  omarchy-speedtest,
  omarchy-screensaver,
  # Build-time only: the font the boot splash's animation frames are set in.
  dejavu_fonts,
  # Branding: this is a NixOS port, so the menu button wears the snowflake.
  nixos-icons,
  # omarchy-update drives the rebuild through nh. Unlike `nix` and
  # `nixos-rebuild`, which every NixOS machine already has on PATH, nh is not
  # guaranteed to be installed, so it has to be carried here.
  nh,
  # The stock themes' stills, a hard dependency of Arch's omarchy package too.
  omarchy-themes-backgrounds,
  callPackage,
  symlinkJoin,
}:
let
  modelIconInstall = writeText "2085-model-icons-install.sh" ''
    root=$out/share/omarchy
    helper=$root/bin/omarchy-models-launchers
    if [[ -e $helper || -L $helper ]]; then
      direct=$(grep -Fxc '    draw_icon "$vendor" "$ICONS/$icon.svg" || icon="omarchy-agent"' "$helper" || :)
      fallback=$(grep -Fxc '    if draw_icon "$vendor" "$FALLBACK_ICONS/$icon.svg"; then' "$helper" || :)
      case "$direct:$fallback" in
        1:0) icon_patch=${./2085-model-icons-direct.patch} ;;
        0:1) icon_patch=${./2085-model-icons-fallback.patch} ;;
        *) echo "omarchy-models-launchers: unknown or ambiguous icon write sites" >&2; exit 1 ;;
      esac
      patch -d "$root" -p1 --forward --fuzz=0 < "$icon_patch"
      install -m644 ${./user-migrations/legacy-model-icons.sha256} "$root/lib/legacy-model-icons.sha256"
      substitute ${./model-icon-guards.sh} "$root/lib/model-icon-guards.sh" \
        --replace-fail '@python@' '${python3}/bin/python3' \
        --replace-fail '@lib@' "$root/lib"
      substituteInPlace "$helper" --replace-fail '@omarchy@' "$root"
    fi
  '';
  isQuattro = import ./is-quattro.nix lib;
  isEdge = isQuattro version;
  # The agent desktop tool's interpreter: PyGObject, with the AT-SPI typelib and the DBus one it needs (#2295).
  agentComputerPython = writeShellScript "omarchy-agent-computer-python" ''
    export GI_TYPELIB_PATH=${at-spi2-core}/lib/girepository-1.0:${gobject-introspection}/lib/girepository-1.0''${GI_TYPELIB_PATH:+:$GI_TYPELIB_PATH}
    exec ${python3.withPackages (p: [ p.pygobject3 ])}/bin/python3 "$@"
  '';
  # Appended to an existing line, so a pin without the tool builds the same derivation.
  agentComputerInstall = lib.optionalString (builtins.pathExists "${src}/default/computer/omarchy_computer/keyboard.py") "\n. ${
    writeText "agent-computer.sh" (
      builtins.replaceStrings
        [ "@python@" "@atspi@" "@xkbcommon@" "@tzdata@" ]
        [ "${agentComputerPython}" "${at-spi2-core}" "${libxkbcommon}" "${tzdata}" ]
        (builtins.readFile ./agent-computer.sh)
    )
  }";
  launcherAliases = writeText "omarchy-launcher-aliases.sh" (
    builtins.replaceStrings
      [
        "@cmp@"
        "@sha256sum@"
      ]
      [
        "${diffutils}/bin/cmp"
        "${coreutils}/bin/sha256sum"
      ]
      (builtins.readFile ./2096-launcher-aliases.sh)
  );
  # Quattro 5f40bae rewrote exit_session around a cover; 745271c, the rc1 tag, did not (#1985).
  hasExitCover = lib.hasInfix "cover_shown" (builtins.readFile "${src}/bin/omarchy-system");
  # Derived from the pinned source, so one line holds under both Omarchy pins
  # (v4.5.0 ships Evince and no qtengine). `src` is a flake input path: no IFD.
  basePackages = builtins.filter (l: l != "" && !(lib.hasPrefix "#" l)) (
    map lib.trim (lib.splitString "\n" (builtins.readFile "${src}/install/omarchy-base.packages"))
  );
  hasPapers = builtins.elem "papers" basePackages;
  hasFiles = builtins.elem "folio" basePackages;
  hasOmaview = builtins.elem "omaview" basePackages;
  hasPhone = builtins.pathExists "${src}/default/phone/omarchy_phone/device.py";
  hasPlain = builtins.elem "plain" basePackages;
  hasScreensaverPackage = builtins.elem "omarchy-screensaver" basePackages;
  preinstallsMoonlight = lib.hasInfix "moonlight-qt" (
    builtins.readFile "${src}/bin/omarchy-install-preinstalls"
  );
  hasQtengine = builtins.pathExists "${src}/config/qtengine";
  hasAccountDispatch = lib.hasInfix "_omarchy_transform_mise_init()" (
    builtins.readFile "${src}/default/bash/init"
  );
  # Quattro 15a2294 dropped the menu's Alt reset that rc3 and 885482a still have (#1985).
  hasMenuAltReset = lib.hasInfix "  function openExistingMenu(initialMenu) {\n    altHeld = false\n    requestSerial += 1" (
    builtins.readFile "${src}/shell/plugins/menu/Menu.qml"
  );
  # rc3 moved the account dispatchers to ~/.local/state; edge's 885482a still has ~/.local/share (#2070).
  hasStateDispatch =
    builtins.pathExists "${src}/bin/omarchy-agent-account-dispatch"
    && lib.hasInfix "local/state/omarchy/agent-accounts" (
      builtins.readFile "${src}/bin/omarchy-agent-account-dispatch"
    );
  # rc3's activate() resets raiseUntil first, which moves 903's context (#2070).
  # Claude sign-in seeds a browser extension through a root installer (#2070).
  hasChromiumClaude =
    builtins.pathExists "${src}/bin/omarchy-agent-account-add"
    && lib.hasInfix "interruptible omarchy-install-chromium-claude" (
      builtins.readFile "${src}/bin/omarchy-agent-account-add"
    );
  hasRaiseReset = lib.hasInfix "A newer choice outranks the answer still owed" (
    builtins.readFile "${src}/shell/plugins/notifications/Service.qml"
  );
  # f327c2d closes a card marked `resident` with its sender (#2432).
  closesResident = lib.hasInfix "hints.resident === true) service.closeToast" (
    builtins.readFile "${src}/shell/plugins/notifications/Service.qml"
  );
  hasRescanQueue = lib.hasInfix "property bool rescanQueued: false" (
    builtins.readFile "${src}/shell/services/PluginRegistry.qml"
  );
  # 39d35ba moved the inline Bash plugin scan into this Perl executable.
  hasPluginScanner = builtins.pathExists "${src}/shell/services/scan-plugins";
  hasSplashGreeter = builtins.pathExists "${src}/default/splash/ui/greeter.qml";
  hasBrowserPrewarm = builtins.pathExists "${src}/default/systemd/user/omarchy-browser-prewarm.service";
  hasClaudeExtensionGrant = builtins.pathExists "${src}/etc/sudoers.d/omarchy-chromium-claude";
  hasOnePasswordBrowserRestart = lib.hasInfix "elif gum confirm \"Restart your browser now" (
    builtins.readFile "${src}/bin/omarchy-install-service-1password"
  );
  # omarchy-cursors draws SVG cursors with cairo and librsvg (#2281).
  cursorPython = writeShellScript "omarchy-cursors-python" ''
    export GI_TYPELIB_PATH=${
      lib.makeSearchPathOutput "lib" "lib/girepository-1.0" [
        librsvg
        gdk-pixbuf
        cairo
        glib
        gobject-introspection
      ]
    }
    exec ${
      python3.withPackages (p: [
        p.pygobject3
        p.pycairo
      ])
    }/bin/python3 "$@"
  '';
  # f327c2d moved the theme commands into one Go program (#2432).
  hasThemeCore = builtins.pathExists "${src}/cmd/omarchy-theme/go.mod";
  hasAgentsCore = builtins.pathExists "${src}/cmd/omarchy-agents/go.mod";
  hasComputerCore = builtins.pathExists "${src}/cmd/omarchy-computer/go.mod";
  # 237a63e installs through omarchy-install-progress and a root omarchy-apply-app-setup (#2281).
  hasInstallProgress = builtins.pathExists "${src}/bin/omarchy-install-progress";
  hasAppSetup = builtins.pathExists "${src}/bin/omarchy-apply-app-setup";
  hasScreensaverPicker = builtins.pathExists "${src}/bin/omarchy-screensaver-run";
  hasRegionSwitch = builtins.pathExists "${src}/bin/omarchy-region-set";
  # Quattro 3592a45 quoted the glob on a line the patch has as context (#2281).
  hasQuotedStateClear =
    hasExitCover
    && lib.hasInfix "omarchy-state clear \"re*-required\"" (
      builtins.readFile "${src}/bin/omarchy-system"
    );
  hasVoice = builtins.pathExists "${src}/default/voice/omarchy_voice/audio.py";
  hasSddm = builtins.pathExists "${src}/default/sddm/omarchy";
  hasSddmRecover = builtins.pathExists "${src}/bin/omarchy-system-sddm-recover";
  # Upstream's own session replaced uwsm (#2258); its launcher replaced uwsm-app.
  nativeSession = builtins.pathExists "${src}/bin/omarchy-system-session";
  appLauncher = if nativeSession then "omarchy-launch-app" else "uwsm-app";

  greeterFallbackSrc = fetchFromGitHub {
    owner = "omacom";
    repo = "omarchy";
    rev = "d0190471dc347c3ff84a16155d310e857f82296a";
    hash = "sha256-yshXYfFwmWmRvRQBqIlpiTSoAd8PYF7u1W2pmQTTRpY=";
  };

  sddmFallbackSrc = fetchFromGitHub {
    owner = "basecamp";
    repo = "omarchy";
    rev = "745271ccd293fc2e7a233b269004a9926a5c6cb4";
    hash = "sha256-0tGp3frcYptp7b40nb8UO+mcol3JZTm1UZYUUxC8jio=";
  };

  greeterSrc = if hasSplashGreeter then src else greeterFallbackSrc;
  sddmSrc = if hasSddm then src else sddmFallbackSrc;
  sddmRecoverSrc = if hasSddmRecover then src else sddmFallbackSrc;

  greetdLauncher = builtins.toFile "nixarchy-greetd.sh" ''
    #!@bash@/bin/bash
    set -euo pipefail

    if [ "$#" -ne 5 ]; then
      echo "usage: nixarchy-greetd <user> <session> <palette-path> <xkb-layout> <xkb-variant>" >&2
      exit 2
    fi

    user=$1
    session=$2
    palette=$3
    layout=$4
    variant=$5

    if [ -z "$user" ]; then
      echo "nixarchy-greetd: login user must not be empty" >&2
      exit 2
    fi

    case "$session" in
      /*) ;;
      *)
        echo "nixarchy-greetd: session launcher must be an absolute path: $session" >&2
        exit 2
        ;;
    esac

    : "''${XDG_RUNTIME_DIR:?XDG_RUNTIME_DIR must be set}"

    export OMARCHY_GREETER_USER=$user
    export OMARCHY_GREETER_SESSION=$session
    export OMARCHY_GREETER_COLORS=$palette
    export OMARCHY_SPLASH_XKBLAYOUT=''${layout:-us}
    export OMARCHY_SPLASH_XKBVARIANT=$variant

    export XDG_CACHE_HOME="$XDG_RUNTIME_DIR/cache"
    export XDG_CONFIG_HOME="$XDG_RUNTIME_DIR/config"
    export XDG_STATE_HOME="$XDG_RUNTIME_DIR/state"
    export XDG_DATA_HOME="$XDG_RUNTIME_DIR/data"
    mkdir -p "$XDG_CACHE_HOME" "$XDG_CONFIG_HOME" "$XDG_STATE_HOME" "$XDG_DATA_HOME"

    export PATH="@hyprland@/bin:@quickshell@/bin:@coreutils@/bin''${PATH:+:$PATH}"

    exec @hyprland@/bin/Hyprland --config "@greeterLua@"
  '';

  osakaJadeTheme = fetchFromGitHub {
    owner = "omacom";
    repo = "omarchy-osaka-jade-theme";
    rev = "bc18781cdd0102f86cbc3e82c6bd6d420c8025b9";
    hash = "sha256-4BGYncJ7a0/qHNTAs91x3C9ciEx+9/tioGMg5fR+siQ=";
  };

  # Why: docs/internals/pkgs/patching.md#chromium-reads-its-flags-through-our-launcher-1491
  chromium-flags = symlinkJoin {
    name = "chromium-flags-${chromium.version}";
    paths = [ chromium ];
    postBuild = ''
      rm -f "$out/bin/chromium" "$out/bin/chromium-browser"
      substitute ${./chromium-flags.sh} chromium-flags.sh --replace-fail @chromium@ ${chromium}/bin/chromium
      install -m 755 chromium-flags.sh "$out/bin/chromium"
      install -m 755 chromium-flags.sh "$out/bin/chromium-browser"
    '';
  };

  # Everything the 438 scripts in bin/ invoke. Kept explicit rather than
  # pulled from a generated file: a missing entry should be a readable diff,
  # not a silent PATH lookup that only fails on someone else's machine.
  # One line of the Default Agent menu, kept out of the build phase because it
  # is JSON containing shell and every layer between here and the file wants to
  # escape something different. Written once, plainly, here.
  # The "Ask" group under Trigger: one row per thing people actually ask their
  # machine for, each routed to the skill that answers it.
  #
  # The prompts are NOT here -- they live in nix-bin/nixarchy-ask, where they can
  # be read, reviewed and fixed as text rather than as JSON-inside-shell. That
  # also keeps the escaping to one level, which the Antigravity row above is a
  # standing argument for.
  #
  # `when` hides the whole group until a default agent is chosen: a menu of
  # things that cannot work is worse than no menu.
  askMenuRows = builtins.toFile "ask-menu-rows.jsonc" ''
    "trigger.ask": {"icon":"󰚩","label":"Ask","aliases":["ai","agent","help","fix"],"when":"[[ -n \"$(omarchy-default-agent)\" ]]"},
    "trigger.ask.logs": {"icon":"󰌪","label":"What's wrong?","aliases":["error","errors","broken","crash","logs","journal","failed","why"],"action":"omarchy-launch-floating-terminal-with-presentation nixarchy-ask logs"},
    "trigger.ask.optimize": {"icon":"󰓅","label":"Make it faster","aliases":["slow","lag","laggy","faster","speed","performance","why"],"action":"omarchy-launch-floating-terminal-with-presentation nixarchy-ask optimize"},
    "trigger.ask.security": {"icon":"󰒃","label":"Am I exposed?","aliases":["security","hacked","ports","exposed","firewall","open"],"action":"omarchy-launch-floating-terminal-with-presentation nixarchy-ask security"},
    "trigger.ask.disk": {"icon":"󰋊","label":"Disk is full","aliases":["disk","space","full","storage","free","garbage"],"action":"omarchy-launch-floating-terminal-with-presentation nixarchy-ask disk"},
    "trigger.ask.gpu": {"icon":"󰢮","label":"GPU not working","aliases":["gpu","graphics","nvidia","amd","driver","display","why"],"action":"omarchy-launch-floating-terminal-with-presentation nixarchy-ask gpu"},
    "trigger.ask.update": {"icon":"󰚰","label":"What changed?","aliases":["update","updated","changed","upgrade","generation"],"action":"omarchy-launch-floating-terminal-with-presentation nixarchy-ask update"},
    "trigger.ask.backup": {"icon":"󰊢","label":"Back up my config","aliases":["back up","save","copy"],"action":"omarchy-launch-floating-terminal-with-presentation nixarchy-ask backup"},
    "trigger.ask.install": {"icon":"󰐗","label":"Install something","aliases":["install","add","package","software","app"],"action":"omarchy-launch-floating-terminal-with-presentation nixarchy-ask install"},
    "trigger.ask.anything": {"icon":"󰭹","label":"Ask anything","aliases":["ask","question","chat","anything","ai"],"action":"omarchy-launch-floating-terminal-with-presentation nixarchy-ask anything"},
    "setup.local-ai": {"icon":"󰭹","label":"Local AI","aliases":["ollama","local model"],"action":"omarchy-launch-floating-terminal-with-presentation nixarchy-local-ai"},
  '';

  # Remote desktop is gliff (#1462; hypr-rdp and nixarchy-remote are gone).
  # The gliff row is gated on gliff, and opens gliff's own window (its own
  # address bar) rather than a wizard.
  #
  # The glyphs are copied from setup.network and setup.monitors rather than
  # chosen: they are proven to render with the shipped font. A Private Use
  # Area codepoint the font lacks is a literal empty box in the menu, which
  # is how the branding one was found (U+E900, tofu in the bar).
  remoteMenuRows = builtins.toFile "remote-menu-rows.jsonc" ''
    "setup.remote": {"icon":"󰛳","label":"Remote desktop","aliases":["remote","screen share"]},
    "setup.remote.gliff": {"icon":"󰐲","label":"Connect with gliff","aliases":["gliff","remote","connect","omarchy","hyprland"],"when":"command -v gliff >/dev/null","action":"${appLauncher} -- gliff"},
    "setup.remote.gliff-manager": {"icon":"󰛳","label":"Manage gliff machines","aliases":["gliff","machines","remote","manager"],"when":"nixarchy-plugin --enabled nixarchy.gliff-manager","action":"nixarchy-plugin nixarchy.gliff-manager"},
  '';

  runtimeDeps = [
    bash
  ]
  # default/hypr/autostart.lua starts `herdr server` at every login, for every
  # user, so it ships here rather than only with the per-user plugin (#1956).
  ++ lib.optional (herdr != null) herdr
  ++ [
    coreutils
    util-linux
    # omarchy-install-font asks it whether a family is installed before
    # deciding between switching to it and explaining how to add it
    fontconfig
    findutils
    gnused
    gnugrep
    gawk
    jq
    gum
    curl
    socat
    systemd
    glib
    dbus
    xdg-utils
    libnotify
    # omarchy-tray-context-menu places an XWayland tray menu by xrandr's geometry
    xrandr
    hyprland
    hyprpicker
    hyprsunset
    hyprlock
    quickshell
    wl-clipboard
    wtype
    grim
    slurp
    imagemagick
    ffmpeg
    librsvg # rsvg-convert, which omarchy-icons-preview needs for a set without a prebuilt preview
    gpu-screen-recorder
    mpv
    yt-dlp
    tesseract
    zbar
    qrencode
    # `lspci`. Eight omarchy-hw-* guards ask it what hardware is present, and a
    # missing command is indistinguishable from absent hardware to every one of
    # them: on a live hybrid-GPU laptop omarchy-hw-hybrid-gpu counted zero GPUs
    # and the menu simply had no GPU row. It belongs here rather than in the
    # module's systemPackages, because it is this package's own scripts that
    # call it -- nothing a user types needs lspci on PATH.
    pciutils
    brightnessctl
    ddcutil
    pulseaudio
    wireplumber
    playerctl
    # pgrep: omarchy-hyprland-session-lock-stranded asks whether another locker runs
    procps
    bluez
    bluez-tools
    networkmanager
    fastfetch
    nh
    # omarchy-update refuses a checkout on a branch nobody chose (#1037)
    (callPackage ../branch-guard.nix { })
    btop
    ripgrep
    fd
    # rc3 replaced the Disk Usage TUI (dua) with disktree: migrations/1791345484.sh.
    disktree
    bat
    fzf
    tmux
    inotify-tools
    python3

    # Application tier. Omitted from the first cut of this list, which is why
    # every terminal launch failed with `Command not found: xdg-terminal-exec`
    # while the bar itself rendered fine -- the utility tier was complete and
    # the application tier was entirely absent.
    #
    # foot is the only terminal in upstream's base.packages, so it is the one
    # xdg-terminal-exec resolves to by default. alacritty, ghostty and kitty
    # are supported by upstream's theming but not installed by it; add them
    # through environment.systemPackages if you want one of those instead.
    xdg-terminal-exec
  ]
  ++ lib.optional (!nativeSession) uwsm
  ++ [
    foot
    chromium-flags
    (if hasFiles then folio else nautilus)
    neovim
    lazygit
    lazydocker
    eza
    zoxide
    starship

    # Cross-checked against upstream's own install/omarchy-base.packages
    # rather than against another hand-grep of the bins. That manifest is what
    # Omarchy declares it needs; curating the list by eye is what produced one
    # missing command per boot.
    gtk3 # gtk-launch, used by every omarchy-install-* to start the app
    # autostart.lua execs this on every login.
    udiskie
    git # theme install, update checks
    desktop-file-utils # update-desktop-database, which user migrations run (#1793)
    less
    man-db
    unzip
    pamixer # audio bins
    alsa-utils # amixer/alsamixer
    (if hasOmaview then omaview else imv) # image viewer the menus open
    (if hasPapers then papers else evince) # PDF viewer
    # See pkgs/omarchy/pacman-shim.sh: turns `pacman: command not found` into
    # a pointer at the Nix equivalent, for the ~15 upstream bins that still
    # call it. nixpkgs does carry a `pacman`, so a user who installs that one
    # gets a systemPackages collision -- which is the correct loud failure.
    (runCommand "pacman-shim" { } ''
      install -Dm755 ${./pacman-shim.sh} $out/bin/pacman
    '')

    # nixpkgs names the binary localsend_app; omarchy-menu-share and the
    # Nautilus extension both look for `localsend`. Without the alias, Share ->
    # Receive reports: Command not found: "localsend"
    (runCommand "localsend-alias" { } ''
      mkdir -p $out/bin
      ln -s ${localsend}/bin/localsend_app $out/bin/localsend
    '')
    tldr
    inxi # omarchy-debug
    ffmpegthumbnailer # nautilus thumbnails
    vips # omarchy-menu-images, the wallpaper picker, shells out to `vips`

    # Found by auditing the running VM's PATH against what the scripts call,
    # rather than by reading base.packages again.
    file # omarchy-webapp-install: "file: command not found"
    libxkbcommon # xkbcli, for the keyboard-layout widget
    xdg-user-dirs # xdg-user-dirs-update
    satty # screenshot annotation
    omasnap # quattro's screenshot, edit and OCR tool, exec'd by name

    # #204: three user-facing paths -- the screenshot notification's Edit,
    # imv's Ctrl+E, and opening an image from clipboard history -- reached for
    # `tensaku-edit`, Omarchy's own editor, which is an Arch package and is not
    # in nixpkgs. All three silently did nothing while satty, right above, was
    # installed on every machine and named by nothing.
    #
    # A wrapper rather than pointing the three call sites straight at satty,
    # because satty takes the image as `--filename FILE`, not as a positional:
    # `satty /tmp/shot.png` exits with "the following required arguments were
    # not provided", which is the same silence again. And the screenshot path
    # cannot carry the flag itself -- upstream passes the editor to
    # omarchy-notification-send as `--exec "$SCREENSHOT_EDITOR" "$FILEPATH"`,
    # and that script rejects a multi-word command ("--exec takes the command
    # as separate words, not one quoted string"), so OMARCHY_SCREENSHOT_EDITOR
    # has to be a single program that takes a bare path.
    #
    # Named satty-edit rather than tensaku-edit: shadowing upstream's name
    # would need no patches at all, but it would also make packaging the real
    # tensaku later a collision instead of a choice.
    (writeShellScriptBin "satty-edit" ''
      exec ${satty}/bin/satty --filename "$@"
    '')
    wl-screenrec # screen recording

    # The screensaver is ASCII art driven through text effects, and ttfx is
    # what drives it. Five scripts call it -- omarchy-screensaver,
    # omarchy-launch-screensaver, omarchy-system-lock, omarchy-provision-owner
    # and omarchy-debug-idle -- so it is not optional, it is what Super + Esc
    # and the idle screensaver are made of.
    #
    # It was packaged here first as an opt-in app, on the mistaken reading that
    # it was a standalone toy. It is a runtime dependency; the catalogue entry
    # went away with this change, because offering to install something that is
    # always present is exactly what the menu's dimming exists to prevent.
    ttfx
    # quattro's omarchy-launch-screensaver execs this native overlay (#1485).
    omarchy-screensaver
  ]
  ++ lib.optional hasPlain plain;
  # arch-name<TAB>kind<TAB>attr<TAB>note<TAB>binary, one per line. Apps come from
  # data/apps.nix so the two cannot drift; everything the menu does not select
  # -- fonts, the packages omarchy-install-dev-env adds behind a language --
  # comes from data/arch-extras.nix.
  #
  # The fifth column is the command the package provides when that differs from
  # its own name, and it is empty for almost every row. omarchy-pkg-add needs it
  # to answer "is this already installed"; see #41.
  archTable =
    let
      apps = import ../../data/apps.nix;
      extras = import ../../data/arch-extras.nix;
      appRows = lib.mapAttrsToList (name: app: "${app.arch}\tapp\t${name}\t\t") (
        lib.filterAttrs (_: a: a ? arch) apps
      );
      extraRows = lib.mapAttrsToList (
        arch: e: "${arch}\t${e.kind}\t${e.attr}\t${e.note or ""}\t${e.binary or ""}"
      ) extras;
    in
    writeText "nixarchy-arch-packages.tsv" (lib.concatStringsSep "\n" (appRows ++ extraRows) + "\n");
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "omarchy";
  inherit version src;

  strictDeps = true;

  # quattro-script-ports.sh reads these; as attributes they cost the install phase nothing (#2234, #2235).
  screensaverPattern = "^[/]${
    lib.replaceStrings [ "." ] [ "[.]" ] (
      lib.removePrefix "/" "${omarchy-screensaver}/lib/omarchy-screensaver/omarchy-screensaver"
    )
  }( |$)";
  timezoneGuidance = ./1304-guidance-timezone.sh;
  idleHelperPython = "${python3.withPackages (p: [ p.pygobject3 ])}/bin/python3";
  # picker-install-ports.sh reads these, for the same reason (#2281).
  inherit cursorPython;
  studioNode = "${nodejs}/bin/node";
  nativeScreensaver = "${omarchy-screensaver}/lib/omarchy-screensaver/omarchy-screensaver";
  shaderCompiler = "${qt6.qtshadertools}/bin/qsb";
  adwaitaCursors = "${adwaita-icon-theme}/share/icons/Adwaita/cursors";
  installProgress = ./install-progress.sh;
  appSetup = ./apply-app-setup.sh;
  inherit launcherAliases;
  # Why: docs/internals/pkgs/patching.md#the-stock-themes-stills-are-their-own-package
  packagedThemes = "${omarchy-themes-backgrounds}/share/omarchy/themes";
  browserWritable = ./browser-theme-writable.sh;
  ${if hasThemeCore then "themeCore" else null} = callPackage ./theme-core.nix {
    inherit src version;
  };
  ${if hasAgentsCore then "agentsCore" else null} = callPackage ./agents-core.nix {
    inherit src version;
  };
  ${if hasComputerCore then "computerCore" else null} = callPackage ./computer-core.nix {
    inherit src version;
  };

  # Not for linking -- this is what patchShebangs resolves against. With
  # strictDeps set it looks interpreters up in $HOST_PATH, which contains only
  # buildInputs; without bash here it finds nothing to rewrite `#!/bin/bash`
  # to and silently leaves all 425 scripts pointing at a path that does not
  # exist on NixOS. The build still succeeds, which is why CI asserts on it.
  buildInputs = [
    bash
    python3
  ]
  ++ lib.optional hasPluginScanner perl;

  # Build-time only, and separate from buildInputs above: strictDeps keeps the
  # two apart, and these are for generating the greeter wordmark, not for
  # patchShebangs to resolve against.
  nativeBuildInputs = [
    python3
    imagemagick
    # The boot splash animation is rendered here, not at boot: Plymouth has no
    # terminal for ttfx to draw in. ttfx is already a runtime dependency below
    # -- this is the same package, asked for at build time as well.
    ttfx
    # And the font those frames are set in. It is the one font already
    # guaranteed to be in the initrd (boot.plymouth.font defaults to it), but
    # that is a runtime fact about NixOS, not a build input, so it has to be
    # named here too. Nothing else in this build renders text.
    dejavu_fonts
  ];

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
                    runHook preInstall

                    # Why: docs/internals/pkgs/lessons.md#keep-the-vendored-omarchy-tree-together
                    mkdir -p $out/share/omarchy
                    cp -r . $out/share/omarchy/
                    rm -rf $out/share/omarchy/{.git,.github,docs,manual,test,plans,agents}
                    ${lib.optionalString isEdge ". ${./quattro-boot-refuse.sh}"}
                    # Shared ownership guard for scripts that edit user files (#1304).
                    install -Dm644 ${./nixarchy-store-owned.sh} $out/share/omarchy/lib/nixarchy-store-owned.sh
                    install -Dm644 ${./user-migrations/1787481313.sh} $out/share/omarchy/lib/nixarchy-retro-82.sh
                    . ${modelIconInstall}

                    # Why: docs/internals/pkgs/patching.md#osaka-jade-is-bundled-again-1698
                    theme_dir=$out/share/omarchy/themes/osaka-jade
                    if [ -e "$theme_dir" ] || [ -L "$theme_dir" ]; then
                      echo "upstream ships osaka-jade again; drop the #1698 carry" >&2
                      exit 1
                    fi
                    mkdir -p "$theme_dir"
                    cp -r --no-preserve=mode ${osakaJadeTheme}/. "$theme_dir/"
                    find "$theme_dir" -type l -delete
                    find "$theme_dir" \( -name '*.lua' -o -name alacritty.toml -o -name foot.ini -o -name ghostty.conf -o -name kitty.conf -o -name vscode.json \) -delete

                    # CARRIED (#1192): the panel Loader's error handler called a function Qt 6's Loader lacks.
                    patch -d "$out/share/omarchy" -p1 --forward --fuzz=0 < ${./1192-panel-loader-errorstring.patch}

                    # Why: docs/internals/pkgs/patching.md#the-elsewhen-probe-guard-2312
                    substituteInPlace $out/share/omarchy/shell/plugins/panels/elsewhen/Panel.qml \
                      --replace-fail '          if (!root.probeQueued) return' '          if (!root || !root.probeQueued) return'

                    # Why: docs/internals/pkgs/patching.md#the-keybindings-menu-drops-undescribed-submap-binds
                    substituteInPlace $out/share/omarchy/bin/omarchy-menu-keybindings \
                      --replace-fail '      if (!seen) return' '      if (!seen) return
      if (f["submap"] != "" && f["description"] == "") { seen = 0; return }'
                    # The tag pin says v19, quattro v22 or v23: one must match.
                    for v in 19 20 21 22 23; do
                      substituteInPlace $out/share/omarchy/bin/omarchy-menu-keybindings --replace-quiet "printf 'v$v\\n'" "printf 'v$v-submaps\\n'"
                    done
                    grep -q "printf 'v[0-9]*-submaps" $out/share/omarchy/bin/omarchy-menu-keybindings \
                      || { echo "omarchy-menu-keybindings: cache tag moved; update the -submaps tag" >&2; exit 1; }
                    # Summoned from a key bind, the menu reaches the screen after omarchy-shell's
                    # 2 s IPC timeout; the script then exits and the menu it opened does nothing.
                    # The script waits for the selection anyway, so a longer timeout costs nothing.
                    substituteInPlace $out/share/omarchy/bin/omarchy-menu-select \
                      --replace-fail 'omarchy-shell shell summon omarchy.menu' 'OMARCHY_SHELL_IPC_TIMEOUT="''${OMARCHY_SHELL_IPC_TIMEOUT:-10s}" omarchy-shell shell summon omarchy.menu'

                    # Quattro also discovers helpers through the system profile.
                    if grep -qF 'OMARCHY_SYSTEM_BIN_DIR=' "$out/share/omarchy/bin/omarchy"; then
                      substituteInPlace "$out/share/omarchy/bin/omarchy" \
                        --replace-fail 'OMARCHY_SYSTEM_BIN_DIR-/usr/bin' 'OMARCHY_SYSTEM_BIN_DIR-/run/current-system/sw/bin' \
                        --replace-fail 'OMARCHY_PACKAGED_BIN_DIR:-/usr/share/omarchy/bin' "OMARCHY_PACKAGED_BIN_DIR:-$out/share/omarchy/bin"
                    fi

                    . ${if hasThemeCore then ./theme-core-ports.sh else ./theme-shell-ports.sh}
    # Keep this line's indent: Nix strips the least-indented line's from every quoted text below.

                    # bin/ is a symlink farm, NOT wrapProgram'd. `bin/omarchy` discovers its
                    # subcommands by grepping the first 80 lines of each sibling for
                    # `# omarchy:summary=` metadata; a generated wrapper script has no such
                    # comment, so wrapping every bin makes the CLI report zero commands.
                    # Runtime deps reach the scripts through the NixOS module's systemPackages
                    # instead -- see passthru.runtimeDeps.
                    mkdir -p $out/bin
                    for script in $out/share/omarchy/bin/*; do
                      ln -s "$script" "$out/bin/$(basename "$script")"
                    done

                    # Upstream installs its bundled icon font to /usr/share/fonts/omarchy.
                    # Nothing on NixOS scans $OMARCHY_PATH for fonts, so without this the
                    # menu button renders U+E900 as tofu -- a literal empty box in the bar.
                    # See default/fonts/omarchy/README.md for the private-use glyph map.
                    install -Dm644 default/fonts/omarchy/omarchy.ttf \
                      $out/share/fonts/truetype/omarchy.ttf

                    # CARRIED (#1368): an AppImage here runs through appimage-run (binfmt), which
                    # passes --appimage-extract to the app instead of extracting. Quattro only.
                    if [ -e $out/share/omarchy/bin/omarchy-install-t3code-app ]; then
                      substituteInPlace $out/share/omarchy/bin/omarchy-install-t3code-app \
                        --replace-fail '  "$download" --appimage-extract t3code.desktop >/dev/null' \
                                       '  { command -v appimage-run >/dev/null || { echo "Installing T3 Code needs AppImage support: programs.appimage.enable = true;" >&2; exit 1; }; } && appimage-run -x squashfs-root "$download" >/dev/null' \
                        --replace-fail "  \"\$download\" --appimage-extract 'usr/share/icons/hicolor/*/apps/t3code.png' >/dev/null" ""
                    fi

                    # Look page takes Node and Playwright from mise on first use; no mise
                    # here, so both come from nixpkgs (#1886). Quattro only.
                    if [ -e $out/share/omarchy/bin/omarchy-agent-look-page ]; then
                      if grep -q 'mise where playwright' $out/share/omarchy/bin/omarchy-agent-look-page; then
                        substituteInPlace $out/share/omarchy/bin/omarchy-agent-look-page \
                          --replace-fail "$(cat ${./look-page-playwright.upstream.sh})" 'playwright=${playwright-driver}' \
                          --replace-fail '"$playwright/node_modules/playwright"' '"$playwright"' \
                          --replace-fail 'mise exec node -- node -' '${nodejs}/bin/node -'
                      else
                        substituteInPlace $out/share/omarchy/bin/omarchy-agent-look-page \
                          --replace-fail '/usr/bin/node -' '${nodejs}/bin/node -'
                      fi
                    fi

                    # #1370: match nixpkgs' wrapped kitty and ghostty process names.
                    . ${./restart-terminal.sh}

                    # Cursor resolves through PATH, because /usr/bin is not where anything
                    # lives here.
                    #
                    # Upstream's last set_theme line names `/usr/bin/cursor` literally, and
                    # nixpkgs' code-cursor ships bin/cursor. The guard is
                    # `omarchy-cmd-present "$editor_cmd" || return 0`, and omarchy-cmd-present
                    # is `command -v` -- which fails on an absolute path that does not exist
                    # and returns 0. So Cursor was skipped SILENTLY: no error, no warning,
                    # and the Install menu offers it (data/apps.nix, install.editor.cursor).
                    # Every other editor changed colour and that one did not. (#653)
                    #
                    # The three above it already resolve through PATH and are untouched.
                    substituteInPlace $out/share/omarchy/bin/omarchy-theme-set-vscode \
                      --replace-fail 'set_theme "/usr/bin/cursor"' 'set_theme "cursor"'

                    # The banner every omarchy-launch-floating-terminal-with-presentation
                    # prints. It says NIXARCHY so it is obvious which of the two is running --
                    # the letters ARCHY are sliced from upstream's own logo.txt rather than
                    # redrawn, so only NIX is new.
                    install -Dm444 ${./branding/logo.txt} $out/share/omarchy/logo.txt
                    python3 ${./check-logo.py} ${./branding/logo.txt} ${src}/logo.txt

                    # No wallpaper decode cap here: quattro decodes each background at
                    # screen size (Background.qml decodeSize), which stays under the
                    # 4096px GL_MAX_TEXTURE_SIZE that turned 7680px wallpapers black.

                    # A new wallpaper's temporary copy that cannot be read, say because theme-set
                    # already deleted it, left the old one up for good; show the real file (#2303).
                    substituteInPlace $out/share/omarchy/shell/plugins/background/Background.qml \
                      --replace-fail 'function maybeStartReveal() {' "$(cat ${./2303-lost-wallpaper-copy.qml})"

                    # Same store-mode problem as omarchy-theme-set, in a different script.
                    # omarchy-plugin-clone copies a first-party plugin out of $OMARCHY_PATH
                    # with `cp -aL`, and -a preserves mode -- so its staging directory lands
                    # read-only and it cannot clean up after itself:
                    #
                    #   rm: cannot remove '.../plugins/.clone.XXXXXX/manifest.json':
                    #   Permission denied
                    #
                    # The clone never completes and nothing appears in the plugin list.
                    # A sed that stops matching changes nothing and says nothing: guard both ends.
                    clone=$out/share/omarchy/bin/omarchy-plugin-clone
                    grep -q 'cp -aL ' "$clone" || {
                      echo "omarchy-plugin-clone no longer copies with cp -aL; the mode patch has nothing to fix" >&2
                      exit 1
                    }
                    sed -i 's/cp -aL /cp -aL --no-preserve=mode /g' "$clone"
                    clone_rest=$(grep -v -- '--no-preserve=mode' "$clone" || true)
                    [[ $clone_rest != *'cp -aL '* ]] || {
                      echo "omarchy-plugin-clone still has a cp -aL without --no-preserve=mode" >&2
                      exit 1
                    }

                    # Why: docs/internals/pkgs/patching.md#every-web-app-failed-with
                    ${lib.optionalString (!isEdge) ''
                      substituteInPlace $out/share/omarchy/bin/omarchy-launch-webapp \
                        --replace-fail \
                          'google-chrome* | brave* | microsoft-edge* | opera* | vivaldi* | helium*) ;;' \
                          'google-chrome* | brave* | microsoft-edge* | opera* | vivaldi* | helium* | chromium*) ;;'
                    ''}

                    # No $BROWSER edit: quattro's omarchy-cmd-default-browser runs
                    # xdg-settings under `env -u BROWSER` itself.

                    # Why: docs/internals/pkgs/patching.md#launch-browser-refuses-to-launch-itself-1342
                    # quattro moved the MOZ_LOG probe into the --private branch; anchor above it (#1398).
                    substituteInPlace $out/share/omarchy/bin/omarchy-launch-browser \
                      --replace-fail 'private_flag="--private"' "$(sed '$d' ${./1342-launch-browser-self-call.sh})"$'\n'"private_flag=\"--private\""

                    # RetroArch loads its cores from /usr/lib/libretro upstream. nixpkgs puts
                    # them inside the wrapper's own store path. The menu resolves that path
                    # now; the installer saves the stable system-profile path. Without either,
                    # RetroArch installs and then reports
                    #
                    #   No RetroArch cores found   /usr/lib/libretro
                    substituteInPlace $out/share/omarchy/bin/omarchy-games-retro-install \
                      --replace-fail '/usr/lib/libretro' '$(omarchy-retroarch-cores)'
                    substituteInPlace $out/share/omarchy/bin/omarchy-install-gaming-retroarch \
                      --replace-fail '/usr/lib/libretro' '/run/current-system/sw/lib/retroarch/cores'
                    substituteInPlace $out/share/omarchy/bin/omarchy-install-gaming-retroarch \
                      --replace-fail 'touch "$CFG"' \
                      'test -d /run/current-system/sw/lib/retroarch/cores || { echo "RetroArch resources are not in the system profile; enable it with nixarchy-app-enable retroarch and rebuild" >&2; exit 1; }; touch "$CFG"'

                    # `omarchy version` said "dev".
                    #
                    # Upstream reads the version from `pacman -Q omarchy`, and treats an
                    # OMARCHY_PATH that is not /usr/share/omarchy as a developer running from a
                    # git checkout -- printing "dev", or "dev (abc1234)" when it can read a
                    # commit. On nixarchy the path is always a store path and there is never a
                    # .git, so it took the developer branch every time and printed a bare
                    # "dev".
                    #
                    # That is not just cosmetic: etc/fastfetch/config.jsonc -- installed to
                    # /etc by modules/nixos.nix -- calls this for the OS line of the About
                    # screen, which reported the desktop as an unversioned dev checkout.
                    # omarchy-snapshot and omarchy-channel-current read it too.
                    substituteInPlace $out/share/omarchy/bin/omarchy-version \
                      --replace-fail 'hash=$(git -C "$omarchy_path" rev-parse --short HEAD 2>/dev/null || true)' \
                      'echo "${version}"; exit 0'

                    # The splash said "Omarchy", on a machine that is not Omarchy.
                    #
                    # etc/fastfetch/config.jsonc prints the OS line from a literal
                    # `echo "Omarchy $version"`, so the About screen on a nixarchy machine
                    # announced itself as the thing it is a port of. The version stays, and
                    # stays labelled as Omarchy's, because that is the honest reading: this
                    # is nixarchy, running Omarchy's tree at that version, and both halves
                    # are worth knowing when something upstream behaves oddly.
                    substituteInPlace $out/share/omarchy/etc/fastfetch/config.jsonc \
                      --replace-fail 'version=$(omarchy-version) && echo \"Omarchy $version\"' 'version=$(omarchy-version) && echo \"Nixarchy (Omarchy $version)\"'

                    # The Network Speed Test panel's client, packaged here rather than at /usr/lib (#1485).
                    substituteInPlace $out/share/omarchy/bin/omarchy-network-speedtest \
                      --replace-fail '/usr/lib/omarchy/speedtest' '${omarchy-speedtest}/bin/omarchy-speedtest'

                    ${lib.optionalString hasScreensaverPackage (
                      "# quattro's launcher execs the native screensaver from /usr/lib; it is packaged here (#1485).\n"
                      # The outer string strips 4 columns from source lines, not from this text.
                      + "                substituteInPlace $out/share/omarchy/bin/omarchy-launch-screensaver \\\n"
                      + (
                        if hasScreensaverPicker then
                          "                  --replace-fail 'native=/usr/lib/omarchy-screensaver/omarchy-screensaver' 'native=${omarchy-screensaver}/lib/omarchy-screensaver/omarchy-screensaver'"
                        else
                          "                  --replace-fail 'exec /usr/lib/omarchy-screensaver/omarchy-screensaver \"$@\"' 'exec ${omarchy-screensaver}/lib/omarchy-screensaver/omarchy-screensaver \"$@\"'"
                      )
                    )}
                    # The channel splice goes in front of the FIRST pacman grep, not before the final comparison.
                    # Why: docs/internals/pkgs/patching.md#version-channel-reads-nixos-version
                    substituteInPlace $out/share/omarchy/bin/omarchy-version-channel \
                      --replace-fail "# Arch Linux ARM's mirrors are the same hosts with an arm- prefix." 'version=$(nixos-version 2>/dev/null) || exit 1; version=$(printf "%s" "$version" | cut -d" " -f1); [ -n "$version" ] || exit 1; printf "%s\n" "$version"; exit 0; # Arch Linux ARM'"'"'s mirrors are the same hosts with an arm- prefix.'

                    # The channel switch is nixarchy-channel's, not pacman's.
                    #
                    # omarchy-channel-current and omarchy-channel-set decide and change the
                    # channel through pacman packages and mirrors, none of which exist here.
                    # The Omarchy axis (stable, edge, or your own checkout) lives in the
                    # machine's flake.nix, and `nixarchy-channel omarchy` reads and edits it,
                    # so both commands hand over to it. The shebang and the `# omarchy:` header
                    # lines are kept because the omarchy CLI reads them -- except
                    # requires-sudo, which nothing here needs. Written with printf: a heredoc
                    # in an indented string makes nixfmt reindent the whole file.
                    delegate() {
                      f=$out/share/omarchy/bin/$1
                      grep -q '^# omarchy:summary=' "$f" || {
                        echo "$1 has no omarchy:summary header; upstream reshaped it" >&2
                        exit 1
                      }
                      shebang=$(head -n 1 "$f")
                      header=$(grep '^# omarchy:' "$f" | grep -v 'requires-sudo' | sed 's/|rc|/|/' || true)
                      printf '%s\n\n%s\n\n%s\n' "$shebang" "$header" "$2" > "$f"
                    }
                    delegate omarchy-channel-current 'exec nixarchy-channel omarchy --current'
                    delegate omarchy-channel-set 'exec nixarchy-channel omarchy "$@"'

                    # Vulkan was never detected.
                    #
                    # Upstream looks in /usr/share/vulkan/icd.d, which does not exist on NixOS:
                    # the ICD manifests live under /run/opengl-driver, put there by
                    # hardware.graphics. So this answered "no Vulkan" on a machine with a dozen
                    # of them, and omarchy-voxtype-install -- the only caller -- took its
                    # no-Vulkan path on every machine.
                    substituteInPlace $out/share/omarchy/bin/omarchy-hw-vulkan \
                      --replace-fail '/usr/share/vulkan/icd.d' '/run/opengl-driver/share/vulkan/icd.d'

                    # Why: docs/internals/pkgs/patching.md#retroarchs-data-paths
                substituteInPlace $out/share/omarchy/bin/omarchy-install-gaming-retroarch \
                  --replace-fail '"/usr/share/libretro/info"' \
                  '"/run/current-system/sw/share/retroarch/cores"' \
                  --replace-fail '"/usr/share/libretro/shaders/shaders_slang"' \
                  '"/run/current-system/sw/share/libretro/shaders/shaders_slang"' \
                  --replace-fail '"/usr/share/libretro/autoconfig"' \
                  '"/run/current-system/sw/share/libretro/autoconfig"' \
                  --replace-fail '"/usr/share/libretro/overlays/keyboards"' \
                  '"$HOME/.local/share/retroarch/overlays/keyboards"' \
                  --replace-fail '"/usr/share/libretro/overlays"' \
                  '"$HOME/.local/share/retroarch/overlays"' \
                  --replace-fail '"/usr/share/libretro/database/rdb"' \
                  '"$HOME/.local/share/retroarch/database/rdb"' \
                  --replace-fail '"/usr/share/libretro/database/cht"' \
                  '"$HOME/.local/share/retroarch/database/cht"' \
                  --replace-fail '"/usr/share/libretro/database/cursors"' \
                  '"$HOME/.local/share/retroarch/database/cursors"'

                # One shader preset the loop above missed, named in full rather than under
                # the directory it lives in.
                substituteInPlace $out/share/omarchy/bin/omarchy-install-gaming-retroarch \
                  --replace-fail '/usr/share/libretro/shaders/shaders_slang/crt/crt-royale.slangp' \
                  '/run/current-system/sw/share/libretro/shaders/shaders_slang/crt/crt-royale.slangp'

                pairCommand=$out/share/omarchy/bin/omarchy-bluetooth-device
                pairLine=$(printf '    timeout 20s bluetoothctl pair "$address" >/dev/null 2>&1 || true\n    trust_device')
                # Why: spec/2026-09-30-1085-bluetooth-pairing.md#design
                pairBranch=$(cat ${./bluetooth-pair-branch.sh})
                substituteInPlace "$pairCommand" --replace-fail "$pairLine" "$pairBranch"

                # The speaker-tuning limiter was never found.
                #
                # omarchy-audio-tuning tests for the LSP limiter at a fixed path under
                # /usr/lib/lv2. NixOS keeps LV2 plugins in the store and points hosts at
                # them with LV2_PATH, so that test failed on every machine -- including
                # ones with the plugin installed -- and the tuning that protects laptop
                # speakers silently never applied.
                #
                # Searched rather than pinned, and lsp-plugins is deliberately NOT added as
                # a runtime dependency: its closure is over 500MB, which is a great deal to
                # put on every install for a feature that matters on some laptops. Anyone
                # who wants it installs it, and this then finds it.
                substituteInPlace $out/share/omarchy/bin/omarchy-audio-tuning \
                  --replace-fail 'ls /usr/lib/lv2/lsp-plugins.lv2/limiter_stereo.ttl >/dev/null 2>&1 || {' \
                  'lv2_found=""
                for lv2_dir in $(printf "%s" "$LV2_PATH" | tr ":" " ") \
                  /run/current-system/sw/lib/lv2 "$HOME/.nix-profile/lib/lv2"; do
                  if [ -e "$lv2_dir/lsp-plugins.lv2/limiter_stereo.ttl" ]; then
                    lv2_found=1
                    break
                  fi
                done
                [ -n "$lv2_found" ] || {' \
                  --replace-fail 'echo "lsp-plugins-lv2 is required for the tuning limiter." >&2' \
                  'echo "The tuning limiter needs the LSP LV2 plugins, which are not installed." >&2
                  echo "Add pkgs.lsp-plugins to environment.systemPackages and rebuild." >&2'

                # Why: docs/internals/pkgs/patching.md#speaker-tuning-execstart
                substituteInPlace $out/share/omarchy/default/systemd/user/omarchy-speaker-tuning.service \
                  --replace-fail 'ExecStart=/usr/bin/pipewire' \
                  'ExecStart=/run/current-system/sw/bin/pipewire'

                # Why: docs/internals/pkgs/patching.md#omarchy-apply-lock-resets-path-to-nothing
                substituteInPlace $out/share/omarchy/bin/omarchy-apply-lock \
                  --replace-fail \
                  'export PATH=/usr/share/omarchy/bin:/usr/local/bin:/usr/bin:/bin' \
                  'export PATH=/run/wrappers/bin:/run/current-system/sw/bin'

                # And its fingerprint probe, in the same file.
                #
                # `[[ -x /usr/bin/fprintd-list ]]` is false here whatever the
                # machine has, so the branch that writes the fingerprint PAM
                # stack never ran -- a laptop with a working reader got a lock
                # screen that only takes a password, silently. Pointed at the
                # system profile it now fires exactly when fprintd is actually
                # installed, which is what the guard was always asking.
                substituteInPlace $out/share/omarchy/bin/omarchy-apply-lock \
                  --replace-fail '/usr/bin/fprintd-list' \
                  '/run/current-system/sw/bin/fprintd-list'
                # quattro (#1285): the fprintd resume hook and stop timeout are
                # declared by modules/nixos.nix wherever fprintd is enabled, so
                # the runtime copies into /usr/lib and /etc/systemd are dropped.
                substituteInPlace $out/share/omarchy/bin/omarchy-apply-lock \
                  --replace-fail 'resume_hook_dst=/usr/lib/systemd/system-sleep/fprintd-resume' "" \
                  --replace-fail 'as_root install -Dm755 -o root -g root "$resume_hook_src" "$resume_hook_dst"' ":" \
                  --replace-fail 'as_root install -Dm644 -o root -g root "$stop_timeout_src" "$stop_timeout_dst"' ":" \
                  --replace-fail 'as_root rm -f /etc/pam.d/omarchy-lock-fingerprint "$resume_hook_dst"' \
                  'as_root rm -f /etc/pam.d/omarchy-lock-fingerprint'
                # NixOS owns the fingerprint lock stack; enrollment and upgrades must leave it alone.
                substituteInPlace $out/share/omarchy/bin/omarchy-apply-lock \
                  --replace-fail "as_root tee /etc/pam.d/omarchy-lock-fingerprint >/dev/null <<'EOF'" ": <<'EOF'" \
                  --replace-fail 'as_root rm -f /etc/pam.d/omarchy-lock-fingerprint' ':'


                substituteInPlace $out/share/omarchy/shell/plugins/bar/indicators/PasswordlessSudo.qml \
                  --replace-fail '  active: granted' '  visible: false; active: granted' \
                  --replace-fail '    if (!root.bar) return' '    return'
                . ${./quattro-desktop-compat.sh} ${bash}/bin/bash ${jq}/bin/jq${agentComputerInstall}

                # quattro's /usr paths that a nixarchy session actually reaches (#1278).
                # The input-method and font tools run stdlib-only Python helpers.
                for f in omarchy-font-cjk omarchy-input-method omarchy-setup-input \
                  omarchy-setup-keyboard omarchy-language; do
                  substituteInPlace $out/share/omarchy/bin/$f \
                    --replace-fail '/usr/bin/python3' '${python3}/bin/python3'
                done
                substituteInPlace $out/share/omarchy/default/input-methods/typing_setup.py \
                  --replace-fail '/usr/share/systemd/kbd-model-map' '${systemd}/share/systemd/kbd-model-map' \
                  --replace-fail '/usr/bin/python3' '${python3}/bin/python3'
                substituteInPlace $out/share/omarchy/shell/Commons/InputMethodState.qml \
                  --replace-fail '/usr/bin/python3' '${
                    python3.withPackages (p: [ p.pygobject3 ])
                  }/bin/python3'
                # Setup > Language (#1289): a locale this system has not built is
                # recorded for the next rebuild, never generated at runtime, and the
                # script stops before LANG or the interface changes. The menu shows
                # no stderr, hence the notification.
                # quattro 2eb7eb3 moved both into a helper that omarchy-language and
                # the formats command (omarchy-region, omarchy-region-formats from
                # quattro efcf615) source; v4.5.0 still has them in omarchy-language.
                locale_helper=$out/share/omarchy/bin/omarchy-language
                if [ -e $out/share/omarchy/bin/omarchy-locale-session ]; then
                  locale_helper=$out/share/omarchy/bin/omarchy-locale-session
                  sourcing=$(grep -lx 'source omarchy-locale-session' $out/share/omarchy/bin/*)
                  # Both the language and a formats command must be patched.
                  [ "$(wc -l <<<"$sourcing")" -ge 2 ] || { echo "omarchy-locale-session: expected two callers, got: $sourcing" >&2; exit 1; }
                  substituteInPlace $sourcing \
                    --replace-fail 'source omarchy-locale-session' 'source "$OMARCHY_PATH/bin/omarchy-locale-session"'
                fi
                substituteInPlace "$locale_helper" \
                  --replace-fail 'generator=/usr/bin/omarchy-locale-generate' \
                  'generator=$OMARCHY_PATH/bin/omarchy-locale-generate' \
                  --replace-fail 'generate_locale() {' 'generate_locale() {
                  local code=$1 locale=$2 msg
                  locale_generated "$locale" && return
                  if [[ ''${0##*/} == omarchy-language ]]; then
                    nixarchy-language-select "$code" >/dev/null
                    msg="$(name_for "$code") needs its locale built into the system. It is recorded in your configuration: apply it (Install > Apply changes, or nixarchy-apply), then choose it again."
                  else
                    msg="$locale is not built into this system. Add \"$locale/UTF-8\" to i18n.extraLocales in your configuration, apply it, then choose it again."
                  fi
                  echo "$msg" >&2
                  omarchy-notification-send "Language" "$msg" >/dev/null 2>&1 || true
                  return 1
                }
                upstream_generate_locale() {'
                # Its only caller is the function above replaced; a stray one gets a reason.
                printf '%s\n' '#!/bin/bash' \
                  '# omarchy:summary=Not used on NixOS: the system build makes locales (#1289)' \
                  '# omarchy:hidden=true' \
                  'echo "omarchy-locale-generate: NixOS builds locales with the system. Record a language with nixarchy-language-select <code>, then apply it." >&2' \
                  'exit 1' >$out/share/omarchy/bin/omarchy-locale-generate
                # The platform probe runs at every first login (first-run ->
                # lifecycle-dispatch setup-user). It re-execs itself under a clean
                # root-owned PATH; /bin/bash and /usr/bin hold nothing here.
                substituteInPlace $out/share/omarchy/bin/omarchy-hw-platform \
                  --replace-fail 'exec /usr/bin/env -i PATH=/usr/bin /bin/bash -p' \
                  'exec /run/current-system/sw/bin/env -i PATH=/run/current-system/sw/bin /run/current-system/sw/bin/bash -p' \
                  --replace-fail 'export PATH=/usr/bin' 'export PATH=/run/current-system/sw/bin'
                substituteInPlace $out/share/omarchy/bin/omarchy-lifecycle-dispatch \
                  --replace-fail 'fixed_path=/usr/local/sbin:/usr/local/bin:/usr/bin' \
                  'fixed_path=/run/current-system/sw/bin' \
                  --replace-fail 'detect=(/usr/bin/env -i' 'detect=(/run/current-system/sw/bin/env -i' \
                  --replace-fail 'exec /usr/bin/env -i "''${environment[@]}"' \
                  'exec /run/current-system/sw/bin/env -i "''${environment[@]}"'
                # #21459 folded the removal into omarchy-security-fingerprint --disable.
                fpid=$out/share/omarchy/bin/omarchy-security-fingerprint
                [ -e "$fpid" ] || fpid=$out/share/omarchy/bin/omarchy-remove-security-fingerprint
                substituteInPlace "$fpid" \
                  --replace-fail '$(/usr/bin/id -nu' '$(/run/current-system/sw/bin/id -nu' \
                  --replace-fail '$(/usr/bin/id -un)' '$(/run/current-system/sw/bin/id -un)'
                substituteInPlace $out/share/omarchy/bin/omarchy-theme-set-fcitx5 \
                  --replace-fail '/usr/share/fcitx5/themes/default' \
                  '/run/current-system/sw/share/fcitx5/themes/default'
                # Why: docs/internals/pkgs/patching.md#fcitx5-packaged-png-glyphs-1688
                patch -d "$out/share/omarchy" -p1 --forward --fuzz=0 < ${./1688-fcitx5-png-glyphs.patch}

                # quattro routes both former tensaku-edit call sites through omasnap,
                # which is in the runtime list above, so neither needs a patch.

                # Why: docs/internals/pkgs/patching.md#onepassword-extension-dir
                ${
                  if hasAppSetup then
                    ""
                  else if isEdge then
                    ''
                      substituteInPlace $out/share/omarchy/bin/omarchy-install-service-1password \
                        --replace-fail '  local dir

                        for dir in /usr/share/google-chrome/extensions /usr/share/chromium/extensions; do
                          sudo mkdir -p "$dir"
                          printf '"'"'{ "external_update_url": "%s" }\n'"'"' "$WEBSTORE_UPDATE_URL" | sudo tee "$dir/$EXTENSION_ID.json" >/dev/null
                          sudo chmod 644 "$dir/$EXTENSION_ID.json"
                        done' \
                        '  echo "Chromium extensions are declared on NixOS, not dropped into a directory." >&2
                        echo "" >&2
                        echo "  Add the extension to your configuration:" >&2
                        echo "" >&2
                        echo "    programs.chromium.enable = true;" >&2
                        echo "    programs.chromium.extensions = [ \"$EXTENSION_ID\" ];" >&2
                        echo "" >&2
                        echo "  then rebuild. 1Password itself is handled above." >&2
                        return'
                    ''
                  else
                    ''
                      substituteInPlace $out/share/omarchy/bin/omarchy-install-service-1password \
                        --replace-fail 'sudo mkdir -p "$EXTENSION_DIR"' \
                        'echo "Chromium extensions are declared on NixOS, not dropped into a directory." >&2
                        echo "" >&2
                        echo "  Add the extension to your configuration:" >&2
                        echo "" >&2
                        echo "    programs.chromium.enable = true;" >&2
                        echo "    programs.chromium.extensions = [ \"$EXTENSION_ID\" ];" >&2
                        echo "" >&2
                        echo "  then rebuild. 1Password itself is handled above." >&2
                        return' \
                        --replace-fail 'printf '"'"'{ "external_update_url": "%s" }\n'"'"' "$WEBSTORE_UPDATE_URL" | sudo tee "$EXTENSION_FILE" >/dev/null' \
                        ':' \
                        --replace-fail 'sudo chmod 644 "$EXTENSION_FILE"' ':' \
                        --replace-fail 'EXTENSION_DIR="/usr/share/chromium/extensions"' \
                        'EXTENSION_DIR=""  # declared, not written -- see the message below'
                    ''
                }

                # Chrome's policy is environment.etc's, filtered by programs.chromium.extraOpts; NixOS owns /etc (#1793).
                ${lib.optionalString isEdge ''
                  substituteInPlace $out/share/omarchy/bin/omarchy-install-browser-extensions \
                    --replace-fail "$(printf '%s\n' \
                      '  browser_policy_dir_hardened "$chrome_policy_dir" &&' \
                      '    browser_policy_parents_hardened "$chrome_policy_dir" &&' \
                      '    cmp -s "$OMARCHY_PATH/default/chromium/policies/chrome-extensions.json" "$chrome_policy_dir/omarchy-extensions.json"')" \
                    '  [[ -e $chrome_policy_dir/omarchy-extensions.json ]]' \
                    --replace-fail '      browser_policy_setup_dir "$chrome_policy_dir"' \
                    "$(printf '%s\n' \
                      '      echo "The Chrome extension policy comes from the system configuration; rebuild to install it." >&2' \
                      '      exit 1')"
                ''}

                # Why: docs/internals/pkgs/patching.md#every-web-app-failed-with
            ${
              if isEdge then
                ''
                  substituteInPlace $out/share/omarchy/bin/omarchy-launch-webapp \
                    --replace-fail '*) browsers=(google-chrome.desktop chromium.desktop) ;;' \
                    '*) browsers=(chromium-browser.desktop google-chrome.desktop) ;;'
                ''
              else
                ''
                  substituteInPlace $out/share/omarchy/bin/omarchy-launch-webapp \
                    --replace-fail '*) browser="chromium.desktop" ;;' \
                    '*) browser="chromium-browser.desktop" ;;'
                ''
            }

            # The registered native host must outlive an update's store-path GC (#1491).
            substituteInPlace $out/share/omarchy/bin/omarchy-install-chromium-copy-url \
              --replace-fail 'HOST_PATH="$OMARCHY_PATH/bin/omarchy-chromium-copy-url-host"' \
              'HOST_PATH=/run/current-system/sw/bin/omarchy-chromium-copy-url-host'
            substituteInPlace $out/share/omarchy/bin/omarchy-install-chromium-ytdlp \
              --replace-fail 'HOST_PATH="$OMARCHY_PATH/bin/omarchy-chromium-ytdlp-host"' \
              'HOST_PATH=/run/current-system/sw/bin/omarchy-chromium-ytdlp-host'

            # Why: docs/internals/pkgs/patching.md#the-browser-theme-policy-and-why-402-broke-it
            substituteInPlace $out/share/omarchy/bin/omarchy-theme-set-browser-policy \
              --replace-fail 'export PATH=/usr/local/sbin:/usr/local/bin:/usr/bin:/usr/sbin:/bin:/sbin' \
              'export PATH=${lib.makeBinPath [ coreutils ]}' \
              --replace-fail 'install -m 0644 -o root -g root -T' \
              'install -m 0644 -T' \
              --replace-fail '[[ -d $policy_dir && ! -L $policy_dir ]]' \
              '[[ -d $policy_dir && ! -L $policy_dir && -w $policy_dir ]]'

            # The escalation itself, and the /usr/bin path it re-execs. sed ranges
            # rather than more --replace-fail: the blocks they delete quote both '
            # and ", which would have to be spelled through two layers of shell for
            # no gain. The greps are what make this loud if upstream reshapes them,
            # which is the only thing --replace-fail was buying.
            policy=$out/share/omarchy/bin/omarchy-theme-set-browser-policy
            for anchor in '^PACKAGED_PATH=/usr/bin/omarchy-theme-set-browser-policy$' '^require_root "$color"$'; do
              grep -q "$anchor" "$policy" || {
                echo "omarchy-theme-set-browser-policy no longer escalates where this patch expects: $anchor" >&2
                exit 1
              }
            done
            sed -i \
              -e '/^# The path etc\/sudoers.d\/omarchy-theme-browser names/,/^PACKAGED_PATH=/d' \
              -e '/^# True when sudo would run this exact command/,/^require_root "$color"$/d' \
              "$policy"

            # Belt and braces, because a sed range that stops matching deletes
            # nothing and says nothing: the session check greps every shipped bin
            # for /usr in code, and this is the file that would trip it.
            policy_code=$(grep -v '^[[:space:]]*#' "$policy" || true)
            [[ $policy_code != *'/usr/'* ]] || {
              echo "omarchy-theme-set-browser-policy still names a /usr path in code:" >&2
              grep -vn '^[[:space:]]*#' "$policy" | grep '/usr/' >&2
              exit 1
            }

            # Clicking Spotify offered to install Spotify.
                #
                # Both launchers focus an existing window if there is one, and otherwise
                # decide whether the app is installed by testing `-x /usr/bin/<app>`. That
                # is never true here -- nixpkgs puts them on PATH from the store -- so a
                # user with programs.nixarchy.apps.spotify enabled clicked Spotify in the
                # menu and got a terminal offering to install it, with the real Spotify one
                # command away on their PATH the whole time.
                #
                # `command -v` rather than a store path, because the app comes from the
                # user's own configuration and may be overridden, in a profile, or absent
                # -- and absent is a case these scripts already handle correctly.
                for app in spotify signal; do
                  case $app in
                    signal) binary=signal-desktop ;;
                    *) binary=$app ;;
                  esac
                  substituteInPlace $out/share/omarchy/bin/omarchy-launch-$app \
                    --replace-fail "[[ -x /usr/bin/$binary ]]" \
                    "command -v $binary >/dev/null 2>&1" \
                    --replace-fail "${appLauncher} -- /usr/bin/$binary" \
                    "${appLauncher} -- $binary"
                done

                for entry in ${
                  lib.optionalString (!isEdge) "'service-spotify spotify' "
                }'service-signal signal-desktop' 'ai-chatgpt chatgpt'; do
                  read -r script binary <<< "$entry"
                  substituteInPlace "$out/share/omarchy/bin/omarchy-install-$script" \
                    --replace-fail "${appLauncher} -- /usr/bin/$binary" "${appLauncher} -- $binary"
                done

                # The App Library's Remove, for an app that came from the store.
                    #
                    # Quick Launcher passes the selected desktop basename to webapp-remove,
                    # which can hide a bundled entry for this user. For native packages
                    # that reach the upstream fallback, explain how to edit the selection.
                    substituteInPlace $out/share/omarchy/bin/omarchy-remove-launcher-entry \
                      --replace-fail 'echo "Don'"'"'t know how to uninstall $desktop_file_name" >&2' \
                      'echo "$desktop_file_name comes from a package, not from your home directory." >&2
                echo "" >&2
                echo "Remove it the way it was installed:" >&2
                echo "  omarchy remove            the Remove menu, which edits your app selection" >&2
                echo "  \$EDITOR ~/.config/nixarchy/apps.nix    then: nixarchy-apply" >&2'

                    # Replace the bins that drive pacman. These are not reachable through the
                    # menu extension: the shell's bar widget and its "Update System"
                    # notification call omarchy-update directly from QML, so overriding a menu
                    # row would fix one of three entry points.
                    #
                    # Each replacement keeps its `# omarchy:summary=` line, because bin/omarchy
                    # discovers subcommands by grepping siblings for exactly that.
                    for replacement in ${./nix-bin}/*; do
                      name=$(basename "$replacement")
                      target=$out/share/omarchy/bin/$name
                      if [ ! -e "$target" ] && ! grep -q '^# nixarchy:new' "$replacement" ${lib.optionalString hasSplashGreeter ''&& ! grep -qx '# nixarchy:keep-after-greetd' "$replacement"''}; then
                        echo "nix-bin/$name replaces nothing in this Omarchy version" >&2
                        exit 1
                      fi
                      install -Dm755 "$replacement" "$target"

                      # The symlink farm above was built from the files upstream shipped, and
                      # it runs before this loop. A replacement already has its link; a
                      # `# nixarchy:new` bin has none, and without one it is not on PATH --
                      # which is exactly how omarchy-retroarch-cores came to be installed and
                      # yet unreachable to the scripts that call it.
                      [ -e "$out/bin/$name" ] || ln -s "$target" "$out/bin/$name"
                    done
                    if [ -e $out/share/omarchy/bin/omarchy-pkg-add-curated ]; then
                      install -m755 ${./curated-pkg-add.sh} $out/share/omarchy/bin/omarchy-pkg-add-curated
                    fi
                    source ${./picker-install-ports.sh}

                    # Why: docs/internals/flake.md#which-nixarchy-built-this-machine-208-for-nixarchy
                    substituteInPlace $out/share/omarchy/bin/nixarchy-version \
                      --replace-fail '@omarchyversion@' '${version}'

                    # The sandbox has no /etc/nixarchy/version.
                    mkdir -p "$TMPDIR/xdg-set/nixarchy" "$TMPDIR/xdg-none"
                    printf '%s\n' 'abc1234 2026-01-02' > "$TMPDIR/xdg-set/nixarchy/version"
                    for fixture in set none; do
                      printed=$(XDG_CONFIG_HOME="$TMPDIR/xdg-$fixture" bash $out/share/omarchy/bin/nixarchy-version)
                      case $fixture:$printed in
                        set:*'${version}'*'abc1234'*'2026-01-02'* | none:*'${version}'*'unknown  unknown'*) ;;
                        *) echo "nixarchy-version fixture $fixture failed: $printed" >&2; exit 1 ;;
                      esac
                    done

                    # Why: docs/internals/pkgs/patching.md#the-agent-skills-upstream-writes-for-arch
                    menu=$out/share/omarchy/default/omarchy/omarchy-menu.jsonc
                    # Each id is its own command; antigravity is the one that differs.
                    # Why: docs/internals/pkgs/patching.md#default-agent-menu-commands-use-the-id
                    # No Agent menu on quattro (#19785).
                    if grep -qF '== \"claude\" ]]' $menu; then
                      for a in agy amp claude codex commandcode copilot crush cursor-agent devin dsh freebuff grok hermes kilo kimi kiro-cli mcode muse omp openclaw opencode ori pi qwen; do
                        substituteInPlace $menu \
                          --replace-fail "== \\\"$a\\\" ]]" "== \\\"$a\\\" ]] && command -v $a >/dev/null"
                      done
                    fi

                    if grep -q '"setup\.dictation\.words":' $menu; then
                      # A profile from Omarchy can name an engine that is not installed here (#2468).
                      substituteInPlace $menu --replace-fail \
                        '"when":"[[ \"$(omarchy-default-dictation)\" == \"dictate\" ]]"' \
                        '"when":"[[ \"$(omarchy-default-dictation)\" == \"dictate\" ]] && omarchy-pkg-present omarchy-dictation"'
                    fi
                    if [ -e $out/share/omarchy/bin/omarchy-install-ai-service ]; then
                      # Left out (#2467): both commands refuse, so no row may lead to them.
                      # Two parents with three agents each; another count means upstream moved them.
                      removed=$(grep -cE '^ *"(install|remove)\.ai\.service(\.(antigravity|claude|codex))?":' $menu || true)
                      sed -i -E '/^ *"(install|remove)\.ai\.service(\.(antigravity|claude|codex))?":/d' $menu
                      if [ "$removed" != 8 ] || grep -nE 'omarchy-(install|remove)-ai-service|"(install|remove)\.ai\.service' $menu; then
                        echo "omarchy-menu.jsonc: removed $removed AI service rows, not 8, or one is left (#2467)" >&2
                        exit 1
                      fi
                    fi

                    # quattro ships its own Antigravity row, id agy, which the loop above
                    # install-checks like every other agent.

                    # The Ask group, inserted before the Trigger row it belongs under
                    # so it reads in menu order. Same file-not-inline reasoning.
                    ${gawk}/bin/awk -v rowfile=${askMenuRows} '
                      BEGIN { while ((getline line < rowfile) > 0) rows = rows line "\n" }
                      !ins && /"trigger\.emoji":/ { printf "%s", rows; ins = 1 }
                      { print }
                    ' $menu > $menu.new && mv $menu.new $menu

                    # Remote desktop, before the Defaults group so it sits with the
                    # other network-shaped setup rows. Same file-not-inline reasoning.
                    ${gawk}/bin/awk -v rowfile=${remoteMenuRows} '
                      BEGIN { while ((getline line < rowfile) > 0) rows = rows line "\n" }
                      !ins && /"setup\.default":/ { printf "%s", rows; ins = 1 }
                      { print }
                    ' $menu > $menu.new && mv $menu.new $menu

                    # The menu is parsed at runtime, where a syntax error is a menu that
                    # does not open -- no error anyone can act on. Parse it here instead, so
                    # a bad substitution fails the build of whoever wrote it. This caught
                    # both escaping bugs above.
                    # A file, not `python3 -c`: inline code in this indented string needs
                    # Python 3.14's automatic dedent, and nixos-26.05 ships 3.13 (#1205).
                    ${python3}/bin/python3 ${./check-menu.py} $menu $out/share/omarchy/bin/omarchy-default-agent

                    # Antigravity has no upstream case.
                    # Why: docs/internals/pkgs/patching.md#omarchy-agent-gets-antigravity
                    substituteInPlace $out/share/omarchy/bin/omarchy-agent \
                      --replace-fail 'omp)' 'antigravity) command=(agy --dangerously-skip-permissions) ;; omp)'

                    # Why: docs/internals/pkgs/patching.md#typed-agents-go-through-a-nix-dispatch-directory
                    patch -d "$out/share/omarchy" -p1 --forward --fuzz=0 --no-backup-if-mismatch < ${
                      if isEdge && hasAccountDispatch && hasStateDispatch then
                        ./1625-no-mise-edge.patch
                      else if isEdge && hasAccountDispatch then
                        ./1625-no-mise-edge-share.patch
                      else if isEdge then
                        ./1625-no-mise-edge-364.patch
                      else
                        ./1625-no-mise.patch
                    }
                    ${lib.optionalString
                      (isEdge && hasAccountDispatch && hasStateDispatch && !hasAgentsCore)
                      ''
                        # A Go program from 3592a45 on; agents-core-codex.patch is its counterpart (#2281).
                        patch -d "$out/share/omarchy" -p1 --forward --fuzz=0 --no-backup-if-mismatch < ${./1625-no-mise-edge-usage-codex.patch}
                      ''
                    }
                    ${lib.optionalString (isEdge && hasAccountDispatch && hasStateDispatch) ''
                      patch -d "$out/share/omarchy" -p1 --forward --fuzz=0 --no-backup-if-mismatch < ${
                        if hasInstallProgress then
                          ./1625-agent-account-add-progress.patch
                        else
                          ./1625-agent-account-add.patch
                      }
                    ''}
                    ${lib.optionalString (isEdge && hasAccountDispatch) ''
                      # A word, not a patch hunk: quattro keeps adding names to this line (#1985).
                      substituteInPlace "$out/share/omarchy/default/bash/init" --replace-fail ' _omarchy_transform_mise_init ' ' '
                      if grep -q '^unset -f.*_omarchy_transform_mise_init' "$out/share/omarchy/default/bash/init"; then echo "bash/init: unset -f still names the mise transform (#1985)" >&2; exit 1; fi
                      # Menu and uwsm launches do not source the shell rc; the column-0 branch is the final launch.
                      substituteInPlace "$out/share/omarchy/bin/omarchy-agent" \
                        --replace-fail 'omarchy-cmd-missing "$agent" && !' 'PATH=$(omarchy-agent-real-path) omarchy-cmd-missing "$agent" && !' \
                        --replace-fail $'\nif [[ $inline == "true" ]]; then' $'\ncommand=(env "PATH=@omarchyDispatch@:$PATH" "''${command[@]}")\nif [[ $inline == "true" ]]; then'
                    ''}
                    # Why: docs/internals/pkgs/patching.md#power-actions-authorise-before-closing-windows-1659
                    patch -d "$out/share/omarchy" -p1 --forward --fuzz=0 --no-backup-if-mismatch < ${
                      if hasQuotedStateClear then
                        ./1659-system-authorise-first-cover-quoted.patch
                      else if hasExitCover then
                        ./1659-system-authorise-first-cover.patch
                      else if isEdge then
                        ./1659-system-authorise-first-edge.patch
                      else
                        ./1659-system-authorise-first.patch
                    }
                    # New quattro keeps only mise-work.sh, which creates Work directories.
                    rm -f $out/share/omarchy/install/user/mise.sh
                    substituteInPlace $out/share/omarchy/bin/omarchy-agent $out/share/omarchy/bin/omarchy-agent-account-exec \
                      --replace-fail '@omarchyDispatch@' "$out/share/omarchy/agent-dispatch"
                    mkdir -p $out/share/omarchy/agent-dispatch
                    for a in claude codex grok; do
                      printf '#!%s\nexec %s %s "$@"\n' ${bash}/bin/bash "$out/bin/omarchy-agent-account-exec" "$a" > "$out/share/omarchy/agent-dispatch/$a"
                      chmod +x "$out/share/omarchy/agent-dispatch/$a"
                    done


                    # Every --replace-fail pattern AND replacement below is a single line
                    # on purpose. `nix fmt` re-indents multi-line strings inside this
                    # expression, which silently breaks a literal match against file
                    # content that was never indented.
                    mv $out/share/omarchy/default/agents/skills/omarchy \
                       $out/share/omarchy/default/agents/skills/nixarchy
                    cp -r --no-preserve=mode ${./skills}/. \
                       $out/share/omarchy/default/agents/skills/

                    skills=$out/share/omarchy/default/agents/skills

                    # Quattro 2eb7eb3 renamed plugins.md to shell.md, while our SKILL.md
                    # still links plugins.md. Our ported apps.md and system.md are copied above.
                    if [ -e $skills/nixarchy/shell.md ] && [ ! -e $skills/nixarchy/plugins.md ]; then
                      ln -s shell.md $skills/nixarchy/plugins.md
                    fi

                    # cp --no-preserve=mode above drops the executable bit.
                    chmod +x $skills/ai-mirror/mirror-vm

                    # Why: docs/internals/pkgs/patching.md#the-agent-skills-upstream-writes-for-arch (#1406)
                    patch -d "$out/share/omarchy" -p1 --forward --fuzz=0 < ${
                      if isEdge then ./1406-omarchy-app-nix-edge.patch else ./1406-omarchy-app-nix.patch
                    }

                    # The boundary between our devenv skill and nix-skills'
                    # devenv-project (#888): ours is devenv ON a nixarchy machine,
                    # theirs is what devenv.nix's options mean. Both are installed
                    # on every machine, so an agent with no line between them
                    # answers from whichever it read first. Asserted here because
                    # the line lives in prose, and prose is what gets tidied away.
                    grep -q devenv-project "$skills/devenv/SKILL.md" || {
                      echo "devenv/SKILL.md no longer hands off to devenv-project (#888)" >&2
                      exit 1
                    }

                    # Paths. $OMARCHY_PATH is exported for every one of these readers, and
                    # hardcoding a store hash into documentation would be wrong at the next
                    # bump anyway.
                    # quattro 2eb7eb3 moved making a theme into the omarchy-make-theme skill.
                    ${lib.optionalString isEdge ''
                      substituteInPlace $skills/omarchy-make-theme/SKILL.md \
                        --replace-fail '(dark or light) from `/usr/share/omarchy/themes/` and change' '(dark or light) from `$OMARCHY_PATH/themes/` and change'
                    ''}
                    substituteInPlace $skills/nixarchy/theming.md \
                      ${
                        lib.optionalString (!isEdge)
                          "--replace-fail '2. See how an existing theme is done via `/usr/share/omarchy/themes/catppuccin`.' '2. See how an existing theme is done via `$OMARCHY_PATH/themes/catppuccin`.'"
                      } \
                      --replace-fail 'Never edit stock themes under `/usr/share/omarchy/themes/` — changes are lost' 'Stock themes live under `$OMARCHY_PATH/themes/` — a read-only store path, so' \
                      --replace-fail 'on update. Two safe options:' 'editing one is not possible. Two safe options:' \
                      --replace-fail 'cp /usr/share/omarchy/themes/catppuccin/colors.toml ~/.config/omarchy/themes/catppuccin/' 'cp --no-preserve=mode "$OMARCHY_PATH"/themes/catppuccin/colors.toml ~/.config/omarchy/themes/catppuccin/' \
                      --replace-fail 'cp -r /usr/share/omarchy/themes/catppuccin ~/.config/omarchy/themes/catppuccin-custom' 'cp -r --no-preserve=mode "$OMARCHY_PATH"/themes/catppuccin ~/.config/omarchy/themes/catppuccin-custom'

                    # `omarchy refresh pacman` does not exist here, so neither does the hook
                    # that runs before it. Marked inert rather than deleted: an agent that
                    # sees the name mentioned upstream should find out here that it is dead.
                    substituteInPlace $skills/nixarchy/hooks.md \
                      --replace-fail '├── pre-refresh-pacman.d/   # After `omarchy refresh pacman` re-syncs the package config, before it updates packages' '├── pre-refresh-pacman.d/   # Arch only — never runs on NixOS' \
                      --replace-fail ${
                        if isEdge then
                          "'├── post-update.d/          # Late in `omarchy update`, after packages, migrations and service restarts'"
                        else
                          "'├── post-update.d/          # At the end of `omarchy update`, after privileged work'"
                      } '├── post-update.d/          # During `omarchy update`, i.e. after nixos-rebuild switch'
                    # quattro 2eb7eb3's paragraph describes Arch's update order (mise, AUR, pacman).
                    ${lib.optionalString isEdge ''
                      substituteInPlace $skills/nixarchy/hooks.md \
                        --replace-fail "Both package hooks run as your user with your PATH. \`post-update\` runs inside \`omarchy update\`'s sudo authorization, so a hook that invokes \`sudo\` does not prompt again; it comes after the system packages, migrations and service restarts, and before mise tools, AUR packages and the boot-file check. \`pre-refresh-pacman\` runs inside \`omarchy refresh pacman\` (which channel switches and \`omarchy reinstall\` use, not \`omarchy update\`), right after it writes the new package config with sudo and before the package transaction, so custom repositories and \`IgnorePkg\` entries shape that transaction." "Both package hooks run as your user with your PATH. \`post-update\` runs during \`omarchy update\`, after \`nixos-rebuild switch\` and the migrations. \`pre-refresh-pacman\` never runs here: \`omarchy refresh pacman\` is Arch only."
                    ''}

                    # The crash skill is upstream's and mostly distro-neutral; three claims
                    # are not. Arch'"'"'s debuginfod does not serve nixpkgs builds, "recent
                    # package updates" has a far better answer here than mtimes, and a bug
                    # report has two possible destinations rather than one.
                    # quattro e4635a4 renamed it omarchy-diagnose-crash; an older edge pin (a fallback) still ships diagnose-crash.
                    crash=$skills/omarchy-diagnose-crash
                    [ -d "$crash" ] || crash=$skills/diagnose-crash
                    substituteInPlace "$crash/SKILL.md" \
                      --replace-fail 'This is Arch, which runs a public debuginfod server:' 'No public debuginfod serves nixpkgs builds. Symbols resolve only if this machine runs `nixseparatedebuginfod` (which serves the whole store on 127.0.0.1:1949 and exports `DEBUGINFOD_URLS` itself) or the package was built with `separateDebugInfo`. Run it anyway — gdb degrades to an unsymbolized stack rather than failing:' \
                      --replace-fail 'DEBUGINFOD_URLS="https://debuginfod.archlinux.org" \' 'DEBUGINFOD_URLS="''${DEBUGINFOD_URLS:-}" \' \
                      --replace-fail '- **Recent package updates.** A crash that starts right after an update points at' '- **Recent system generations.** A crash that starts right after a rebuild points at' \
                      --replace-fail '  the update.' '  the rebuild. `nix profile diff-closures --profile /nix/var/nix/profiles/system` names exactly what changed between generations — stronger evidence than any package log — and `sudo nixos-rebuild --rollback switch` tests the theory in one command.' \
                      ${
                        if isEdge then
                          "--replace-fail '  Reporting a confirmed Omarchy bug upstream follows the omarchy-contribute skill.' '  Reporting a confirmed Nixarchy or Omarchy bug follows the omarchy-contribute skill.'"
                        else
                          "--replace-fail '  Covers reporting a confirmed Omarchy bug upstream — see reporting.md.' '  Covers reporting a confirmed Nixarchy or Omarchy bug — see reporting.md.'"
                      } \
                      --replace-fail '## If it is an Omarchy bug' '## If it is a Nixarchy or Omarchy bug' \
                      --replace-fail 'Most application crashes are upstream bugs in those applications, not Omarchy'"'"'s' 'Most application crashes are upstream bugs in those applications, not the distribution'"'"'s' \
                      --replace-fail 'doing. In the minority of cases where the cause really does sit within Omarchy'"'"'s' 'doing. In the minority of cases where the cause really does sit within Nixarchy'"'"'s or Omarchy'"'"'s'

                    # The prompt sets the destination before the skill is read. Left alone it
                    # says "reporting upstream to Omarchy", so the agent arrives at reporting.md
                    # already pointed at Basecamp and the two-project rule reads as an exception.
                    substituteInPlace $out/share/omarchy/bin/omarchy-agent-crash \
                      --replace-fail 'A process crashed on this Omarchy machine and I want to know why.' 'A process crashed on this Nixarchy machine and I want to know why.' \
                      --replace-fail 'when a crash is worth reporting upstream to Omarchy. If your harness has no skill' 'when a crash is worth reporting to Nixarchy or Omarchy. If your harness has no skill'

                    # quattro 2eb7eb3 folded reporting.md into the omarchy-contribute skill: the
                    # same two-project rule and room steps, moved with it (#1847).
                    source ${./crash-report-port.sh} ${./crash-room-search.md} ${./crash-room-loop.md}

                    # The Arch-name lookup omarchy-pkg-add answers with. Generated rather than
                    # hand-written into the script: data/apps.nix already maps every Install
                    # row that names a package and CI holds it to that, so deriving from it
                    # means a newly mapped app is answered without touching this script.
                    install -Dm644 ${archTable} $out/share/omarchy/nixarchy-arch-packages.tsv
                    substituteInPlace $out/share/omarchy/bin/omarchy-pkg-add \
                      --replace-fail '@table@' \
                        "$out/share/omarchy/nixarchy-arch-packages.tsv"

                    substituteInPlace $out/share/omarchy/bin/omarchy-games-retro-cores \
                      --replace-fail '@info@' '${libretro-core-info}/share/retroarch/cores'

                    # The desktop entries, which were not installed at all: without them the
                    # shipped web apps -- HEY, Basecamp, WhatsApp, X, YouTube, Zoom, Discord,
                    # the Google ones -- and the Docker and Disk Usage launchers are simply
                    # absent from the launcher, and `omarchy webapp` can only add new ones.
                    install -d $out/share/applications $out/share/icons/hicolor/256x256/apps
                    for desktop in ${src}/applications/*.desktop; do
                      base=$(basename "$desktop")

                      # foot, imv and mpv already ship these, and two identical relative paths
                      # make buildEnv refuse to construct the profile at all. Upstream carries
                      # them because on Arch it owns /usr/share/applications outright.
                      case "$base" in
                        foot.desktop | imv.desktop | mpv.desktop) continue ;;
                      esac

                      # Why: docs/internals/pkgs/patching.md#web-app-desktop-files-are-prefixed
                      case "$base" in
                        omarchy-*.desktop) install -m644 "$desktop" "$out/share/applications/$base" ;;
                        *) install -m644 "$desktop" "$out/share/applications/omarchy-$base" ;;
                      esac
                    done

                    # Every entry a shipped mimeapps list names must exist, or links open nothing.
                    for list in $out/share/omarchy/config/*mimeapps.list; do
                      for id in $(sed -n 's/^[^#=]*=//p' "$list" | tr ';' ' '); do
                        [ -e "$out/share/applications/$id" ] || { echo "$list names $id, which is not installed" >&2; exit 1; }
                      done
                    done

                    # The dock drops a pin with no entry of that id, silently, so a pinned
                    # web app (X, YouTube) follows its entry to the prefixed name (#1777).
                    shell_json=$out/share/omarchy/config/omarchy/shell.json
                    # nixpkgs names Chromium's entry chromium-browser.desktop, Arch's chromium (#1777).
                    ${jq}/bin/jq '.dock.pinned |= map(if . == "chromium" then "chromium-browser" else . end)' \
                      "$shell_json" > shell.json.tmp && mv shell.json.tmp "$shell_json"
                    pins=$(${jq}/bin/jq -r '.dock.pinned[]?' "$shell_json") || exit 1
                    for pin in $pins; do
                      if [ ! -e "$out/share/applications/$pin.desktop" ] && [ -e "$out/share/applications/omarchy-$pin.desktop" ]; then
                        ${jq}/bin/jq --arg p "$pin" '.dock.pinned |= map(if . == $p then "omarchy-" + $p else . end)' \
                          "$shell_json" > shell.json.tmp && mv shell.json.tmp "$shell_json"
                      fi
                    done
                    pins=$(${jq}/bin/jq -r '.dock.pinned[]?' "$shell_json") || exit 1
                    for pin in $pins; do
                      app=$out/share/applications
                      if [ ! -e "$app/$pin.desktop" ] && { [ -e "$app/omarchy-$pin.desktop" ] || [[ $pin == omarchy-* ]]; }; then
                        echo "the dock pins $pin, which is not installed under that id" >&2
                        exit 1
                      fi
                    done

                    # The one place a shipped entry is named rather than merely launched.
                    # quattro efcf615 dropped HEY's mailto default; the tag still sets it.
                    if grep -q 'HEY.desktop' $out/share/omarchy/bin/omarchy-provision-user; then
                      substituteInPlace $out/share/omarchy/bin/omarchy-provision-user \
                        --replace-fail 'xdg-mime default HEY.desktop' \
                          'xdg-mime default omarchy-HEY.desktop'
                    fi

                    ${lib.optionalString isEdge ''
                      sharedMimeInfo=${shared-mime-info}
                      . ${./quattro-user-files.sh}
                    ''}


                    # No skill links into ~/.codex/skills: Codex reads ~/.agents/skills
                    # too and does not merge same-named skills, so upstream's list made it
                    # show every skill twice. Matches the relink loop in modules/home.nix;
                    # --replace-fail so an upstream change here breaks the build, not Codex.
                    # quattro 2eb7eb3 moved the linking into omarchy-agent-skills-link.
                    if [ -e $out/share/omarchy/bin/omarchy-agent-skills-link ]; then
                      substituteInPlace $out/share/omarchy/bin/omarchy-agent-skills-link \
                        --replace-fail 'dirs=(~/.agents/skills ~/.claude/skills ~/.codex/skills ~/.pi/agent/skills' \
                          'dirs=(~/.agents/skills ~/.claude/skills ~/.pi/agent/skills'
                    else
                      substituteInPlace $out/share/omarchy/bin/omarchy-provision-user \
                        --replace-fail '~/.claude/skills ~/.codex/skills ~/.pi/agent/skills' \
                          '~/.claude/skills ~/.pi/agent/skills' \
                        --replace-fail 'ln -sfn "$skill" ~/.codex/skills/"$name"' \
                          ': # nixarchy: not ~/.codex/skills; Codex reads ~/.agents/skills'
                    fi

                    # Why: docs/internals/pkgs/patching.md#chromium-browserdesktop-is-renamed-on-three-more-paths-that-name-it
                    for f in ${
                      lib.optionalString (!isEdge) "omarchy-provision-user "
                    }omarchy-default-browser omarchy-remove-browser; do
                      substituteInPlace $out/share/omarchy/bin/$f \
                        --replace-fail 'chromium.desktop' 'chromium-browser.desktop'
                    done

                    # #1303: docs/internals/tests/menu.md#menu-conditions-and-hibernate-resume
                    for f in omarchy-default-browser omarchy-remove-browser; do
                      substituteInPlace $out/share/omarchy/bin/$f \
                        --replace-fail 'zen.desktop' 'zen-beta.desktop'
                    done

                    # #1398: quattro's setters install a missing app; nixpkgs' helix is `hx`, nixarchy's Zen is `zen-beta`.
                    substituteInPlace $out/share/omarchy/bin/omarchy-default-editor \
                      --replace-fail 'if omarchy-cmd-missing "$editor"; then' 'if omarchy-cmd-missing "$([[ $editor == helix ]] && echo hx || echo "$editor")"; then'
                    substituteInPlace $out/share/omarchy/bin/omarchy-default-browser \
                      --replace-fail 'command="zen-browser"' 'command="zen-beta"'

                    # #2263: an id the table does not know.
                    substituteInPlace $out/share/omarchy/bin/omarchy-default-browser \
                      --replace-fail '*) echo "$current_browser" ;;' '*) ${writeShellScript "nixarchy-default-browser-name" (builtins.readFile ./default-browser-name.sh)} "$current_browser" ;;'

                    # #1623: missing defaults are enabled declaratively, then set after rebuild.
                    substituteInPlace $out/share/omarchy/bin/omarchy-default-browser \
                      --replace-fail 'omarchy-install-browser "$browser" || exit 1' 'exec nixarchy-default-install browser "$browser" "$command"' \
                      --replace-fail 'default-web-browser "$desktop_id" || exit 1' 'default-web-browser "$desktop_id" || exit 1; rm -f "''${XDG_STATE_HOME:-$HOME/.local/state}/nixarchy/pending-default-browser"'
                    substituteInPlace $out/share/omarchy/bin/omarchy-default-editor \
                      --replace-fail "$(cat ${
                        if
                          lib.hasInfix ''plain) echo "Installing $name..."; omarchy-pkg-add-curated'' (
                            builtins.readFile "${src}/bin/omarchy-default-editor"
                          )
                        then
                          ./default-editor-install-curated.upstream.sh
                        else if
                          lib.hasInfix ''plain) echo "Installing $name...";'' (
                            builtins.readFile "${src}/bin/omarchy-default-editor"
                          )
                        then
                          ./default-editor-install-notice.upstream.sh
                        else if hasPlain then
                          ./default-editor-install-plain.upstream.sh
                        else
                          ./default-editor-install.upstream.sh
                      })" 'exec nixarchy-default-install editor "$selection" "$editor"' \
                      --replace-fail '>"$editor_file"' '>"$editor_file" && rm -f "''${XDG_STATE_HOME:-$HOME/.local/state}/nixarchy/pending-default-editor"'

                    # Upstream's own step installs packages. It was superwhisper.sh until quattro
                    # 3592a45; under a name first login does not run, ours does nothing (#2281).
                    step=superwhisper.sh
                    [ -e $out/share/omarchy/install/user/first-run/$step ] || step=dictation.sh
                    grep -qF "first-run/$step" $out/share/omarchy/bin/omarchy-provision-first-run || {
                      echo "omarchy: first login runs no first-run/$step; our dictation notice needs a new home (#1613)" >&2
                      exit 1
                    }
                    install -Dm755 ${./superwhisper-first-run.sh} \
                      $out/share/omarchy/install/user/first-run/$step

                    # #1303: docs/internals/tests/menu.md#menu-conditions-and-hibernate-resume
                    substituteInPlace $out/share/omarchy/bin/omarchy-launch-editor \
                      --replace-fail 'omarchy-cmd-present "$editor" || editor="nvim"' \
                        '[[ $editor == helix ]] && editor=hx; omarchy-cmd-present "$editor" || editor="nvim"'

                    # #1303: docs/internals/tests/menu.md#menu-conditions-and-hibernate-resume
                    # The tag names the file; quattro (#1543) names it $RESUME_CONF_PATH, whose now
                    # unused default is dropped too. The grep stands in for --replace-fail.
                    canHibernate='[[ $(busctl call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager CanHibernate 2>/dev/null) =~ ^s\ \"(yes|challenge)\"$ ]]'
                    substituteInPlace $out/share/omarchy/bin/omarchy-hibernation-available \
                      --replace-quiet '[[ -f /etc/mkinitcpio.conf.d/omarchy_resume.conf ]]' "$canHibernate" \
                      --replace-quiet '[[ -f $RESUME_CONF_PATH ]]' "$canHibernate" \
                      --replace-quiet 'RESUME_CONF_PATH="''${OMARCHY_RESUME_CONF_PATH:-/etc/mkinitcpio.conf.d/omarchy_resume.conf}"' ""
                    grep -qF CanHibernate $out/share/omarchy/bin/omarchy-hibernation-available

                    # #1303: docs/internals/tests/menu.md#menu-conditions-and-hibernate-resume
                    substituteInPlace $out/share/omarchy/bin/omarchy-font-list \
                      --replace-fail "'emoji|signwriting|omarchy'" "'emoji|signwriting|omarchy|^cursor\.pcf$'"

                    # Why: docs/internals/pkgs/patching.md#nothing-may-sed-etcpamd
                    pambin=$out/share/omarchy/bin
                    # #21459 merged each setup/remove pair into omarchy-security-X [--active|--disable];
                    # the file that ships decides, so the tag keeps its pairs.
                    for kind in fido2 fingerprint sudoless_docker; do
                      name=security-''${kind//_/-}
                      if [ -e "$pambin/omarchy-$name" ]; then
                        printf -v "setup_$kind" %s "$pambin/omarchy-$name"
                        printf -v "remove_$kind" %s "$pambin/omarchy-$name"
                      else
                        printf -v "setup_$kind" %s "$pambin/omarchy-setup-$name"
                        printf -v "remove_$kind" %s "$pambin/omarchy-remove-$name"
                      fi
                    done
                    for pair in \
                      "$setup_fido2:setup_pam_config" \
                      "$remove_fido2:remove_pam_config" \
                      "$remove_fingerprint:remove_pam_config" \
                      "$remove_fingerprint:remove_resume_hook" \
                      "$remove_fingerprint:remove_lock_fingerprint_pam"; do
                      grep -q "^''${pair#*:}() {$" "''${pair%%:*}" || {
                        echo "''${pair%%:*} no longer defines ''${pair#*:}() where the patch below expects it" >&2
                        exit 1
                      }
                    done
                    sed -i \
                      -e '/^setup_pam_config() {$/,/^}$/d' \
                      "$setup_fido2"
                    if grep -q '^setup_pam_config() {$' "$setup_fingerprint"; then
                      sed -i '/^setup_pam_config() {$/,/^}$/d' "$setup_fingerprint"
                      substituteInPlace "$setup_fingerprint" \
                        --replace-fail 'setup_pam_config' "$(cat ${./1975-setup-pam-guidance.sh})"
                    fi
                    sed -i '/^remove_pam_config() {$/,/^}$/d' \
                      "$remove_fido2" \
                      "$remove_fingerprint"
                    sed -i '/^remove_resume_hook() {$/,/^}$/d' "$remove_fingerprint"
                    sed -i '/^remove_lock_fingerprint_pam() {$/,/^}$/d' "$remove_fingerprint"
                    ! grep -q '^\(setup_pam_config\|remove_pam_config\|remove_resume_hook\|remove_lock_fingerprint_pam\)() {$' \
                      "$setup_fido2" "$remove_fido2" "$setup_fingerprint" "$remove_fingerprint" || {
                      echo "a function deleted above survived its sed range delete" >&2
                      exit 1
                    }

                    # Only the PAM step goes. Everything before it works and is worth
                    # keeping: pamu2fcfg really does register a key into /etc/fido2/fido2,
                    # and fprintd-enroll really does enroll a print. What cannot be done
                    # from inside a running system is the last step, so that is the step
                    # that says so -- and exits non-zero, because at that point the feature
                    # is registered but not yet usable.
                    substituteInPlace "$setup_fido2" \
                      --replace-fail 'setup_pam_config' \
                        'echo "" >&2
                        echo "PAM is configured by your NixOS build, not by editing /etc/pam.d." >&2
                        echo "" >&2
                        echo "  Your key is registered -- /etc/fido2/fido2 holds the credential." >&2
                        echo "  What is left is telling PAM to accept it:" >&2
                        echo "" >&2
                        echo "    security.pam.u2f.enable = true;" >&2
                        echo "    security.pam.u2f.settings.authfile = \"/etc/fido2/fido2\";" >&2
                        echo "    security.pam.u2f.settings.cue = true;" >&2
                        echo "    security.pam.services.sudo.u2fAuth = true;" >&2
                        echo "    security.pam.services.polkit-1.u2fAuth = true;" >&2
                        echo "" >&2
                        echo "  then: sudo nixos-rebuild switch --flake <your-flake>" >&2
                        exit 1'

                    # --active only reads, and through a variable, so the drift guard below stays literal.
                    if [ "$setup_fido2" = "$remove_fido2" ]; then
                      substituteInPlace "$setup_fido2" \
                        --replace-fail '--active) grep -q pam_u2f.so /etc/pam.d/sudo ;;' \
                          '--active) stacks=/etc/pam.d; grep -qs pam_u2f.so "$stacks/sudo" ;;'
                    fi

                    # Only the FIDO2 removal exits 1 before dropping packages. The fingerprint
                    # removal is cut below (#1620). /etc/pam.d/omarchy-lock-fingerprint is
                    # declared by modules/nixos.nix when fprintd is on, so removing it by hand is wrong.
                    substituteInPlace "$remove_fido2" \
                      --replace-fail 'remove_pam_config' \
                        'echo "PAM is configured by your NixOS build, so there is nothing to unpick" >&2
                        echo "in /etc/pam.d. Drop security.pam.u2f and the u2fAuth lines from your" >&2
                        echo "configuration and rebuild. The registration itself is removed below." >&2
                        echo "" >&2'

                    # #1620: the row deletes prints and stops. From the anchor down is Arch's teardown, so it is
                    # cut rather than jumped over; the ledger and checks.menu-actions read this file as text.
                    fp=$remove_fingerprint
                    if [ "$fp" = "$setup_fingerprint" ]; then
                      source ${./2155-fingerprint-merged.sh} ${./1620-remove-fingerprint.sh}
                    else
                      grep -q '^# fprintd finds no reader when it is off or unplugged:' "$fp" || {
                        echo "omarchy-remove-security-fingerprint: the anchor for its tail moved" >&2
                        exit 1
                      }
                      sed -i '/^# fprintd finds no reader when it is off or unplugged:/,$d' "$fp"
                      cat ${./1620-remove-fingerprint.sh} >> "$fp"
                      removal=$(cat "$fp")
                      substituteInPlace "$fp" \
                        --replace-fail '# omarchy:summary=Remove fingerprint authentication from sudo, polkit, and lock screen' \
                          '# omarchy:summary=Delete your saved fingerprints'
                    fi
                    ! grep -E 'omarchy-pkg-drop|omarchy-lifecycle-dispatch|/etc/pam\.d|remove_pam_config|remove_lock_fingerprint_pam|remove_resume_hook' <<<"$removal" || {
                      echo "$fp: something from the removal's tail survived the cut" >&2
                      exit 1
                    }
                    substituteInPlace "$fp" \
                      --replace-fail 'echo -e "\e[32mRemoving fingerprint scanner from authentication.\n\e[0m"' \
                        'echo -e "\e[32mDelete $fingerprint_user'"'"'s saved fingerprints\n\e[0m"'

                    # The drift guard for all four: if an upstream release moves these edits
                    # into a script this does not name, the build stops here rather than
                    # shipping something that detaches a PAM stack.
                    if [ -e "$pambin/omarchy-apply-fingerprint-pam" ]; then
                      install -m 0755 ${./1975-apply-fingerprint-pam.sh} "$pambin/omarchy-apply-fingerprint-pam"
                    fi
                    if grep -rln '/etc/pam.d/sudo\|/etc/pam.d/polkit-1' $out/share/omarchy/bin/; then
                      echo "the scripts above still edit a NixOS-managed PAM stack" >&2
                      exit 1
                    fi

                    # #1304: each exits 1 before its first writer (data/menu-actions.nix).
                    substituteInPlace $out/share/omarchy/bin/omarchy-dns \
                      --replace-fail 'require_root "$provider"' \
                        "$(cat ${./1304-guidance-dns.sh})"

                    substituteInPlace "$setup_sudoless_docker" \
                      --replace-fail $'echo "⚠️  WARNING: Enabling sudoless Docker adds you to the \'docker\' group."' \
                        "$(cat ${./1304-guidance-sudoless-docker-setup.sh})"

                    substituteInPlace "$remove_sudoless_docker" \
                      --replace-fail 'echo "Removing $USER from the docker group..."' \
                        "$(cat ${./1304-guidance-sudoless-docker-remove.sh})"

                    substituteInPlace "$remove_fido2" \
                      --replace-fail 'echo -e "\e[32mRemoving FIDO2 device from authentication.\n\e[0m"' \
                        "$(cat ${./1304-guidance-remove-fido2.sh})"

                    # #2184: the TPM SSH agent is the configuration's choice.
                    [ ! -f $out/share/omarchy/install/user/first-run/ssh-agent.sh ] || echo : > $out/share/omarchy/install/user/first-run/ssh-agent.sh
                    # fingerprint setup, first-run wifi and the local model runner (#1577, #1623, #1896)
                    source ${./quattro-script-ports.sh} ${./1304-guidance-setup-fingerprint.sh} ${./agent-local-use.upstream.sh} ${./agent-local-preflight.sh} ${./1896-guidance-hostname.sh} ${./1985-bluetooth-service-guidance.patch} ${coreutils}/bin/true ${iw}/bin/iw ${./agent-local-use-graphical.upstream.sh}

                    # Each Icon= key is the file's basename lowercased with runs of non
                    # alphanumerics collapsed to a dash -- safe_icon_name() in
                    # omarchy-webapp-install, which is what names icons for web apps the user
                    # adds later. Same rule here so both kinds resolve the same way.
                    for icon in ${src}/applications/icons/*.png; do
                      base=$(basename "$icon" .png)
                      name=$(printf '%s' "$base" | tr '[:upper:]' '[:lower:]' \
                        | sed 's/[^[:alnum:]]\+/-/g; s/^-//; s/-$//')
                      install -m644 "$icon" \
                        "$out/share/icons/hicolor/256x256/apps/$name.png"
                    done

                    # Every Icon= must resolve, or the entry shows up in the launcher as a
                    # blank tile. This is the drift guard: an upstream release that adds a
                    # desktop file, or renames an icon, fails here rather than shipping.
                    for desktop in $out/share/applications/*.desktop; do
                      ${lib.optionalString isEdge "grep -qx 'NoDisplay=true' \"$desktop\" && continue"}
                      icon=$(sed -n 's/^Icon=//p' "$desktop")
                      [ -n "$icon" ] || continue
                      # Themed and papercraft icons are drawn into the home by omarchy-theme-set-icons (#1776, #1793).
                      if [ ! -e "$out/share/icons/hicolor/256x256/apps/$icon.png" ] \
                        && [ ! -e "$out/share/omarchy/default/themed/icons/$icon.svg.tpl" ] \
                        && [ ! -e "$out/share/omarchy/icons/papercraft/$icon.svg.tpl" ] \
                        && [ ! -e "$out/share/omarchy/icons/papercraft/$icon.svg" ]; then
                        echo "$(basename "$desktop") wants icon '$icon', which is not installed" >&2
                        exit 1
                      fi
                    done

                    # Why: docs/internals/pkgs/patching.md#xcompose-includes-etc-omarchy
                    substituteInPlace $out/share/omarchy/install/user/xcompose.sh       --replace-fail '/usr/share/omarchy/default/xcompose'         '/etc/omarchy/xcompose'

                    # Why: docs/internals/pkgs/patching.md#the-sddm-greeter-theme-and-why-it-is-not-omarchy-refresh-sddms-copy
                    install -d $out/share/plymouth/themes
                    cp -r ${src}/default/plymouth $out/share/plymouth/themes/omarchy
                    chmod -R u+w $out/share/plymouth/themes/omarchy
                    # The Nixarchy script does not draw upstream's new shutdown art.
                    rm -f "$out/share/plymouth/themes/omarchy/shutdown.png"

                    # The theme names its own directory twice, absolutely, and Plymouth reads
                    # those literally -- left alone it would look for the script under
                    # /usr/share and render nothing. NixOS copies themes into the initrd at a
                    # path of its own, so the reference has to be relative to wherever it lands
                    # rather than to the store.
                    substituteInPlace $out/share/plymouth/themes/omarchy/omarchy.plymouth \
                      --replace-fail 'ImageDir=/usr/share/plymouth/themes/omarchy' \
                      'ImageDir=/etc/plymouth/themes/omarchy' \
                      --replace-fail 'ScriptFile=/usr/share/plymouth/themes/omarchy/omarchy.script' \
                      'ScriptFile=/etc/plymouth/themes/omarchy/omarchy.script'

                    install -d $out/share/sddm/themes
                    cp -r ${sddmSrc}/default/sddm/omarchy $out/share/sddm/themes/omarchy
                    # cp from the store carries the store's read-only bits across, and the
                    # wordmark below is written over one of these files.
                    chmod -R u+w $out/share/sddm/themes/omarchy

                    # Nothing seeds /var/lib/sddm/state.conf, so lastUser is "" without this.
                    # Why: docs/internals/pkgs/patching.md#sddm-lastuser-is-seeded-in-main-qml
                    substituteInPlace $out/share/sddm/themes/omarchy/Main.qml \
                      --replace-fail 'property string currentUser: userModel.lastUser' \
                      'property string currentUser: userModel.lastUser || userModel.data(userModel.index(0, 0), Qt.UserRole + 1) || ""'

                    # Omarchy's shell for zsh. Upstream has a bash rc chain and nothing else,
                    # so a zsh user got none of the aliases or functions the manual documents.
                    # See the file for what is sourced as-is and what had to be rewritten.

                    # First-run must not enable NixOS's linked user units. Check
                    # upstream's names before replacing the whole script.
                    for u in omarchy-recover-internal-monitor omarchy-sleep-lock \
                      omarchy-migrate-notify omarchy-fcitx5 omarchy-crash-watch; do
                      grep -q "$u.service" install/user/first-run/enable-user-units.sh || {
                        echo "enable-user-units.sh no longer names $u.service -- upstream changed" >&2
                        echo "the set; read it against pkgs/omarchy/enable-user-units.sh." >&2
                        exit 1
                      }
                    done
                    install -Dm755 ${./enable-user-units.sh} \
                      $out/share/omarchy/install/user/first-run/enable-user-units.sh
                    install -Dm644 ${./zsh-rc} $out/share/omarchy/default/zsh/rc

                    # And fish, which cannot source any of it -- see the file for why nothing
                    # is translated and everything is derived from the same bash instead.
                    install -Dm644 ${./fish-rc} $out/share/omarchy/default/fish/rc

                    # The rc fallback is this build's own path, not /usr/share/omarchy.
                    # Why: docs/internals/pkgs/patching.md#shell-rc-files-name-their-own-omarchy-path
                    for rc in bash zsh fish; do
                      substituteInPlace $out/share/omarchy/default/$rc/rc \
                        --replace-fail /usr/share/omarchy $out/share/omarchy
                    done

                    # Wear the name. Omarchy's logo is a pixel font on a 15-unit grid and
                    # logo.png is logo.svg rendered 800px wide and tinted, so "NIXARCHY" can be
                    # built from the same source: ARCHY is upstream's own five glyphs moved
                    # right, and only N, I and X are drawn -- on the same grid, with the same
                    # one-cell beveled corners. Deriving it means the wordmark still matches
                    # after an Omarchy bump instead of drifting into a lookalike.
                    python3 ${./nixarchy-logo.py} ${src}/logo.svg nixarchy-logo.svg
                    magick -background none nixarchy-logo.svg -resize 800x       -fill '#a8cd76' -colorize 100       $out/share/sddm/themes/omarchy/logo.png

                    # The wordmark on the boot splash, and the theme's own name.
                    # Why: docs/internals/pkgs/patching.md#the-boot-splash-wears-the-nixarchy-wordmark
                    magick -background none nixarchy-logo.svg -resize 800x       -fill '#a8cd76' -colorize 100       $out/share/plymouth/themes/omarchy/logo.png

                    substituteInPlace $out/share/plymouth/themes/omarchy/omarchy.plymouth                   --replace-fail 'Name=Omarchy' 'Name=nixarchy'                   --replace-fail 'Description=Omarchy splash screen.' 'Description=nixarchy splash screen.'

                    # Why: docs/internals/pkgs/patching.md#the-rest-of-the-lock-screen-theme-track-bar-passphrase-field-and-dots
                    python3 ${./nixarchy-plymouth-chrome.py} chrome
                    for asset in progress_bar progress_box entry lock bullet; do
                      magick -background none chrome/$asset.svg \
                        png32:$out/share/plymouth/themes/omarchy/$asset.png
                    done

                    # ttfx runs here as stills because Plymouth is not a terminal; the frame count is asserted.
                    # Why: docs/internals/pkgs/patching.md#boot-splash-animation-is-played-at-build-time
                    ttfx --parity-dump --seed 1 \
                      --canvas-width 84 --canvas-height 12 --ignore-terminal-dimensions \
                      --no-color expand \
                      < ${./branding/logo.txt} > frames.dump 2> frames.log
                    if ! grep -qx 'frames=119' frames.log; then
                      echo "plymouth: ttfx produced $(cat frames.log), expected frames=119" >&2
                      echo "plymouth: the effect changed -- re-check the animation before" >&2
                      echo "plymouth: moving the number, the theme script plays what is here" >&2
                      exit 1
                    fi

                    # One in four of those, plus the last, which is the finished wordmark.
                    kept=$(python3 ${./nixarchy-plymouth-frames.py} frames.dump frames)

                    # Set in DejaVu Sans Mono because it has the box-drawing glyphs the
                    # banner is built from and it is already the font NixOS puts in the
                    # initrd. The 84-column canvas is the 81-column banner plus the margin
                    # the effect had before #764, and -pointsize 16.4 lands its ink on
                    # logo.png's -- asserted below, because that is what the handoff shows.
                    for f in frames/frame-*.txt; do
                      magick -background none -fill '#a8cd76' \
                        -font ${dejavu_fonts}/share/fonts/truetype/DejaVuSansMono.ttf \
                        -pointsize 16.4 label:@"$f" \
                        png32:$out/share/plymouth/themes/omarchy/"$(basename "$f" .txt)".png
                    done

                    # Every frame has to be the same size. The script positions one sprite
                    # once and swaps the image under it, so a frame of a different size
                    # would slide the wordmark sideways mid-animation -- which is the kind
                    # of thing that looks like a Plymouth bug for a year.
                    sizes=$(identify -format '%wx%h\n' \
                      $out/share/plymouth/themes/omarchy/frame-*.png | sort -u | wc -l)
                    if [ "$sizes" -ne 1 ]; then
                      echo "plymouth: animation frames are not all the same size" >&2
                      exit 1
                    fi

                    # The last frame hands off to logo.png, and the script centres each on its
                    # own width -- so the INK has to match, in width and in where its middle
                    # falls, or the wordmark jumps at the end of the animation (#764).
                    theme=$out/share/plymouth/themes/omarchy
                    last=$theme/frame-$((kept - 1)).png
                    ink() { echo "$(identify -format %w "$1") $(magick "$1" -trim -format '%w %X' info: | tr -d +)"; }
                    read -r fw fiw fix < <(ink "$last")
                    read -r lw liw lix < <(ink $theme/logo.png)
                    dw=$((fiw - liw)); dc=$(((2 * fix + fiw - fw) / 2 - (2 * lix + liw - lw) / 2))
                    if [ "''${dw#-}" -gt 16 ] || [ "''${dc#-}" -gt 16 ]; then
                      echo "plymouth: last frame's ink is ''${fiw}px, centred ''${dc}px off logo.png's ''${liw}px" >&2
                      echo "plymouth: the handoff would jump -- retune -pointsize/--canvas-width" >&2
                      exit 1
                    fi

                    # The script that plays them. This is the one file in the theme that
                    # is ours rather than upstream's with the branding swapped: it carries
                    # the frame player and it shows the progress bar on every boot, where
                    # upstream shows it only after a passphrase prompt -- so on a machine
                    # with no encrypted disk, never.
                    #
                    # A copy rather than a substituteInPlace of upstream's, because the
                    # change touches four separate places in a 235-line script and
                    # multi-line replacements in code with no anchors are unreviewable and
                    # fail silently. The cost of a copy is drift, so drift is what the
                    # hash below catches.
                    install -Dm444 ${./nixarchy-plymouth.script} \
                      $out/share/plymouth/themes/omarchy/omarchy.script

                    # Review upstream's script before allowing a new hash.
                    # 8e209b21 changes only the shutdown branch background; f327c2d first tries a
                    # theme's shutdown picture, which nothing writes here (#2432). 3592a45 only
                    # animates that picture, over up to 16 frames (#2281).
                    case $(sha256sum < ${src}/default/plymouth/omarchy.script | cut -d' ' -f1) in
                      908adf752b05afdb2f5b0fe08fa81bf76963baf88aa67860610e3b6391f5725d | e68af11fdf48a5e8ed192a87d215112862e20b136a2d8dbcf9477c0709a58100 | 988953f2cbdca6af9dd5ab80829d713484495a7f36c7e0b2bf531c0fb8f75710 | 8d3de3ba5ec90a4b9056e9dc7abb2c34138622773f7327184bc1cc56f97c046f | c70e239d691a4ecbc7f0f431ca71ec431bcc51add963f577bf2744f4ac8dcfc7 | c269ce1d80944ef34bdbc0ef2a189d1ae914b5e36767b53ec8b573a6c75a988e | 0237167a6a9a9b3efa0a8592fe94e2ec4933986c3055b10f672f32c762bcbede) ;;
                      *)
                      echo "plymouth: upstream's omarchy.script changed." >&2
                      echo "plymouth: read it against nixarchy-plymouth.script, take what" >&2
                      echo "plymouth: is worth taking, then update the hash here." >&2
                      exit 1
                      ;;
                    esac

                    # And what the script says it plays has to be what was written. The
                    # two numbers are set in different files by different tools; this is
                    # the only place they meet.
                    declared=$(sed -n 's/^global\.frame_count = \([0-9]*\);.*/\1/p' \
                      $out/share/plymouth/themes/omarchy/omarchy.script)
                    if [ "$declared" != "$kept" ]; then
                      echo "plymouth: the script plays $declared frames, the build wrote $kept" >&2
                      exit 1
                    fi

                    # preview-unlock.png, the sixth file and the one that made this worth
                    # finishing. Plymouth does not draw it -- it is what a theme browser
                    # shows -- but upstream's copy is a 1920x1080 screenshot with OMARCHY
                    # across the middle, shipped inside a theme this build otherwise
                    # renamed to nixarchy. Left alone it is the largest piece of another
                    # project's branding on the disk.
                    #
                    # Composited rather than screenshotted, from the assets above and
                    # omarchy.script's own arithmetic: logo centred, entry 40px below it,
                    # lock 15px to its left at 0.8 of its height, bullets 20px in on a 12px
                    # pitch. A preview that is generated from the theme cannot drift out of
                    # date with it.
                    magick -size 1920x1080 xc:'#1a1b26' \
                      $out/share/plymouth/themes/omarchy/logo.png -geometry +560+447 -composite \
                      $out/share/plymouth/themes/omarchy/entry.png -geometry +817+672 -composite \
                      \( $out/share/plymouth/themes/omarchy/lock.png -resize 34x38! \) \
                        -geometry +768+677 -composite \
                      preview.png
                    for i in 0 1 2 3 4; do
                      magick preview.png \
                        \( $out/share/plymouth/themes/omarchy/bullet.png -resize 7x7 \) \
                        -geometry +$((817 + 20 + i * 12))+692 -composite preview.png
                    done
                    mv preview.png $out/share/plymouth/themes/omarchy/preview-unlock.png

                    # And the acceptance asserted rather than believed. Every branded file
                    # above is a copy that upstream also ships, so the way this regresses is
                    # not someone deleting a line -- it is an Omarchy bump adding an asset,
                    # or renaming one, and the cp above quietly restoring another project's
                    # artwork to the screen a passphrase is typed into. checks.omarchy is
                    # this package, so the bump fails here instead of at boot.
                    #
                    # logos/oma.png is the one exclusion, for the reason given above: it is
                    # in a subdirectory, nothing draws it, and $out/.../*.png does not reach
                    # it.
                    for asset in ${src}/default/plymouth/*.png; do
                      ours=$out/share/plymouth/themes/omarchy/$(basename $asset)
                      if cmp -s "$asset" "$ours"; then
                        echo "plymouth: $(basename $asset) is still upstream's file" >&2
                        exit 1
                      fi
                    done

                    # The greeter's own compositor config, referenced by upstream's
                    # 10-wayland.conf. Nothing in the theme reaches outside its directory, so
                    # this is the only companion file it needs.
                    install -Dm644 ${sddmSrc}/default/sddm/hyprland.lua $out/share/sddm/hyprland.lua

                    # Say when the machine is rebuilding.
                    #
                    # The one bar indicator that is ours rather than upstream's,
                    # and it exists because of the difference this distribution is
                    # built on: on Arch the Install menu finishes in seconds, here
                    # it starts a rebuild that runs for minutes behind a desktop
                    # that looks idle. See the file.
                    #
                    # An indicator is a bare .qml in indicators/ -- no manifest --
                    # picked up by name from the list in Indicators.qml, so adding
                    # one means installing the file and naming it there.
                    install -Dm644 ${./switch-indicator.qml} \
                      $out/share/omarchy/shell/plugins/bar/indicators/SystemSwitch.qml

                    # The four properties the indicator inherits and sets. QML
                    # resolves them at runtime, so an upstream rename does not
                    # break the build -- it produces a bar with a dead icon on it,
                    # found by whoever next waits ten minutes for a rebuild with no
                    # sign it started. Checked here instead, where it is a build
                    # failure naming the property that moved.
                    for prop in active activeText inactiveText indicatorHost; do
                      grep -q "property.* $prop\b" \
                        $out/share/omarchy/shell/Ui/BarIndicator.qml \
                        || { echo "BarIndicator no longer has '$prop'; SystemSwitch.qml needs updating" >&2; exit 1; }
                    done

                    # First in upstream's list, whatever else it names. --replace-fail: if the
                    # list is renamed, the build stops rather than quietly dropping the
                    # indicator and leaving rebuilds invisible again.
                    substituteInPlace $out/share/omarchy/shell/plugins/bar/widgets/Indicators.qml \
                      --replace-fail \
                      'defaultIndicatorEntries: [ ' 'defaultIndicatorEntries: [ "SystemSwitch", '

                    # Carried, to be dropped once upstream has the verbs; the anchor is asserted before the insert.
                    # Why: docs/internals/pkgs/patching.md#shell-panel-open-verbs-are-carried
                    shellQml=$out/share/omarchy/shell/shell.qml
                    anchor='    function togglePanelAt(section: string, index: string): string {'
                    grep -qF "$anchor" "$shellQml" || {
                      echo "shell-state-ipc: anchor gone from shell.qml; upstream moved it" >&2
                      exit 1
                    }
                    awk -v snippet="$(cat ${./shell-state-ipc.qml})" -v anchor="$anchor" '
                      $0 == anchor && !inserted { print snippet; inserted = 1 }
                      { print }
                    ' "$shellQml" > "$shellQml.new"
                    mv "$shellQml.new" "$shellQml"
                    grep -qF 'function openPanels(): string {' "$shellQml" || {
                      echo "shell-state-ipc: insert produced nothing" >&2
                      exit 1
                    }

                    # Why: docs/internals/pkgs/patching.md#a-keep-loaded-plugin-lost-its-shell-api-the-first-time-shelljson-changed
                    hasKindOld=$(printf '%s\n' \
                      '  function manifestHasKind(manifest, kind) {' \
                      '    return !!manifest && Array.isArray(manifest.kinds)' \
                      '      && manifest.kinds.indexOf(kind) !== -1' \
                      '  }')
                    hasKindNew=$(printf '%s\n' \
                      '  function manifestHasKind(manifest, kind) {' \
                      '    // nixarchy CARRIED patch (#877): kinds read through a QML property is a Qt' \
                      '    // sequence, for which Array.isArray is false; accept anything list-shaped.' \
                      '    var kinds = manifest ? manifest.kinds : null' \
                      '    return !!kinds && typeof kinds.length === "number"' \
                      '      && Array.prototype.indexOf.call(kinds, kind) !== -1' \
                      '  }')
                    substituteInPlace "$shellQml" --replace-fail "$hasKindOld" "$hasKindNew"

                    # Why: docs/internals/pkgs/patching.md#omarchy-plugin-remove-rebuilt-every-plugin-twice-and-took-the-bar-with-it
                    rescanOld=$(printf '%s\n' \
                      '    function rescanPlugins(): void {' \
                      '      shell.reloadPlugins()' \
                      '    }')
                    rescanNew=$(printf '%s\n' \
                      '    function rescanPlugins(): void {' \
                      '      // nixarchy CARRIED patch (#893): through the same debounce as the' \
                      '      // watcher, so one removal costs one reload rather than two.' \
                      '      localPluginReloadTimer.restart()' \
                      '    }')
                    # Quattro made the IPC an in-place rescan (#1736): only the old tree needs it.
                    if [[ $(<"$shellQml") == *"$rescanOld"* ]]; then
                      substituteInPlace "$shellQml" --replace-fail "$rescanOld" "$rescanNew"
                    fi

                    # Why: docs/internals/pkgs/patching.md#a-layout-only-shelljson-save-rebuilt-every-plugin-and-froze-the-bar

                    # The helper, before computePanelEntries -- a single
                    # unique anchor, asserted by --replace-fail itself.
                    helpersAnchor='  function computePanelEntries() {'
                    helpersNew=$(printf '%s\n' \
                      '  // nixarchy CARRIED patch (#901): what "the enabled set changed" means,' \
                      '  // using the same predicate every consumer uses, so "changed" is exactly' \
                      '  // what they would see change. Ids carry no spaces.' \
                      '  function enabledPluginSignature() {' \
                      '    var reg = shell.pluginRegistry' \
                      '    if (!reg) return ""' \
                      '    var ids = []' \
                      '    for (var id in reg.installedPlugins)' \
                      '      if (reg.isEnabled(id)) ids.push(id)' \
                      '    ids.sort()' \
                      '    return ids.join(" ") + "|" + shell.selectedBarId' \
                      '  }' \
                      "" \
                      "$helpersAnchor")
                    substituteInPlace "$shellQml" --replace-fail "$helpersAnchor" "$helpersNew"

                    # A: fan out only when the enabled set changed. registryRevision
                    # still moves unconditionally -- it drives cheap bindings, and
                    # dropping it could leave a bar switch unnoticed. The else
                    # branch keeps settings reaching keep-loaded plugins, which is
                    # the #877 case one patch up.
                    cfgOld=$(printf '%s\n' \
                      '  onShellConfigChanged: {' \
                      '    if (failedBarId !== "") failedBarId = ""' \
                      '    pluginRegistry.registryRevision++' \
                      '    pluginRegistry.pluginsChanged()' \
                      '  }')
                    cfgNew=$(printf '%s\n' \
                      '  property string _enabledPluginSignature: ""' \
                      "" \
                      '  onShellConfigChanged: {' \
                      '    if (failedBarId !== "") failedBarId = ""' \
                      '    pluginRegistry.registryRevision++' \
                      '    // nixarchy CARRIED patch (#901): a layout or settings-only save must' \
                      '    // not rebuild every plugin. The first load (signature "" -> real)' \
                      '    // still fans out, as today.' \
                      '    var signature = shell.enabledPluginSignature()' \
                      '    if (signature !== shell._enabledPluginSignature) {' \
                      '      shell._enabledPluginSignature = signature' \
                      '      pluginRegistry.pluginsChanged()' \
                      '    } else {' \
                      '      shell.syncPluginApis()' \
                      '    }' \
                      '  }')
                    substituteInPlace "$shellQml" --replace-fail "$cfgOld" "$cfgNew"

                    # Why: docs/internals/pkgs/patching.md#refresh_shell_config-has-no-rescanplugins-fallback-901
                    shellConfigHelper=$out/share/omarchy/bin/omarchy-shell-config
                    refreshOld=$(printf '%s\n' \
                      'refresh_shell_config() {' \
                      '  if ! omarchy-shell shell reloadConfig >/dev/null 2>&1; then' \
                      '    omarchy-shell -q shell rescanPlugins >/dev/null 2>&1 || true' \
                      '  fi' \
                      '}')
                    refreshNew=$(printf '%s\n' \
                      'refresh_shell_config() {' \
                      '  # nixarchy CARRIED patch (#901): no rescanPlugins fallback. A busy shell' \
                      '  # missing the 2 s IPC timeout made it reload every plugin; the file watch' \
                      '  # (userConfigFile watchChanges) applies the write regardless.' \
                      '  omarchy-shell shell reloadConfig >/dev/null 2>&1 || true' \
                      '}')
                    substituteInPlace "$shellConfigHelper" --replace-fail "$refreshOld" "$refreshNew"

                    # Why: docs/internals/pkgs/patching.md#omarchy-shell-finds-its-instance-by-config-path-which-moves-here
                    textSizeBin=$out/share/omarchy/bin/omarchy-display-text-size
                    substituteInPlace "$textSizeBin" --replace-fail \
                      'set_terminal_size() {' \
                      "$(printf '%s\n' 'set_terminal_size() {' "$(cat ${./text-size-managed-guard.sh})")"

                    restartBin=$out/share/omarchy/bin/omarchy-restart-shell
                    substituteInPlace "$out/share/omarchy/bin/omarchy-launch-shell" \
                      --replace-fail 'run_shell() {' \
                      $'run_shell() {\n  export PATH="$OMARCHY_PATH/bin:$PATH"' \
                      --replace-fail '  shell_pid=$!' \
                      "$(printf '%s\n' '  shell_pid=$!' \
                        "  $out/bin/nixarchy-shell-session sync --pid \"\$shell_pid\" --wait 10 || logger -t omarchy-shell 'Could not synchronize the desktop environment'")"
                    substituteInPlace "$restartBin" \
                      --replace-fail 'omarchy-shell lock' "$out/bin/omarchy-shell lock" \
                      --replace-fail 'omarchy-shell shell ping' "$out/bin/omarchy-shell shell ping" \
                      --replace-fail 'session_omarchy_path=$(systemctl --user show-environment 2>/dev/null | sed -n '"'"'s/^OMARCHY_PATH=//p'"'"' | tail -n 1)' \
                      "session_omarchy_path=\$($out/bin/nixarchy-shell-session tree --if-running) || exit 1"
                    relaunchOld="hyprctl dispatch 'hl.dsp.exec_cmd(\"omarchy-launch-shell\")' >/dev/null"
                    relaunchNew=$(printf '%s\n' \
                      '# nixarchy patch (#982): relaunch on the CURRENT tree.' \
                      'nixarchy_tree=$(sed -n '"'"'s/^export OMARCHY_PATH="\(.*\)"$/\1/p'"'"' \' \
                      '  /run/current-system/etc/set-environment 2>/dev/null | tail -n 1)' \
                      'if [[ -n ''${nixarchy_tree:-} ]]; then' \
                      '  # printf, not escaped quotes: this string crosses a Nix'"'"'"'"'"'"'"'"' '"'"'"'"'"'"'"'"' string,' \
                      '  # a shell string and hyprctl'"'"'"'"'"'"'"'"'s own parser, and a backslash means' \
                      '  # something different in each. printf has no backslashes to lose.' \
                      '  hyprctl dispatch "$(printf '"'"'hl.dsp.exec_cmd("env OMARCHY_PATH=%s %s/bin/omarchy-launch-shell")'"'"' "$nixarchy_tree" "$nixarchy_tree")" >/dev/null' \
                      'else' \
                      "  hyprctl dispatch 'hl.dsp.exec_cmd(\"omarchy-launch-shell\")' >/dev/null" \
                      'fi')
                    substituteInPlace "$restartBin" --replace-fail "$relaunchOld" "$relaunchNew"

                    # No #953 kill-loop patch: quattro's omarchy-restart-shell gives each kill
                    # 30 s and then waits for the instance to be gone before relaunching.
                    readyOld='for (( attempt = 0; attempt < 20; attempt++ )); do'
                    readyNew=$(printf '%s\n' \
                      '# nixarchy CARRIED patch (#953): a plugin-heavy shell takes 30-60 s to answer.' \
                      'ready_deadline=$((SECONDS + ''${OMARCHY_SHELL_READY_TIMEOUT:-60}))' \
                      'while (( SECONDS < ready_deadline )); do')
                    substituteInPlace "$restartBin" --replace-fail "$readyOld" "$readyNew"

                    # Why: docs/internals/pkgs/patching.md#omarchy-menu-close-never-starts-dictation-1070
                    menuBin=$out/share/omarchy/bin/omarchy-menu
                    menuCloseNew=$(printf '%s\n' \
                      '# nixarchy CARRIED patch (#1070): a scripted close must not start dictation.' \
                      '    # `call` answers "unknown" with exit 0 when the menu has no dismiss(), so match the reply.' \
                      '    if [[ $(omarchy-shell shell call omarchy.menu dismiss "{}" 2>/dev/null) == ok ]]; then exit 0; fi' \
                      '    exec omarchy-shell shell hide omarchy.menu')
                    substituteInPlace "$menuBin" --replace-fail 'exec omarchy-shell shell hide omarchy.menu' "$menuCloseNew"

                    shellBin=$out/share/omarchy/bin/omarchy-shell
                    # 39d35ba sets two Qt options on the call; they are carried through.
                    qtOpts=""
                    if grep -qF 'output=$(QT_QPA_PLATFORMTHEME="" QT_NO_XDG_DESKTOP_PORTAL=1 timeout' "$shellBin"; then
                      qtOpts='QT_QPA_PLATFORMTHEME="" QT_NO_XDG_DESKTOP_PORTAL=1 '
                    fi
                    ipcOld="output=\$($qtOpts"'timeout --kill-after=1s "$ipc_timeout" qs ipc -n -p "$OMARCHY_PATH/shell" call -- "$@" 2>/dev/null)'
                    # LC_ALL: quickshell 0.3.2 writes a non-UTF-8 locale warning into the reply on stdout.
                    ipcNew=$(printf '%s\n' \
                      'session_pid=$(timeout --kill-after=1s "$ipc_timeout" @session@ pid 2>/dev/null) || fail "cannot resolve the running Omarchy shell"' \
                      'output=$(LC_ALL=C.UTF-8 @qt@timeout --kill-after=1s "$ipc_timeout" qs ipc --pid "$session_pid" call -- "$@" 2>/dev/null)')
                    ipcNew="''${ipcNew//@session@/$out/bin/nixarchy-shell-session}"
                    ipcNew="''${ipcNew//@qt@/$qtOpts}"
                    # A collected caller tree must not block live-instance discovery.
                    substituteInPlace "$shellBin" \
                      --replace-fail '[[ -n ''${OMARCHY_PATH:-} ]] || fail "OMARCHY_PATH is not set"' ':' \
                      --replace-fail '[[ -f $OMARCHY_PATH/shell/shell.qml ]] || fail "omarchy-shell config not found: $OMARCHY_PATH/shell/shell.qml"' ':'
                    substituteInPlace "$shellBin" --replace-fail "$ipcOld" "$ipcNew"
                    # Use the same display resolver for desktop and SSH callers;
                    # choosing the newest socket can target an unrelated session.
                    displayOld=$(sed -n '/^if \[\[ -z \''${WAYLAND_DISPLAY:-} ||/,/^fi$/p' "$shellBin")
                    [[ -n $displayOld ]] || { echo "Missing upstream display discovery" >&2; exit 1; }
                    substituteInPlace "$shellBin" --replace-fail "$displayOld" ':'
                    # quattro 94a8c3c then fails with no display; the session resolver needs none.
                    noDisplay=$(printf '%s\n' 'if [[ -z ''${WAYLAND_DISPLAY:-} ]]; then' '  fail "omarchy-shell is not running"' 'fi')
                    if grep -qxF 'if [[ -z ''${WAYLAND_DISPLAY:-} ]]; then' "$shellBin"; then
                      substituteInPlace "$shellBin" --replace-fail "$noDisplay" ':'
                    fi


                    # A monitor surviving a rebuild must use its own helpers,
                    # whose IPC resolver can reach either shell generation.
                    substituteInPlace "$out/share/omarchy/bin/omarchy-system-sleep-monitor" \
                      --replace-fail 'sleep_lock="$OMARCHY_PATH/bin/omarchy-system-sleep-lock"' \
                      "sleep_lock=\"$out/bin/omarchy-system-sleep-lock\"" \
                      --replace-fail 'sleep_monitor="$OMARCHY_PATH/bin/omarchy-system-sleep-monitor"' \
                      'sleep_monitor="$(readlink -f "$0")"'
                    sleepLock=$out/share/omarchy/bin/omarchy-system-sleep-lock
                    substituteInPlace "$sleepLock" \
                      --replace-fail ' omarchy-shell "$@"' " $out/bin/omarchy-shell \"\$@\""
                    if grep -qF OMARCHY_TINY "$sleepLock"; then
                      substituteInPlace "$sleepLock" \
                        --replace-fail 'if [[ ''${OMARCHY_TINY:-} == "1" ]]; then' \
                        'if false; then # Tiny is unavailable on NixOS.'
                    fi

                    # No #901 keyed-layout patch: quattro's ModuleList Repeater already uses a
                    # keyed ScriptModel (objectProp "key"), the fix that patch carried.

                    # A notification its sender closes stayed on screen -- for ever, if critical
                    # (#1032). CARRIED until omacom/omarchy fixes the same handler; --fuzz=0 so
                    # the bump that rewords it fails here. checks.session closes one and watches.
                    patch -d "$out/share/omarchy" -p1 --forward --fuzz=0 < ${
                      if closesResident then
                        ./902-notification-sender-close-resident.patch
                      else
                        ./902-notification-sender-close.patch
                    }

                    # The companion shows notifications itself while it holds a lease (#133). CARRIED until
                    # omacom/omarchy takes it; --fuzz=0 so a bump that rewords the handler fails here.
                    # Sits on 902: same file. checks.session delegates one and watches.
                    patch -d "$out/share/omarchy" -p1 --forward --fuzz=0 < ${
                      if hasRaiseReset then
                        ./903-notification-delegate.patch
                      else
                        ./903-notification-delegate-pre-rc3.patch
                    }

                    # Why: docs/internals/pkgs/patching.md#notification-history-keeps-text-for-the-newest-rows-1663
                    patch -d "$out/share/omarchy" -p1 --forward --fuzz=0 < ${./904-notification-history-text.patch}
                    substituteInPlace $out/share/omarchy/shell/plugins/notifications/Service.qml \
                      --replace-fail 'readonly property int replayCount: 6' 'readonly property int replayCount: Store.HISTORY_TEXT_ROWS'

                    # Why: docs/internals/pkgs/patching.md#user-file-migrations-1610
                    if [ -f "$out/share/omarchy/migrations/1795200237.sh" ] || [ -f "$out/share/omarchy/migrations/1795380483.sh" ]; then
                      patch -d "$out/share/omarchy" -p1 --forward --fuzz=0 < ${./1975-local-models-bar-migration.patch}
                    fi

                    # Why: docs/internals/pkgs/patching.md#nixarchy-menu-loads-synchronously-1313
                    # Only `asynchronous` changes: 39d35ba added !shell.startupDeferring to `active`.
                    loaderActive=$(grep '^        active: panelEntry.sourceUrl !== "" && ' $out/share/omarchy/shell/shell.qml)
                    substituteInPlace $out/share/omarchy/shell/shell.qml \
                      --replace-fail "$(printf '%s\n' "$loaderActive" '        asynchronous: true')" \
                        "$(printf '%s\n' "$loaderActive" '        asynchronous: panelEntry.pluginId !== "nixarchy.menu"')"

                    # Why: docs/internals/pkgs/patching.md#the-watcher-reaper-checks-the-scan-1923
                    patch -d "$out/share/omarchy" -p1 --forward --fuzz=0 < ${
                      if hasPluginScanner then
                        ./1923-reaper-check-scanner.patch
                      else if hasRescanQueue then
                        ./1923-reaper-check-155.patch
                      else
                        ./1923-reaper-check.patch
                    }
                    patch_reaper_guard
                    if grep -q '^    if (shell.pluginReloading || shell.pluginRegistry.scanning) {$' "$out/share/omarchy/shell/shell.qml"; then
                      patch -d "$out/share/omarchy" -p1 --forward --fuzz=0 < ${./1923-rescan-guard.patch}
                    fi

                    # Why: docs/internals/pkgs/patching.md#the-menu-asks-pacman-and-ignores-disabled-1301
                    substituteInPlace $out/share/omarchy/shell/plugins/menu/MenuModel.js \
                      --replace-fail "$(cat ${./1301-pkg-has.old.js})" "$(cat ${./1301-pkg-has.new.js})"

                    # The menu's own bugs, carried until omacom/omarchy fixes them (#1305).
                    # Why: docs/internals/pkgs/patching.md#the-menus-own-bugs-1305
                    # Bug 3: an override in the user's menu file copies only the keys it states.
                    substituteInPlace $out/share/omarchy/shell/plugins/menu/MenuModel.js \
                      --replace-fail '    out.push(normalizeItem(id, entry))' "$(cat ${./1305-menu-stated-keys.js})" \
                      --replace-fail '      for (var k2 in entry) merged[k2] = entry[k2]' "$(cat ${./1305-menu-merge-stated.js})"
                    # Bug 1: Right opens a submenu or follows a link, and never runs a row.
                    substituteInPlace $out/share/omarchy/shell/plugins/menu/Menu.qml \
                      --replace-fail '            if (root.dmenuActive) {' "$(cat ${./1305-menu-right-guard.js})"$'\n'"            if (root.dmenuActive) {" \
                      --replace-fail '  function activateIndex(index, fromPointer) {' "$(cat ${./1305-menu-right-enters.js})"$'\n\n'"  function activateIndex(index, fromPointer) {"
                    # Bug 2: a request the next one displaces releases its caller.
                    substituteInPlace $out/share/omarchy/shell/plugins/menu/Menu.qml \
                      --replace-fail "  function openExistingMenu(initialMenu) {"$'\n'"${lib.optionalString hasMenuAltReset "    altHeld = false\n"}    requestSerial += 1" "$(cat ${./1305-menu-release-displaced.js})"$'\n\n'"  function openExistingMenu(initialMenu) {"$'\n'"${lib.optionalString hasMenuAltReset "    altHeld = false\n"}    root.releaseDisplacedRequest()"$'\n'"    requestSerial += 1" \
                      --replace-fail "  function openDmenu(payload) {"$'\n'"    requestSerial += 1" "  function openDmenu(payload) {"$'\n'"    root.releaseDisplacedRequest()"$'\n'"    requestSerial += 1"

                    # Why: docs/internals/pkgs/patching.md#the-menu-fits-its-widest-label-1339
                    if grep -qF ', panel.roomAcross)' $out/share/omarchy/shell/plugins/menu/Menu.qml; then
                      # 3592a45 also leaves room for a vertical bar (#2281).
                      substituteInPlace $out/share/omarchy/shell/plugins/menu/Menu.qml \
                        --replace-fail '  property int cardWidth: Math.min(Style.space(root.dmenuActive ? root.dmenuWidth : (root.menuWidths[root.activeMenu] || 300)), panel.roomAcross)' "$(sed 's/panel\.width - Style\.gapsOut \* 2/panel.roomAcross/' ${./1339-menu-fit-width-menuwidths.qml})"
                    elif grep -q 'root.menuWidths\[root.activeMenu\]' $out/share/omarchy/shell/plugins/menu/Menu.qml; then
                      substituteInPlace $out/share/omarchy/shell/plugins/menu/Menu.qml \
                        --replace-fail '  property int cardWidth: Math.min(Style.space(root.dmenuActive ? root.dmenuWidth : (root.menuWidths[root.activeMenu] || 300)), panel.width - Style.gapsOut * 2)' "$(cat ${./1339-menu-fit-width-menuwidths.qml})"
                    else
                      substituteInPlace $out/share/omarchy/shell/plugins/menu/Menu.qml \
                        --replace-fail '  property int cardWidth: Math.min(root.dmenuActive ? Style.space(root.dmenuWidth) : (root.wideMenus[root.activeMenu] === true ? Style.space(520) : Style.space(300)), panel.width - Style.gapsOut * 2)' "$(cat ${./1339-menu-fit-width-155.qml})"
                    fi

                    # The plugin lives in the system profile, not /usr/lib (#1572).
                    substituteInPlace $out/share/omarchy/default/hypr/workspace-modes.lua \
                      --replace-fail '/usr/lib/omarchy-hyprland-titlebars/titlebars.so' \
                      '/run/current-system/sw/lib/omarchy-hyprland-titlebars/titlebars.so'

                    # Wear the snowflake.
                    substitute ${./menu-bar-widget.qml} \
                      $out/share/omarchy/shell/plugins/menu/BarWidget.qml \
                      --subst-var-by snowflake \
                      "${nixos-icons}/share/icons/hicolor/256x256/apps/nix-snowflake.png"

                    # Hyprforge (#1059) saves to ~/.config/hypr/hyprforge.lua; the session
                    # runs this store hyprland.lua, so the optional require belongs here.
                    # Its exact text is what Hyprforge's Connect looks for.
                    # Why: docs/internals/pkgs/patching.md#hyprforge-s-hook-lives-in-the-store-hyprland-lua
                    substituteInPlace $out/share/omarchy/config/hypr/hyprland.lua \
                      --replace-fail 'require("hypr.autostart")' \
                      $'require("hypr.autostart")\nrequire("default.hypr.require_optional").module("hypr.hyprforge") -- Hyprforge (Omarchy plugin)'

                    # Generated binds files from the Nixi companion and ai-mirror Home Manager
                    # modules, loaded when present, after the user's bindings.lua (#2331).
                    # Why: docs/internals/pkgs/patching.md#binds-files-load-point
                    substituteInPlace $out/share/omarchy/config/hypr/hyprland.lua \
                      --replace-fail 'require("default.hypr.require_optional").module("hypr.hyprforge") -- Hyprforge (Omarchy plugin)' \
                      $'require("default.hypr.require_optional").module("hypr.hyprforge") -- Hyprforge (Omarchy plugin)\nrequire("default.hypr.require_optional").module("hypr.nixi-companion-binds") -- Nixi companion keys (#2331)\nrequire("default.hypr.require_optional").module("hypr.ai-mirror-binds") -- ai-mirror kill switch (#2331)'

                    # Optional ~/.config/hypr/layouts.lua, loaded right after looknfeel (#1596).
                    # Why: docs/internals/pkgs/patching.md#layouts-load-point
                    substituteInPlace $out/share/omarchy/config/hypr/hyprland.lua \
                      --replace-fail 'require("hypr.looknfeel")' \
                      $'require("hypr.looknfeel")\nrequire("default.hypr.require_optional").module("hypr.layouts") -- nixarchy: layout settings (#1596)'

                    substituteInPlace $out/share/omarchy/config/hypr/hyprland.lua \
                      --replace-fail 'dofile((os.getenv("OMARCHY_PATH") or "/usr/share/omarchy") .. "/default/hypr/bootstrap.lua")' \
                      $'dofile((os.getenv("OMARCHY_PATH") or "/usr/share/omarchy") .. "/default/hypr/bootstrap.lua")\npackage.path = package.path .. ";" .. (os.getenv("OMARCHY_PATH") or "/usr/share/omarchy") .. "/config/?.lua" -- nixarchy: shipped defaults for a missing ~/.config/hypr file (#1950)'

                    # The default plugins' binds (#766), in the SEED, so new homes get
                    # them and nobody's edited bindings.lua is touched. Appended after
                    # upstream's last line, asserted first so a reworded seed fails here.
                    binds=$out/share/omarchy/config/hypr/bindings.lua
                    [ "$(tail -n1 "$binds")" = '-- o.bind("SUPER + PERIOD", nil, { panel = "omarchy.emojis" })' ] || {
                      echo "default-plugin binds: upstream's seed bindings.lua no longer ends where it did" >&2
                      exit 1
                    }
                    # printf, not a heredoc: docs/internals/pkgs/lessons.md#a-long-build-phase-is-one-indented-string-and-it-strips-one-indent
                    printf '%s\n' "" \
                      "-- nixarchy's own plugins (#766). The helper says so if one is turned off." \
                      'o.bind("SUPER + ALT + N", "Packages", "nixarchy-plugin nixarchy.pkg")' \
                      'o.bind("SUPER + ALT + O", "Podman", "nixarchy-plugin nixarchy.podman")' \
                      'o.bind("SUPER + ALT + P", "GitLab Pipelines", "nixarchy-plugin olafkfreund.gitlab-pipelines")' \
                      'o.bind("SUPER + CTRL + ALT + P", "GitLab Pipelines keybindings", "python3 $HOME/.config/omarchy/plugins/olafkfreund.gitlab-pipelines/menu.py keys")' \
                      'o.bind("SUPER + ALT + A", "GitHub Actions", "nixarchy-plugin olafkfreund.github-actions")' \
                      'o.bind("SUPER + CTRL + ALT + A", "GitHub Actions keybindings", "python3 $HOME/.config/omarchy/plugins/olafkfreund.github-actions/menu.py keys")' \
                      'o.bind("SUPER + ALT + H", "Herdr", "nixarchy-plugin nixarchy.herdr")' \
                      'o.bind("SUPER + ALT + V", "MicroVMs", "nixarchy-plugin nixarchy.microvm")' \
                      'o.bind("SUPER + ALT + D", "Distrobox", "nixarchy-plugin nixarchy.distrobox")' \
                      'o.bind("SUPER + ALT + E", "Dev environments", "nixarchy-plugin nixarchy.devenv")' \
                      'o.bind("SUPER + ALT + U", "Plugin browser", "nixarchy-plugin io.github.olafkfreund.nixarchy-plugin-browser")' \
                      "" \
                      "-- ai-mirror's kill switch (#773): revoke agent control and release held keys." \
                      'o.bind("SUPER + SHIFT + ESCAPE", "ai-mirror: stop agent control", "ai-mirror control off")' \
                      >>"$binds"

                    runHook postInstall
  '';

  postInstall = ''
    ${lib.optionalString hasPhone ''
      # The server `omarchy phone` pushes to the phone (#2351).
      substituteInPlace $out/share/omarchy/default/phone/omarchy_phone/device.py \
        --replace-fail '"/usr/share/omarchy-android-control/' '"${omarchy-android-control}/share/omarchy-android-control/'
    ''}
    # The install phase captures qtOpts and loaderActive from the upstream lines.
    if [[ -n $qtOpts ]] && ! grep -qxF 'output=$(LC_ALL=C.UTF-8 QT_QPA_PLATFORMTHEME="" QT_NO_XDG_DESKTOP_PORTAL=1 timeout --kill-after=1s "$ipc_timeout" qs ipc --pid "$session_pid" call -- "$@" 2>/dev/null)' "$shellBin"; then
      echo 'FAIL: #2155 IPC Qt options port lost QT_QPA_PLATFORMTHEME="" or QT_NO_XDG_DESKTOP_PORTAL=1 on the PID-based qs ipc call' >&2
      exit 1
    fi
    if [[ $loaderActive == *'!shell.startupDeferring'* ]] && ! grep -qxF '        asynchronous: panelEntry.pluginId !== "nixarchy.menu"' "$out/share/omarchy/shell/shell.qml"; then
      echo 'FAIL: #2155 menu loader port lost synchronous loading for nixarchy.menu' >&2
      exit 1
    fi

    # Nothing may ship an unprefixed desktop file. Upstream's names are the
    # names of real programs -- Zoom, Discord, Docker -- and a user who has any
    # of those packages gets a profile buildEnv refuses to construct, with a
    # message that never mentions nixarchy. The prefix is what makes that
    # impossible, so it is checked rather than assumed.
    for desktop in $out/share/applications/*.desktop; do
      case "$(basename "$desktop")" in
        omarchy-*) ;;
        *)
          echo "$(basename "$desktop") is not prefixed; it can collide with a" >&2
          echo "package of the same name in a user's profile." >&2
          exit 1
          ;;
      esac
    done

    launcherTree=$out/share/omarchy
    # 39d35ba's sortedEntries() first starts the scans it now defers.
    aliasesPatch=${./2096-app-library-aliases.patch}
    if grep -qF 'function startDeferredScans()' "$launcherTree/shell/services/AppLibrary.qml"; then
      aliasesPatch=${./2096-app-library-aliases-deferred.patch}
    fi
    patch -d "$launcherTree" -p1 --forward --fuzz=0 < "$aliasesPatch"
    # quattro 1bc13ea puts a --help line above the block this patch replaces.
    webappPatch=${./2113-webapp-remove.patch}
    if grep -qF 'exec omarchy webapp install --help' "$launcherTree/bin/omarchy-webapp-install"; then
      webappPatch=${./2113-webapp-remove-help.patch}
    fi
    # f327c2d's remove-all keeps the apps named in a file (#2432).
    if grep -qF -- '--keep-listed' "$launcherTree/bin/omarchy-webapp-remove-all"; then
      webappPatch=${./2113-webapp-remove-keep.patch}
    fi
    patch -d "$launcherTree" -p1 --forward --fuzz=0 --no-backup-if-mismatch < "$webappPatch"
    # By substitution, not in the patch: quattro e82480c rewrote the lines around these (#2281).
    places=$(grep -oF '$HOME/.local/share/' "$launcherTree/bin/omarchy-webapp-install" | wc -l || true)
    [ "$places" = 6 ] || { echo "omarchy-webapp-install names ~/.local/share in $places places, not 6: read the new ones" >&2; exit 1; }
    substituteInPlace $out/share/omarchy/bin/omarchy-webapp-install \
      --replace-fail 'ICON_DIR="$HOME/.local/share/' $'# shellcheck source=/dev/null\nsource \'@launcher-aliases@\'\ndata_home=$(desktop_data_home)\nICON_DIR="$data_home/' \
      --replace-fail '$HOME/.local/share/' '$data_home/'
    removalCommands=("$launcherTree/bin/omarchy-webapp-remove"{,-all})
    substituteInPlace "$launcherTree/shell/services/desktop-entries.sh" "''${removalCommands[@]}" \
      --replace-fail '@stock-applications@' "$launcherTree/applications"
    substituteInPlace "$launcherTree/shell/services/desktop-entries.sh" "$launcherTree/bin/omarchy-refresh-applications" \
      "$launcherTree/bin/omarchy-remove-service-microsoft" \
      "$launcherTree/bin/omarchy-webapp-install" "$launcherTree/bin/omarchy-remove-launcher-entry" "''${removalCommands[@]}" \
      --replace-fail '@launcher-aliases@' '${launcherAliases}'

    # Why: docs/internals/pkgs/patching.md#the-greeter-follows-the-omarchy-theme-1927
    patch -d "$out/share/sddm/themes/omarchy" -p1 --forward --fuzz=0 < ${./1927-greeter-theme.patch}
    install -m644 ${./greeter/Tinted.qml} "$out/share/sddm/themes/omarchy/Tinted.qml"
    ln -s /var/lib/nixarchy-greeter/out/current/theme.conf "$out/share/sddm/themes/omarchy/theme.conf.user"

    ${lib.optionalString hasVoice ''
      voice=$out/share/omarchy/default/voice/omarchy_voice
      # Voice runs the system's pipewire, whose modules NixOS links under the system
      # profile, and desktop entries live in XDG_DATA_DIRS, not /usr (#2191).
      substituteInPlace "$voice/audio.py" \
        --replace-fail '"/usr/lib/pipewire-0.3/' '"/run/current-system/sw/lib/pipewire-0.3/' \
        --replace-fail '"/usr/lib/spa-0.2/' '"/run/current-system/sw/lib/spa-0.2/'
      # Omi's own voice and hearing, for when they are packaged (#2468). Until then
      # neither file is there, and it uses the voice server the person set up.
      if [ -e "$voice/speech.py" ]; then
        substituteInPlace "$voice/speech.py" --replace-fail '"/usr/share/omarchy-voice"' '"/run/current-system/sw/share/omarchy-voice"'
      fi
      if [ -e "$voice/hearing.py" ]; then
        substituteInPlace "$voice/hearing.py" \
          --replace-fail '"/usr/lib/omarchy-speech/' '"/run/current-system/sw/lib/omarchy-speech/' \
          --replace-fail '"/usr/share/omarchy-speech"' '"/run/current-system/sw/share/omarchy-speech"'
      fi
      substituteInPlace "$voice/brain.py" --replace-fail \
        "$(printf '%s\n' '    Path("/usr/local/share/applications"),' '    Path("/usr/share/applications"),')" \
        '    *(Path(d) / "applications" for d in os.environ.get("XDG_DATA_DIRS", "").split(":") if d),'
      if grep -n '/usr/' "$voice"/*.py; then
        echo "omarchy: Omarchy Voice names /usr above; patch it for NixOS (#2191)" >&2
        exit 1
      fi
    ''}
    ${lib.optionalString hasRegionSwitch ''
      printf '%s\n' '#!/bin/bash' '# omarchy:summary=Report why Omarchy edition switching is unavailable' \
        'echo "The Arch mirror and provisioning switch is unavailable on NixOS." >&2' 'exit 1' \
        > "$out/share/omarchy/bin/omarchy-region-set"
    ''}
    ${lib.optionalString hasClaudeExtensionGrant ''
      bin=$out/share/omarchy/bin
      substituteInPlace "$bin/omarchy-agent-account-add" \
        --replace-fail "$(printf '%s\n' \
          '  # A Claude subscription brings the Claude browser extension with it. The' \
          '  # installer is passwordless through etc/sudoers.d/omarchy-chromium-claude' \
          '  # and does nothing once the extension is seeded.' \
          '  if [[ $provider == "claude" ]]; then' \
          '    interruptible omarchy-install-chromium-claude </dev/null >/dev/null 2>&1 || true' \
          '  fi')" ""
      printf '%s\n' '#!/bin/bash' '# omarchy:summary=Show the declarative Chromium extension configuration for Claude' \
        'echo "Add the Claude extension to your NixOS configuration, then rebuild:" >&2' \
        'echo "  programs.chromium.enable = true;" >&2' \
        'echo "  programs.chromium.extensions = [ \"fcoeoabgfenejglbffodgkkbkcdhcgfn\" ];" >&2' \
        > "$bin/omarchy-install-chromium-claude"
    ''}
    ${lib.optionalString hasBrowserPrewarm ''
      tree=$out/share/omarchy
      rm "$tree/default/systemd/user/omarchy-browser-prewarm.service"
      autostart=$tree/default/hypr/autostart.lua
      system=$tree/bin/omarchy-system
      prewarmComment=$(printf '%s\n' \
        '  -- The hidden browser keeps the environment it starts with all session, and a' \
        '  -- queued command may need the browser closed, so it starts after both and' \
        '  -- out of the way of the first frame.')
      if grep -qF -- "$(head -n 1 <<<"$prewarmComment")" "$autostart"; then
        substituteInPlace "$autostart" \
          --replace-fail "$(grep 'omarchy-browser-prewarm.service' "$autostart")" \
          '  hl.exec_cmd("dbus-update-activation-environment --systemd --all; omarchy-provision-next-boot")'
        substituteInPlace "$autostart" --replace-fail "$prewarmComment" ""
      else
        # 39d35ba publishes the environment in its own call; only the prewarm goes.
        substituteInPlace "$autostart" \
          --replace-fail "$(grep 'omarchy-browser-prewarm.service' "$autostart")" \
          '  hl.exec_cmd("omarchy-provision-next-boot")'
      fi
      grep -qF 'omarchy-provision-next-boot' "$autostart" || {
        echo 'FAIL: #2155 browser prewarm port lost omarchy-provision-next-boot in autostart.lua' >&2
        exit 1
      }
      substituteInPlace "$system" \
        --replace-fail "$(grep 'omarchy-browser-prewarm.service' "$system")" "" \
        --replace-fail "$(printf '%s\n' \
          '  # Proceed as soon as apps exit, with a bound for unresponsive windows. The' \
          '  # hidden browser outlives its windows, so it is stopped alongside them.')" \
        '  # Proceed as soon as apps exit, with a bound for unresponsive windows.'
      printf '%s\n' '#!/bin/bash' '# omarchy:summary=Report why browser prewarming is disabled' \
        '# omarchy:args=[--quiet|--force]' \
        'echo "Browser prewarming is disabled on NixOS." >&2' \
        > "$tree/bin/omarchy-restart-browser"
      printf '%s\n' '#!/bin/bash' '# omarchy:summary=Report why browser prewarming is disabled' \
        '# omarchy:hidden=true' \
        'echo "Browser prewarming is disabled on NixOS." >&2' \
        > "$tree/bin/omarchy-launch-browser-prewarm"
      if [ -f "$tree/bin/omarchy-cmd-browser-prewarm-stop" ]; then
        printf '%s\n' '#!/bin/bash' '# omarchy:summary=Report why browser prewarming is disabled' \
          '# omarchy:hidden=true' \
          'echo "Browser prewarming is disabled on NixOS." >&2' \
          > "$tree/bin/omarchy-cmd-browser-prewarm-stop"
      fi
    ''}

    # Memory tuning writes /etc, Chromium policy and the kernel command line with sudo;
    # here it is configuration (#2281).
    ${lib.optionalString (builtins.pathExists "${src}/bin/omarchy-update-memory") ''
      printf '%s\n' '#!/bin/bash' '# omarchy:summary=Not used on NixOS: memory tuning is part of your configuration (#2281)' \
        'echo "omarchy-update-memory: on NixOS, zram and memory tuning come from your configuration (zramSwap.*, boot.kernel.sysctl, boot.kernelParams). Change it there, then apply it with nixarchy-apply." >&2' \
        'exit 1' > "$out/share/omarchy/bin/omarchy-update-memory"
    ''}

    ${lib.optionalString hasOnePasswordBrowserRestart ''
      substituteInPlace "$out/share/omarchy/bin/omarchy-install-service-1password" \
        --replace-fail "$(printf '%s\n' \
          '# The browser only picks up the extension when it starts.' \
          'if ! omarchy-runs-browser; then' \
          '  omarchy-restart-browser --quiet && exit 0' \
          'elif gum confirm "Restart your browser now to load the 1Password extension?"; then' \
          '  omarchy-restart-browser --force && exit 0' \
          'fi' "" 'echo "Restart your browser to load the extension."')" ""
    ''}

    # Package the quattro greetd greeter assets and entry point (#1991).
    ${lib.optionalString hasSplashGreeter ''source ${./greetd-script-ports.sh} "$out/share/omarchy/bin"''}
    install -d "$out/share/omarchy/default/splash/ui"
    install -m644 ${greeterSrc}/default/splash/greeter.lua "$out/share/omarchy/default/splash/greeter.lua"
    for f in Eye.qml Keyboard.qml Layouts.qml Lock.qml Logo.qml Password.qml Splash.qml SplashColors.qml greeter.qml; do
      install -m644 "${greeterSrc}/default/splash/ui/$f" "$out/share/omarchy/default/splash/ui/$f"
    done
    substituteInPlace "$out/share/omarchy/default/splash/greeter.lua" \
      --replace-fail '/usr/share/omarchy/default/splash/ui/greeter.qml' \
      "$out/share/omarchy/default/splash/ui/greeter.qml"
    substituteInPlace "$out/share/omarchy/default/splash/ui/greeter.qml" \
      --replace-fail 'readonly property var session: ["/usr/share/omarchy/default/splash/login-session"]' \
      'readonly property var session: [Quickshell.env("OMARCHY_GREETER_SESSION") ?? ""]' \
      --replace-fail 'path: "/var/lib/omarchy/login/colors"' \
      'path: Quickshell.env("OMARCHY_GREETER_COLORS") ?? ""'
    substituteInPlace "$out/share/omarchy/default/splash/ui/Splash.qml" \
      --replace-fail 'file:///usr/share/fonts/noto/NotoSansMono-Regular.ttf' \
      "file://${dejavu_fonts}/share/fonts/truetype/DejaVuSansMono.ttf"
    install -d "$out/libexec"
    ${lib.optionalString (!hasSddm) ''
      install -Dm644 ${sddmSrc}/default/sddm/hyprland.lua "$out/share/omarchy/default/sddm/hyprland.lua"
    ''}
    ${
      if hasSddmRecover then
        ''
          ln -s ../share/omarchy/bin/omarchy-system-sddm-recover "$out/libexec/nixarchy-sddm-recover"
        ''
      else
        lib.optionalString hasSplashGreeter ''
          install -m755 ${sddmRecoverSrc}/bin/omarchy-system-sddm-recover "$out/libexec/nixarchy-sddm-recover"
          patchSddmRecover "$out/libexec/nixarchy-sddm-recover"
          patchShebangs "$out/libexec/nixarchy-sddm-recover"
        ''
    }
    substitute ${greetdLauncher} "$out/libexec/nixarchy-greetd" \
      --replace-fail '@bash@' "${bash}" \
      --replace-fail '@hyprland@' "${hyprland}" \
      --replace-fail '@quickshell@' "${quickshell}" \
      --replace-fail '@coreutils@' "${coreutils}" \
      --replace-fail '@greeterLua@' "$out/share/omarchy/default/splash/greeter.lua"
    chmod 0755 "$out/libexec/nixarchy-greetd"
    ${lib.optionalString hasChromiumClaude ''
      # Its installer writes /usr/share as root, so a Claude sign-in would raise polkit (#2070).
      # Last, and skipped when gone: edge's carry removes the same block earlier, with its comment.
      bin=$out/share/omarchy/bin
      if grep -qF 'interruptible omarchy-install-chromium-claude' "$bin/omarchy-agent-account-add"; then
        substituteInPlace "$bin/omarchy-agent-account-add" \
          --replace-fail 'interruptible omarchy-install-chromium-claude </dev/null >/dev/null 2>&1 || true' ':'
      fi
    ''}
  '';

  # Upstream ships `#!/bin/bash`, which does not exist on NixOS.
  postFixup = ''
    # patch backs up every file a hunk lands at an offset; upstream ships no .orig (#2258).
    find $out/share/omarchy -name '*.orig' -type f -delete
    patchShebangs $out/share/omarchy/bin
    ${lib.optionalString hasPluginScanner ''
      # PluginRegistry.qml executes it directly; /usr/bin/perl does not exist here.
      patchShebangs $out/share/omarchy/shell/services/scan-plugins
      grep -q '^#!/nix/store/.*/perl$' $out/share/omarchy/shell/services/scan-plugins
    ''}
  '';

  passthru = {
    chromeExtensionsPolicy = isEdge;
    inherit
      runtimeDeps
      hasQtengine
      hasFiles
      hasOmaview
      hasPhone
      hasPlain
      basePackages
      preinstallsMoonlight
      ;
    fileManagerDesktop = if hasFiles then "folio.desktop" else null;
    mediaViewerDesktop = if hasOmaview then "omaview.desktop" else null;
    fileManager = if hasFiles then folio else null;
    fileChooserPortal = hasFiles;
    editorDesktop = if hasPlain then "plain.desktop" else "nvim.desktop";
    pdfViewer = if hasPapers then papers else evince;
    pdfDesktop = if hasPapers then "org.gnome.Papers.desktop" else "org.gnome.Evince.desktop";
    userMigrations = callPackage ./user-migrations.nix {
      omarchy = finalAttrs.finalPackage;
    };

    # The desktop shell this build actually uses, so it can be asserted on
    # (#528). flake.nix pins it to a FLOOR: on a nixpkgs shipping quickshell
    # below 0.3.1 the argument is overridden, because 0.3.0's session lock
    # reaches qFatal when screens sleep while locked and leaves the machine
    # with nowhere to type a password.
    #
    # Exposed because `pkgs.quickshell` is the wrong place to look and would
    # give the wrong answer: the floor is deliberately scoped to this package
    # rather than applied as an overlay, so that a user's own quickshell is
    # left exactly as their nixpkgs has it. The version the SESSION launches
    # is this one, and until now nothing could see it.
    inherit quickshell;
  };

  meta = {
    description = "Omarchy desktop environment, vendored for NixOS";
    longDescription = ''
      The upstream basecamp/omarchy tree packaged as-is: 438 shell commands,
      a QuickShell desktop shell, 22 themes, and the Hyprland Lua defaults.
      Vendored rather than reimplemented so that tracking an upstream release
      is a source bump instead of a re-port.
    '';
    homepage = "https://omarchy.org";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "omarchy";
  };
})
