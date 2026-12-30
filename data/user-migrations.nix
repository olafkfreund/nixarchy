# Every Omarchy migration that touches a user's files (`grep -lE 'HOME|XDG_CONFIG|\.config|shell\.json|~/' migrations/*.sh`,
# or through a `follow = true` command in `data/user-migration-commands.nix`)
# has a row here or is in `predates`; `checks.user-migrations-ledger` (tests/user-migrations-ledger.nix)
# compares this file with the pinned source, and a bump adds a row for each new hit it names.
# See docs/internals/pkgs/patching.md#user-file-migrations-1610.
{
  "1786719479" = {
    decision = "ported";
    run = "edited";
    reason = "replace the Gemini default, remove its old wrapper, and link agent skills (#1681)";
  };
  "1786967403" = {
    decision = "not-needed";
    reason = "no mise here; omarchy-mise-install refuses (#1625)";
  };
  "1787215824" = {
    decision = "not-needed";
    reason = "no mise here; omarchy-mise-install refuses (#1625)";
  };
  "1787342993" = {
    decision = "not-needed";
    reason = "no mise here; omarchy-mise-install refuses (#1625)";
  };
  "1787481315" = {
    decision = "ported";
    run = "port";
    reason = "re-stage a repository-installed theme once, so staged code from an older install is dropped (#1705)";
  };
  "1787573629" = {
    decision = "not-needed";
    reason = "no mise here; omarchy-mise-install refuses (#1625)";
  };
  "1787679775" = {
    decision = "ported";
    run = "upstream";
    reason = "remove saved layouts for named workspaces and reload Hyprland (#1673)";
  };
  "1788129995" = {
    decision = "ported";
    run = "edited";
    reason = "replace old Satty and Tensaku imv bindings with Omasnap and remove its stale launcher (#1671)";
  };
  "1788261467" = {
    decision = "not-needed";
    reason = "portal set by modules/nixos.nix, and config/ is seeded on activation by modules/home.nix";
  };
  "1788281348" = {
    decision = "ported";
    run = "upstream";
    reason = "refresh active themes with packaged intro videos (#1674)";
  };
  "1788595060" = {
    decision = "not-needed";
    reason = "modules/home.nix (nixarchyChromiumHosts) runs omarchy-install-chromium-copy-url and omarchy-install-chromium-ytdlp on every activation (#1491), and Brave Origin is unavailable here (data/apps.nix, #1676)";
  };
  "1788941927" = {
    decision = "not-needed";
    reason = "no mise here; omarchy-mise-install refuses (#1625)";
  };
  "1789310715" = {
    decision = "not-needed";
    reason = "no mise here; omarchy-mise-install refuses (#1625)";
  };
  "1789764927" = {
    decision = "not-needed";
    reason = "gated on omarchy-pkg-*, pacman or /var/lib; apps and system state come from the flake";
  };
  "1790042972" = {
    decision = "ported";
    run = "bar";
    reason = "ported in omarchy-migrate-user (#1610)";
  };
  "1790457067" = {
    decision = "not-needed";
    reason = "no mise here; omarchy-mise-install refuses (#1625)";
  };
  "1790528634" = {
    decision = "not-needed";
    reason = "no seed ever had omacom.elsewhen";
  };
  "1790539857" = {
    decision = "not-needed";
    reason = "gated on omarchy-pkg-*, pacman or /var/lib; apps and system state come from the flake";
  };
  "1790542069" = {
    decision = "not-needed";
    reason = "gated on omarchy-pkg-*, pacman or /var/lib; apps and system state come from the flake";
  };
  "1790702606" = {
    decision = "not-needed";
    reason = "modules/home.nix runs nixarchy-skills-relink (pkgs/skills-relink.nix) on every activation (#888), and 1786719479 already links agent skills (#1681)";
  };
  "1790863209" = {
    decision = "not-needed";
    reason = "no mise here; omarchy-mise-install refuses (#1625)";
  };
  "1790973240" = {
    decision = "not-needed";
    reason = "gated on ASUS ProArt P14 NVIDIA N1x ARM hardware and omarchy-pkg-add; this port targets x86_64-linux and speaker tuning is patched in pkgs/omarchy/default.nix";
  };
  "1791123731" = {
    decision = "declined";
    reason = "a commented example in looknfeel.lua; no visible break (#1674)";
  };
  "1791345484" = {
    decision = "not-needed";
    reason = "handled in the package and runtimeDeps; see docs/internals/pkgs/patching.md (Disktree)";
  };
  "1791376887" = {
    decision = "ported";
    run = "upstream";
    reason = "enable overlay scrollbars in existing Chromium-family flags files (#1676)";
  };
  "1791382872" = {
    decision = "not-needed";
    reason = "no mise here; omarchy-mise-install refuses (#1625)";
  };
  "1791470456" = {
    decision = "ported";
    run = "upstream";
    reason = "repair saved JPG backgrounds after bundled images moved to WebP (#1674)";
  };
  "1791479273" = {
    decision = "ported";
    run = "port";
    reason = "switch an unused Superwhisper default to installed Voxtype (#1677)";
  };
  "1791640449" = {
    decision = "declined";
    reason = "a v4.0.x seed keeps the keyboard-layout widget in the centre, where it still works; newer seeds already put it on the right, and omarchy-migrate-user ports only the three bar moves #1610 names (#1763)";
  };
  "1791676907" = {
    decision = "ported";
    run = "upstream";
    reason = "restore Shift for an empty Fcitx alternate trigger list (#1677)";
  };
  "1791696584" = {
    decision = "ported";
    run = "upstream";
    reason = "add window classes to standard web app launchers (#1675)";
  };
  "1791698594" = {
    decision = "ported";
    run = "upstream";
    reason = "convert saved workspace layout rules to modes (#1673)";
  };
  "1791705142" = {
    decision = "ported";
    run = "upstream";
    reason = "move the saved animation opacity rule to the opaque toggle (#1674)";
  };
  "1791708587" = {
    decision = "not-needed";
    reason = "gated on omarchy-pkg-*, pacman or /var/lib; apps and system state come from the flake";
  };
  "1791722809" = {
    decision = "ported";
    run = "upstream";
    reason = "make the old black Herdr tab bar transparent while retaining a black dim surface (#1678)";
  };
  "1791723398" = {
    decision = "ported";
    run = "edited";
    reason = "add Omarchy 4.5 transparency files only to configs with an unmodified Omarchy transparency file, unless Neovim is off (#1672)";
  };
  "1791769486" = {
    decision = "not-needed";
    reason = "no nixarchy release shipped the USB approval units";
  };
  "1791875754" = {
    decision = "ported";
    run = "upstream";
    reason = "add window classes to custom command web app launchers (#1675)";
  };
  "1791968925" = {
    decision = "partial";
    run = "bar";
    reason = "order ported in omarchy-migrate-user; duplicate trays kept (no IPC delete; no seed had two)";
  };
  "1791969355" = {
    decision = "ported";
    run = "bar";
    reason = "ported in omarchy-migrate-user (#1610)";
  };
  "1792020559" = {
    decision = "not-needed";
    reason = "omarchy-theme-set runs omarchy-theme-set-fcitx5 on theme switches, and modules/home.nix repairs existing fcitx5 themes via post-boot.d/fcitx5-glyphs (#1624, #1688)";
  };
  "1792202836" = {
    decision = "not-needed";
    reason = "omarchy-install-video-decode is gated on omarchy-hw-aarch64-qualcomm (Snapdragon aarch64), which this port does not target";
  };
  "1792259038" = {
    decision = "ported";
    run = "upstream";
    reason = "repair saved selections of renumbered bundled backgrounds (#1674)";
  };
  "1792343099" = {
    decision = "not-needed";
    reason = "no mise here; omarchy-mise-default-tools refuses (#1625)";
  };
  "1792343225" = {
    decision = "not-needed";
    reason = "no mise here; omarchy-mise-install refuses (#1625)";
  };
  "1792345511" = {
    decision = "not-needed";
    reason = "gated on omarchy-pkg-*, pacman or /var/lib; apps and system state come from the flake";
  };
  "1792474908" = {
    decision = "declined";
    reason = "Brave Origin is unavailable on nixarchy (data/apps.nix) (#1676)";
  };
  "1792504295" = {
    decision = "not-needed";
    reason = "no mise here; omarchy-mise-default-tools refuses (#1625)";
  };
  "1792648436" = {
    decision = "ported";
    run = "upstream";
    reason = "removes 4.0 notification files and carries Do Not Disturb into quiet state (#1680)";
  };
  "1792902457" = {
    decision = "ported";
    run = "edited";
    reason = "points Qt at qtengine; nixpkgs provides the qtengine package (#1736)";
  };
  "1792977340" = {
    decision = "declined";
    reason = "installs ASUS ProArt P16 speaker firmware with pacman, then auto-enables the speaker tuning; Nixarchy keeps speaker tuning opt-in, as for 1795613633 (#2155)";
  };
  "1793179949" = {
    decision = "ported";
    run = "upstream";
    reason = "keeps a user's own touchpad gestures by turning Omarchy's new defaults off in hyprland.lua; grep and sed only, runs as shipped (quattro, #1696)";
  };
  "1793301931" = {
    decision = "not-needed";
    reason = "gated on omarchy-hw-aarch64-qualcomm (Snapdragon aarch64) and omarchy-pkg-add, which this port does not target";
  };
  "1793315076" = {
    decision = "not-needed";
    reason = "Apple Silicon ~/.bashrc; bash setup comes from /etc/bashrc (modules/nixos.nix)";
  };
  "1793477875" = {
    decision = "ported";
    run = "upstream";
    reason = "retain existing dictation keys and move Superwhisper off Alt+Space (#1677)";
  };
  "1793461630" = {
    decision = "ported";
    run = "upstream";
    reason = "moves the monitor workspace blocks and scaling log under ~/.local/state/omarchy/monitors; mv and cat only, runs as shipped (quattro, #1696)";
  };
  "1793467369" = {
    decision = "declined";
    reason = "default/hypr/monitors.lua and default/hypr/toggles.lua already apply the monitor defaults and panel settings, while omarchy-hyprland-monitor-config-upgrade writes through readlink -f and leaves a .bak file beside monitors.lua (#1304)";
  };
  "1793565796" = {
    decision = "ported";
    run = "upstream";
    reason = "set OpenCode 2 system theme without replacing a chosen theme (#1679)";
  };
  "1793667581" = {
    decision = "not-needed";
    reason = "gated on omarchy-pkg-*, pacman or /var/lib; apps and system state come from the flake";
  };

  # In v4.0.6 already; every nixarchy seed carries its effect.
  "1787481313" = {
    edge = "only";
    decision = "ported";
    run = "port";
    reason = "renames the person's own Retro 82 theme and background folders to Afterglow and switches to it. Home Manager activation runs the port before it replaces a vanished theme (modules/home.nix), so at login it finds nothing to do; a folder Home Manager owns stays (#2281)";
  };
  "1787481314" = {
    decision = "not-needed";
    reason = "the package bundles Osaka Jade, so $OMARCHY_PATH/themes/osaka-jade/colors.toml exists and the migration exits 0 before it clones or switches (#1698)";
  };
  "1793650506" = {
    decision = "not-needed";
    reason = "Snapdragon OEM firmware through pacman, sudo and mkinitcpio; aarch64 Qualcomm only, which this port does not target";
  };
  "1794068501" = {
    decision = "ported";
    run = "upstream";
    reason = "reseeds the Herdr desktop app's keybindings through omarchy-refresh-herdr-app, only when ~/.config/herdr-app exists (quattro, #1696)";
  };
  "1794165002" = {
    decision = "ported";
    run = "edited";
    reason = "switches the PDF default from Evince to Papers; nixpkgs provides papers, and the rewrite leaves a symlinked mimeapps.list alone (#1736)";
  };
  "1794210626" = {
    decision = "not-needed";
    reason = "modules/home.nix (nixarchyChromiumHosts) runs omarchy-install-chromium-copy-url and omarchy-install-chromium-ytdlp on every activation (#1491), and Chrome policy is managed in modules/nixos.nix";
  };
  "1794330979" = {
    decision = "partial";
    run = "edited";
    reason = "points a Nautilus handler at Files and leaves a symlinked mimeapps.list alone; the dock pin is not moved, because shell.json is written only through the shell (#847, #1750)";
  };
  "1794341736" = {
    decision = "ported";
    run = "edited";
    reason = "keeps Neovim for an existing home without a saved editor; a symlinked mimeapps.list is left alone (#1750)";
  };
  "1794344676" = {
    decision = "ported";
    run = "upstream";
    reason = "links the shared AGENTS.md into added Grok accounts; omarchy-agent-account-state link creates a link only where nothing exists (#1760)";
  };
  "1794387387" = {
    decision = "ported";
    run = "edited";
    reason = "rebinds the exact legacy Super + Ctrl + X dictation line 1793477875 wrote so the agents panel keeps the key; a store-owned bindings.lua is left alone (#1760)";
  };
  "1794390043" = {
    decision = "ported";
    run = "upstream";
    reason = "points text types at the editor handler unless the user chose an app; a Home Manager mimeapps.list is left alone, and NixOS's /etc/xdg list counts as a choice (#1760)";
  };
  "1794397144" = {
    decision = "partial";
    run = "port";
    reason = "the GTK and Qt settings that named Yaru move to Adwaita; there is no pacman and the store is read-only, so the package removal and the /usr/share/icons/Yaru cleanup do not apply (#1760)";
  };
  "1794484010" = {
    decision = "ported";
    run = "upstream";
    reason = "redraws Omarchy's app icons in the current theme through omarchy-theme-refresh; activation themes only a first run, so an existing home would wait for its next theme switch (#1776)";
  };
  "1794495065" = {
    decision = "not-needed";
    reason = "the package installs omarchy-terminal.desktop and omarchy-browser.desktop into share/applications (pkgs/omarchy/default.nix), and a copy in ~/.local/share/applications would shadow every later package version (#1776)";
  };
  "1794642577" = {
    decision = "ported";
    run = "upstream";
    reason = "edge shipped Slack theme sync, whose slack.desktop override in ~/.local/share/applications runs omarchy-launch-slack, which quattro 74de104 removes; this puts Slack's own launcher back (#1782)";
  };
  "1794644424" = {
    decision = "ported";
    run = "upstream";
    reason = "moves the user's themed/icons/*.svg.tpl to icons/papercraft/ with mv -n and redraws; reads the read-only tree only (#1793)";
  };
  "1794741886" = {
    decision = "ported";
    run = "upstream";
    reason = "runs omarchy-install-browser-extensions chrome; the policy itself is environment.etc's and already names the new ids, so here it refreshes the native-messaging hosts under ~/.config (#1793)";
  };
  "1794763180" = {
    decision = "ported";
    run = "upstream";
    reason = "installs omarchy-agent-<provider>.desktop from $OMARCHY_PATH/default/applications for signed-in agents (#1793)";
  };
  "1794774234" = {
    decision = "partial";
    run = "edited";
    reason = "deletes stock imv/mpv launchers by checksum as upstream does; omarchy-pkg-add omaview and omarchy-pkg-drop imv mpv-mpris are the runtime list's job (#1793)";
  };
  "1794775358" = {
    decision = "ported";
    run = "upstream";
    reason = "adds FileChooser=folio;gtk to the user's hyprland-portals.conf only where no chooser is chosen (#1793)";
  };
  "1794839007" = {
    decision = "ported";
    run = "edited";
    reason = "runs omarchy-agent-local-launchers once, so local models set up before launchers existed get theirs in ~/.local/share/applications; edited to skip a machine without omarchy-local-ai, which is opt-in here (services.agent-local) where Arch ships it everywhere: the launchers script exits 1 without it, and a failed migration stops every later one (#1847)";
  };
  "1794931275" = {
    decision = "ported";
    run = "upstream";
    reason = "gives each agent harness already installed its own launcher in ~/.local/share/applications through omarchy-agent-launcher, then redraws the icon set; it asks omarchy-default-agent --installed, which nixarchy's replacement answers by its exit status as upstream's does (#1847)";
  };
  "1794938310" = {
    decision = "ported";
    run = "upstream";
    reason = "appends `[update] version_check = false` to ~/.config/herdr/config.toml when the file exists, is not a symlink at any level and has no [update] table. It holds here: nixpkgs' herdr 0.9.5 leaves the check on, recognises a /nix/store binary and tells the user to \"update through Nix\", a notice they cannot act on outside a rebuild. Its python3 (tomllib) is in Omarchy's runtimeDeps, on the session PATH the migration hook keeps";
  };
  predates = [
    "1780057136"
    "1780294774"
    "1780517689"
    "1780739888"
    "1781043107"
    "1781063758"
    "1781158082"
    "1781485962"
    "1781587663"
    "1782049344"
    "1784401744"
    "1784479832"
    "1784508556"
    "1784510887"
    "1784763917"
    "1784767406"
    "1784909971"
    "1784960000"
    "1784989000"
    "1785002349"
    "1785095882"
    "1785101000"
    "1785166747"
    "1785167800"
    "1785189600"
    "1785344985"
    "1785543725"
    "1785591762"
    "1785608166"
    "1785617047"
    "1785633225"
    "1785846769"
    "1786098807"
    "1786099804"
    "1786181929"
    "1786183928"
    "1786273938"
    "1786278735"
    "1786279107"
    "1786451567"
    "1786517850"
    "1786539345"
    "1786549201"
    "1786643346"
    "1786782461"
    "1787580187"
    "1787618700"
    "1787843905"
    "1788025225"
    "1788102906"
    "1788124236"
    "1788577553"
    "1788619462"
    "1788724825"
    "1788745941"
    "1788848726"
    "1788996284"
    "1789095456"
    "1789130779"
    "1790017600"
    "1790114905"
    "1790397381"
    "1791934674"
    "1791935188"
    "1792334754"
  ];
  "1794988405" = {
    decision = "not-needed";
    reason = "runs omarchy-agent-skills-link once; modules/home.nix runs nixarchy-skills-relink (pkgs/skills-relink.nix) on every activation (#888), which links every shipped skill into .agents, .claude, .pi and, where they exist, Gemini and Hermes (#1847)";
  };
  "1795023056" = {
    decision = "not-needed";
    reason = "installs Fantasi with omarchy-pkg-add, which is the package list's job here, and Fantasi is not packaged (#1847)";
  };
  "1795080474" = {
    decision = "not-needed";
    reason = "copies Game Vibes.desktop into ~/.local/share/applications for existing installs; this port installs it system-wide as omarchy-Game Vibes.desktop, so a copy would list Game Vibes twice (#1847)";
  };
  "1795093910" = {
    decision = "not-needed";
    reason = "runs omarchy-agent-skills-link for the renamed omarchy-make-* skills; nixarchy-skills-relink on every activation links the new names and removes links into a store skills tree that is gone (#888, #1847)";
  };
  "1795099916" = {
    decision = "not-needed";
    reason = "gated on omarchy-hw-aarch64-qualcomm (Snapdragon aarch64), which this port does not target";
  };
  "1795113315" = {
    decision = "not-needed";
    reason = "restages the current theme when its packaged background loops exist; omarchy-themes-loops is not packaged here (data/omarchy-packages.nix), so the loops directory it tests for never exists (#1896)";
  };
  "1795181196" = {
    decision = "not-needed";
    reason = "runs omarchy-agent-skills-link for the omarchy-diagnose-crash rename; nixarchy-skills-relink on every activation links the new name and removes links into a store skills tree that is gone (#888, #1896)";
  };
  "1795191169" = {
    decision = "not-needed";
    reason = "installs Flowtunes with omarchy-pkg-add, which is the package list's job here, and Flowtunes is not packaged (#1896)";
  };
  "1795200237" = {
    decision = "ported";
    run = "bar";
    reason = "inserts omarchy.local-models before each omarchy.agents entry through shell IPC, only when agents are present and local models are absent (#1975)";
  };
  "1795263097" = {
    decision = "ported";
    run = "upstream";
    reason = "marks the first-update setup task done under ~/.local/state/omarchy/done/, so the bar's update icon watches Omarchy only; a marker is harmless on a machine whose updates are rebuilds (#1896)";
  };
  "1795277141" = {
    decision = "ported";
    run = "upstream";
    reason = "runs omarchy-models-launchers to take away the launchers of image, video and music models, which Fantasi now lists itself, leaving the coding models' alone. Upstream already skips a machine without omarchy-local-ai, which is opt-in here (services.agent-local), so it holds unedited (#1896)";
  };
  "1795318856" = {
    decision = "not-needed";
    reason = "moves Pi from a mise tool to the pi-coding-agent package; there is no mise here, and Pi comes from nixpkgs through omarchy-default-agent or services.agent-local (#1896)";
  };
  "1795372675" = {
    decision = "ported";
    run = "upstream";
    reason = "reruns omarchy-agent-pi-defaults, as 1795294173 does, to leave the loaded-resource listing out of Pi's startup; it does nothing until the user installs Pi (#1896)";
  };
  "1795380483" = {
    decision = "ported";
    run = "bar";
    reason = "removes every omarchy.local-models bar entry through shell IPC after local models moved into the agents panel, leaving the local models service enabled (#1975)";
  };
  "1795376239" = {
    decision = "ported";
    run = "upstream";
    reason = "turns Pi's quietStartup \"header\" into true with jq, only when the earlier Pi migration set it; a value the user chose stays, and with no Pi settings file it does nothing (#1896)";
  };
  "1795294173" = {
    decision = "ported";
    run = "upstream";
    reason = "runs omarchy-agent-pi-defaults to link Omarchy's Pi extensions and condense Pi's changelog. It holds unedited: the link points into the Omarchy tree and is moved to the current one at the next run, and it does nothing until the user installs Pi (#1896)";
  };
  "1795441383" = {
    decision = "not-needed";
    reason = "moves Arch's bundled mise tools to packages and removes retired agent defaults and launchers; Nixarchy has its own package and agent routes, so existing user selections stay";
  };
  "1795602376" = {
    decision = "declined";
    reason = "queues an offer to switch from Chromium to Google Chrome at next login; keep the user's default browser and NixOS Chromium policy (#1985)";
  };
  "1795613633" = {
    decision = "declined";
    reason = "auto-enables Dell XPS 16 speaker tuning after an Arch package install; Nixarchy supports user-installed LSP limiter tuning and keeps activation opt-in";
  };
  "1795692660" = {
    decision = "declined";
    reason = "clock catch-up expects /usr/lib/systemd/user units and may link them into user config; Nixarchy would need declarative user units";
  };
  "1795697268" = {
    decision = "declined";
    reason = "auto-enables Flower Sakura speaker tuning after an Arch package install; Nixarchy supports user-installed LSP limiter tuning and keeps activation opt-in";
  };
  "1795704234" = {
    decision = "not-needed";
    reason = "ASUS speaker tuning refresh targets Qualcomm ARM hardware, while this port targets x86_64-linux";
  };
  "1795705800" = {
    decision = "not-needed";
    reason = "Anduril camera migration depends on the Arch anduril-bluechip-support package and its legacy units";
  };
  "1795709363" = {
    decision = "declined";
    reason = "installs Shure's hidraw udev rule with sudo into /etc/udev/rules.d, which NixOS generates, then puts omarchy.mv7plus on the bar. The NixOS module ships the rule through services.udev.packages when the pin has it; the existing bar is left as it is, and an owner of the mic can run `omarchy bar put omarchy.mv7plus`";
  };
  "1795743653" = {
    decision = "not-needed";
    reason = "repairs Git credential helpers after Omarchy retired its mise-provided gh. Nixarchy never provided that shim; it leaves any user-managed Git credential configuration alone (#1985)";
  };
  "1795777042" = {
    decision = "declined";
    reason = "unconditionally removes imv.desktop, including a customized file or a Home Manager link. The checksum-based 1794774234 already removes stock copies while preserving user-owned launchers (#1985)";
  };
  "1795778751" = {
    decision = "declined";
    reason = "rewrites Chromium-family flags files through symlinks and overrides browser settings the user may manage declaratively (#1985)";
  };
  "1795791370" = {
    decision = "not-needed";
    reason = "reorders Arch's mise shims by editing its PAM environment file. Nixarchy has no managed mise shims, and NixOS owns the SSH PAM configuration (#1985)";
  };
  "1795799308" = {
    decision = "declined";
    reason = "translates udiskie keyfile rules into persistent automatic-unlock links. It assumes Arch's /usr/bin/python3 and package installation, and the new automounter cannot preserve all udiskie device rules. Leave existing configuration and keyfiles in place (#1985)";
  };
  "1795860829" = {
    decision = "not-needed";
    reason = "gated on ASUS Zenbook 14 UX3480QA Qualcomm ARM hardware, pacman and omarchy-pkg-add; this port targets x86_64-linux (#1985)";
  };
  "1795870000" = {
    decision = "ported";
    run = "upstream";
    reason = "refreshes the current theme when it is Tokyo Night, so its splash and login colors reach the staged copy; the splash and greeter retint on NixOS is not verified by this row (#1985)";
  };
  "1795870526" = {
    decision = "ported";
    run = "upstream";
    reason = "switches Chromium profiles that never chose a frame to the system title bar, queueing the switch for the next login while a browser runs (#1985)";
  };
  "1795961905" = {
    decision = "ported";
    run = "edited";
    reason = "adds StartupWMClass to the HEY and Zoom web app launchers in ~/.local/share/applications, as #1675's rows did for the others; edited to leave a launcher that is a link alone (#1985)";
  };
  "1795963011" = {
    decision = "ported";
    run = "edited";
    reason = "adds the titlebar icon line to installed copies of launchers Omarchy ships, then redraws the icon set; edited to leave a launcher that is a link alone (#1985)";
  };
  "1795964473" = {
    decision = "ported";
    run = "upstream";
    reason = "gives Chromium browsers with no profile yet a first profile on the system title bar, queued for the next login while a browser runs (#1985)";
  };
  "1795985640" = {
    edge = "only";
    decision = "not-needed";
    reason = "installs qt6-shadertools, which omarchy-screensaver-run names by store path, and links the screensaver skill; nixarchy-skills-relink on every activation links every shipped skill (#888, #2281)";
  };
  "1796064502" = {
    decision = "ported";
    run = "edited";
    reason = "removes byte-identical user-owned copies of the packaged launchers for absent agents, preserving links, customized copies and installed-agent launchers (#1985)";
  };
  "1796068910" = {
    decision = "ported";
    run = "edited";
    reason = "moves an implicit bottom dock to the right of a bottom bar through the shell config writer, preserving explicit positions and managed files (#1985)";
  };
  "1796068911" = {
    decision = "ported";
    run = "edited";
    reason = "sets unset dock visibility from the upstream workspace layout, preserving explicit visibility and either value of legacy autohide (#1985)";
  };
  "1796121281" = {
    decision = "ported";
    run = "edited";
    reason = "adds the shipped Foot titlebar icon to eligible user-owned launchers, preserving explicit choices and managed files (#1985)";
  };
  "1796123140" = {
    decision = "ported";
    run = "edited";
    reason = "adds the shipped Activity Monitor titlebar icon to eligible user-owned launchers, preserving explicit choices and managed files (#1985)";
  };
  "1796124612" = {
    decision = "ported";
    run = "edited";
    reason = "replaces known local-model fallback tiles when the selected set has drawn a replacement and adds titlebar icons to unchanged generated launchers (#2085)";
  };
  "1796127612" = {
    decision = "not-needed";
    reason = "edits /etc/security/pam_env.conf and runs omarchy-agent-account-dispatch; pam_env is generated here and the dispatchers live in the package (#1625)";
  };
  "1796128215" = {
    decision = "ported";
    run = "edited";
    reason = "when agy is already installed, fills in altScreenMode in ~/.gemini/antigravity-cli/settings.json without overwriting a choice; edited to skip a settings file Home Manager links through the store (store_owned), where the installer's temp file cannot be made (#2070)";
  };
  "1796159873" = {
    decision = "not-needed";
    reason = "adds the apple GPU to btop's shown_gpus for Apple Silicon; aarch64 hardware, not targeted";
  };
  "1796163594" = {
    decision = "not-needed";
    reason = "seeds ~/.config/cliamp/config.toml with welcome_track, which nixpkgs' cliamp 2.4.0 does not read; port it when cliamp reads the key (#2070)";
  };
  "1796972059" = {
    edge = "only";
    decision = "ported";
    run = "upstream";
    reason = "keeps the speaker tuning's two filter nodes running, in the person's own ~/.config/pipewire fragment; it skips a link and any setting of theirs (#2432)";
  };
  "1798327487" = {
    edge = "only";
    decision = "ported";
    run = "upstream";
    reason = "the Quake console starts a terminal by default now; writes `agent` to ~/.config/omarchy/defaults/qconsole for a person without that file, so theirs keeps starting the agent (#2432)";
  };
  "1798390043" = {
    edge = "only";
    decision = "ported";
    run = "upstream";
    reason = "swaps two labels in ~/.config/tmux/tmux.conf where the lines are still Omarchy's; a file that cannot be written, as Home Manager's, is left alone with a message (#2432)";
  };
  "1796126326" = {
    edge = "only"; # quattro f327c2d's omarchy-theme-set-icons is a wrapper, which the scan does not follow (#2432)
    decision = "ported";
    run = "edited";
    reason = "refreshes the selected icon set only when its output paths are unmanaged (#1985)";
  };
  "1796213685" = {
    edge = "only"; # quattro f327c2d's omarchy-theme-set-icons is a wrapper, which the scan does not follow (#2432)
    decision = "ported";
    run = "edited";
    reason = "redraws Cursor's icon as Grok Build's mark when the icon outputs are unmanaged (#1985)";
  };
  "1796092766" = {
    decision = "declined";
    reason = "installs the ASUS Zenbook A14 camera support package and reloads udev with pacman and sudo, then auto-enables the camera tuning; Arch hardware enablement, and the tuning stays opt-in (#2155)";
  };
  "1796229600" = {
    decision = "declined";
    reason = "runs the Snapdragon video-decode installer, which writes Arch-specific decoder flags to the user's Chromium and Chrome configuration (#1985)";
  };
  "1796630073" = {
    edge = "only";
    decision = "declined";
    reason = "installs ssh-tpm-agent with omarchy-pkg-add, waits for Omarchy's TPM udev rule, then makes the TPM agent the user's SSH agent over gcr. On NixOS the package, the udev rule and the user agent units are the configuration's to choose (#2184)";
  };
  "1796371830" = {
    edge = "only";
    decision = "not-needed";
    reason = "Tiny is disabled and NixOS owns the sleep-lock user unit, which retains its graphical-session.target lifetime for the full desktop (#2132)";
  };
  "1796457399" = {
    edge = "only";
    decision = "not-needed";
    reason = "copies GTK bookmarks into ~/.config/folio/bookmarks.json; the packaged Folio 0.8.6 reads ~/.config/gtk-3.0/bookmarks itself while bookmarks.json is absent (omacom/folio#371)";
  };
  "1796658668" = {
    decision = "declined";
    reason = "installs lsp-plugins-lv2 with omarchy-pkg-add, then auto-enables the Lenovo Yoga Slim 7x 14Q8X9 speaker tuning; Nixarchy supports user-installed LSP limiter tuning and keeps activation opt-in";
  };
  "1796858936" = {
    decision = "declined";
    reason = "requires the Arch microsoft-surface-laptop-8-support package (checked with pacman and vercmp), reloads udev with sudo, then auto-enables the Surface Laptop 8 front camera tuning; Arch hardware enablement, and the tuning stays opt-in";
  };
  "1797182527" = {
    decision = "not-needed";
    reason = "rewrites the PATH DEFAULT line Omarchy's Arch installer wrote into /etc/security/pam_env.conf; NixOS generates that file and nixarchy never writes the line, so there is nothing to move";
  };
  "1797201613" = {
    edge = "only";
    decision = "not-needed";
    reason = "runs omarchy-agent-skills-link for the new omarchy-computer skill, which ships with the agent desktop tool (#2295); nixarchy-skills-relink on every activation links every shipped skill (#888, #2281)";
  };
  "1797208454" = {
    edge = "only";
    decision = "not-needed";
    reason = "runs omarchy-agent-skills-link for the new omarchy-phone skill; nixarchy-skills-relink on every activation links every shipped skill (#888, #2281)";
  };
  "1797249403" = {
    decision = "ported";
    run = "edited";
    reason = "on a laptop with Superwhisper, sets keepMicrophoneReady to false in ~/.config/superwhisper/preferences.json when the user never chose, and removes WirePlumber links into a superwhisper tree, so the sound chip can sleep; files Home Manager owns, and preferences that are not a JSON object, are left alone (#2398)";
  };
  "1797258432" = {
    edge = "only";
    decision = "not-needed";
    reason = "runs omarchy-agent-skills-link for the new omarchy-browser skill, which ships with the agent desktop tool (#2295); nixarchy-skills-relink on every activation links every shipped skill (#888, #2281)";
  };
  "1797955500" = {
    edge = "only";
    decision = "declined";
    reason = "waits for a linux-omarchy-dtbs version (pacman, vercmp), installs lenovo-yoga-slim-7-14q8y11-support, loads v4l2loopback and reloads udev with sudo, then auto-enables the Yoga Slim 7 14Q8Y11 front camera tuning; ARM Qualcomm hardware enablement, and the tuning stays opt-in (#2281)";
  };
  "1798067057" = {
    edge = "only";
    decision = "not-needed";
    reason = "waits for a linux-omarchy-dtbs version (pacman, vercmp), then enables the Samsung Galaxy Book4 Edge 16 front camera tuning; Snapdragon aarch64 hardware, which this port does not target";
  };
  "1798081780" = {
    edge = "only";
    decision = "declined";
    reason = "switches everyone who has not picked a cursor to Kite; here nobody's cursor changes until they choose one from Appearance > Cursors (#2281)";
  };
  "1798085000" = {
    edge = "only";
    decision = "not-needed";
    reason = "runs omarchy-install-video-decode only on Snapdragon aarch64, which this port does not target";
  };
  "1798135346" = {
    edge = "only";
    decision = "not-needed";
    reason = "copies the Theme Studio launcher into ~/.local/share/applications; the package ships it in share/applications, and icons are drawn at the next theme change";
  };
  "1798140438" = {
    edge = "only";
    decision = "not-needed";
    reason = "removes the launchers omarchy setup phone wrote into the home folder; ours came from the omarchy-phone package and leave with it, and nixarchy-skills-relink prunes the skill link (#2281)";
  };
  "1798488620" = {
    edge = "only";
    decision = "ported";
    run = "upstream";
    reason = "the shell loads a theme's fonts from a copy omarchy-theme-set keeps, which a theme applied before the update lacks; refreshes the theme only when it brings fonts (#2281)";
  };
  "1798501624" = {
    edge = "only";
    decision = "not-needed";
    reason = "display boot and front camera of the Samsung Galaxy Book4 Edge 14; Snapdragon aarch64 hardware, which this port does not target (#2281)";
  };
  "1798510085" = {
    edge = "only";
    decision = "not-needed";
    reason = "sleep mode and speaker tuning of the Samsung Galaxy Book4 Edge 14; Snapdragon aarch64 hardware, which this port does not target (#2281)";
  };
}
