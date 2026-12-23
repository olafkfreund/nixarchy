# Every Arch package name Omarchy's install lists name, and what this port does
# about it.
#
# Omarchy installs from install/*.packages. A name added there upstream is a
# decision for this port: ship it, let a NixOS option provide it, or leave it
# out knowingly. #1572 found Omarchy 4.5 adding Hype, Monologue, Signed,
# Disktree and the titlebars plugin, and nothing here saying so -- the delta
# script only reports a name changing, and nobody had decided about the new ones.
#
# ## The rule
#
# Each row is a decision. It has exactly ONE of:
#
#   nix     the attribute path in pkgs (with the nixarchy overlay) that
#           provides it, and nixarchy ships it: a runtime dependency, a
#           systemPackages entry, a font, or an app on by default through
#           programs.nixarchy.omarchyApps.enable.
#   module  the NixOS option that provides it, which modules/*.nix sets.
#   skip    a one-line reason it is knowingly absent. When unsure, say so here:
#           an honest skip is reviewed, a guess is trusted.
# `retired = true` records a name removed during quattro that an older pin still lists.
# `pkgbuild = true` records a name no install list has, because Arch's `omarchy`
# package pulls it in as a hard `depends` (omacom/omarchy-pkgs); the tree carries
# no PKGBUILD, so the check cannot hold such a row to a list.
#
# tests/omarchy-package-ledger.nix fails in three ways and names every offender
# in one pass: a name in the lists with no row (unclassified), a row for a name
# no list has any more (stale), and a `nix` attribute that does not evaluate
# (unresolvable). It does NOT check that a `module` option is set; that is
# read by hand against modules/*.nix.
{

  # ── Shipped as a package ──────────────────────────────────────────────────
  "adwaita-cursors" = {
    edge = "only";
    nix = "adwaita-icon-theme";
  };
  "aether" = {
    nix = "nixarchy-apps.aether";
  };
  "alsa-utils" = {
    nix = "alsa-utils";
  };
  "bat" = {
    nix = "bat";
  };
  "bluez-tools" = {
    nix = "bluez-tools";
  };
  "brightnessctl" = {
    nix = "brightnessctl";
  };
  "btop" = {
    nix = "btop";
  };
  "btrfs-progs" = {
    edge = "absent";
    nix = "btrfs-progs";
  };
  "chromium" = {
    edge = "absent";
    nix = "chromium";
  };
  "cliamp" = {
    nix = "cliamp";
  };
  "crun" = {
    edge = "only";
    skip = "podman's OCI runtime, a base package since quattro 74de104; here virtualisation.podman brings its own runtime where services.agent-local or Boxes turn podman on.";
  };
  "cups-pk-helper" = {
    nix = "cups-pk-helper";
  };
  "ddcutil" = {
    nix = "ddcutil";
  };
  "disktree-bin" = {
    nix = "disktree";
  };
  "dosfstools" = {
    nix = "dosfstools";
  };
  "eza" = {
    nix = "eza";
  };
  "fastfetch" = {
    nix = "fastfetch";
  };
  "fd" = {
    nix = "fd";
  };
  "ffmpeg" = {
    nix = "ffmpeg";
  };
  "ffmpegthumbnailer" = {
    nix = "ffmpegthumbnailer";
  };
  "folio" = {
    edge = "only";
    nix = "nixarchy-apps.folio";
  };
  "fontconfig" = {
    nix = "fontconfig";
  };
  "foot" = {
    nix = "foot";
  };
  "fzf" = {
    nix = "fzf";
  };
  "git" = {
    nix = "git";
  };
  "gliff" = {
    nix = "gliff";
  };
  "gnome-disk-utility" = {
    nix = "gnome-disk-utility";
  };
  "gnome-keyring" = {
    nix = "gnome-keyring";
  };
  "gnome-themes-extra" = {
    nix = "gnome-themes-extra";
  };
  "gpu-screen-recorder" = {
    nix = "gpu-screen-recorder";
  };
  "grim" = {
    nix = "grim";
  };
  "gum" = {
    nix = "gum";
  };
  "hp-omnibook-3-audio" = {
    edge = "only";
    skip = "HP OmniBook 3 (Snapdragon) speakers and microphones; aarch64 hardware, not targeted.";
  };
  "hp-omnibook-ultra-14-audio" = {
    edge = "only";
    skip = "HP OmniBook Ultra 14 (Snapdragon) speakers; aarch64 hardware, not targeted.";
  };
  "hp-omnibook-ultra-14-support" = {
    edge = "only";
    skip = "Arch laptop support bundle. NixOS hardware support belongs in the host hardware module.";
  };
  "hype" = {
    nix = "nixarchy-apps.hype";
  };
  "hyprland-guiutils" = {
    nix = "hyprland-guiutils";
  };
  "hyprland-preview-share-picker" = {
    nix = "hyprland-preview-share-picker";
  };
  "hyprpicker" = {
    nix = "hyprpicker";
  };
  "hyprsunset" = {
    nix = "hyprsunset";
  };
  "imagemagick" = {
    nix = "imagemagick";
  };
  "imv" = {
    edge = "absent";
    nix = "imv";
  };
  "inotify-tools" = {
    nix = "inotify-tools";
  };
  "intel-ipu7-drivers-dkms" = {
    edge = "only";
    skip = "Intel IPU7 camera driver as DKMS, the alternative to linux-omarchy-ipu7; same decision as intel-ipu7-camera, not enabled.";
  };
  "inxi" = {
    nix = "inxi";
  };
  "jq" = {
    nix = "jq";
  };
  "lazygit" = {
    nix = "lazygit";
  };
  "less" = {
    nix = "less";
  };
  "libpulse" = {
    edge = "absent";
    nix = "pulseaudio";
  };
  "libreoffice-fresh" = {
    nix = "libreoffice";
  };
  "libvips" = {
    nix = "vips";
  };
  "libyaml" = {
    nix = "libyaml";
  };
  "linux-omarchy-ipu7" = {
    edge = "only";
    skip = "Intel IPU7 camera module built for Omarchy's own kernel; NixOS does not run linux-omarchy, and intel-ipu7-camera is not enabled.";
  };
  "linux-omarchy-v4l2loopback" = {
    edge = "only";
    skip = "v4l2loopback built for Omarchy's own kernel, for the Cam Link 4K relay and IPU7 camera; NixOS does not run linux-omarchy, and the relay is not ported yet (#1610).";
  };
  "linux-omarchy-xpadneo" = {
    edge = "only";
    skip = "Prebuilt driver for the Arch linux-omarchy kernel. NixOS selects a driver built for its kernel.";
  };
  "localsend" = {
    nix = "localsend";
  };
  "maplemono-nf-cn-basic" = {
    edge = "only";
    skip = "Simplified Chinese monospace font installed by Arch's base list; NixOS retains its declarative font selection through fonts.packages.";
  };
  "man-db" = {
    nix = "man-db";
  };
  "microsoft-surface-snapdragon-addresses" = {
    edge = "only";
    skip = "Surface Laptop 7 (Snapdragon) board addresses; aarch64 hardware, not targeted.";
  };
  "mise-bin" = {
    skip = "nixarchy does not ship mise (#1625). A person who wants it adds pkgs.mise to their own configuration.";
  };
  "monologue" = {
    nix = "nixarchy-apps.monologue";
  };
  "mpv" = {
    edge = "absent";
    nix = "mpv";
  };
  "noto-fonts" = {
    nix = "noto-fonts";
  };
  "noto-fonts-cjk" = {
    edge = "absent";
    nix = "noto-fonts-cjk-sans";
  };
  "noto-fonts-cjk-vf" = {
    edge = "only";
    nix = "noto-fonts-cjk-sans";
  };
  "noto-fonts-emoji" = {
    nix = "noto-fonts-color-emoji";
  };
  "nvim" = {
    nix = "neovim";
  };
  "obsidian" = {
    nix = "obsidian";
  };
  "omacalc" = {
    nix = "nixarchy-apps.omacalc";
  };
  "omacut" = {
    nix = "nixarchy-apps.omacut";
  };
  "omarchy-boot-secure" = {
    edge = "only";
    skip = "Arch secure boot and key management. NixOS owns the bootloader and its keys.";
  };
  "omarchy-hyprland-titlebars" = {
    nix = "nixarchy-apps.omarchy-hyprland-titlebars";
  };
  "omarchy-nvim" = {
    nix = "omarchy-nvim-config";
  };
  "omarchy-local-ai" = {
    edge = "only";
    nix = "nixarchy-apps.omarchy-local-ai";
  };
  "omarchy-screensaver" = {
    edge = "only";
    nix = "nixarchy-apps.omarchy-screensaver";
  };
  "omarchy-tiny-background" = {
    edge = "only";
    skip = "Tiny session startup is disabled in the NixOS port.";
  };
  "omarchy-tiny-launcher" = {
    edge = "only";
    skip = "Only the disabled Tiny session starts the launcher.";
  };
  "omarchy-tiny-status" = {
    edge = "only";
    skip = "Tiny session startup is disabled in the NixOS port.";
  };
  "omasnap" = {
    nix = "nixarchy-apps.omasnap";
  };
  "omaview" = {
    edge = "only";
    nix = "nixarchy-apps.omaview";
  };
  "omawrite" = {
    nix = "nixarchy-apps.omawrite";
  };
  "owe" = {
    nix = "nixarchy-apps.owe";
  };
  "papers" = {
    edge = "only";
    nix = "papers";
  };
  "podman" = {
    edge = "only";
    skip = "a base package since quattro 74de104, for the local model runner; here services.agent-local and Boxes turn on virtualisation.podman, and the runner's preflight names that option (#1577).";
  };
  "xorg-xrandr" = {
    edge = "only";
    nix = "xrandr";
  };
  "pamixer" = {
    nix = "pamixer";
  };
  "pciutils" = {
    nix = "pciutils";
  };
  "pinta" = {
    # Quattro 882c109 dropped Pinta; main's tag still lists it.
    retired = true;
    nix = "pinta";
  };
  "plain" = {
    edge = "only";
    nix = "nixarchy-apps.plain";
  };
  "qrencode" = {
    nix = "qrencode";
  };
  "qtengine" = {
    edge = "only";
    nix = "qtengine";
  };
  "quickshell" = {
    nix = "quickshell";
  };
  "ripgrep" = {
    nix = "ripgrep";
  };
  "signed" = {
    nix = "nixarchy-apps.signed";
  };
  "slurp" = {
    nix = "slurp";
  };
  "snapper" = {
    edge = "absent";
    nix = "snapper";
  };
  "socat" = {
    nix = "socat";
  };
  "starship" = {
    nix = "starship";
  };
  "tesseract" = {
    nix = "tesseract";
  };
  "tldr" = {
    nix = "tldr";
  };
  "tmux" = {
    nix = "tmux";
  };
  "tree-sitter-cli" = {
    nix = "tree-sitter";
  };
  "ttf-jetbrains-mono-nerd-basic" = {
    nix = "nerd-fonts.jetbrains-mono";
  };
  "ttfx" = {
    nix = "nixarchy-apps.ttfx";
  };
  "udiskie" = {
    # Quattro fd25d60 switched to UDisks2; the RC fallback still lists udiskie.
    retired = true;
    nix = "udiskie";
  };
  "unzip" = {
    nix = "unzip";
  };
  "uwsm" = {
    nix = "uwsm";
    # Quattro replaced uwsm with its own systemd user session (#2258); main's tag still lists it.
    retired = true;
  };
  "wl-clipboard" = {
    nix = "wl-clipboard";
  };
  "woff2-font-awesome" = {
    nix = "font-awesome";
  };
  "wtype" = {
    nix = "wtype";
  };
  "xdg-desktop-portal-gtk" = {
    nix = "xdg-desktop-portal-gtk";
  };
  "xdg-desktop-portal-hyprland" = {
    nix = "xdg-desktop-portal-hyprland";
  };
  "xdg-terminal-exec" = {
    nix = "xdg-terminal-exec";
  };
  "xdg-user-dirs" = {
    edge = "only";
    nix = "xdg-user-dirs";
  };
  "xpadneo" = {
    edge = "only";
    skip = "The Arch kernel driver package is not installed imperatively. The NixOS module configures the driver for the running kernel.";
  };
  "yaru-icon-theme" = {
    edge = "absent";
    nix = "yaru-theme";
  };
  "yt-dlp" = {
    nix = "yt-dlp";
  };
  "zbar" = {
    nix = "zbar";
  };
  "zoxide" = {
    nix = "zoxide";
  };

  # ── Provided by a NixOS option the module sets ────────────────────────────
  "avahi" = {
    module = "services.avahi.enable";
  };
  "bash-completion" = {
    module = "programs.bash.completion.enable";
  };
  "bluez" = {
    module = "hardware.bluetooth.enable";
  };
  "bluez-utils" = {
    module = "hardware.bluetooth.enable";
  };
  "cups" = {
    module = "services.printing.enable";
  };
  "cups-filters" = {
    module = "services.printing.enable";
  };
  "docker" = {
    module = "virtualisation.docker.rootless.enable";
  };
  "fcitx5" = {
    module = "i18n.inputMethod.enable";
  };
  "fcitx5-chewing" = {
    module = "i18n.inputMethod.fcitx5.addons";
  };
  "fcitx5-chinese-addons" = {
    module = "i18n.inputMethod.fcitx5.addons";
  };
  "fcitx5-gtk" = {
    module = "i18n.inputMethod.enable";
  };
  "fcitx5-hangul" = {
    module = "i18n.inputMethod.fcitx5.addons";
  };
  "fcitx5-mozc" = {
    module = "i18n.inputMethod.fcitx5.addons";
  };
  "fcitx5-qt" = {
    module = "i18n.inputMethod.enable";
  };
  "fcitx5-table-extra" = {
    module = "i18n.inputMethod.fcitx5.addons";
  };
  "gvfs-mtp" = {
    module = "services.gvfs.enable";
  };
  "gvfs-nfs" = {
    module = "services.gvfs.enable";
  };
  "gvfs-smb" = {
    module = "services.gvfs.enable";
  };
  "hyprland" = {
    module = "programs.hyprland.enable";
  };
  "linux-firmware" = {
    edge = "absent";
    module = "hardware.enableRedistributableFirmware";
  };
  "networkmanager" = {
    module = "networking.networkmanager.enable";
  };
  "nss-mdns" = {
    module = "services.avahi.nssmdns4";
  };
  "omarchy-power-profiles-daemon" = {
    module = "services.power-profiles-daemon.enable";
  };
  "pipewire" = {
    edge = "absent";
    module = "services.pipewire.enable";
  };
  "pipewire-alsa" = {
    edge = "absent";
    module = "services.pipewire.alsa.enable";
  };
  "pipewire-jack" = {
    nix = "pipewire.jack";
  };
  "pipewire-pulse" = {
    edge = "absent";
    module = "services.pipewire.pulse.enable";
  };
  "plocate" = {
    module = "services.locate.enable";
  };
  "plymouth" = {
    module = "boot.plymouth.enable";
  };
  "rtkit" = {
    module = "security.rtkit.enable";
  };
  "sddm" = {
    # Quattro moved its login screen to greetd; the tag still lists SDDM (#1985).
    retired = true;
    module = "services.displayManager.sddm.enable";
  };
  "greetd" = {
    edge = "only";
    module = "services.greetd.enable";
  };
  "udisks2" = {
    edge = "only";
    module = "services.udisks2.enable";
  };
  "ufw" = {
    module = "networking.firewall.enable";
  };
  "wireless-regdb" = {
    module = "hardware.wirelessRegulatoryDatabase";
  };
  "wireplumber" = {
    module = "services.pipewire.wireplumber.enable";
  };
  "zram-generator" = {
    module = "zramSwap.enable";
  };

  # ── Arch-only tooling and packaging ───────────────────────────────────────
  "autoconf-archive" = {
    edge = "absent";
    skip = "Arch build dependency; not installed by default.";
  };
  "base" = {
    edge = "absent";
    skip = "Arch base meta-package; NixOS has its own base system.";
  };
  "base-devel" = {
    skip = "Arch build meta-package; makepkg is not used here.";
  };
  "dkms" = {
    edge = "absent";
    skip = "Arch out-of-tree module build; NixOS builds modules into the kernel package set.";
  };
  "expac" = {
    skip = "pacman helper.";
  };
  "fakeroot" = {
    skip = "makepkg helper; not used on NixOS.";
  };
  "kernel-modules-hook" = {
    skip = "Arch kernel-upgrade hook; NixOS boots a generation that carries its own modules.";
  };
  "limine" = {
    edge = "absent";
    skip = "Arch boot-loader choice; the installer picks the boot loader.";
  };
  "limine-mkinitcpio-hook" = {
    edge = "absent";
    skip = "Arch limine/mkinitcpio integration.";
  };
  "limine-snapper-sync" = {
    edge = "absent";
    skip = "Arch limine/snapper integration.";
  };
  "pacman-contrib" = {
    skip = "pacman tooling; nixarchy ships a pacman shim instead.";
  };
  "ufw-docker" = {
    skip = "Arch ufw/docker glue; the firewall is a NixOS option.";
  };
  "yay" = {
    skip = "AUR helper; no AUR here.";
  };
  "yay-debug" = {
    edge = "absent";
    skip = "AUR helper debug package.";
  };

  # ── Hardware this port does not target ────────────────────────────────────
  "acer-aspire-16-ai-audio" = {
    skip = "an Arch package fixing one Acer laptop's speaker topology; not checked against nixos-hardware";
    edge = "only";
  };
  "asus-zenbook-a16-audio" = {
    edge = "only";
    skip = "ASUS Zenbook A16 speaker quirk from Omarchy's Arch repo; a host with one carries it in its own config or nixos-hardware.";
  };
  "asus-zenbook-a16-firmware" = {
    edge = "only";
    skip = "ASUS Zenbook A16 firmware from Omarchy's Arch repo; not targeted.";
  };
  "anduril-bluechip-support" = {
    edge = "only";
    skip = "Arch hardware support for Anduril Bluechip; no targeted NixOS host has this device.";
  };
  "asus-zenbook-a16-support" = {
    edge = "only";
    skip = "Arch hardware support for ASUS Zenbook A16; a host with one needs its own NixOS hardware configuration.";
  };
  "iptsd" = {
    edge = "only";
    skip = "Surface touch and pen daemon; a Surface host gets it from nixos-hardware's microsoft-surface modules, not from this port.";
  };
  "microsoft-surface-laptop-8-support" = {
    edge = "only";
    skip = "One Microsoft laptop; not targeted.";
  };
  "microsoft-surface-laptop-7-support" = {
    edge = "only";
    skip = "Surface Laptop 7 (Snapdragon) battery and camera support; aarch64 hardware, not targeted.";
  };
  "microsoft-surface-pro-11-sensors" = {
    edge = "only";
    skip = "Surface Pro 11 (Snapdragon) sensors; aarch64 hardware, not targeted.";
  };
  "microsoft-surface-pro-11-support" = {
    edge = "only";
    skip = "Surface Pro 11 (Snapdragon) board support; aarch64 hardware, not targeted.";
  };
  "microsoft-surface-pro-12th-edition-support" = {
    edge = "only";
    skip = "Surface Pro 12th Edition (Snapdragon X2) board support for Arch. A Surface host selects its hardware support in the NixOS configuration (#1985).";
  };
  "apple-bcm-firmware-fetcher" = {
    skip = "Apple Silicon hardware; this port targets x86_64.";
  };
  "apple-t2-audio-config" = {
    skip = "Intel T2 Mac hardware; not targeted.";
  };
  "asahi-bless" = {
    retired = true;
    skip = "Apple Silicon hardware; this port targets x86_64.";
  };
  "aurora-bless" = {
    edge = "only";
    skip = "Apple Silicon hardware; this port targets x86_64.";
  };
  "ath12k-board-fallback" = {
    edge = "only";
    skip = "Arch board-data fallback for unlisted Qualcomm Wi-Fi cards; not targeted.";
  };
  "asdcontrol" = {
    skip = "Apple Studio Display brightness; not shipped.";
  };
  "asus-proart-p14-audio" = {
    edge = "only";
    skip = "One ASUS laptop; not targeted.";
  };
  "asus-proart-p16-audio" = {
    skip = "ASUS ProArt P16 (NVIDIA N1x, aarch64) speaker firmware; not targeted (#2155).";
  };
  "asus-proart-pz13-audio" = {
    edge = "only";
    skip = "One ASUS laptop; not targeted.";
  };
  "asus-zenbook-14-ux3480qa-audio" = {
    edge = "only";
    skip = "One ASUS laptop; not targeted.";
  };
  "asusctl" = {
    skip = "ASUS laptops; services.asusd is the user choice.";
  };
  "avd-fw" = {
    skip = "Apple Silicon hardware; this port targets x86_64.";
  };
  "bolt" = {
    skip = "Thunderbolt authorisation; services.hardware.bolt is not enabled here.";
  };
  "broadcom-wl-dkms" = {
    skip = "Proprietary Broadcom Wi-Fi; a user hardware choice.";
  };
  "dell-xps-touchpad-haptics" = {
    skip = "Dell XPS hardware; not targeted.";
  };
  "dell-xps13-sidecar-amps" = {
    retired = true;
    skip = "Dell XPS hardware; not targeted.";
  };
  "egl-wayland" = {
    edge = "absent";
    skip = "NVIDIA EGL glue; comes with the user NVIDIA driver choice.";
  };
  "intel-ipu7-camera" = {
    skip = "Intel IPU7 camera; unsure whether nixpkgs hardware.ipu7 covers it, not enabled.";
  };
  "intel-lpmd" = {
    skip = "Intel low-power daemon; not enabled.";
  };
  "intel-media-driver" = {
    skip = "Intel VA-API driver: a host gets it from nixos-hardware's common-gpu-intel or its own hardware.graphics.extraPackages, not from this port.";
  };
  "lib32-nvidia-580xx-utils" = {
    edge = "absent";
    skip = "As nvidia-open-dkms.";
  };
  "lib32-nvidia-utils" = {
    edge = "absent";
    skip = "As nvidia-open-dkms; 32-bit is hardware.graphics.enable32Bit, left to the user.";
  };
  "facetimehd-dkms" = {
    edge = "only";
    skip = "The FaceTime HD camera driver of Intel Macs; here hardware.facetimehd.enable provides it, which needs unfree firmware, so it is the user's own hardware choice and not set.";
  };
  "facetimehd-firmware-fetcher" = {
    edge = "only";
    skip = "As facetimehd-dkms: hardware.facetimehd.enable brings the firmware in nixpkgs, so nothing downloads it from Apple at boot.";
  };
  "kmscon" = {
    edge = "only";
    skip = "Draws Omarchy's Arch installer and first-boot owner setup (omarchy-provision-owner), neither of which runs here; nixarchy has its own installer.";
  };
  "pi-coding-agent" = {
    edge = "only";
    skip = "A base package upstream. Here it is not on every machine: our omarchy-default-agent installs pi from nixpkgs on request, and services.agent-local puts it in the system with its agents list (#1896).";
  };
  "libva-intel-driver" = {
    skip = "Old Intel VA-API driver; not listed.";
  };
  "libva-nvidia-driver" = {
    skip = "As nvidia-open-dkms.";
  };
  "libva-v4l2_request-avd" = {
    skip = "Apple Silicon hardware; this port targets x86_64.";
  };
  "libvpl" = {
    skip = "Intel video library; not listed.";
  };
  "linux-firmware-cirrus-dx13260" = {
    retired = true;
    skip = "Cirrus codec firmware for one laptop; not targeted.";
  };
  "linux-firmware-marvell" = {
    module = "hardware.enableRedistributableFirmware"; # linux-firmware carries Marvell's blobs
  };
  "linux-firmware-qcom" = {
    skip = "Qualcomm (aarch64); not targeted.";
  };
  "linux-omarchy" = {
    skip = "Omarchy own kernel for n1x; nixarchy uses the NixOS kernel.";
  };
  "linux-omarchy-headers" = {
    skip = "As linux-omarchy.";
  };
  "linux-omarchy-nvidia-580xx" = {
    edge = "only";
    skip = "Prebuilt NVIDIA 580xx modules for linux-omarchy; nixarchy uses the NixOS kernel, and the driver is the user own hardware.nvidia choice.";
  };
  "linux-omarchy-nvidia-open" = {
    edge = "only";
    skip = "Prebuilt NVIDIA modules for linux-omarchy; nixarchy uses the NixOS kernel, and the driver is the user own hardware.nvidia choice.";
  };
  "linux-t2" = {
    skip = "Intel T2 Mac kernel; not targeted.";
  };
  "linux-t2-headers" = {
    skip = "Intel T2 Mac kernel; not targeted.";
  };
  "macbook12-spi-driver-dkms" = {
    skip = "MacBook12 hardware; not targeted.";
  };
  "nsight-compute" = {
    skip = "GB10 (aarch64) only.";
  };
  "nsight-systems" = {
    skip = "GB10 (aarch64) only.";
  };
  "nvidia-580xx-dkms" = {
    skip = "As nvidia-open-dkms.";
  };
  "nvidia-580xx-utils" = {
    skip = "As nvidia-open-dkms.";
  };
  "nvidia-container-toolkit" = {
    skip = "GB10 (aarch64) only.";
  };
  "nvidia-dkms" = {
    edge = "absent";
    skip = "As nvidia-open-dkms.";
  };
  "nvidia-open-dkms" = {
    edge = "absent";
    skip = "The NVIDIA driver is the user own hardware.nvidia choice; Omarchy picks an Arch package by detection, nixarchy does not.";
  };
  "nvidia-utils" = {
    skip = "As nvidia-open-dkms.";
  };
  "omarchy-mac" = {
    skip = "Apple Silicon hardware; this port targets x86_64.";
  };
  "omarchy-mac-boot" = {
    skip = "Apple Silicon hardware; this port targets x86_64.";
  };
  "pipewire-libcamera" = {
    skip = "Qualcomm/other camera path; not shipped.";
  };
  "qcom-firmware-extract" = {
    skip = "Qualcomm (aarch64); not targeted.";
  };
  "qmk-hid" = {
    skip = "Keyboard firmware tool; not shipped.";
  };
  "raspberry-pi-4-bluetooth-firmware" = {
    edge = "only";
    skip = "Raspberry Pi 4 hardware (aarch64); this port targets x86_64.";
  };
  "rdma-core" = {
    skip = "GB10 (aarch64) only.";
  };
  "samsung-galaxy-book4-edge-14-support" = {
    edge = "only";
    skip = "Samsung Galaxy Book4 Edge 14 (Snapdragon) board package; aarch64 hardware, not targeted.";
  };
  "sof-firmware" = {
    module = "hardware.enableRedistributableFirmware"; # nixos/modules/hardware/all-firmware.nix lists it
  };
  "systemd-stub-omarchy" = {
    edge = "only";
    skip = "Snapdragon boot-image stub holding every device tree (quattro dceae18); aarch64 hardware, not targeted.";
  };
  "systemd-ukify" = {
    skip = "Qualcomm (aarch64) boot tooling; not targeted.";
  };
  "t2fanrd" = {
    skip = "Intel T2 Mac fan daemon; not targeted.";
  };
  "thermald" = {
    skip = "Intel thermal daemon; services.thermald is not enabled here.";
  };
  "tuxedo-drivers-nocompatcheck-dkms" = {
    edge = "absent";
    skip = "Tuxedo laptops; hardware.tuxedo-drivers is the user choice.";
  };
  "vpl-gpu-rt" = {
    skip = "Intel video runtime; not listed.";
  };
  "vulkan-asahi" = {
    edge = "absent";
    skip = "Apple Silicon hardware; this port targets x86_64.";
  };
  "vulkan-freedreno" = {
    skip = "Qualcomm GPU; Mesa on NixOS covers freedreno.";
  };
  "vulkan-panfrost" = {
    skip = "Arm Mali GPU on aarch64 boards; this port targets x86_64, and NixOS's Mesa carries panfrost where it applies (#2155).";
  };
  "hp-omnibook-3-16-ct0-audio" = {
    skip = "HP OmniBook 3 (aarch64) audio firmware; not targeted (#2155).";
  };
  "asus-zenbook-a14-ux3407na-support" = {
    skip = "ASUS Zenbook A14 (Snapdragon, aarch64) camera support; not targeted (#2155).";
  };
  "vulkan-intel" = {
    skip = "Mesa on NixOS covers Intel Vulkan.";
  };
  "vulkan-radeon" = {
    skip = "Mesa on NixOS covers Radeon Vulkan.";
  };
  "wf-recorder" = {
    skip = "nixpkgs has it; this port ships gpu-screen-recorder and wl-screenrec instead.";
  };
  "widevine" = {
    skip = "aarch64 Widevine for Apple Silicon.";
  };

  # ── Libraries and language packages that dependants bring ─────────────────
  "dotnet-runtime" = {
    # Quattro 882c109 dropped it with Pinta; main's tag still lists it.
    retired = true;
    skip = "Language runtime; the dotnet app installs the SDK.";
  };
  "gst-plugin-pipewire" = {
    skip = "GStreamer plugin; not shipped separately.";
  };
  "gtk4-layer-shell" = {
    edge = "absent";
    skip = "Library; comes with the programs that link it.";
  };
  "libsecret" = {
    skip = "Library; comes with the programs that link it.";
  };
  "lua51" = {
    skip = "Arch Neovim plugin dependency; Neovim comes from nixpkgs.";
  };
  "luarocks" = {
    skip = "Arch Neovim plugin dependency; Neovim comes from nixpkgs.";
  };
  "mariadb-libs" = {
    skip = "Library for Arch language bindings.";
  };
  "postgresql-libs" = {
    skip = "Library for Arch language bindings.";
  };
  "python-gobject" = {
    skip = "Arch python bindings; nautilus-python and friends not shipped.";
  };
  "python-poetry-core" = {
    skip = "Arch python build dependency.";
  };
  "qt6-base" = {
    skip = "Qt runtime; our Qt apps carry theirs through wrapQtAppsHook.";
  };
  "qt6-declarative" = {
    skip = "As qt6-base.";
  };
  "qt6-imageformats" = {
    skip = "As qt6-base.";
  };
  "qt6-multimedia" = {
    skip = "As qt6-base.";
  };
  "qt6-svg" = {
    skip = "As qt6-base.";
  };
  "qt6-wayland" = {
    skip = "As qt6-base.";
  };
  "ruby" = {
    skip = "Language runtime; installed on request through the language rows.";
  };
  "webp-pixbuf-loader" = {
    edge = "absent";
    skip = "gdk-pixbuf loader; not shipped separately.";
  };

  # ── nixpkgs has it; this port does not install it by default ──────────────
  "ssh-tpm-agent" = {
    edge = "only";
    skip = "quattro d10a208's TPM SSH agent (#2184): replacing the user's SSH agent is the configuration's choice, so migration 1796630073 is declined and the menu rows that need it are hidden.";
  };
  "amdsmi" = {
    edge = "only";
    skip = "Optional AMD GPU telemetry via rocmPackages.amdsmi. Keep it opt-in (#2132).";
  };
  "cmake" = {
    skip = "the omarchy-app skill builds through its own Nix flake, which brings CMake";
    edge = "only";
  };
  "docker-buildx" = {
    skip = "nixpkgs docker bundles it.";
  };
  "docker-compose" = {
    skip = "Not installed by default; installable with the Install menu.";
  };
  "exfatprogs" = {
    skip = "Not installed by default.";
  };
  "google-chrome" = {
    skip = "unfree; Chromium stays nixarchy's default browser, and Install > Browser offers Chrome";
    edge = "only";
  };
  "herdr" = {
    nix = "herdr";
  };
  "inetutils" = {
    skip = "Not installed by default.";
  };
  "lsp-plugins-lv2" = {
    skip = "Mapped for pkg-add advice only (data/arch-extras.nix); not installed.";
  };
  "mpv-mpris" = {
    edge = "absent";
    skip = "Unsure; mpv-with-scripts may carry it.";
  };
  "qemu-user-static-binfmt" = {
    skip = "Not installed by default.";
  };
  "rocminfo" = {
    edge = "only";
    skip = "Optional AMD GPU diagnostics via rocmPackages.rocminfo. Keep it opt-in (#2132).";
  };
  "rocm-smi-lib" = {
    edge = "only";
    skip = "Optional AMD GPU management via rocmPackages.rocm-smi. Keep it opt-in (#2132).";
  };
  "superwhisper-bin" = {
    skip = "Packaged here, but arrives only when the person chooses it.";
  };
  "system-config-printer" = {
    skip = "Not installed by default.";
  };
  "tesseract-data-eng" = {
    skip = "nixpkgs tesseract bundles English data.";
  };
  "tobi-try" = {
    skip = "Not packaged here.";
  };
  "ttf-ia-writer" = {
    # Quattro ff6533e stopped installing the iA Writer fonts (#1896); the tag still lists them.
    edge = "absent";
    skip = "Not packaged here.";
  };
  "tzupdate" = {
    skip = "services.tzupdate is not enabled here.";
  };
  "usage" = {
    skip = "Not installed by default.";
  };
  "v4l2-relayd" = {
    skip = "Upstream's Cam Link 4K relay. Not ported yet; an opt-in module would use boot.extraModulePackages and services.v4l2-relayd (#1610).";
  };
  "v4l2loopback-dkms" = {
    skip = "Upstream's Cam Link 4K relay. Not ported yet; an opt-in module would use boot.extraModulePackages and services.v4l2-relayd (#1610).";
  };
  "v4l2loopback-utils" = {
    skip = "Upstream's Cam Link 4K relay. Not ported yet; an opt-in module would use boot.extraModulePackages and services.v4l2-relayd (#1610).";
  };
  "vi" = {
    module = "environment.systemPackages"; # lowPrio wrapper to nvim in modules/nixos.nix (#1623)
  };
  "whois" = {
    skip = "Not installed by default.";
  };
  "asus-proart-p14-speaker-firmware" = {
    skip = "One ASUS laptop; not targeted.";
    edge = "absent";
  };
  "evince" = {
    nix = "evince";
    edge = "absent";
  };
  "moonlight-qt" = {
    nix = "moonlight-qt";
    edge = "absent";
  };
  "nautilus" = {
    nix = "nautilus";
    edge = "absent";
  };
  "nautilus-python" = {
    skip = "Nautilus extension host; not shipped.";
    edge = "absent";
  };
  "sushi" = {
    nix = "sushi";
    edge = "absent";
  };
  "terminus-font" = {
    skip = "console font for upstream's Arch first-boot screens (install/provisioning/console-font.sh); the console here is configured by the flake.";
    edge = "only";
  };
  "xorg-xsetroot" = {
    skip = "X11 tool; the session is Wayland.";
    edge = "absent";
  };
  "fantasi" = {
    edge = "only";
    skip = "Omarchy's local-model image maker (omacom/fantasi, C++), new in quattro 2eb7eb3 and not packaged yet; its install migration is not-needed until it is (#1847)";
  };
  "flowtunes" = {
    edge = "only";
    skip = "Omarchy's endless genre-music player (omacom/flowtunes), new in quattro e4635a4's base list and not packaged yet; its install migration is not-needed until it is (#1896)";
  };
  "nodejs" = {
    edge = "only";
    nix = "nodejs";
  };
  "playwright-cli" = {
    edge = "only";
    skip = "Upstream CLI is installed by its package manager; omarchy-agent-look-page here uses nixpkgs playwright-driver and nodejs directly.";
  };
  "uv" = {
    edge = "only";
    nix = "uv";
  };
  "ghostscript" = {
    edge = "only";
    skip = "added to quattro 2eb7eb3's base list with no caller in bin/, default/ or shell/; left out until something here needs it (#1847)";
  };
  "omarchy-themes-intros" = {
    edge = "only";
    skip = "intro videos for the stock themes; omarchy-theme-set copies them only when the packaged directory exists, so themes switch without them. Not packaged yet (#1847)";
  };
  # The stock themes' stills; omarchy-theme-set reads them from this package (#2246).
  "omarchy-themes-backgrounds" = {
    pkgbuild = true;
    nix = "omarchy-themes-backgrounds";
  };
  "omarchy-themes-loops" = {
    edge = "only";
    skip = "background loops for OWE; omarchy-theme-set copies them only when the packaged directory exists, so themes switch without them. Not packaged yet (#1847)";
  };
  "seatd" = {
    edge = "only";
    skip = "the seat daemon for the sway that hosts Omarchy's own greeter; nixarchy's greetd (modules/greetd.nix) runs its own greeter under logind (#1985).";
  };
  "omarchy-splashd" = {
    edge = "only";
    skip = "Omarchy's native boot splash daemon, started from its initcpio hook and splash session; nixarchy keeps the NixOS initrd and Plymouth (#2155).";
  };
  "sway" = {
    edge = "only";
    skip = "hosts Omarchy's own greeter (default/splash/sway.conf); nixarchy's greetd (modules/greetd.nix) runs its own greeter (#1985).";
  };
  "wlroots0.20" = {
    edge = "only";
    skip = "sway's library, for Omarchy's own greeter; not needed while sway is skipped (#1985).";
  };
  "linux-omarchy-openrazer" = {
    edge = "only";
    skip = "OpenRazer built for Omarchy's own kernel; NixOS does not run linux-omarchy (#1985).";
  };
  "openrazer-driver" = {
    edge = "only";
    skip = "Razer keyboard lighting; on NixOS that is hardware.openrazer.enable plus the openrazer group, left to the user's own config (#1985).";
  };
  "lenovo-yoga-slim-7-14q8y11-audio" = {
    edge = "only";
    skip = "Lenovo Yoga Slim 7 14Q8Y11 (Snapdragon, aarch64) speakers; not targeted (#2281).";
  };
  "lenovo-yoga-slim-7-14q8y11-support" = {
    edge = "only";
    skip = "Lenovo Yoga Slim 7 14Q8Y11 (Snapdragon, aarch64) camera support; not targeted (#2281).";
  };
  "qualcomm-glymur-power" = {
    edge = "only";
    skip = "Snapdragon X2 (aarch64) power and sleep support; this port targets x86_64 (#2281).";
  };
}
