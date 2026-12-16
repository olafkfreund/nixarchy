# Every file in upstream's /etc overlay, and what answers it here.
#
# Omarchy's Arch package copies `etc/` straight into `/etc`. This port copies
# the same tree into `$out/share/omarchy/etc` -- the `cp -r .` in
# pkgs/omarchy/default.nix -- and, until #649, NOTHING INSTALLED IT. Not one
# of these 40 files was read on a running nixarchy machine, and until this
# file existed nothing in the repository said so, or said what took each
# one's place. Now the rows classed `installed` are the exception, and this
# file is what installs them: modules/nixos.nix reads it and declares
# environment.etc.<path> for each, pointing at the shipped file.
#
# So the risk is not that a file is ignored. It is that a file is ignored
# WITHOUT A DECISION: upstream adds a sysctl, a modprobe quirk, a sudoers
# rule, and the desktop quietly behaves differently from Omarchy's with
# nothing to notice it.  A row here is that decision, written down.
#
# ## The rule that keeps this file honest
#
# tests/etc-overlay.nix diffs these keys against the shipped tree and fails in
# BOTH directions: a file upstream ships with no row is unclassified, and a row
# for a file upstream dropped is stale. So a source bump cannot be merged by
# editing this file alone -- the same argument data/bin-ledger.nix makes about
# classification, applied to an inventory.
#
# A sysctl.d row may also carry differs."<key>" = { upstream = "<value>"; reason = "..."; };
# when this port deliberately sets another value. tests/etc-sysctl.nix accepts it only
# while upstream still says <value> and the configuration still differs.
#
# ## The classes
#
#   native      a NixOS option in modules/ declares the equivalent
#   installed   the file itself, at its upstream path, through environment.etc
#               in modules/nixos.nix -- which reads this class from this file
#   seed        modules/home.nix seeds it per user
#   covered     another mechanism satisfies it -- the reason names which
#   na          Arch-stack specific, nothing here to answer it
#   divergent   meaningful on NixOS, deliberately NOT adopted
#
# `divergent` is not in #642's four classes, and is the reason this file is
# worth reading: a row that would do something here and that we deliberately do
# not do, with the measured reason. #642 found fourteen. #649 adopted eleven as
# NixOS options (`native`), found nixpkgs already sets the file-watcher limit
# (`covered`), and kept the two passwordless sudoers rules `divergent` -- on
# NixOS they name an envfs path resolved through the caller's PATH, and change
# state a rebuild reverts. Calling any of them `na` would have made the
# inventory the rubber stamp #642 warns about.
#
# No row is `seed`: modules/home.nix seeds `config/` and `default/`, never
# `etc/`. Two files here (fastfetch and kitty) are the system half of a pair
# whose user half IS seeded, and both were `divergent` until #649 made them
# `installed`. Those two were the user-visible symptoms -- a stub config
# pointing at a file that did not exist, an About screen in fastfetch's stock
# layout -- and a file whose program reads it by path is the same shape of
# change: turn the row's class, and modules/nixos.nix installs it.
#
# ## What a reason is for
#
# One or two sentences a reader can check after an Omarchy release, naming the
# option, the file, or the mechanism. "Not applicable to NixOS" is true of the
# whole tree and therefore distinguishes nothing; the check enforces a floor on
# reason length for that reason alone.
#
# The fail-closed manifest and the both-direction inventory diff are ideas from
# zicochaos/omarchy-nix (MIT), an independent port that built the comparison
# this repository had only written down. The code here is ours.
{
  "NetworkManager/conf.d/omarchy-connectivity.conf" = {
    class = "native";
    reason = "NetworkManager's connectivity check against http://ping.omacom.io/nm-check.txt (204, empty body), which upstream's captive-portal flow waits on through `nmcli networking connectivity check`. modules/nixos.nix sets networking.networkmanager.settings.connectivity uri and response at mkDefault rather than shipping the conf.d file, which NetworkManager reads after NetworkManager.conf and would override a user's own setting. Off: networking.networkmanager.settings.connectivity.enabled = false (#1428).";
  };
  "NetworkManager/conf.d/omarchy-wifi-powersave.conf" = {
    class = "native";
    reason = "wifi.powersave = 2 turns the driver's power saving off, which stops the latency spikes and dropped links on idle wifi. modules/nixos.nix sets networking.networkmanager.wifi.powersave = false at mkDefault, which NetworkManager's module writes as that same value.";
  };

  "NetworkManager/dispatcher.d/95-omarchy-captive-dns" = {
    edge = "only";
    class = "divergent";
    reason = "Not installed (#2281). It hands omarchy-network-captive-dns a fallback to DHCP DNS when omarchy-dns has pinned global DNS in /etc/NetworkManager/conf.d/20-omarchy-dns.conf and a captive portal blocks it. omarchy-dns refuses here and names networking.nameservers (#1304), so that file never exists and the helper would have nothing to undo. A user who pins DNS through networking.nameservers behind a captive portal is not covered; that is recorded on #2281.";
  };
  "cups/cups-browsed.conf" = {
    class = "covered";
    reason = "services.printing.browsed.enable = false in modules/nixos.nix, so cups-browsed never runs and has no configuration to read. Discovery is avahi's here, enabled in the same block with nssmdns4.";
  };

  "cups/cups-files.conf" = {
    class = "native";
    reason = "services.printing.enable generates /etc/cups/cups-files.conf from the module. The User/Group 209 in upstream's copy is Arch's cups uid, which is exactly the kind of number a NixOS machine must not be handed.";
  };

  "docker/daemon.json" = {
    class = "native";
    reason = "json-file log rotation at 10m x 5, set on the rootless daemon Docker runs as here through virtualisation.docker.rootless.daemon.settings at mkDefault. The bip/dns half pins the rooted bridge to the resolved stub, and rootless Docker (slirp4netns) has no such bridge, so that half is not carried.";
  };

  "fastfetch/config.jsonc" = {
    class = "installed";
    reason = "Upstream's About layout, which omarchy-launch-about renders through fastfetch and fastfetch finds at /etc/fastfetch/config.jsonc when ~/.config has none. Installed as the shipped file, so the one patch this repository applies to the etc tree (pkgs/omarchy/default.nix, the Nixarchy OS line) is read. #649.";
  };

  "gnupg/dirmngr.conf" = {
    class = "na";
    reason = "Keyserver fallbacks and a short connect timeout for the system dirmngr, which on Arch exists to keep `pacman-key --refresh-keys` working. There is no system keyring to refresh here; a user's own gpg reads ~/.gnupg/dirmngr.conf, which is theirs.";
  };

  "limine-entry-tool.d/omarchy-defaults.conf" = {
    class = "covered";
    reason = "limine-entry-tool is Arch-only and installer/host.nix boots systemd-boot. The half that is not about the bootloader -- a quiet splash -- is nixpkgs': boot.plymouth adds `splash` and NixOS already passes loglevel and udev.log_level. The snapshot entries are snapper's, which this port does not use.";
  };

  "limine-entry-tool.d/omarchy-uki.conf" = {
    class = "na";
    reason = "Turns on unified-kernel-image generation in limine-entry-tool. NixOS builds its boot entries from the system closure, so there is no equivalent switch to set.";
  };

  "mise/conf.d/omarchy-agent-accounts.toml" = {
    edge = "absent";
    class = "divergent";
    reason = "Not installed: nixarchy ships no mise (#1625). Inert under share/omarchy/etc so checks.etc-overlay still sees upstream.";
  };

  "mise/conf.d/omarchy-tools.toml" = {
    class = "divergent";
    reason = "Lazy mise installs of about 22 tools (node, gh, claude, codex and more). Deliberately not adopted: nixarchy ships no mise (#1625), and it would put mise downloads ahead of the Nix builds, which is what data/apps.nix exists to prevent.";
  };

  "mise/conf.d/omarchy.toml" = {
    class = "divergent";
    reason = "Not installed: nixarchy ships no mise (#1625). Inert under share/omarchy/etc so checks.etc-overlay still sees upstream.";
  };

  "mkinitcpio.conf.d/00-omarchy-hooks.conf" = {
    class = "na";
    reason = "The platform's HOOKS baseline for mkinitcpio. NixOS builds its initrd from boot.initrd.*; there is no hook list to set.";
  };

  "mkinitcpio.conf.d/i2c_hid_of_module.conf" = {
    class = "na";
    reason = "MODULES+=(i2c-hid-of) for mkinitcpio, only when omarchy-hw-aarch64-qualcomm detects a Snapdragon laptop, so its internal keyboard can type the disk passphrase. nixarchy builds x86_64-linux only, and NixOS builds its initrd from boot.initrd.*; there is no MODULES list to append to.";
  };

  "mkinitcpio.conf.d/omarchy_compression.conf" = {
    edge = "only";
    class = "na";
    reason = "Sets mkinitcpio's COMPRESSION to zstd, because Arch Linux ARM patches its fallback to single-core gzip. NixOS builds its initrd from boot.initrd.*, whose compressor is boot.initrd.compressor (zstd by default), so there is no mkinitcpio setting to make.";
  };
  "mkinitcpio.conf.d/omarchy_hooks.conf" = {
    class = "na";
    reason = "HOOKS for mkinitcpio, including dropping kms on an NVIDIA-only machine. NixOS builds its initrd from boot.initrd.*; there is no hook list to order.";
  };

  "mkinitcpio.conf.d/omarchy_mount_events.conf" = {
    class = "na";
    edge = "only";
    reason = "Copies systemd's 20-mount-events.conf into a mkinitcpio systemd initramfs, so PID 1 in the initrd keeps the raised mount-event burst. NixOS builds its initrd from boot.initrd.*, and modules/nixos.nix sets the burst through systemd.managerEnvironment (#1896).";
  };
  "mkinitcpio.conf.d/omarchy_vconsole.conf" = {
    class = "na";
    reason = "Wraps mkinitcpio's add_file so a non-Latin first keyboard layout's /etc/vconsole.conf stays out of the initramfs, keeping a LUKS passphrase typeable at the Plymouth prompt (4.0.6). NixOS builds its initrd from boot.initrd.* and console.*, without mkinitcpio, so there is no add_file to wrap.";
  };

  "mkinitcpio.conf.d/thunderbolt_module.conf" = {
    class = "covered";
    reason = "MODULES+=(thunderbolt) for mkinitcpio. modules/nixos.nix feeds boot.initrd.availableKernelModules the whole nixpkgs all-hardware list, so an initrd here carries the Thunderbolt drivers without being told.";
  };

  "modprobe.d/omarchy-usb-autosuspend.conf" = {
    class = "native";
    reason = "`options usbcore autosuspend=-1` stops the kernel suspending USB devices, which keeps a keyboard or dock from waking slowly or dropping. modules/nixos.nix writes the same line through boot.extraModprobeConfig; lines merge, so it is a plain assignment.";
  };

  "mpv/mpv.conf" = {
    edge = "absent";
    class = "installed";
    reason = "hwdec=auto-safe, so mpv decodes video on the GPU where it safely can. libmpv reads /etc/mpv, and ~/.config/mpv still overrides it; installed as the shipped file through environment.etc.";
  };

  "nsswitch.conf" = {
    class = "native";
    reason = "NixOS generates /etc/nsswitch.conf from system.nssModules and system.nssDatabases. services.avahi.nssmdns4 in modules/nixos.nix adds the mdns entry this file's hosts line exists for.";
  };

  "pipewire/client.conf.d/50-omarchy-rtkit.conf" = {
    edge = "only";
    class = "native";
    reason = "module.rt.args rtportal.enabled = false, so PipeWire clients ask rtkit for realtime directly rather than through xdg-desktop-portal, whose budget reads 0 when it started before rtkit. modules/nixos.nix declares the same key through services.pipewire.extraConfig.client.\"50-omarchy-rtkit\", which nixpkgs writes to this path; nixpkgs asserts against environment.etc.\"pipewire/...\", so the shipped file cannot be installed as it is (#1498).";
  };

  "pipewire/jack.conf.d/50-omarchy-rtkit.conf" = {
    edge = "only";
    class = "native";
    reason = "module.rt.args rtportal.enabled = false, so JACK clients ask rtkit for realtime directly rather than through xdg-desktop-portal, whose budget reads 0 when it started before rtkit. modules/nixos.nix declares the same key through services.pipewire.extraConfig.jack.\"50-omarchy-rtkit\", which nixpkgs writes to this path; nixpkgs asserts against environment.etc.\"pipewire/...\", so the shipped file cannot be installed as it is (#1498).";
  };

  "plymouth/plymouthd.conf" = {
    class = "native";
    reason = "boot.plymouth.theme = \"omarchy\" in modules/nixos.nix, with themePackages naming the package that carries share/plymouth/themes/omarchy. programs.nixarchy.bootSplash chooses between mkDefault and mkForce for it.";
  };

  "profile.d/omarchy.sh" = {
    class = "covered";
    reason = "Sources /usr/share/omarchy/default/bash/env-bootstrap. programs.bash.interactiveShellInit sources the same default/bash/rc chain into /etc/bashrc, and modules/nixos.nix records that the two /usr paths that chain mentions are behind `[ -r ]` guards whose jobs this module and NixOS already do.";
  };

  # Quattro's graphical greetd migration keeps NixOS's boot and PAM integration.
  "initcpio/hooks/omarchy-splash" = {
    edge = "only";
    class = "na";
    reason = "Arch's mkinitcpio hook starts the early splash. Nixarchy keeps the NixOS initrd and Plymouth prompt through disk unlock.";
  };

  "initcpio/install/omarchy-splash" = {
    edge = "only";
    class = "na";
    reason = "Arch adds the splash and its programs to the initrd here. The NixOS initrd and Plymouth package supply the boot UI.";
  };

  "initcpio/install/omarchy-slim-hwdb" = {
    edge = "only";
    class = "na";
    reason = "Arch's mkinitcpio install hook that trims the hwdb in the initrd. The NixOS initrd is built by the system, and no mkinitcpio runs (#2155).";
  };

  "initcpio/install/omarchy-kms" = {
    edge = "only";
    class = "na";
    reason = "Arch's mkinitcpio hook adds non-NVIDIA DRM and privacy-screen modules to the initramfs; NixOS handles early KMS declaratively through boot.initrd and hardware.nvidia configuration.";
  };

  "pam.d/greetd-greeter" = {
    edge = "only";
    class = "native";
    reason = "The dedicated greeter has a NixOS-generated PAM session. The Arch file would bypass the NixOS PAM dependency paths and session policy.";
  };

  "pam.d/omarchy-login" = {
    edge = "only";
    class = "native";
    reason = "The authenticated greetd session uses a declarative NixOS PAM stack for local users, account checks, logind and keyring.";
  };

  "sudoers.d/omarchy-theme-login" = {
    edge = "only";
    class = "divergent";
    reason = "The Nixarchy theme publisher accepts bounded user input and publishes a read-only palette. It does not grant a privileged writer for the ESP.";
  };

  "systemd/system/greetd.service.d/10-omarchy-wait-drm.conf" = {
    edge = "only";
    class = "divergent";
    reason = "The NixOS greetd unit waits for the existing Plymouth handoff. Arch's pre-start DRM probe and its fixed /usr paths are not installed.";
  };

  "systemd/system/greetd.service.d/20-omarchy-shutdown-splash.conf" = {
    edge = "only";
    class = "divergent";
    reason = "The drop-in hands a running compositor to the Arch splash during shutdown. Nixarchy retains its NixOS-managed Plymouth lifecycle.";
  };

  "systemd/system/omarchy-shutdown-splash.service" = {
    edge = "only";
    class = "divergent";
    reason = "Arch's service starts its shutdown compositor. Nixarchy retains the existing Plymouth lifecycle and does not start the Arch daemon.";
  };

  "systemd/system/omarchy-splash-hold.service" = {
    edge = "only";
    class = "divergent";
    reason = "Holds the framebuffer handoff from the early splash until the Arch session starts. The NixOS greetd unit waits for Plymouth to exit.";
  };

  "systemd/system/plymouth-halt.service" = {
    edge = "only";
    class = "divergent";
    reason = "The Arch override routes shutdown display handling through its compositor handoff. NixOS retains its native Plymouth units.";
  };

  "systemd/system/plymouth-kexec.service" = {
    edge = "only";
    class = "divergent";
    reason = "The Arch override routes shutdown display handling through its compositor handoff. NixOS retains its native Plymouth units.";
  };

  "systemd/system/plymouth-poweroff.service" = {
    edge = "only";
    class = "divergent";
    reason = "The Arch override routes shutdown display handling through its compositor handoff. NixOS retains its native Plymouth units.";
  };

  "systemd/system/plymouth-reboot.service" = {
    edge = "only";
    class = "divergent";
    reason = "The Arch override routes shutdown display handling through its compositor handoff. NixOS retains its native Plymouth units.";
  };

  "systemd/system/session-.scope.d/10-omarchy-shutdown-splash.conf" = {
    edge = "only";
    class = "divergent";
    reason = "Keeps the session scope alive long enough for the Arch splash to take the display. NixOS retains its normal session and Plymouth ordering.";
  };

  "systemd/system/systemd-hibernate.service.d/10-omarchy-login-recover.conf" = {
    edge = "only";
    class = "divergent";
    reason = "Arch restarts a seatless login process after sleep. Nixarchy refreshes only the recorded local greetd greeter after successful sleep.";
  };

  "systemd/system/systemd-hybrid-sleep.service.d/10-omarchy-login-recover.conf" = {
    edge = "only";
    class = "divergent";
    reason = "Arch restarts a seatless login process after sleep. Nixarchy refreshes only the recorded local greetd greeter after successful sleep.";
  };

  "systemd/system/systemd-suspend-then-hibernate.service.d/10-omarchy-login-recover.conf" = {
    edge = "only";
    class = "divergent";
    reason = "Arch restarts a seatless login process after sleep. Nixarchy refreshes only the recorded local greetd greeter after successful sleep.";
  };

  "systemd/system/systemd-suspend.service.d/10-omarchy-login-recover.conf" = {
    edge = "only";
    class = "divergent";
    reason = "Arch restarts a seatless login process after sleep. Nixarchy refreshes only the recorded local greetd greeter after successful sleep.";
  };

  "systemd/system/user@.service.d/28-omarchy-nice.conf" = {
    edge = "only";
    class = "native";
    reason = "systemd.services.\"user@\".serviceConfig.LimitNICE = 20 in modules/nixos.nix, gated on this file (#2281). Chromium raises a lowered priority back to nice 0 before it lowers background tabs' renderer main threads to nice 5.";
  };
  "systemd/system/user@.service.d/30-omarchy-shutdown-splash.conf" = {
    edge = "only";
    class = "divergent";
    reason = "Orders the Arch user manager around its compositor handoff. The NixOS user manager and Plymouth service retain their existing ordering.";
  };

  "sddm.conf.d/10-theme.conf" = {
    removedByGreetd = true;
    class = "native";
    reason = "services.displayManager.sddm.theme = \"omarchy\" in modules/nixos.nix, which names the theme the package installs under share/sddm/themes.";
  };

  "sddm.conf.d/10-wayland.conf" = {
    removedByGreetd = true;
    class = "native";
    reason = "services.displayManager.sddm.wayland.enable = true in modules/nixos.nix. The CompositorCommand naming /usr/share/sddm/hyprland.lua is Arch's path; nixpkgs' sddm module supplies its own compositor command, so taking this file would break the greeter rather than configure it.";
  };
  "systemd/system/sddm.service.d/10-omarchy-wait-drm.conf" = {
    edge = "only";
    class = "divergent";
    reason = "Runs /usr/bin/omarchy-system-sddm-wait-drm before Arch's SDDM unit to wait for the real DRM driver. NixOS has no /usr/bin program or upstream unit override here; the host display manager is configured by modules/nixos.nix.";
  };
  "systemd/user/app-models.slice" = {
    edge = "only";
    class = "divergent";
    reason = "Places upstream's local AI model containers under a low-weight user slice. Nixarchy's agent-local service is a NixOS Podman service, so this upstream user slice is not installed or used.";
  };
  "systemd/user/omarchy-agent-local-model-.service.d/10-omarchy.conf" = {
    edge = "only";
    class = "divergent";
    reason = "Tunes the upstream template user unit for local AI model containers. Nixarchy does not install that user unit: programs.nixarchy.services.agent-local runs through its NixOS module instead.";
  };

  "security/faillock.conf" = {
    class = "covered";
    reason = "Raises Arch's three failed passwords before a lockout to ten. NixOS' pam stack wires pam_faillock only as the logFailures audit module, never the preauth/authfail pair that locks an account, so there is no lockout limit to raise.";
  };

  "sudoers.d/omarchy-chromium-claude" = {
    edge = "only";
    class = "divergent";
    reason = "Grants passwordless root execution of /usr/bin/omarchy-install-chromium-claude to write Chromium external-extension files; NixOS does not grant sudo over envfs paths or manage extensions imperatively.";
  };

  "sudoers.d/omarchy-dns" = {
    class = "divergent";
    reason = "NOPASSWD for `/usr/bin/omarchy-dns Cloudflare|Google|DHCP`. Not adopted, for two measured reasons: /usr/bin here is envfs, which resolves each name through the CALLING process's PATH, so a passwordless rule on that path would run whatever the user's PATH puts first as root; and the script writes /etc/systemd/resolved.conf, which services.resolved regenerates, so the switch does not survive a rebuild (data/bin-ledger.nix). `omarchy dns` keeps its password prompt.";
  };

  "sudoers.d/omarchy-locale-generate" = {
    class = "covered";
    reason = "NOPASSWD for the locale generator. The generator is a stub here, and programs.nixarchy.language builds locales with the system, so nothing needs root at runtime.";
  };

  "sudoers.d/omarchy-network-speedtest" = {
    edge = "only";
    class = "divergent";
    reason = "NOPASSWD for `/usr/bin/iw dev <iface> scan abort`, so the speed test can stop an in-flight Wi-Fi scan. Not adopted: /usr/bin here is envfs, which resolves the name through the calling process's PATH, so a passwordless rule on that path would run whatever the user's PATH puts first as root (as sudoers.d/omarchy-dns). The speed test calls it with `sudo -n ... || true`, so it measures without the abort.";
  };

  "sudoers.d/omarchy-passwd-tries" = {
    class = "native";
    reason = "`Defaults passwd_tries=10`, the sudo half of the lockout Omarchy loosens, so a mistyped password does not end the attempt at three. modules/nixos.nix carries the same line through security.sudo.extraConfig.";
  };

  "sudoers.d/omarchy-sudo-no-lecture" = {
    edge = "only";
    class = "divergent";
    reason = "Disables sudo's first-use lecture. Nixarchy leaves that authentication policy to the host, which can declare Defaults lecture=never through security.sudo.extraConfig.";
  };

  "sudoers.d/omarchy-sudo-timeout" = {
    class = "divergent";
    reason = "`Defaults timestamp_timeout=10`, upstream's ten-minute sudo grace period (v4.5.0-rc3, omacom/omarchy#17000). Not adopted, by the owner's choice: nixarchy keeps sudo's own default. A user who wants upstream's period sets it in security.sudo.extraConfig.";
  };

  "sudoers.d/omarchy-theme-browser" = {
    class = "covered";
    reason = "NOPASSWD for omarchy-theme-set-browser-policy, which writes an accent colour into each browser's policy directory. modules/nixos.nix creates those directories owned by programs.nixarchy.browserThemeUser through systemd.tmpfiles instead, so the script needs no root at all.";
  };

  "sudoers.d/omarchy-tzupdate" = {
    class = "divergent";
    reason = "NOPASSWD for `timedatectl set-timezone`. Not adopted: every machine the installer writes sets time.timeZone (installer/template/host/configuration.nix), which makes /etc/localtime NixOS's to own, so the command cannot change it here and a passwordless root grant would buy nothing; and the rule names /usr/bin, which is envfs, resolved through the caller's PATH.";
  };

  "sudoers.d/omarchy-theme-splash" = {
    edge = "only";
    class = "divergent";
    reason = "Grants passwordless root writes for four validated splash colors. NixOS builds the Plymouth theme declaratively, and Nixarchy publishes greeter colors without granting a shell command through sudo.";
  };

  "sysctl.d/90-omarchy-arp.conf" = {
    class = "native";
    reason = "arp_ignore=1 and arp_announce=2 on all and default, so Wi-Fi does not answer ARP for a dock's Ethernet address. modules/nixos.nix sets the four keys through boot.kernel.sysctl at priority 1250, so a machine's own value wins, its own mkDefault included.";
  };

  "sysctl.d/90-omarchy-file-watchers.conf" = {
    class = "covered";
    reason = "fs.inotify.max_user_watches=524288, the limit that stops a watcher in a large checkout failing with ENOSPC. nixpkgs' own nixos/modules/config/sysctl.nix already sets exactly 524288 by default, on every NixOS machine, so nothing here needs to.";
  };

  "sysctl.d/99-omarchy-desktop.conf" = {
    edge = "only";
    class = "divergent";
    reason = "Changes split-lock mitigation, VM counters and TCP buffer behavior for desktop responsiveness. Nixarchy leaves these tradeoffs to the host through boot.kernel.sysctl.";
    differs = {
      "kernel.split_lock_mitigate" = {
        upstream = "0";
        reason = "Preserve the kernel's split-lock protection.";
      };
      "vm.stat_interval" = {
        upstream = "10";
        reason = "Keep the kernel's reporting interval so memory statistics stay fresh.";
      };
      "net.ipv4.tcp_slow_start_after_idle" = {
        upstream = "0";
        reason = "Keep the host's congestion behavior for idle TCP flows.";
      };
      "net.ipv4.tcp_notsent_lowat" = {
        upstream = "131072";
        reason = "Leave unsent-data queue sizing to the host and applications.";
      };
      "net.core.rmem_max" = {
        upstream = "16777216";
        reason = "Leave the maximum receive-buffer size to the host.";
      };
      "net.core.wmem_max" = {
        upstream = "16777216";
        reason = "Leave the maximum send-buffer size to the host.";
      };
      "net.ipv4.tcp_wmem" = {
        upstream = "4096 16384 16777216";
        reason = "Preserve the kernel's RAM-scaled TCP send-buffer ceiling.";
      };
    };
  };

  "sysctl.d/99-omarchy-nmi-watchdog.conf" = {
    edge = "only";
    class = "divergent";
    reason = "Disables the NMI hard-lockup watchdog to free a performance counter. Nixarchy leaves kernel hard-lockup detection under the host's boot.kernel.sysctl settings.";
    differs."kernel.nmi_watchdog" = {
      upstream = "0";
      reason = "Keep the host's hard-lockup diagnostics and kernel default.";
    };
  };

  "sysctl.d/99-omarchy-sysctl.conf" = {
    class = "native";
    reason = "BBR and fq, plus desktop memory and writeback tuning: tcp_mtu_probing, default_qdisc fq, tcp_congestion_control bbr, swappiness 150 for the zramSwap modules/nixos.nix enables, vfs_cache_pressure, page-cluster, watermarks and dirty bytes. modules/nixos.nix sets each through boot.kernel.sysctl at priority 1250, so a machine's own value wins, its own mkDefault included. checks.etc-sysctl compares each with upstream's file.";
    differs."vm.swappiness" = {
      # Quattro since 3642699; an older quattro fallback still agrees (#1940).
      # main's tag says 1, quattro since 71f8737 says 60 (#2281).
      edge = "only";
      upstream = [
        "1"
        "60"
      ];
      reason = "Keep 150 with zram: preferring cheap compressed swap preserves file cache. Upstream's 1 suited its capped zram plus disk swapfile and would delay using zram here until memory is nearly full; its 60 still prefers dropping file cache ahead of compressing cold app pages, while zram is all the swap here and nixarchy pins no session.slice memory floor.";
    };
  };

  "systemd/system/ldconfig.service.d/10-omarchy.conf" = {
    class = "na";
    edge = "only";
    reason = "Drops ldconfig.service's ConditionNeedsUpdate, because pacman already rebuilds /etc/ld.so.cache after every transaction. NixOS has no /usr for that condition to compare and no system-wide library cache for pacman to refresh.";
  };

  "systemd/system/omarchy-shutdown-ramfs.timer" = {
    class = "na";
    edge = "only";
    reason = "Pre-generates mkinitcpio's shutdown ramfs after boot, behind ConditionPathExists=/run/initramfs/mkinitcpio-shutdown.conf. NixOS does not build its initrd or shutdown ramfs with mkinitcpio, so the condition is never true here.";
  };

  "systemd/system/systemd-user-sessions.service" = {
    class = "divergent";
    edge = "only";
    reason = "A whole replacement of systemd's unit that drops network.target from its After=, so a graphical login does not wait for network setup. Not adopted: it runs /usr/lib/systemd/systemd-user-sessions, which does not exist on NixOS, and dropping the ordering would gain nothing measured: on the 2026-11-24 boots network.target was reached at 19.7 s on p620 and 9.1 s on razer, while user sessions waited on Home Manager's activation until 45.1 s and 13.7 s.";
  };

  "systemd/system/thermald.service.d/10-omarchy.conf" = {
    class = "na";
    edge = "only";
    reason = "Keeps thermald from starting on ThinkPads whose firmware does thermal management (dytc_lapmode). Nothing here enables services.thermald, so there is no thermald unit for the drop-in to condition.";
  };

  "systemd/system/ufw.service" = {
    class = "na";
    edge = "only";
    reason = "A whole replacement of ufw's unit that orders it before network-pre.target. The firewall here is the NixOS firewall (networking.firewall, modules/nixos.nix), not ufw, so there is no ufw unit to reorder.";
  };

  "systemd/user.conf.d/10-faster-shutdown.conf" = {
    class = "native";
    edge = "only";
    reason = "DefaultTimeoutStopSec=2s for the user manager, so a user unit holding a process that ignores SIGTERM does not stall the session stop. modules/nixos.nix sets it through systemd.user.settings.Manager at mkDefault, on edge pins only, since the tag does not ship it.";
  };

  "sysusers.d/omarchy-cups-browsed.conf" = {
    class = "covered";
    reason = "Allocates the cups-browsed system user. cups-browsed is off here (services.printing.browsed.enable = false), and NixOS declares users through users.users rather than sysusers.d in any case.";
  };

  "systemd/logind.conf.d/10-ignore-power-button.conf" = {
    class = "native";
    reason = "services.logind.settings.Login.HandlePowerKey = \"ignore\" in modules/nixos.nix, which is what lets Omarchy's own power menu answer the button instead of NixOS shutting the machine down.";
  };

  "systemd/logind.conf.d/20-inhibit-delay.conf" = {
    class = "native";
    reason = "services.logind.settings.Login.InhibitDelayMaxSec = 15 in modules/nixos.nix, giving omarchy-sleep-lock time to secure the screen before logind suspends anyway.";
  };

  "systemd/logind.conf.d/30-lid-external-power.conf" = {
    edge = "only";
    class = "divergent";
    reason = "HandleLidSwitchExternalPower=ignore, so a docked laptop on external power does not suspend while its display re-enumerates. Not adopted: it changes what closing the lid on AC does on an existing machine. A host that wants it sets services.logind.settings.Login.HandleLidSwitchExternalPower = \"ignore\".";
  };

  "systemd/oomd.conf.d/10-omarchy.conf" = {
    class = "native";
    reason = "systemd-oomd kills at 50% memory pressure held for 20s rather than nixpkgs' 60% and systemd's 30s, so one runaway app goes before the session thrashes. modules/nixos.nix sets both through systemd.oomd.settings.OOM at mkDefault.";
  };

  "systemd/resolved.conf.d/10-disable-multicast.conf" = {
    class = "covered";
    reason = "Turns LLMNR and resolved's MulticastDNS off so they do not race avahi. services.resolved is not enabled by this module at all -- avahi answers mDNS here -- so there is no second responder to silence.";
  };

  "systemd/resolved.conf.d/20-docker-dns.conf" = {
    class = "covered";
    reason = "A resolved stub listener on the docker bridge, the other half of etc/docker/daemon.json. Neither resolved nor the rooted docker daemon is enabled here, and rootless docker does not use that bridge.";
  };

  "systemd/system.conf.d/10-faster-shutdown.conf" = {
    class = "native";
    reason = "DefaultTimeoutStopSec=5s, so power-off does not wait out systemd's 90 seconds on a hung unit. modules/nixos.nix sets it through systemd.settings.Manager at mkDefault; a unit that declares its own TimeoutStopSec keeps it.";
  };

  "systemd/system.conf.d/20-mount-events.conf" = {
    class = "native";
    reason = "Raises PID 1's mount-event burst from 5 to 30 a second, so boot does not defer mounts. modules/nixos.nix sets SYSTEMD_DEFAULT_MOUNT_RATE_LIMIT_BURST through systemd.managerEnvironment, which nixpkgs writes into ManagerEnvironment.";
  };

  "systemd/system.conf.d/20-omarchy-nofile.conf" = {
    class = "native";
    reason = "DefaultLimitNOFILE=65536:524288, the descriptor limit every system unit inherits instead of systemd's soft 1024. modules/nixos.nix sets it through systemd.settings.Manager at mkDefault.";
  };

  "systemd/system/cups-browsed.service.d/10-omarchy.conf" = {
    class = "covered";
    reason = "Sandboxing for cups-browsed -- its own user, ProtectSystem=strict, NoNewPrivileges. The service is off here (services.printing.browsed.enable = false), so there is nothing to harden.";
  };

  "systemd/system/docker.service.d/no-block-boot.conf" = {
    class = "covered";
    reason = "DefaultDependencies=no so a rooted docker.service does not hold up boot. modules/nixos.nix leaves virtualisation.docker.enable at false and runs the rootless daemon as a user unit, which is not in the boot path at all.";
  };

  "systemd/system/plocate-updatedb.service.d/ac-only.conf" = {
    class = "native";
    reason = "ConditionACPower=true keeps the locate database rebuild off a laptop on battery. NixOS names the unit update-locatedb, not plocate-updatedb, so modules/nixos.nix sets the condition on that unit, only while services.locate.enable is on.";
  };

  "systemd/system/proc-sys-fs-binfmt_misc.mount.d/10-omarchy-conditions.conf" = {
    class = "divergent";
    reason = "Conditions matching the eager binfmt_misc mount in systemd-binfmt's drop-in. Not ported: no boot-time binfmt deferral has been seen here, and the pair needs overrideStrategy = \"asDropin\" units, so it is not a line or two. Tracked in #1386.";
  };

  "systemd/system/systemd-binfmt.service.d/10-eager-mount.conf" = {
    class = "divergent";
    reason = "Mounts binfmt_misc eagerly before systemd-binfmt runs. Not ported: no boot-time binfmt deferral has been seen here, and the pair needs overrideStrategy = \"asDropin\" units, so it is not a line or two. Tracked in #1386.";
  };

  "systemd/system/snapper-cleanup.service.d/10-omarchy.conf" = {
    edge = "only";
    class = "divergent";
    reason = "Allows Arch's Limine post-cleanup sync one minute to finish. The NixOS Snapper service does not use that hook, so it keeps its existing stop timeout.";
  };

  "systemd/system/systemd-hibernate.service.d/10-omarchy-sddm-recover.conf" = {
    edge = "only";
    class = "native";
    reason = "systemd.services.systemd-hibernate.serviceConfig.ExecStopPost in modules/nixos.nix runs upstream's script after sleep through a wrapper with its own PATH, patched from sddm.service to display-manager.service; gated on nixarchy's SDDM and a pin that ships the script (#1905).";
  };

  "systemd/system/systemd-hybrid-sleep.service.d/10-omarchy-sddm-recover.conf" = {
    edge = "only";
    class = "native";
    reason = "systemd.services.systemd-hybrid-sleep.serviceConfig.ExecStopPost in modules/nixos.nix runs upstream's script after sleep through a wrapper with its own PATH, patched from sddm.service to display-manager.service; gated on nixarchy's SDDM and a pin that ships the script (#1905).";
  };

  "systemd/system/systemd-suspend-then-hibernate.service.d/10-omarchy-sddm-recover.conf" = {
    edge = "only";
    class = "native";
    reason = "systemd.services.systemd-suspend-then-hibernate.serviceConfig.ExecStopPost in modules/nixos.nix runs upstream's script after sleep through a wrapper with its own PATH, patched from sddm.service to display-manager.service; gated on nixarchy's SDDM and a pin that ships the script (#1905).";
  };

  "systemd/system/systemd-suspend.service.d/10-omarchy-sddm-recover.conf" = {
    edge = "only";
    class = "native";
    reason = "systemd.services.systemd-suspend.serviceConfig.ExecStopPost in modules/nixos.nix runs upstream's script after sleep through a wrapper with its own PATH, patched from sddm.service to display-manager.service; gated on nixarchy's SDDM and a pin that ships the script (#1905).";
  };

  "systemd/system/user@.service.d/10-faster-shutdown.conf" = {
    class = "native";
    reason = "TimeoutStopSec=5s on the user manager, the per-user half of the faster shutdown, so logout and power-off do not wait on a stuck user service. modules/nixos.nix sets it on systemd.services.\"user@\" at mkDefault.";
  };

  "systemd/user/session.slice.d/10-omarchy.conf" = {
    edge = "only";
    class = "divergent";
    reason = "MemorySwapMax=0 and CPUWeight=500 protect the compositor, shell, audio and portals in session.slice under app.slice pressure. Not adopted: modules/nixos.nix currently tunes app.slice for oomd, and this new user slice policy has not been measured on a NixOS session.";
  };

  "systemd/user.conf.d/20-omarchy-nofile.conf" = {
    class = "native";
    reason = "DefaultLimitNOFILE=65536:524288 for the user manager, the limit every graphical application actually inherits. modules/nixos.nix sets it through systemd.user.settings.Manager at mkDefault.";
  };

  "systemd/user/wayland-wm@hyprland.desktop.service.d/10-keep-shell.conf" = {
    removedByNativeSession = true;
    class = "native";
    reason = "KillMode=mixed, so the compositor stops before its shell clients. modules/nixos.nix sets it on the wayland-wm@ template through systemd.user.services, because uwsm names the instance start\\x2dhyprland here and upstream's instance name would never match.";
  };

  "tmpfiles.d/omarchy-nopasswd-sudo.conf" = {
    class = "covered";
    reason = "Reaps /etc/sudoers.d/99-omarchy-nopasswd-* at boot so a temporary passwordless sudo cannot outlive it. pkgs/omarchy/nix-bin/omarchy-sudo-passwordless replaces the command that writes those files with a message pointing at security.sudo, so the file this cleans up is never written.";
  };

  "tmpfiles.d/linux-modules-cleanup.conf" = {
    class = "na";
    edge = "only";
    reason = "Defers kernel-modules-hook's cleanup of /usr/lib/modules/.old to systemd-tmpfiles-clean. NixOS keeps kernel modules in the store per generation, so there is no /usr/lib/modules/.old and no Arch hook to replace.";
  };

  "tmpfiles.d/omarchy-zswap.conf" = {
    class = "covered";
    reason = "Writes N to zswap's enabled parameter so it cannot compete with zram. nixpkgs' kernels leave CONFIG_ZSWAP_DEFAULT_ON off and nothing here turns zswap on, so zram -- enabled in modules/nixos.nix -- is already the only compressed swap.";
  };

  "intel_lpmd/omarchy-mtl.xml" = {
    edge = "only";
    class = "divergent";
    reason = "Enables Intel Low Power Mode Daemon workload hints on Meteor Lake when passed with -c. Nixarchy does not configure this machine-specific daemon or its policy.";
  };

  "systemd/journald.conf.d/10-omarchy.conf" = {
    edge = "only";
    class = "divergent";
    reason = "Caps persistent and runtime journals at 100 MB and 32 MB. Nixarchy leaves retention to services.journald so hosts keep their chosen diagnostic history.";
  };

  "systemd/system/user-.slice.d/10-omarchy-memory.conf" = {
    edge = "only";
    class = "divergent";
    reason = "Delegates 768 MiB of memory.low through per-user system slices. Nixarchy has not adopted the session.slice reclaim policy that consumes this budget.";
  };

  "systemd/system/user.slice.d/10-omarchy-memory.conf" = {
    edge = "only";
    class = "divergent";
    reason = "Protects 768 MiB of memory across all user slices to back upstream's session.slice policy. Nixarchy leaves cgroup memory budgets to the host.";
  };

  "systemd/system/user@.service.d/20-omarchy-memory.conf" = {
    edge = "only";
    class = "divergent";
    reason = "Delegates memory.low to the user manager and orders it after upstream's high-memory unit. Nixarchy neither ships that unit nor applies this session memory policy.";
  };

  "tmpfiles.d/omarchy-intel-hwp-boost.conf" = {
    edge = "only";
    class = "divergent";
    reason = "Enables intel_pstate dynamic boost on I/O wakeups at boot. Nixarchy leaves Intel CPU governor tuning to the machine's power and thermal configuration.";
  };

  "tmpfiles.d/omarchy-power-profiles.conf" = {
    edge = "only";
    class = "divergent";
    reason = "Seeds power-profiles-daemon state to prevent its battery-aware downgrade. Nixarchy allows the host power policy and the daemon's own settings to govern this.";
  };

  "tmpfiles.d/omarchy-thp.conf" = {
    edge = "only";
    class = "divergent";
    reason = "Sets transparent huge pages to madvise through sysfs. Nixarchy leaves that memory policy to the host rather than setting it at boot through tmpfiles.";
  };

  "udev/rules.d/60-omarchy-motorcomm-pm.rules" = {
    edge = "only";
    class = "native";
    reason = "Installed byte-identical through services.udev.packages by modules/nixos.nix, gated on the source file, like the Shure rule (#2281). It turns off runtime power management for the Motorcomm YT6801 Ethernet controller; its own DRIVER, vendor and device match on one line is the hardware gate, which checks.hardware-gates asserts.";
  };
  "udev/rules.d/60-omarchy-io-scheduler.rules" = {
    class = "divergent";
    reason = "Kyber on whole SATA, MMC and virtual disks (quattro since 71f8737 leaves NVMe on the kernel default; main's tag also sets it on NVMe). Not ported: a udev rule cannot be mkDefault, so it would silently override a host's own scheduler (p620 runs bfq). The owner declined it on 2026-10-20, recorded in #1386.";
  };

  "udev/rules.d/60-omarchy-nvme-tuning.rules" = {
    edge = "only";
    class = "divergent";
    reason = "Lowers default NVMe APST exit latency from 100 ms to 15 ms, trading idle power for response time. Nixarchy leaves the kernel default and host NVMe power policy in control.";
  };

  "udev/rules.d/71-omarchy-tpm-uaccess.rules" = {
    edge = "only";
    class = "divergent";
    reason = "Grants the logged-in user access to /dev/tpmrm0 for ssh-tpm-agent (#2184). Not ported: the TPM SSH agent is the configuration's choice, and security.tpm2 (its tssGroup) is NixOS's route to the device.";
  };

  "udev/rules.d/71-omarchy-accel-uaccess.rules" = {
    edge = "only";
    class = "divergent";
    reason = "Grants local-seat access to matching DRM accelerator devices. NixOS and the host's declared udev policy continue to govern accelerator access.";
  };

  "xdg/kitty/kitty.conf" = {
    class = "installed";
    reason = "Omarchy's kitty defaults -- font, padding, the CSI-u bindings for shift+enter, the remote-control socket. kitty reads $XDG_CONFIG_DIRS/kitty/kitty.conf and NixOS sets that to /etc/xdg, so the shipped file is the system half; modules/home.nix seeds upstream's config/kitty/kitty.conf, the stub whose comment points at this one. #649.";
  };

  "xkb/rules/evdev" = {
    class = "installed";
    reason = "Defines the omarchy:shift_caps_compose option that Omarchy's Hyprland input config always sets, so Shift+Caps is Compose and Caps alone is still Caps Lock. libxkbcommon searches /etc/xkb first, and the shipped file is installed through environment.etc.";
  };

  "xkb/symbols/omarchy" = {
    class = "installed";
    reason = "The omarchy symbols file that xkb/rules/evdev's shift_caps_compose option pulls in. Installed at /etc/xkb/symbols/omarchy through environment.etc, where libxkbcommon finds it.";
  };

  "NetworkManager/dispatcher.d/90-omarchy-resync-time" = {
    edge = "only";
    class = "native";
    reason = "Restarts systemd-timesyncd when a connection with a gateway comes up. Installed as shipped through networking.networkmanager.dispatcherScripts in modules/nixos.nix, only while services.timesyncd.enable holds (#2150).";
  };

  "NetworkManager/dispatcher.d/90-omarchy-wifi-powersave" = {
    edge = "only";
    class = "divergent";
    reason = "Imperative per-device Wi-Fi powersave. NixOS uses the existing NetworkManager declarative settings.";
  };
  "wireplumber/wireplumber.conf.d/50-cix-sky1-audio.conf" = {
    edge = "only";
    class = "divergent";
    reason = "Node names and speaker priority for CIX Sky1 / Radxa Orion boards (aarch64). Not installed: this port targets x86_64. Inert under share/omarchy/etc so checks.etc-overlay still sees upstream (#2155).";
  };
  "udev/rules.d/99-omarchy-wifi-powersave.rules" = {
    edge = "only";
    class = "divergent";
    reason = "Calls the Arch powersave helper when wireless devices appear. The NixOS profile supplies its existing declarative default.";
  };
  "systemd/user/app-@autostart.service.d/10-omarchy.conf" = {
    edge = "only";
    class = "native";
    reason = "Installed through systemd.packages from the omarchy package's session manifest, with /usr paths rewritten (#2258). Puts XDG autostart apps in app-graphical.slice and ties them to the autostart target.";
  };
  "systemd/user/app-flatpak-.scope.d/10-omarchy-session.conf" = {
    edge = "only";
    class = "native";
    reason = "Installed through systemd.packages from the omarchy package's session manifest, with /usr paths rewritten (#2258). Puts Flatpak app scopes in app-graphical.slice and ties them to the graphical session.";
  };
  "systemd/user/app-.scope.d/10-omarchy.conf" = {
    edge = "only";
    class = "native";
    reason = "Installed through systemd.packages from the omarchy package's session manifest (#2281). CPUWeight=100 and Slice=app-graphical.slice for every app scope, so a busy CPU is split between app scopes and self-made scopes (Chromium, Flatpak) join the slice's memory cap.";
  };
  "systemd/user/app-graphical.slice" = {
    edge = "only";
    class = "native";
    reason = "Linked by modules/nixos.nix from upstream's tree, which needs no rewrite (#2258, #2272). The slice omarchy-launch-app starts every app scope in, stopped with the session. With programs.uwsm.enable it is a drop-in on uwsm's own slice, adding the omarchy session's shutdown target; uwsm added to systemd.packages without that option still collides.";
  };
  "systemd/user/omarchy-hyprland.service" = {
    edge = "only";
    class = "native";
    reason = "Installed through systemd.packages from the omarchy package's session manifest, with /usr paths rewritten (#2258). The native session's compositor. A drop-in in modules/nixos.nix resets ExecStart to start-hyprland with the store hyprland.lua.";
  };
  "systemd/user/omarchy-session-shutdown.target" = {
    edge = "only";
    class = "native";
    reason = "Installed through systemd.packages from the omarchy package's session manifest, with /usr paths rewritten (#2258). Stops the native session's units together at logout or when the compositor exits.";
  };
  "systemd/user/omarchy-session.target" = {
    edge = "only";
    class = "native";
    reason = "Installed through systemd.packages from the omarchy package's session manifest, with /usr paths rewritten (#2258). Binds graphical-session.target to the native session's compositor.";
  };
  "systemd/user/omarchy-sleep-lock.service.d/10-omarchy-session.conf" = {
    edge = "only";
    class = "native";
    reason = "Installed through systemd.packages from the omarchy package's session manifest, with /usr paths rewritten (#2258). Orders the sleep lock after the compositor; modules/nixos.nix also sets that After= on the unit it declares.";
  };
  "systemd/user/xdg-document-portal.service.d/10-omarchy.conf" = {
    edge = "only";
    class = "divergent";
    reason = "Arch gates the portal on a post-install Flatpak marker. NixOS owns portal availability through the selected system configuration.";
  };
  "sudoers.d/omarchy-bluetooth" = {
    edge = "only";
    class = "divergent";
    reason = "Grants passwordless access to Bluetooth systemctl operations through /usr/bin. NixOS keeps service ownership declarative.";
  };
  "tmpfiles.d/omarchy-chromium.conf" = {
    edge = "only";
    class = "covered";
    reason = "The three Chromium and Chrome singleton-directory cleanup exclusions are declared in modules/nixos.nix.";
  };
}
