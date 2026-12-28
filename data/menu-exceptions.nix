# Install rows that are deliberately NOT applications in this port.
#
# One file, read by both gates that ask the question -- .github/scripts/
# check-menu-mapping.py and tests/options.nix. Before this existed the answer
# lived only in tests/options.nix, so recording a decision satisfied one gate
# and left the other red on the same row. A bump then looked like two
# problems and was one.
#
# ## What belongs here
#
# A row whose action installs something this port cannot or should not offer
# as `programs.nixarchy.apps.<name>`:
#
#   - an ACTION rather than an application (install.webapp, install.aur)
#   - a package nixpkgs does not carry, where wrapping it would mean packaging
#     it first
#   - a row upstream documents as needing a hand
#
# A row does NOT belong here just because mapping it is work. The reason is
# read by a human at review time and by whoever bumps Omarchy next; "not done
# yet" is a TODO, not an exception.
#
# ## What the reason is for
#
# Both gates require it to be non-empty. It is the difference between "we
# decided" and "nobody looked", and on a bump those are the only two states
# that matter -- see docs/internals/omarchy-bumps.md.
{
  # Actions, not applications.
  "install.aur" = "an Arch package manager. There is no NixOS equivalent to map.";
  # quattro's Install > Service > Microsoft (#1278): Outlook, Word, Excel,
  # PowerPoint, Teams and OneDrive as web apps, through omarchy-webapp-install,
  # which works here unchanged. An action, not a package.
  "install.service.microsoft" =
    "Microsoft 365 as web apps: omarchy-webapp-install creates them, the same as on Arch; nothing to map.";
  # Quattro f327c2d (#2432).
  "install.service.google" = {
    reason = "Google's apps as web apps: omarchy-webapp-install creates them; nothing to map.";
    edge = "only";
  };
  # quattro's Install > AI > Claude Desktop (#1278).
  "install.ai.claude" =
    "Claude Desktop: nixpkgs has no claude-desktop package (checked 2026-10-15). The Claude Code agent is in the Default Agent menu.";
  "install.ai.desktop.claude" = {
    reason = "Claude Desktop has no mapped Linux package; Claude Code CLI is a separate app selection.";
  };
  "install.package" = "installs an arbitrary named package; the row IS the mechanism.";
  "install.preinstalls" =
    "re-runs Omarchy's own preinstall set, which this port expresses as modules.";
  "install.style.background" = {
    reason = "sets a wallpaper. Not a package.";
    edge = "only"; # main's tag; 237a63e moved it to appearance.*
  };
  "install.style.theme" = {
    reason = "installs a theme. Handled by programs.nixarchy.theme.";
    edge = "only"; # main's tag; 237a63e moved it to appearance.*
  };
  "install.tui" = "installs a TUI app by name, like install.package.";
  "install.webapp" = "installs a web app as a chromium PWA. Nothing to package.";
  "install.windows" = "a Windows VM helper needing rooted Docker; dimmed with a reason (#1320).";
  # quattro 36b70f1 removed the row (#1760).
  "install.service.chromium-account" = {
    reason = "adds a browser profile. Not a package.";
    edge = "absent";
  };

  # Fonts go through omarchy-install-font and the Arch-name map.
  "install.style.font.bitstream" = {
    reason = "font, installed by omarchy-install-font.";
    edge = "only"; # main's tag; 237a63e moved it to appearance.*
  };
  "install.style.font.cascadia" = {
    reason = "font, installed by omarchy-install-font.";
    edge = "only"; # main's tag; 237a63e moved it to appearance.*
  };
  "install.style.font.fira" = {
    reason = "font, installed by omarchy-install-font.";
    edge = "only"; # main's tag; 237a63e moved it to appearance.*
  };
  "install.style.font.iosevka" = {
    reason = "font, installed by omarchy-install-font.";
    edge = "only"; # main's tag; 237a63e moved it to appearance.*
  };
  "install.style.font.maple" = {
    reason = "omarchy-install-font selects Maple Mono NF CN once pkgs.maple-mono.NF-CN is registered in fonts.packages.";
    edge = "only"; # main's tag; 237a63e moved it to appearance.*
  };
  "install.style.font.meslo" = {
    reason = "font, installed by omarchy-install-font.";
    edge = "only"; # main's tag; 237a63e moved it to appearance.*
  };
  "install.style.font.victor" = {
    reason = "font, installed by omarchy-install-font.";
    edge = "only"; # main's tag; 237a63e moved it to appearance.*
  };

  # Documented gaps -- the README names these as needing a hand.
  "install.ai.ollama" =
    "rewired (#1304) to setup.local-ai's action: Ollama is programs.nixarchy.localAi, a service rather than an app.";
  "install.gaming.battlenet" =
    "a Windows launcher under umu-launcher; the row ends at omarchy-pkg-add's declarative umu-launcher line.";
  "install.gaming.geforce-now" =
    "rewired (#1304) to nixarchy-service-enable geforce-now, the Flatpak in data/flatpaks.nix.";
  "install.gaming.retro-launcher" = "needs a hand; documented in the README.";
  "install.gaming.tools" = {
    reason = "Dimmed because the Arch bundle mixes 32-bit packages and an imperative group edit. On NixOS declare MangoHud and Gamescope as packages and enable programs.gamemode.";
    edge = "only"; # main's tag; 237a63e dropped it
  };
  "install.media.rawmakase" = {
    reason = "RAWmakase has no nixpkgs package; the row ends at omarchy-pkg-add's message.";
    edge = "only";
  };
  "install.ai.desktop.muse" = {
    reason = "Muse is a web app here: the row runs upstream's own web app installer, nothing to package.";
    edge = "only";
  };
  "install.gaming.xbox-cloud" = "a web app: omarchy-webapp-install, nothing to package.";
  "install.development.docker-dbs" = "a compose stack, not a package.";
  "install.development.elixir.phoenix" =
    "a framework scaffold with no package; dimmed and pointing at devenv's languages.* (#1625).";
  "install.development.php.laravel" =
    "a framework scaffold with no package; dimmed and pointing at devenv's languages.* (#1625).";
  "install.development.rails" =
    "a framework scaffold with no package; dimmed and pointing at devenv's languages.* (#1625).";

  # New in Omarchy 4.0.3.
  "install.ai.hermes" =
    "dimmed with a reason (#1320): upstream installs a binary with its own installer under "
    + "/usr/share/hermes-desktop; nixpkgs has no hermes";
  "install.ai.desktop.hermes" = {
    reason = "Hermes Desktop uses an upstream binary installer, not a Nixarchy app selection.";
  };
  # New in quattro ae64a4b.
  "install.ai.desktop.herdr" = {
    reason =
      "Herdr's desktop app, which Herdr's own installer puts in ~/.local/share/herdr-app and updates itself; "
      + "nixpkgs has no herdr-app (its herdr is the terminal multiplexer, carried as nixarchy's herdr plugin). "
      + "The row runs upstream's installer unchanged, and the app runs through nix-ld (untested).";
  };
  "install.ai.desktop.opencode" = {
    reason = "OpenCode Desktop is a separate Electron app from the mapped opencode CLI; no desktop package is selected by programs.nixarchy.apps.opencode.";
  };
  "install.ai.desktop.perplexity" = {
    reason = "Perplexity Desktop has no mapped package in this catalogue; its upstream action uses the Arch package.";
  };
  # Quattro's new agent CLIs are Arch curated packages. The four available
  # catalogue apps (Amp, Claude Code, Codex and OpenCode) are mapped above.
  "install.ai.cli.antigravity" = {
    reason = "Antigravity CLI is separate from the mapped Antigravity desktop app; no CLI app is offered by this catalogue.";
  };
  "install.ai.cli.copilot" = {
    reason = "GitHub Copilot CLI is an Arch curated package, not a Nixarchy app selection.";
  };
  "install.ai.cli.crush" = {
    reason = "Crush CLI is an Arch curated package, not a Nixarchy app selection.";
  };
  "install.ai.cli.cursor" = {
    reason = "Cursor Agent is separate from the mapped Cursor desktop app; no CLI app is offered by this catalogue.";
  };
  "install.ai.cli.deepseek" = {
    reason = "DeepSeek dsh is an Arch curated package, not a Nixarchy app selection.";
  };
  "install.ai.cli.devin" = {
    reason = "Devin CLI is an Arch curated package, not a Nixarchy app selection.";
  };
  "install.ai.cli.freebuff" = {
    reason = "Freebuff CLI is an Arch curated package, not a Nixarchy app selection.";
  };
  "install.ai.cli.grok" = {
    reason = "Grok CLI is separate from the mapped Grok Bot desktop app; no CLI app is offered by this catalogue.";
  };
  "install.ai.cli.kilo" = {
    reason = "Kilo CLI is an Arch curated package, not a Nixarchy app selection.";
  };
  "install.ai.cli.kimi" = {
    reason = "Kimi CLI is an Arch curated package, not a Nixarchy app selection.";
  };
  "install.ai.cli.minimax" = {
    reason = "MiniMax CLI is an Arch curated package, not a Nixarchy app selection.";
  };
  "install.ai.cli.muse" = {
    reason = "Muse CLI is an Arch curated package, not a Nixarchy app selection.";
  };
  "install.ai.cli.oh-my-pi" = {
    reason = "Oh My Pi is an Arch curated package, not a Nixarchy app selection.";
  };
  "install.ai.cli.ori" = {
    reason = "Ori CLI is an Arch curated package, not a Nixarchy app selection.";
  };
  "install.ai.cli.qwen" = {
    reason = "Qwen CLI is an Arch curated package, not a Nixarchy app selection.";
  };
  "install.cli.basecamp" = {
    reason = "Basecamp CLI uses upstream's installer, not an app package selected by this catalogue.";
  };
  "install.cli.cloudflare" = {
    reason = "Cloudflare CLI is requested through Omarchy's curated package action, not this app catalogue.";
  };
  "install.cli.github" = {
    reason = "GitHub CLI is requested through Omarchy's curated package action, not this app catalogue.";
  };
  "install.cli.hey" = {
    reason = "Hey CLI uses upstream's installer, not an app package selected by this catalogue.";
  };
  "install.cli.hunk" = {
    reason = "Hunk CLI is requested through Omarchy's curated package action, not this app catalogue.";
  };
  # New in quattro efcf615 (#1896), with regions.
  "install.service.dingtalk" = {
    reason =
      "DingTalk, offered only on a machine installed for mainland China (omarchy-region-cn), which nixarchy never is; "
      + "nixpkgs has no dingtalk, so the row would end at omarchy-pkg-add's refusal naming the search.";
  };
  "install.service.wechat" = {
    reason =
      "WeChat (x86_64): upstream installs the AUR wechat-bin. nixpkgs' wechat is unfree and not mapped here yet, "
      + "so the row ends at omarchy-pkg-add's refusal naming the search; mapping it is a data/apps.nix row.";
  };
  # New in quattro 36b70f1 (#1760), once Chrome became upstream's default.
  "install.browser.chromium" = {
    reason =
      "Chromium is nixarchy's default browser and ships inside the omarchy package (its chromium-flags wrapper), "
      + "so every machine already has it; there is nothing to install or map.";
  };
  # New in quattro 9f68da8 (#1793), with icon sets.
  "install.style.icons" = {
    edge = "only"; # main's tag; 237a63e moved it to appearance.*
    reason = "an action, not a package: omarchy-icons-install clones an icon set's git repository into ~/.config/omarchy/icons.";
  };
  # New in quattro 2eb7eb3 (#1847), with Game Vibes.
  "install.gaming.vibes" = {
    reason = "an action, not a package: omarchy-games-vibes-install clones a web game's git repository into ~/Games/vibes.";
  };
  "install.ai.perplexity" =
    "dimmed with a reason (#1320): a pacman package nixpkgs does not carry, not a web app";
}
