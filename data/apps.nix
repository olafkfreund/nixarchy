# Every app Omarchy's Install menu offers, mapped to how NixOS installs it.
#
# The ids and labels come from upstream's own
# default/omarchy/omarchy-menu.jsonc; the right-hand side is the curated part
# and is the only place in this repo that needs a human when upstream adds an
# app. build.yml and omarchy.yml both compare this file against that menu and
# fail on anything unmapped, so the list cannot rot silently.
#
# Per-app fields:
#   label      Shown in the generated template and the menu.
#   category   Groups rows in the template; matches the menu's own grouping.
#   attr       nixpkgs attribute, for apps that are only a package.
#   option     NixOS option path for apps that are a module rather than a
#              package. `settings` is merged HERE, which is what makes
#              `apps._1password.settings.polkitPolicyOwners` land in the right
#              place. An app with an `option` must NOT also set `attr`: the
#              module owns installing its own package.
#   unfree     Marks a package nixpkgs licenses as unfree. nixarchy defaults
#              allowUnfree on, so this is a note in the template rather than a
#              build failure nobody can read -- it still matters to anyone who
#              turns the default back off.
#   note       Anything a reader would otherwise have to discover the hard way.
#   preinstall Omarchy installs this app by default; on by default here through
#              omarchyApps.enable, which follows preinstalls (#1572).
#   needsOmarchy  A passthru flag of the Omarchy package. Where the pin's is not
#              true, enabling the app installs nothing and warns.
#   arch       Upstream's Arch package name. Kept solely so the CI cross-check
#              can match rows; nothing at runtime reads it.
{
  # ── Browsers ────────────────────────────────────────────────────────────
  brave = {
    menuId = "install.browser.brave";
    label = "Brave";
    category = "Browser";
    unavailable = "nixpkgs removed Brave on 2026-11-03 over security issues nobody could unblock; Chrome, Chromium, Zen and Firefox remain.";
    arch = "brave-bin";
  };
  chrome = {
    menuId = "install.browser.chrome";
    label = "Chrome";
    category = "Browser";
    attr = "google-chrome";
    unfree = true;
    arch = "google-chrome";
  };
  edge = {
    menuId = "install.browser.edge";
    label = "Edge";
    category = "Browser";
    attr = "microsoft-edge";
    unfree = true;
    arch = "microsoft-edge-stable-bin";
  };
  firefox = {
    menuId = "install.browser.firefox";
    label = "Firefox";
    category = "Browser";
    option = [
      "programs"
      "firefox"
    ];
    arch = "firefox";
    note = "A NixOS module, so policies and extensions are declarative too.";
  };
  ladybird = {
    menuId = "install.browser.ladybird";
    label = "Ladybird";
    category = "Browser";
    attr = "ladybird";
    arch = "ladybird-bin";
  };

  # ── Media (Omarchy 237a63e, #2281) ─────────────────────────────────────
  audacity = {
    menuId = "install.media.audacity";
    edge = "only";
    label = "Audacity";
    category = "Media";
    attr = "audacity";
    arch = "audacity";
  };
  blender = {
    menuId = "install.media.blender";
    edge = "only";
    label = "Blender";
    category = "Media";
    attr = "blender";
    arch = "blender";
  };
  kdenlive = {
    menuId = "install.media.kdenlive";
    edge = "only";
    label = "Kdenlive";
    category = "Media";
    attr = "kdePackages.kdenlive";
    arch = "kdenlive";
  };
  obs = {
    menuId = "install.media.obs";
    edge = "only";
    label = "OBS Studio";
    category = "Media";
    attr = "obs-studio";
    binary = "obs";
    arch = "obs-studio";
  };
  pinta = {
    menuId = "install.media.pinta";
    edge = "only";
    label = "Pinta";
    category = "Media";
    attr = "pinta";
    arch = "pinta";
  };

  # ── Editors ─────────────────────────────────────────────────────────────
  vscode = {
    menuId = "install.editor.vscode";
    label = "VSCode";
    category = "Editor";
    attr = "vscode";
    unfree = true;
    arch = "visual-studio-code-bin";
  };
  cursor = {
    menuId = "install.editor.cursor";
    label = "Cursor";
    category = "Editor";
    attr = "code-cursor";
    unfree = true;
    arch = "cursor-bin";
  };
  zed = {
    menuId = "install.editor.zed";
    label = "Zed";
    category = "Editor";
    attr = "zed-editor";
    arch = "zed";
  };
  helix = {
    menuId = "install.editor.helix";
    label = "Helix";
    category = "Editor";
    attr = "helix";
    arch = "helix";
  };
  emacs = {
    menuId = "install.editor.emacs";
    label = "Emacs";
    category = "Editor";
    attr = "emacs";
    arch = "omarchy-emacs";
  };
  vim = {
    menuId = "install.editor.vim";
    label = "Vim";
    category = "Editor";
    attr = "vim";
    arch = "vim";
  };
  sublime = {
    menuId = "install.editor.sublime";
    label = "Sublime Text";
    category = "Editor";
    # nixpkgs marks sublimetext4 broken -- "Packages, including core ones, do
    # not run without plug-in host depending on insecure OpenSSL" -- and
    # enabling it aborts the whole rebuild rather than failing on its own.
    unavailable = "nixpkgs marks sublimetext4 broken over an insecure OpenSSL dependency; enabling it fails the rebuild. Zed and VSCode are in the catalogue.";
    arch = "sublime-text-4";
  };

  # ── Terminals ───────────────────────────────────────────────────────────
  # foot already ships in the base session, but its Install row still exists
  # upstream and has to be mapped or it stays wired to pacman. Enabling it is
  # harmless: systemPackages is a set.
  foot = {
    menuId = "install.terminal.foot";
    label = "Foot";
    category = "Terminal";
    attr = "foot";
    arch = "foot";
  };
  alacritty = {
    menuId = "install.terminal.alacritty";
    label = "Alacritty";
    category = "Terminal";
    attr = "alacritty";
    arch = "alacritty";
  };
  ghostty = {
    menuId = "install.terminal.ghostty";
    label = "Ghostty";
    category = "Terminal";
    attr = "ghostty";
    arch = "ghostty";
  };
  kitty = {
    menuId = "install.terminal.kitty";
    label = "Kitty";
    category = "Terminal";
    attr = "kitty";
    arch = "kitty";
  };

  # ── Services ────────────────────────────────────────────────────────────
  _1password = {
    menuId = "install.service.1password";
    label = "1Password";
    category = "Service";
    option = [
      "programs"
      "_1password-gui"
    ];
    arch = "1password";
    unfree = true;
    note = ''
      Needs the module, not the package: unlocking requires a setuid helper
      that only programs._1password-gui installs. Set
      `settings.polkitPolicyOwners = [ "yourname" ]`.
    '';
  };
  dropbox = {
    menuId = "install.service.dropbox";
    label = "Dropbox";
    category = "Service";
    # A package, not a module: nixpkgs has no services.dropbox option, despite
    # dropbox being a daemon on other distros.
    attr = "dropbox";
    unfree = true;
    arch = "dropbox";
  };
  # quattro's Install > Service > Slack (#1278).
  slack = {
    menuId = "install.service.slack";
    label = "Slack";
    category = "Service";
    attr = "slack";
    unfree = true;
    arch = "slack-desktop";
  };
  signal = {
    menuId = "install.service.signal";
    label = "Signal";
    category = "Service";
    attr = "signal-desktop";
    arch = "signal-desktop";
  };
  spotify = {
    edge = "absent";
    menuId = "install.service.spotify";
    label = "Spotify";
    category = "Service";
    attr = "spotify";
    unfree = true;
    arch = "spotify";
  };
  bitwarden = {
    menuId = "install.service.bitwarden";
    label = "Bitwarden";
    category = "Service";
    attr = "bitwarden-desktop";
    arch = "bitwarden";
  };
  nordvpn = {
    menuId = "install.service.nordvpn";
    label = "NordVPN";
    category = "Service";
    attr = "nordvpn";
    unfree = true;
    arch = "nordvpn-bin";
  };

  # ── Gaming ──────────────────────────────────────────────────────────────
  steam = {
    menuId = "install.gaming.steam";
    label = "Steam";
    category = "Gaming";
    option = [
      "programs"
      "steam"
    ];
    unfree = true;
    arch = "steam";
    note = "A module, not a package: Steam needs an FHS wrapper to run at all.";
  };
  lutris = {
    menuId = "install.gaming.lutris";
    label = "Lutris";
    category = "Gaming";
    attr = "lutris";
    arch = "lutris";
  };
  moonlight = {
    menuId = "install.gaming.moonlight";
    label = "Moonlight";
    category = "Gaming";
    attr = "moonlight-qt";
    arch = "moonlight-qt";
  };
  heroic = {
    menuId = "install.gaming.heroic";
    label = "Heroic (Epic Games)";
    category = "Gaming";
    attr = "heroic";
    arch = "heroic-games-launcher-bin";
  };
  epic = {
    menuId = "install.gaming.epic";
    label = "Epic Games";
    category = "Gaming";
    attr = "epic-games-launcher";
    unfree = true;
    arch = "epic-games-launcher-bin";
  };
  retroarch = {
    menuId = "install.gaming.retroarch";
    label = "RetroArch";
    category = "Gaming";
    # Not plain `pkgs.retroarch`: that is `retroarch-with-cores` built with no
    # cores at all, so it installs cleanly and then emulates nothing.
    attr = "retroarch";
    ours = true;
    arch = "retroarch";
    note = ''
      Ships 13 free cores. For more -- including snes9x, genesis-plus-gx, mame
      and dolphin, which nixpkgs marks unfree -- set allowUnfree and override
      the package:
        apps.retroarch.package =
          pkgs.retroarch.withCores (c: [ c.snes9x c.mame c.dolphin ]);
    '';
  };
  xbox-controllers = {
    menuId = "install.gaming.xbox-controllers";
    label = "Xbox Controllers";
    category = "Gaming";
    option = [
      "hardware"
      "xpadneo"
    ];
    # Both pins' menu rows name xpadneo first, before xpadneo-dkms (#2147).
    arch = "xpadneo";
    note = "A kernel driver, so it is a hardware option rather than a package.";
  };

  # ── AI ──────────────────────────────────────────────────────────────────
  lm-studio = {
    menuId = "install.ai.lm-studio";
    label = "LM Studio";
    category = "AI";
    attr = "lmstudio";
    unfree = true;
    arch = "lmstudio-bin";
  };
  superwhisper = {
    label = "Superwhisper";
    category = "AI";
    attr = "superwhisper";
    ours = true;
    unfree = true;
    prebuilt = true;
    note = "Installs only after you choose it as the dictation engine in Setup. Proprietary software; enable allowUnfree to use it.";
  };
  # `prebuilt` keeps the three out of the public cache: their models are large,
  # and their publishers host them (#2468).
  offline-voice = {
    label = "Offline voice";
    category = "AI";
    attr = "offline-voice";
    ours = true;
    needsOmarchy = "hasOfflineVoice";
    prebuilt = true;
    note = "Lets Omarchy's assistant speak English and hear 14 languages on this machine, with no voice server. About 415 MB.";
  };
  omarchy-dictation = {
    label = "Omarchy Dictation";
    category = "AI";
    attr = "omarchy-dictation";
    ours = true;
    needsOmarchy = "hasDictate";
    prebuilt = true;
    note = "Dictation that runs on this machine only. Choose it in Setup > Dictation > Engine, which turns this on. About 480 MB.";
  };
  hex = {
    label = "Hex";
    category = "AI";
    attr = "hex-dictation";
    ours = true;
    prebuilt = true;
    note = "Dictation by Anomaly. Choose it in Setup > Dictation > Engine, which turns this on and downloads its speech model.";
  };

  # ── Development ─────────────────────────────────────────────────────────
  php = {
    menuId = "install.development.php.php";
    label = "PHP";
    category = "Development";
    attr = "php";
    arch = "php";
  };
  symfony = {
    menuId = "install.development.php.symfony";
    label = "Symfony";
    category = "Development";
    attr = "symfony-cli";
    unfree = true;
    arch = "symfony-cli";
  };

  # ── No nixpkgs equivalent ───────────────────────────────────────────────
  # Listed so the CI cross-check stays honest and so the menu can say WHY a
  # row is gone rather than silently dropping it. `unavailable` entries
  # generate no option and no template row.
  minecraft = {
    menuId = "install.gaming.minecraft";
    label = "Minecraft";
    category = "Gaming";
    # nixpkgs removed `minecraft` as broken and its own error message says
    # to use prismlauncher, so this is nixpkgs' recommendation rather than a
    # substitution invented here.
    attr = "prismlauncher";
    arch = "minecraft-launcher";
  };
  zen = {
    menuId = "install.browser.zen";
    label = "Zen";
    category = "Browser";
    # Upstream's own flake, not a derivation here: it tracks Zen's releases
    # far more closely than we could.
    attr = "zen-browser";
    ours = true;
    # Upstream ships a built binary and the derivation patches it, so a user
    # who installs this downloads it either way -- from us or from Zen. The
    # 394 MiB it costs nixarchy.cachix.org buys nobody a build (#725).
    prebuilt = true;
    arch = "zen-browser-bin";
  };
  brave-origin = {
    menuId = "install.browser.brave-origin";
    label = "Brave Origin";
    category = "Browser";
    unavailable = "Brave's managed build is AUR-only with no published source, and nixpkgs has since removed stock Brave too.";
    arch = "brave-origin-bin";
  };
  chatgpt = {
    menuId = "install.ai.chatgpt";
    label = "ChatGPT Desktop";
    category = "AI";
    attr = "chatgpt";
    unfree = true;
    arch = "openai-codex-desktop";
  };
  amp-desktop = {
    # nixpkgs has amp-cli, the terminal agent, and not this Electron app;
    # mapping the CLI would install a different thing.
    menuId = "install.ai.amp";
    label = "Amp Desktop";
    category = "AI";
    unavailable = "Amp Desktop is an AUR binary with no nixpkgs package; the Amp CLI is in nixpkgs as amp-cli.";
    arch = "amp-desktop-bin";
  };
  amp-cli = {
    menuId = "install.ai.cli.amp";
    label = "Amp CLI";
    category = "AI";
    attr = "amp-cli";
    arch = "amp-cli";
  };
  notion-desktop = {
    # nixpkgs' notion-app builds only for aarch64-darwin, so there is nothing
    # to map on NixOS. Install > Web App reaches Notion's site.
    menuId = "install.service.notion";
    label = "Notion";
    category = "Utility";
    unavailable = "Notion's desktop app has no Linux package in nixpkgs; its notion-app is macOS-only.";
    arch = "notion-desktop";
  };
  # Quattro gives these terminal agents CLI install rows. `edge` gates only
  # the menu row; the app selection remains available on the stable pin.
  claude-code = {
    menuId = "install.ai.cli.claude";
    label = "Claude Code";
    category = "AI";
    attr = "claude-code";
    arch = "claude-code";
    # Anthropic's licence is not a free-software licence; nixpkgs marks the
    # package unfree, and an entry without this flag fails to evaluate for a
    # user who has not set allowUnfree.
    unfree = true;
  };
  # #774. Not a default and not in defaultPluginSet: the closure is 7.2 GiB,
  # measured (`nix path-info -Sh` on omarchy-voice 2.4.0, #1147; 6.7 GiB on
  # 0.3.0), which is where whisper and the Piper models land. The issue estimated "about 1 GiB" and
  # that was out by a factor of six, which is the whole argument for this being
  # a row somebody picks rather than something every machine carries.
  #
  # `option` is the PREFIX, as everywhere in this file -- the writer appends
  # .enable. programs, not services: upstream's is a Home Manager module
  # (nix/hm-module.nix:30), checked rather than assumed, because a row naming
  # an option that does not exist writes configuration that will not build.
  omarchy-voice = {
    # No menuId, like codex and opencode above: a menuId must name a row that
    # exists in upstream's menu, and there is no install.ai submenu -- the
    # build says so ("upstream menu has no rows: install.ai.voice") rather than
    # producing a menu with a dead entry. Voice is found through
    # Install > Search, which is where the front page points anyway.
    label = "Voice";
    category = "AI";
    option = [
      "programs"
      "nixarchy"
      "voice"
    ];
    note = ''
      Speech into desktop actions. 7.2 GiB installed, most of it whisper and
      the Piper voice models. Desktop control, the wake word and notification
      logging each start off; turn on what you want in
      `programs.omarchy-voice`.
    '';
  };

  codex = {
    menuId = "install.ai.cli.codex";
    label = "Codex";
    category = "AI";
    attr = "codex";
    arch = "openai-codex";
    # Apache-2.0. Not unfree, unlike the ChatGPT desktop app above, which is a
    # different piece of software from the same vendor.
  };

  opencode = {
    menuId = "install.ai.cli.opencode";
    label = "OpenCode";
    category = "AI";
    attr = "opencode";
    arch = "opencode";
    # Absent from this catalogue until now, which was an oversight rather than
    # a decision: omarchy-default-agent already maps `opencode` to this exact
    # attribute and installs it through nixarchy-pkg-add, and
    # programs.nixarchy.localAi installs it too. It was reachable both ways and
    # listed in neither menu -- the only agent in the tree that could not be
    # browsed to, and the one modules/local-ai.nix calls "the better agent".
  };
  gemini-cli = {
    label = "Gemini CLI";
    category = "AI";
    attr = "gemini-cli";
    # Apache-2.0.
    #
    # Worth knowing before you rely on this one: nixpkgs is a long way behind
    # upstream here. On 2026-09-05 both the old and the new nixpkgs pin carried
    # 0.47.0 while upstream had shipped 0.58.0 -- eleven minor versions, and a
    # gap no pin bump closes, because it is nixpkgs itself that is stale. The
    # other three track upstream within days.
  };
  antigravity = {
    # The marker gates the menu row only; quattro moved it under AI > Desktop.
    menuId = "install.ai.desktop.antigravity";
    arch = "antigravity";
    label = "Antigravity";
    category = "AI";
    attr = "antigravity";
    unfree = true;
  };
  # #942. `option`, not `attr`: installing the package alone is what this row
  # did before, and it left dictation silently dead -- no daemon, no config, no
  # model, so F9 and Super+Ctrl+X fired into nothing. The module behind this
  # option turns on home-manager's `services.voxtype`, which writes the unit
  # with a stable ExecStart and fetches the model.
  #
  # `binary`, because an `option` app has no `attr` for `appBinary` to read a
  # mainProgram from, and without it the generated row's `command -v` test
  # would name `dictation` -- a command that does not exist. That field did
  # nothing at all until #942; see modules/apps.nix's appBinary.
  dictation = {
    # quattro moved dictation to Setup > Default > Dictation; Voxtype is the
    # row this option provides. Newer pins have it at setup.dictation.engine.voxtype,
    # which menuIdOf in modules/apps.nix follows (#2281).
    menuId = "setup.default.dictation.voxtype";
    label = "Dictation";
    category = "AI";
    option = [
      "programs"
      "nixarchy"
      "dictation"
    ];
    arch = "voxtype-bin";
    binary = "voxtype";
    note = ''
      Hold F9 to dictate, or toggle with Super+Ctrl+X. Downloads a ~150 MB
      whisper model on first activation, into your own data directory rather
      than the store. `~/.config/voxtype/config.toml` is seeded once and is
      then yours to edit.
    '';
  };
  grok-bot = {
    menuId = "install.ai.grok-bot";
    label = "Grok Bot";
    category = "AI";
    # Removed in #1201. The entry stays so upstream's row says why it is
    # gone, and so an apps.nix that still enables it warns instead of failing.
    unavailable = "Removed from nixarchy: an unfree Electron build pinned to a Cursor CDN commit with no update path.";
    arch = "grok-bot";
  };
  t3-code = {
    # The row arrived in Omarchy 4.0.3, exactly as the note that stood here
    # predicted: "the menu row returns when the omarchy input is bumped". It
    # did, and the bump's own gate is what noticed.
    menuId = "install.ai.t3-code";
    label = "T3 Code";
    category = "AI";
    attr = "t3code";
    arch = "t3code-bin";
  };
  openclaw = {
    # New in Omarchy 4.0.3.
    #
    # nixpkgs' `openclaw` is the right package and that was checked rather
    # than assumed, because the name is shared: there is a well-known
    # Captain Claw reimplementation by that name, and mapping it would have
    # installed a platformer to someone asking for an AI agent. nixpkgs
    # describes this one as "Self-hosted, open-source AI assistant/agent"
    # with homepage openclaw.ai, which is what upstream's
    # omarchy-install-ai-openclaw fetches with `omarchy-pkg-add openclaw`.
    #
    # This is the `hey` trap in the hey-cli entry below, one release later.
    menuId = "install.ai.openclaw";
    label = "OpenClaw";
    category = "AI";
    attr = "openclaw";
    arch = "openclaw";
  };
  omawrite = {
    # No menuId: Omarchy has no install row for its own applications -- upstream
    # installs omawrite, omacalc, omacut and aether as preinstalls instead.
    # nixpkgs carries none of them, so nixarchy builds them, and they come
    # through omarchyApps.enable.
    label = "Omawrite";
    category = "Utility";
    attr = "omawrite";
    ours = true;
    preinstall = true;
    arch = "omawrite";
  };
  omacalc = {
    # As omawrite. Ships no .desktop of its own, so the package writes one --
    # see pkgs/apps/omacalc.nix.
    label = "Omacalc";
    category = "Utility";
    attr = "omacalc";
    ours = true;
    preinstall = true;
    arch = "omacalc";
  };
  hype = {
    # Omarchy 4.5's presentation app; see programs.nixarchy.omarchyApps.enable
    # for the whole preinstall set (#1572).
    label = "Hype";
    category = "Utility";
    attr = "hype";
    ours = true;
    preinstall = true;
    arch = "hype";
  };
  monologue = {
    label = "Monologue";
    category = "Utility";
    attr = "monologue";
    ours = true;
    preinstall = true;
    arch = "monologue";
  };
  cards = {
    label = "Cards";
    category = "Utility";
    attr = "cards";
    ours = true;
    preinstall = true;
    arch = "cards";
  };
  checkmate = {
    label = "Checkmate";
    category = "Utility";
    attr = "checkmate";
    ours = true;
    preinstall = true;
    arch = "checkmate";
  };
  omarchy-local-ai = {
    # Omarchy's local model runner (rootless Podman); the system side is
    # programs.nixarchy.services.agent-local (#1577).
    label = "Omarchy Local AI";
    category = "Utility";
    attr = "omarchy-local-ai";
    ours = true;
    arch = "omarchy-local-ai";
  };
  signed = {
    label = "Signed";
    category = "Utility";
    attr = "signed";
    ours = true;
    preinstall = true;
    arch = "signed";
  };
  android-tools = {
    # adb, for the wireless pairing dance scrcpy needs over Wi-Fi (#364).
    #
    # scrcpy over USB needs nothing else: it is a wrapper that puts adb on the
    # path of ITS OWN process. That is also why this row exists -- `adb` is
    # then not on the user's PATH, so `adb pair` is command-not-found on a
    # machine where scrcpy works perfectly.
    #
    # `binary`, because the attribute is not a command. This package ships adb,
    # fastboot, mkbootimg and a dozen more, so nixpkgs states no mainProgram --
    # correctly -- and without this the catalogue would answer "android-tools"
    # and report the app missing on a machine that has it.
    #
    # No menuId: upstream ships no Install row for it. No arch: with no
    # upstream row there is nothing for `omarchy-pkg-present` to match, and a
    # plausible name would fire on somebody else's package.
    label = "Android platform tools (adb)";
    category = "Utility";
    attr = "android-tools";
    binary = "adb";
  };

  freerdp = {
    # A general RDP client, opt-in. nixarchy no longer serves or tunnels RDP
    # (hypr-rdp and nixarchy-remote were removed in #1462; use gliff).
    #
    # `binary`, because the attribute is not a command: this package ships
    # xfreerdp, wlfreerdp, sdl-freerdp, a proxy and a shadow server, so
    # nixpkgs states no mainProgram -- correctly -- and without this the
    # catalogue would look for `freerdp` and report the app missing on a
    # machine that has it.
    #
    # sdl-freerdp rather than wlfreerdp, which prints a deprecation notice on
    # every run in favour of the SDL3 client.
    #
    # No menuId and no arch: upstream has no remote desktop at all, so there
    # is no Install row to match and a plausible Arch name would fire on
    # somebody else's package.
    label = "Remote desktop client (FreeRDP)";
    category = "Utility";
    attr = "freerdp";
    binary = "sdl-freerdp";
    note = "A general RDP client for connecting to Windows or other RDP servers. For Hyprland-to-Hyprland remote desktop use gliff (Setup > Remote desktop > Connect with gliff).";
  };

  scrcpy = {
    # Android apps from the phone you already own, and NOT emulation: it
    # mirrors and controls a device over USB or Wi-Fi, so everything works --
    # including apps with hardware attestation, which refuse to run in a
    # container and are exactly the class Waydroid (#362) cannot help with.
    #
    # No menuId, and that is not an oversight. The row generator FAILS on a
    # menuId upstream does not ship, and the vendored omarchy-menu.jsonc has no
    # install row for scrcpy alone; edge's Phone row is `phone` below. So it is reachable as
    # programs.nixarchy.apps.scrcpy and through nixarchy-app-enable, and gains
    # a menu row for free if upstream ever adds one.
    #
    # No arch either. That field maps an Arch package name onto our id so the
    # generator can rewrite upstream's remove.* rows, which name their target
    # with `omarchy-pkg-present <arch>`. With no upstream row there is nothing
    # to match, and a plausible-looking name would not be inert -- it would
    # fire on somebody else's package.
    label = "scrcpy";
    category = "Utility";
    attr = "scrcpy";
  };
  phone = {
    # scrcpy, adb, Omarchy's Phone launchers and the server `omarchy phone`
    # uses, which is what its installer would pacman and write (#2351).
    menuId = "install.phone";
    edge = "only";
    needsOmarchy = "hasPhone";
    label = "Phone";
    category = "Utility";
    attr = "omarchy-phone";
    ours = true;
    arch = "omarchy-android-control";
    note = "Turn on USB debugging or wireless debugging on the phone, then run `omarchy setup phone`. While the phone is connected, agents can see and operate it.";
  };

  omacut = {
    # As omawrite and omacalc. Needs ffmpeg at runtime, which the package wraps
    # in rather than adding to systemPackages -- see pkgs/apps/omacut.nix.
    label = "Omacut";
    category = "Utility";
    attr = "omacut";
    ours = true;
    preinstall = true;
    arch = "omacut";
  };
  aether = {
    # The fourth of the four in the note on omawrite, and the only one that is
    # not a script or a small Qt program: a Wails app, a Go backend and a Svelte
    # frontend in one binary rendered through webkitgtk.
    #
    # Utility rather than a theming category, because there is no theming
    # category: it sits beside Omacalc and Omacut, which is where someone
    # looking for the Omarchy applications will look.
    label = "Aether";
    category = "Utility";
    attr = "aether";
    ours = true;
    preinstall = true;
    arch = "aether";
  };
  hey-cli = {
    # No menuId: Omarchy v4.0.1 ships no HEY row at all -- hey.com/agents asks
    # for "Omarchy 4.1 or later", which is unreleased, and v4.0.1's AI group is
    # chatgpt/dictation/grok-bot/lm-studio/ollama. The package is available now
    # as programs.nixarchy.apps.hey-cli; the menu row arrives with the omarchy
    # bump. The generator fails on a menuId upstream does not ship, which is
    # what keeps this honest.
    #
    # `hey-cli` rather than `hey`, because nixpkgs already has a `hey` and it is
    # an unrelated HTTP load generator. The binary still installs as `hey`; see
    # meta.mainProgram in pkgs/apps/hey-cli.nix, which is what the Install menu
    # and nixarchy-doctor use to notice you already have it.
    label = "HEY CLI";
    category = "AI";
    attr = "hey-cli";
    ours = true;
  };
  once = {
    menuId = "install.service.once";
    label = "ONCE";
    category = "Service";
    attr = "once";
    ours = true;
    arch = "once-bin";
  };

  # ── Preinstalls ─────────────────────────────────────────────────────────
  # Upstream ships these installed and offers Remove > Preinstalls to take
  # them away; programs.nixarchy.preinstalls is the declarative form of that
  # and covers the rest of the group. Obsidian cannot travel with it: an
  # unfree package in the always-on set aborts the entire rebuild rather than
  # failing on its own, so it is opt-in here instead.
  # No menuId: upstream has no per-app Install row for a preinstall either,
  # and inventing one would put a row in the menu that Omarchy does not have.
  # It reaches users through the app-selection template instead.
  obsidian = {
    label = "Obsidian";
    category = "Preinstalls";
    attr = "obsidian";
    unfree = true;
    arch = "obsidian";
    note = ''
      Preinstalled upstream, opt-in here because it is unfree. Theme syncing
      needs the Omarchy theme selected under Appearance > Themes in the app;
      omarchy-theme-set-obsidian writes it on every theme change.
    '';
  };

  # ── Development environments ────────────────────────────────────────────
  #
  # Upstream installs these with `mise use --global <lang>@latest`, which
  # fetches a prebuilt toolchain into ~/.local/share/mise. That is a poor fit
  # twice over: nothing about it survives into the configuration, and mise's
  # binaries are dynamically linked against paths NixOS does not have, so
  # several of them will not execute at all.
  #
  # As selection entries they go through the same Install / Remove / Apply
  # loop as every other app, and the compiler comes from the same nixpkgs the
  # rest of the system does. nixarchy does not ship mise (#1625).
  go = {
    menuId = "install.development.go";
    label = "Go";
    category = "Development";
    attr = "go";
    arch = "go";
    note = "mise use --global go@latest downloads a toolchain outside Nix. This is nixpkgs' go, rebuilt with the system.";
  };
  rust = {
    menuId = "install.development.rust";
    label = "Rust";
    category = "Development";
    attr = "rustup";
    arch = "rustup";
    note = "rustup manages its own toolchains under ~/.rustup, the same as upstream. Use pkgs.cargo and pkgs.rustc instead if you would rather Nix pinned the compiler.";
  };
  nodejs = {
    menuId = "install.development.javascript.node";
    label = "Node.js";
    category = "Development";
    attr = "nodejs";
    arch = "nodejs";
    note = "mise' prebuilt Node is dynamically linked against paths NixOS does not have, so it often will not execute at all. This one does.";
  };
  bun = {
    menuId = "install.development.javascript.bun";
    label = "Bun";
    category = "Development";
    attr = "bun";
    arch = "bun";
  };
  deno = {
    menuId = "install.development.javascript.deno";
    label = "Deno";
    category = "Development";
    attr = "deno";
    arch = "deno";
  };
  java = {
    menuId = "install.development.java";
    label = "Java";
    category = "Development";
    attr = "jdk";
    arch = "jdk-openjdk";
  };
  elixir = {
    menuId = "install.development.elixir.elixir";
    label = "Elixir";
    category = "Development";
    attr = "elixir";
    arch = "elixir";
  };
  zig = {
    menuId = "install.development.zig";
    label = "Zig";
    category = "Development";
    attr = "zig";
    arch = "zig";
  };
  clojure = {
    menuId = "install.development.clojure";
    label = "Clojure";
    category = "Development";
    attr = "clojure";
    arch = "clojure";
  };
  scala = {
    menuId = "install.development.scala";
    label = "Scala";
    category = "Development";
    attr = "scala";
    arch = "scala";
  };
  dotnet = {
    menuId = "install.development.dotnet";
    label = ".NET";
    category = "Development";
    attr = "dotnet-sdk";
    arch = "dotnet-sdk";
  };
  python = {
    menuId = "install.development.python";
    label = "Python";
    category = "Development";
    attr = "python3";
    arch = "python";
    note = ''
      Already on the system as a runtime dependency of Omarchy's own scripts,
      so this row shows dim on a stock install. Select it to say so in your
      configuration rather than relying on that.
    '';
  };
  ocaml = {
    menuId = "install.development.ocaml";
    label = "OCaml";
    category = "Development";
    attr = "ocaml";
    arch = "ocaml";
  };

  git-lfs = {
    # An option, not an attr, because the package alone is a trap: git-lfs
    # only works after its filter config is written, and without it a clone
    # of an LFS repo silently hands you pointer files instead of content.
    # NixOS's programs.git.lfs module installs the package AND writes
    # filter.lfs into the system gitconfig, so no user ever has to know
    # `git lfs install` exists (#566).
    #
    # No menuId and no arch: upstream ships no Install row for it, the row
    # generator fails on a menuId upstream does not ship, and an invented
    # arch name would fire on somebody else's package -- same reasoning as
    # scrcpy.
    label = "Git LFS";
    category = "Development";
    option = [
      "programs"
      "git"
      "lfs"
    ];
    note = "Installs git-lfs and writes the LFS filter config system-wide, so cloning an LFS repo just works.";
  };

  uv = {
    # No menuId and no arch, as git-lfs above. The `python` devenv preset
    # pins uv per project; this is the machine-wide copy for everything
    # outside a project -- `uv tool install`, `uvx`, a quick script (#566).
    label = "uv";
    category = "Development";
    attr = "uv";
    note = "Astral's Python package and project manager. `nixarchy dev init python` gives each project its own; this one is for everywhere else.";
  };
}
