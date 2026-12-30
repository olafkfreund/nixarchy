# Every command this port does not ship verbatim, and why.
#
# Omarchy is 444 commands. This port ships all of them and 10 of its own, and
# 386 of the 444 are byte-identical below the shebang -- patchShebangs rewrites
# line 1 and nothing else touches them. So the interesting surface is the rows
# here, and CI derives the rest rather than trusting a hand list.
#
# ## The rule that keeps this file honest
#
# A vendored command does NOT get a row, unless it carries a `pacman` or an
# allowance field -- see below, and note that neither of those restates the
# comparison. Otherwise a row is a CLAIM that the shipped file
# differs from upstream, and .github/scripts/check-bin-ledger.py fails in BOTH
# directions: a file that differs with no row is unclassified, and a row whose
# derived class no longer matches is stale. Neither can be satisfied by editing
# this file alone.
#
# That matters because a hand-maintained list that only agrees with itself
# proves nothing -- the same argument omarchy-patched-files.sh already makes,
# applied to classification instead of to file names.
#
# ## The classes, all derived and then checked against the row
#
#   vendor    identical to upstream below line 1. Gets no row.
#   patch     differs below the shebang, via substituteInPlace in
#             pkgs/omarchy/default.nix
#   replace   a file in pkgs/omarchy/nix-bin with an upstream name
#   new       a file in pkgs/omarchy/nix-bin with no upstream counterpart
#   shim      pacman, from pacman-shim.sh
#
# The diff-based derivation is strictly stronger than grepping for
# substituteInPlace: it catches the sed sites that no grep can see.
#
# ## What the file DOES, beside what changed
#
# The classes above answer "did this file change". They cannot answer "what
# does this file do", and on NixOS that is the question that bites: a vendored
# command that gains `systemctl enable`, `usermod`, a write under /etc or an
# initramfs regeneration at the next Omarchy bump is byte-identical to the new
# upstream, derives as `vendor`, and passes.
#
# So a row may also carry `allow`, a space-separated list of the behaviour
# groups .github/scripts/check-bin-ledger.py finds in the shipped script --
# ufw, systemctl-system, systemctl-user, etc-write, boot-write, modprobe,
# account-tools, kernel-ctl, initrd-boot, rfkill, nmcli-radio, ctl-set,
# remote-exec. Same
# biconditional as everything else here: a script matching a group with no
# allowance fails, and an allowance the script no longer matches fails too, so
# an upstream cleanup is reported rather than assumed.
#
# `allow`, `edge_allow` and `tag_allow` are space-separated strings of distinct
# groups. "Edge" here means `pkgs/omarchy/is-quattro.nix`, which is also true
# for main's 4.6.x tag: `edge_allow` applies when it holds, `tag_allow` when it
# does not, and `edge = "only"`/`"absent"` keep a whole row only where it does
# or does not. So none of them separates main's tag from edge's quattro pin:
# `upstreamFile` does, and `pending_allow` tolerates both (AGENTS.md §8, #2226).
# `pending_allow` permits a group without requiring it, for a call one
# supported pin makes and an older one does not yet; move it to `allow` or
# `edge_allow` once every pin makes it. Every field is checked before a row
# is filtered; unknown fields and non-string values are errors. `adopted` names
# the quattro commit that ships the file unchanged: on an edge pin where it
# derives `vendor` the row is dropped, and older pins still check it.
# `upstreamContains` enables a row only where the vendored command has that
# source marker. The shipped file is still compared with the vendored file.
# `upstreamFile` limits a row to pins that carry the specified source file.
# `pacmanFile` does the same for the row's `pacman` reason alone.
#
# The patterns over-match on purpose -- `cp /etc/skel/. ~/` reads /etc and
# still counts -- because a false positive costs one row saying so, and a false
# negative costs the whole point. That is also why a vendor row may carry
# `allow`: unlike a bare vendor row it restates nothing the comparison already
# proves.
#
# The fail-closed pattern-group scheme is zicochaos/omarchy-nix's idea (MIT).
# The patterns, the groups and the code are ours.
#
# ## What a reason is for
#
# One or two sentences saying WHY the file differs, specific enough that a
# reader can tell whether it is still true after an Omarchy release. "Adapted
# for NixOS" is true of everything here and therefore distinguishes nothing;
# naming upstream's actual command or path is what makes a row checkable.
#
# When upstream adopts one of our patches, this file is where that shows up --
# the row goes stale, CI says so, and the row is deleted. Being told is the
# point.
{
  "nixarchy-android" = {
    class = "new";
    reason = "Not in upstream. scrcpy over Wi-Fi needs adb pair and adb connect on two different ports, one of them regenerated every time the pairing dialog opens, with a code valid for seconds; and `adb mdns services` cannot find them because nixpkgs' android-tools is built without an mDNS backend. This discovers both through avahi, which nixarchy already runs.";
  };
  "nixarchy-ask" = {
    class = "new";
    reason = "Not in upstream. Wraps omarchy-agent-prompt with prompts that name the skill and insist on measure-then-propose, so routing is fixed here rather than re-guessed on every invocation.";
  };
  "nixarchy-channel" = {
    class = "new";
    reason = "Not in upstream. The generated flake documents following stable as prose telling you to hand-edit nixpkgs AND home-manager; this does both or neither, because moving one without the other is the pairing that breaks.";
  };
  "nixarchy-config-repo" = {
    class = "new";
    reason = "Not in upstream. The installer leaves /etc/nixos as a git repository with a staged tree and no commit; this commits it, adds a remote and CI, and is idempotent on a re-run.";
  };
  "nixarchy-home-backup" = {
    class = "new";
    reason = "Not in upstream. modules/home.nix seeds ~/.config with `cp -rn`, so those files sit outside generations and /etc/nixos; this backs an allowlisted slice of $HOME into a second git repository.";
  };
  "nixarchy-local-ai" = {
    class = "new";
    reason = "Not in upstream. programs.nixarchy.localAi enables the service but deliberately downloads no weights; this pulls a model at runtime and sizes it against VRAM, which Nix cannot read.";
  };
  "nixarchy-preview" = {
    class = "new";
    reason = "Not in upstream, where a config change is a pacman transaction with no dry run to look at. Builds nixosConfigurations.<host>.config.system.build.vm -- the same configuration re-evaluated under qemu-vm.nix -- and boots it in a window, on a managed disk that is refused when stale rather than silently reused.";
  };
  "nixarchy-reinstall-iso" = {
    class = "new";
    reason = "Not in upstream, whose recovery story is snapper snapshots on the same disk. Builds a network reinstall image carrying this machine's /etc/nixos, never /home or secrets. Installation needs a network; uncached packages compile or fail. Checks disk space and the committed tree, warns on drift, and reports what caches cannot supply.";
  };
  "nixarchy-rollback" = {
    class = "new";
    reason = "Not in upstream, whose undo is omarchy-snapshot via snapper and limine. Lists and switches NixOS system generations, which are the bootable snapshot every rebuild already leaves behind.";
  };
  "nixarchy-try" = {
    class = "new";
    reason = "Not in upstream, where trying an app IS installing it (pacman, then remove). Runs a catalogue app or nixpkgs attribute once from the machine's own pinned nixpkgs -- nix shell -f with the catalogue's binary field, never nix run's mainProgram guess -- and prints the app-enable/pkg-add hand-off when it exits.";
  };
  "nixarchy-unfreeze" = {
    class = "new";
    reason = "Not in upstream. Machines installed before the fix pin nixarchy by commit in flake.nix and in the lock's `original`, so `nix flake update` can never move; this rewrites those two lines only.";
  };
  "nixarchy-version" = {
    class = "new";
    reason = "Not in upstream, whose `omarchy --version` answers only which Omarchy. Prints the nixarchy revision and date, spliced in by pkgs/omarchy/default.nix from what the flake actually built.";
  };
  "omarchy" = {
    upstreamContains = "OMARCHY_SYSTEM_BIN_DIR=";
    class = "patch";
    reason = "Quattro discovers independent helpers in the NixOS system profile and recognizes symlinks to the packaged command tree.";
  };
  "omarchy-agent" = {
    class = "patch";
    reason = "Three edits: the launch carries the agent dispatch directory, because the menu's `bash -c` sources no rc; a missing agent also sends a notification, because a keypress has no terminal; and an `antigravity` case is added, which upstream's launcher has no arm for. Where quattro runs the SSE4.2 check for the distro's agent at /usr/bin, it runs for the system profile's, which is the same Bun build, and the lookup skips agent-dispatch (#2226).";
  };
  "omarchy-install-ai-cli" = {
    upstreamContains = "/usr/bin/$agent";
    class = "patch";
    reason = "Quattro runs the SSE4.2 check for the distro's agent at /usr/bin. Here that is the system profile's, the same Bun build, which dies with SIGILL on an older CPU; the lookup skips agent-dispatch (#2226).";
  };
  "omarchy-agent-cpu-supported" = {
    class = "patch";
    reason = "Leaves out pi, and local, which starts pi: nixpkgs builds Pi for Node, so it does not need the SSE4.2 and POPCNT that upstream's Bun executable does (#2393).";
  };
  "omarchy-agent-real-path" = {
    class = "new";
    reason = "Not in upstream. PATH without any generation's agent-dispatch directory, so a dispatch entry never reads as the installed CLI and the exec cannot recurse (#1625).";
  };
  "omarchy-agent-crash" = {
    class = "patch";
    reason = "The prompt is retargeted from `this Omarchy machine` and `reporting upstream to Omarchy` to Nixarchy or Omarchy, so the agent does not reach reporting.md already pointed at Basecamp.";
  };
  "omarchy-agent-account-exec" = {
    class = "patch";
    reason = "Finds the real CLI by dropping every dispatch directory from PATH itself, restores this generation's for an agent's subprocesses, and refuses with exit 127 instead of a mise install (#1386, #1625).";
  };
  "omarchy-agent-account-add" = {
    class = "patch";
    reason = "Checks for the real CLI without dispatch on PATH and names the Nix install route instead of running mise. Current quattro still selects the signed-in Claude account and installs its launcher, while extension installation is declarative (#1896, #1985).";
  };
  "omarchy-agent-usage-agy" = {
    class = "patch";
    # The marker quattro-script-ports.sh patches; v4.6.0 has it without quattro's other files (#2147).
    upstreamContains = "/usr/bin/true";
    reason = "Routes the browser-blocking shim to the packaged coreutils true binary.";
  };
  "omarchy-agent-usage-codex" = {
    class = "patch";
    # A wrapper of the Go program from 3592a45 on (#2281).
    upstreamContains = "def find_codex_binary";
    reason = "Skips agent dispatch entries when probing for Codex, so a dispatcher does not count as an installed CLI or get run by the usage probe.";
  };
  "omarchy-agent-account-copy" = {
    class = "vendor";
    reason = "Vendored unchanged. Sends logins over ssh -T to a receiver command omarchy-agent-account-transfer generates naming /bin/bash and /usr/bin/python3, which must resolve on the far end, with OMARCHY_PATH set there. On nixarchy that takes envfs; checks.session runs it over a real sshd, and checks.account-copy pins the failures (#1616).";
    allow = "remote-exec";
  };
  "omarchy-system-session" = {
    edge = "only";
    class = "vendor";
    reason = "Vendored unchanged. Quattro's session entry point (#2258): it imports the session environment into the user manager and starts omarchy-hyprland.service, so `systemctl --user` is the whole job. nixarchy's session launcher execs it on a native-session pin.";
    allow = "systemctl-user";
  };
  "omarchy-agent-look-page" = {
    class = "patch";
    reason = "Upstream installs Node and Playwright through mise on first use, and there is no mise here. Node and playwright-core come from nixpkgs; the browser is still Chrome or Chromium from PATH (#1886).";
  };
  "omarchy-agent-computer" = {
    class = "patch";
    edge = "only";
    upstreamFile = "bin/omarchy-agent-computer";
    # A wrapper of the Go program from 3592a45 on (#2281).
    upstreamContains = "omarchy_computer";
    reason = "Upstream execs `python3` from the caller's PATH. Here it execs a store Python with PyGObject and the AT-SPI typelib; its package's /usr/lib/at-spi* launchers and bare libxkbcommon soname are store paths (#2295).";
  };
  "omarchy-agent-browser" = {
    class = "patch";
    edge = "only";
    upstreamFile = "bin/omarchy-agent-browser";
    # A wrapper of the Go program from 3592a45 on (#2281).
    upstreamContains = "omarchy_computer";
    reason = "Upstream execs `python3` from the caller's PATH. Here it execs the same store Python as omarchy-agent-computer; the browser is still the first Chromium on PATH (#2295).";
  };
  "omarchy-apply-bluetooth-privacy" = {
    class = "patch";
    upstreamFile = "bin/omarchy-apply-bluetooth-privacy";
    reason = "Bluetooth privacy is declarative. Refuses before editing BlueZ configuration or restarting a service.";
  };
  "omarchy-bluetooth" = {
    class = "patch";
    upstreamFile = "etc/sudoers.d/omarchy-bluetooth";
    reason = "Keeps adapter operations and service status. Refuses the new system service operations before mutating Bluetooth or user units.";
  };
  "omarchy-hw-aarch64-apple" = {
    class = "patch";
    reason = "Edge only: quattro 94a8c3c detects aarch64 with /usr/bin/uname, which does not exist on NixOS, so the check could never pass; it calls the uname on PATH instead (#1896).";
  };
  "omarchy-hw-aarch64-gb10" = {
    class = "patch";
    reason = "Edge only: quattro 94a8c3c detects aarch64 with /usr/bin/uname, which does not exist on NixOS, so the check could never pass; it calls the uname on PATH instead (#1896).";
  };
  "omarchy-hw-aarch64-n1x" = {
    class = "patch";
    reason = "Edge only: quattro 94a8c3c detects aarch64 with /usr/bin/uname, which does not exist on NixOS, so the check could never pass; it calls the uname on PATH instead (#1896).";
  };
  "omarchy-hw-aarch64-qualcomm" = {
    class = "patch";
    reason = "Edge only: quattro 94a8c3c detects aarch64 with /usr/bin/uname, which does not exist on NixOS, so the check could never pass; it calls the uname on PATH instead (#1896).";
  };
  "omarchy-install-ai-chatgpt" = {
    class = "patch";
    reason = "The install command launches /usr/bin/chatgpt, which is absent on NixOS; launch the installed command from PATH.";
  };
  "omarchy-install-browser-extensions" = {
    class = "patch";
    reason = "Repairs Chromium-family browsers' bundled extensions. Chrome's policy is declared by environment.etc, so its repair refuses instead of writing /etc (#1793).";
  };
  "omarchy-install-chromium-claude" = {
    class = "patch";
    upstreamFile = "etc/sudoers.d/omarchy-chromium-claude";
    reason = "On the pin that grants passwordless installation, direct invocation gives programs.chromium.extensions guidance before escalation, and Claude sign-in no longer invokes it (#1985).";
  };
  "omarchy-install-flatpak" = {
    class = "patch";
    upstreamFile = "bin/omarchy-install-flatpak";
    reason = "Explains the declarative Flatpak option before installing a package or restarting the portal.";
  };
  "omarchy-launch-browser-prewarm" = {
    class = "patch";
    reason = "The hidden-browser user service is inactive on NixOS. Its launcher reports that browser prewarming is disabled without invoking Arch browser executable paths (#1985).";
  };
  "omarchy-network-wifi-powersave" = {
    class = "patch";
    upstreamFile = "bin/omarchy-network-wifi-powersave";
    reason = "NixOS owns the NetworkManager powersave default. Refuses runtime changes to existing profiles.";
  };
  "omarchy-restart-browser" = {
    class = "patch";
    reason = "Reports that browser prewarming is disabled and leaves browser processes and user services alone, even when invoked directly with --force (#1985).";
  };
  "omarchy-install-service-signal" = {
    class = "patch";
    reason = "The install command launches /usr/bin/signal-desktop, which is absent on NixOS; launch the installed command from PATH.";
  };
  "omarchy-install-service-spotify" = {
    edge = "absent";
    class = "patch";
    reason = "The install command launches /usr/bin/spotify, which is absent on NixOS; launch the installed command from PATH.";
  };
  "omarchy-apply-fingerprint-pam" = {
    class = "patch";
    reason = "Checks the active NixOS-declared sudo and polkit fingerprint rules instead of editing their PAM stacks.";
  };
  "omarchy-apply-lock" = {
    class = "patch";
    reason = "Its root PATH reset points at /usr/bin, which holds nothing here, and its `-x /usr/bin/fprintd-list` probe was never true. NixOS owns the fingerprint lock PAM stack, resume hook and stop timeout, so their runtime writes and removal are dropped.";
    allow = "etc-write";
  };
  "omarchy-apply-timezone" = {
    class = "vendor";
    edge = "only";
    upstreamFile = "bin/omarchy-apply-timezone";
    reason = "Vendored; nothing here reaches it working. omarchy-menu-timezone and omarchy-network-suggest-timezone are patched to say time.timeZone owns the zone (#1304), and the elsewhen panel calls it at /usr/bin, which NixOS lacks, so its sudo -n fails (#2281).";
    allow = "ctl-set";
  };
  "omarchy-tailscale-bridge" = {
    class = "patch";
    edge = "only";
    upstreamFile = "bin/omarchy-tailscale-bridge";
    reason = "Three edits. Two leave a read-only ~/.ssh/config or browser flags file alone, because Home Manager owns it, and say so instead of stopping half way (#2386). The third: systemctl --user enable saved this build's store path in ~/.config/systemd/user, so a bridge was gone after a garbage collection; enable_units links /etc/systemd/user instead (#2350). The omarchy-tailscale-bridge@ and -receive@ user units come with the native session's units; they run only where the system profile has tailscaled (#2281). Since quattro e9c385f it also writes a git proxy include for bridged domains and adds it to the global git config with git config --global; where home-manager owns that file the add fails and the script says so.";
    allow = "systemctl-user";
  };
  "omarchy-apply-pacman" = {
    class = "vendor";
    reason = "Vendored unchanged. This row exists only to record why an Arch-only package path is carried and unreachable -- see `pacman` below.";
    pacman = "Renders /etc/pacman.conf and the mirrorlist from channel templates and a regional profile. Not reached by nixarchy's flows: its callers are omarchy-refresh-pacman (unreachable, see its row), the Arch installer's post-install, and omarchy-channel-set, which is patched to delegate to nixarchy-channel (#1431).";
  };
  "omarchy-apply-system" = {
    class = "vendor";
    reason = "Vendored unchanged, and the account-tools match is prose: `usermod` appears only in the --defer-provisioning paragraph of the usage heredoc, which comment-stripping cannot see. The script is upstream's chroot entry point for an Arch install; the installer here is installer/, which never calls it.";
    allow = "account-tools";
  };
  "omarchy-audio-tuning" = {
    class = "patch";
    reason = "It tests for the LSP limiter at a fixed path under /usr/lib/lv2. NixOS keeps LV2 plugins in the store and points hosts at them with LV2_PATH, so the search is over LV2_PATH and the system profile.";
    allow = "systemctl-user";
  };
  "omarchy-bluetooth-device" = {
    class = "patch";
    reason = "Upstream pairs without an agent lifecycle. For #1085, the pair action starts a temporary NoInputNoOutput bt-agent, waits until the adapter is pairable, then stops that agent after pairing and trust but before connect; the other actions keep upstream behavior.";
  };
  "omarchy-bluetooth-power" = {
    class = "vendor";
    reason = "Vendored unchanged. `rfkill block/unblock bluetooth` sets the radio's soft block, which is runtime kernel state rather than configuration, so it behaves here as it does upstream and is meant not to survive a reboot.";
    allow = "rfkill";
  };
  "omarchy-channel-current" = {
    class = "patch";
    reason = "Upstream reads pacman packages to name the channel. The body is replaced by a delegation to `nixarchy-channel omarchy --current`, which reads the machine's flake.nix. The shebang and `# omarchy:` header lines are kept.";
  };
  "omarchy-channel-set" = {
    class = "patch";
    reason = "Upstream switches channels with pacman and mirrors. The body is replaced by a delegation to `nixarchy-channel omarchy`, which edits the machine's flake.nix (stable, edge, or a checkout of your own; rc is refused). The shebang and `# omarchy:` header lines are kept, minus requires-sudo.";
  };
  "omarchy-cmd-editor-mimetypes" = {
    class = "patch";
    reason = "Leaves Home Manager mimeapps and desktop lists alone, counts NixOS's /etc/xdg list as a choice, reads aliases from shared-mime-info, and does not copy the handler into ~/.local/share (#1760).";
  };
  "omarchy-crash-watch" = {
    class = "vendor";
    pending_allow = "systemctl-user";
    reason = "Vendored unchanged. Quattro rc3 asks the user manager whether a terminal scope survived an OOM kill; it reads unit state and starts or stops nothing. Pending because edge's 885482a predates the call.";
  };
  "omarchy-cursor-set" = {
    class = "new";
    reason = "Not in upstream, which sets a cursor size but never a theme, because on Arch one arrives with the desktop packages. Picks Bibata Ice or Classic from the mode in the theme's colors.toml.";
  };
  "omarchy-debug" = {
    class = "vendor";
    reason = "Vendored unchanged. This row exists only to record why an Arch-only package path is carried and unreachable -- see `pacman` below.";
    pacman = "Reads pacman state for display only; nothing is installed or removed.";
  };
  "omarchy-launch-versions" = {
    class = "vendor";
    reason = "Vendored unchanged. This row exists only to record why an Arch-only package path is carried and unreachable -- see `pacman` below.";
    pacman = "Asks pacman -Qo which package owns each launcher entry, for display only; the shim fails, its stderr goes to /dev/null, and the app grid shows no version (#1776).";
  };
  "omarchy-debug-idle" = {
    class = "patch";
    reason = "Looks for the screensaver by its store path, not /usr/lib (#2234). Reads `systemctl --user status omarchy-sleep-lock.service` for a diagnostic dump; nothing is started, stopped or enabled.";
    allow = "systemctl-user";
  };
  "omarchy-agent-instructions" = {
    class = "patch";
    reason = "Never writes through or moves onto linked shared AGENTS.md, skips harness links and store-linked directories, and names Home Manager for a store-owned shared file on --edit (#1760).";
  };
  "omarchy-default-agent" = {
    class = "replace";
    reason = "Upstream installs the agent with `mise use -g`: imperative, its shims only reach an interactive shell (the menu launches through `bash -c`), and its npm backend needs a node that is not in this closure.";
  };
  "omarchy-default-browser" = {
    class = "patch";
    reason = "It names chromium.desktop, which nixpkgs calls chromium-browser.desktop, so setting the browser exited 1 having set nothing and the no-argument read printed the raw desktop id. It also names zen.desktop; nixarchy's Zen is the zen-browser flake's beta, which installs zen-beta.desktop, so the setter set a desktop id that does not exist and the reader never answered zen (#1303). Quattro also probes `zen-browser` before setting, and nixarchy's binary is `zen-beta` (#1398). Missing browsers now enter the declarative install and are set after rebuild (#1623). The reader knows nixpkgs' reverse-DNS ids, and names any other id by the program its desktop file runs, so a browser installed under another file name still gets its check mark (#2263).";
  };
  "omarchy-default-editor" = {
    class = "patch";
    reason = "quattro's setter installs an editor it thinks is missing, and probes `helix`, which nixpkgs installs as `hx`. So choosing an installed Helix tried an Arch install and set nothing (#1398). Missing editors now enter the declarative install and are set after rebuild (#1623).";
  };
  "omarchy-dev-install-ydoo" = {
    class = "vendor";
    reason = "Vendored unchanged. Upstream adds $USER to the input group with pkexec usermod, loads uinput with modprobe, and starts ydotool.service as a user unit. The first two are declarative here -- users.users.<name>.extraGroups and boot.kernelModules -- so a run does not survive the next rebuild.";
    allow = "account-tools modprobe systemctl-user";
  };
  "omarchy-dev-link" = {
    class = "vendor";
    reason = "Vendored unchanged. Points /etc/omarchy.conf at a development checkout with `sudo tee`, after validating a sudoers fragment with `visudo -cf`. OMARCHY_PATH is a store path here, so the file it writes contradicts the one the session reads.";
    allow = "account-tools etc-write";
  };
  "omarchy-dev-pkg-test" = {
    class = "vendor";
    reason = "Vendored unchanged. This row exists only to record why an Arch-only package path is carried and unreachable -- see `pacman` below.";
    pacman = "Development tooling, not on any user path.";
  };
  "omarchy-dev-unlink" = {
    class = "vendor";
    reason = "Vendored unchanged. The other half of omarchy-dev-link: rewrites /etc/omarchy.conf back to the default target with `sudo tee`, and is wrong here for the same reason.";
    allow = "etc-write";
  };
  "omarchy-setup-hostname" = {
    class = "patch";
    reason = "Setup > Network > Hostname, new in quattro efcf615. Upstream renames the machine with hostnamectl; here the hostname is networking.hostName, so it exits 1 with that route before asking for a name or calling hostnamectl (#1896).";
  };
  "omarchy-dns" = {
    class = "patch";
    reason = "Writes resolved.conf and NetworkManager state imperatively; exits 1 with the networking.nameservers route at require_root, before any write (#1304).";
    allow = "etc-write";
  };
  "omarchy-display-text-size" = {
    class = "patch";
    reason = "Its terminal-font step edits ~/.config/{alacritty,ghostty,foot,kitty} with `sed -i`. On Arch those are ordinary files; here they can be Home Manager symlinks into the store, so sed dies with `couldn't open temporary file /nix/store/sedXXXXXX: Read-only file system` while the shell and GTK sizes still apply -- a partial result and an error nobody can act on (#948). A guard returns early and names the files instead, so an unmanaged config keeps today's behaviour.";
  };
  "omarchy-font-list" = {
    class = "patch";
    reason = "Its fc-list :spacing=100 also matches X11's cursor glyph font, which fontconfig reports as family `cursor.pcf` wherever font-cursor-misc is installed -- NixOS adds it with services.xserver.enable. The grep -v that already drops emoji fonts also drops that family (#1303).";
  };
  "omarchy-games-retro-cores" = {
    class = "replace";
    reason = "Upstream filters a hardcoded list of 23 preferred cores against /usr/lib/libretro. Lists whatever the built retroarch package actually carries, labelled from libretro-core-info.";
  };
  "omarchy-games-retro-install" = {
    class = "patch";
    reason = "It hardcodes /usr/lib/libretro. nixpkgs puts the cores inside the retroarch wrapper's own store path, so the directory is resolved at runtime with `omarchy-retroarch-cores`.";
  };
  "omarchy-hibernation-available" = {
    class = "patch";
    reason = "It decided hibernation was set up by testing for /etc/mkinitcpio.conf.d/omarchy_resume.conf, which only Omarchy's Arch installer writes, so a NixOS machine with swap and boot.resumeDevice never saw the Hibernate row. That term asks logind's CanHibernate instead -- the same authority `systemctl hibernate` uses. Upstream's image_size, swap-size and zram terms stay (#1303).";
  };
  "omarchy-hibernation-remove" = {
    class = "replace";
    stub = "true";
    reason = "Refuses, with the configuration to write instead (#2258). Upstream turns the swap file off, disables omarchy-hibernate-swap.service, takes the entry out of /etc/fstab and reruns limine-mkinitcpio. The configuration generates fstab and the initrd here, so there is nothing for it to undo.";
  };
  "omarchy-hibernation-setup" = {
    class = "replace";
    stub = "true";
    reason = "Refuses, with the configuration to write instead (#2258). Upstream's swap file, /etc/fstab edit, mkinitcpio and boot-loader drop-ins and omarchy-hibernate-swap.service are all built from the configuration here, and its boot-backend guard compares stdout with `none`, which a refused omarchy-boot-backend never prints, so on edge it ran on into the system writes.";
  };
  "omarchy-hw-vulkan" = {
    class = "patch";
    reason = "It looks in /usr/share/vulkan/icd.d, which does not exist on NixOS -- hardware.graphics puts the ICD manifests under /run/opengl-driver -- so it answered no Vulkan on every machine.";
  };
  "omarchy-install-chromium-copy-url" = {
    class = "patch";
    reason = "It registers the native-messaging host at $OMARCHY_PATH/bin, a store path that is garbage-collected after an Omarchy update, so the registered host dangles. Registers /run/current-system/sw/bin instead (#1491).";
  };
  "omarchy-install-chromium-ytdlp" = {
    class = "patch";
    reason = "It registers the native-messaging host at $OMARCHY_PATH/bin, a store path that is garbage-collected after an Omarchy update, so the registered host dangles. Registers /run/current-system/sw/bin instead (#1491).";
  };
  "omarchy-install-dictation-dictate" = {
    class = "replace";
    reason = "Turns the app on in the app selection and rebuilds instead of asking pacman, and selects the engine only after that worked (#2468).";
    upstreamFile = "bin/omarchy-install-dictation-dictate";
  };
  "omarchy-remove-dictation-dictate" = {
    class = "replace";
    reason = "Turns the app off in the app selection and rebuilds; a failed rebuild keeps the selected engine and says how to finish (#2468).";
    upstreamFile = "bin/omarchy-remove-dictation-dictate";
  };
  "omarchy-install-dictation-superwhisper" = {
    class = "replace";
    reason = "Shows vendor terms and asks before enabling the unfree app; writes crash-report preferences before the first daemon start (#1613).";
    allow = "systemctl-user";
  };
  "omarchy-install-dev-env" = {
    class = "replace";
    reason = "Upstream installs languages and frameworks globally through mise and pacman. nixarchy ships no mise, so this refuses and names Install > Development and nixarchy dev init (#1625).";
  };
  "omarchy-install-font" = {
    class = "replace";
    reason = "Upstream runs `omarchy-pkg-add <package> && sleep 2 && omarchy-font-set`, so the && meant the switch never ran either. Asks fontconfig first, and defers to omarchy-pkg-add only if the family is absent; on the missing-font path with no terminal it reopens itself in one (#1304).";
  };
  "omarchy-install-gaming-retroarch" = {
    class = "patch";
    reason = "Nine /usr/share/libretro paths it writes into retroarch.cfg: core info, shaders and joypad autoconfig now point at the system profile, and the rest, which have none, at ~/.local/share/retroarch.";
  };
  "omarchy-install-gaming-epic" = {
    class = "patch";
    reason = "Refuses installation before adding Arch packages or changing launcher settings.";
  };
  "omarchy-install-gaming-tools" = {
    upstreamFile = "bin/omarchy-install-gaming-tools"; # 237a63e dropped it
    class = "vendor";
    allow = "account-tools";
    reason = "The Arch installer adds the caller to gamemode with sudo usermod after the package step succeeds. The Nixarchy menu disables this action and points to programs.gamemode so group and package policy stays declarative.";
  };
  "omarchy-install-gaming-xbox-controllers" = {
    class = "patch";
    reason = "Keeps the direct command visible but refuses Arch kernel module and group changes. The menu selects the existing declarative NixOS route.";
  };
  "omarchy-install-hermes-cli" = {
    class = "patch";
    reason = "Retires Omarchy's Hermes wrapper without running mise or removing the environment it built; stopping omarchy-hermes-theme.service after --now remains session state.";
    allow = "systemctl-user";
  };
  "omarchy-install-openclaw-cli" = {
    class = "vendor";
    reason = "Vendored unchanged. Stops, disables, queries and restarts the openclaw-<role> user units it installed; user-unit state, not configuration.";
    allow = "systemctl-user";
  };
  "omarchy-install-preinstalls" = {
    class = "replace";
    reason = "Upstream reseeds through omarchy-refresh-applications and install/user/mise.sh, then exits on omarchy-pkg-add so the marker never clears. Seeds through nix-bin's omarchy-refresh-applications, runs no mise.sh, and clears the marker (#1304, #1319, #1625).";
  };
  "omarchy-install-service-1password" = {
    class = "patch";
    reason = "Extension setup names the declarative programs.chromium.extensions option instead of writing browser extension files as root. On current quattro it also omits the browser restart and prompt (#1985).";
  };
  "omarchy-install-service-nordvpn" = {
    class = "vendor";
    reason = "Vendored unchanged. Older sources run `systemctl enable --now nordvpnd` and `usermod -aG nordvpn` here; 237a63e asks omarchy-apply-app-setup, which names the options. data/apps.nix carries nordvpn as a package; the daemon and the group belong in the configuration, not in an enable call.";
    # 237a63e moved both into omarchy-apply-app-setup, replaced here.
    pending_allow = "account-tools systemctl-system";
  };
  "omarchy-install-service-once" = {
    class = "vendor";
    reason = "Vendored unchanged. Older sources run `systemctl enable --now once-background.service`, for a unit no module here defines; 237a63e asks omarchy-apply-app-setup. Either way the installer stops there.";
    # 237a63e moved it into omarchy-apply-app-setup, replaced here.
    pending_allow = "systemctl-system";
  };
  "omarchy-install-service-sunshine" = {
    class = "vendor";
    reason = "Vendored unchanged. Opens ports with `ufw allow` and enables sunshine as a user unit. There is no ufw on this system -- modules/nixos.nix uses networking.firewall -- and no sunshine module, so both halves are imperative paths with no declarative counterpart yet.";
    allow = "systemctl-user ufw";
  };
  "omarchy-install-service-tailscale" = {
    class = "vendor";
    reason = "Vendored unchanged. Enables a user receive unit and, in older sources, tailscaled.service. modules/services/tailscale.nix already declares the daemon, so the system half duplicates a service the configuration owns.";
    allow = "systemctl-user";
    pending_allow = "systemctl-system"; # as above
  };
  "omarchy-launch-browser" = {
    class = "patch";
    reason = "It refuses a default browser entry that runs the launcher itself, which recursed without bound when a 4.0.4 session met 4.0.5's mimeapps list (#1342). The desktop-file search-path edit went with quattro 1381fa0, which reads XDG_DATA_DIRS (#1447).";
  };
  "omarchy-launch-editor" = {
    class = "patch";
    reason = "omarchy-default-editor saves `helix`, but nixpkgs' helix installs only `hx`, so the launcher's omarchy-cmd-present fell back to nvim. A saved `helix` is read as `hx` (#1303).";
  };
  "omarchy-launch-openclaw" = {
    class = "vendor";
    reason = "Vendored unchanged, and read-only: `systemctl --user is-enabled openclaw-gateway.service` decides whether to launch the gateway or the client.";
    allow = "systemctl-user";
  };
  "omarchy-launch-screensaver" = {
    class = "patch";
    reason = "quattro's launcher is one line, `exec /usr/lib/omarchy-screensaver/omarchy-screensaver`, from Arch's omarchy-screensaver package. It execs the store path of pkgs/apps/omarchy-screensaver.nix instead (#1485).";
  };
  "omarchy-launch-signal" = {
    class = "patch";
    reason = "It decides Signal is installed by testing `-x /usr/bin/signal-desktop`, never true here, so the menu offered to install an app already on PATH. Uses `command -v` and launches by name.";
  };
  "omarchy-launch-spotify" = {
    class = "patch";
    reason = "Same as omarchy-launch-signal: `-x /usr/bin/spotify` is never true on NixOS, so clicking Spotify offered to install it. Uses `command -v` and hands uwsm-app the bare name.";
  };
  "omarchy-launch-webapp" = {
    class = "patch";
    reason = "Three edits: the chromium-browser.desktop fallback name, `chromium*` added to the browser case, and quoting `$browser_exec` for uwsm-app. The search-path and no-browser edits went with quattro 1381fa0, which reads XDG_DATA_DIRS and refuses an empty browser itself (#1447); the `env -u BROWSER` edit went in 4.0.5.";
  };
  "omarchy-menu" = {
    class = "patch";
    reason = "`close` asks the menu to dismiss() over `shell call` before falling back to upstream's `shell hide`: hide reaches the menu's close(), which nixarchy-menu turns into dictation when voice is on (the hotkey's second tap), so a script that closed the menu started a recording (#1070). `call` exits 0 with \"unknown\" when the enabled menu has no dismiss(), so the reply is matched, not the status.";
  };
  "omarchy-menu-keybindings" = {
    class = "patch";
    reason = "Bound the Lua scan of a user's hyprland.lua to three seconds so a loop cannot leave a CPU pinned when the keybindings menu opens, and drop undescribed submap binds so a hint plugin's thousands of them cannot push the list past the 128 KiB argument limit (#1181).";
  };
  "omarchy-menu-select" = {
    class = "patch";
    reason = "Summon the menu with a 10 s IPC timeout instead of omarchy-shell's 2 s: from a key bind the shell answers later than that, and the script would exit and leave the menu it opened doing nothing (#1189).";
  };
  "omarchy-menu-timezone" = {
    class = "patch";
    reason = "timedatectl from a terminal-less menu row, with no sudoers rule, where time.timeZone is always set; notifies with the time.timeZone line and exits 1 (#1304).";
  };
  "omarchy-migrate" = {
    class = "replace";
    reason = "Upstream's migration scripts use sudo, write under /usr and call pacman, and with no state directory every one counts as pending. --pending reports nothing to do; a bare run is told why and exits 0, because the explanation is the answer and a non-zero status shows it as a failure. The user-file ones are decided in data/user-migrations.nix, and those that apply are ported into omarchy-migrate-user (#1610).";
    pacman = "Ours, in pkgs/omarchy/nix-bin. The pacman line is heredoc prose or upstream code left dead after an early exit -- neither of which comment-stripping can see.";
  };
  "omarchy-migrate-user" = {
    class = "new";
    reason = "Not in upstream. Run once per user from a post-boot hook: ports the bar's three 4.5 migrations through the shell's IPC on a v4.0.x seed, with upstream's own migration markers (#1610).";
  };
  "omarchy-migrate-dictation-default" = {
    class = "new";
    reason = "Not in upstream. Replace a Superwhisper default with Voxtype only when Voxtype is installed and Superwhisper has no preferences, preserving configured users (#1677).";
  };
  "omarchy-mise-default-tools" = {
    class = "replace";
    reason = "Upstream reads /etc/mise/conf.d/omarchy-tools.toml and edits ~/.config/mise/miserc.toml to opt out of default mise tools. nixarchy ships no mise and installs no /etc/mise files, so this refuses (#1625).";
  };
  "omarchy-mise-install" = {
    class = "replace";
    reason = "Upstream writes a mise-backed wrapper into ~/.local/bin that runs `mise use -g` and `mise x`. nixarchy ships no mise, so this refuses (#1625).";
  };
  "omarchy-mise-unshadow" = {
    class = "new";
    reason = "Not in upstream. Run on every activation: removes upstream's exact generated mise launchers from ~/.local/bin, because mise is gone and they can only fail and shadow their replacement, and records what mise left (#707, #1625).";
  };
  "omarchy-models" = {
    class = "patch";
    reason = "omarchy-agent-local, renamed in quattro ebd2974. Upstream's `use` installs Podman with pacman or omarchy-pkg-add, which do not exist here. Replaced by the same preflight, naming programs.nixarchy.services.agent-local when Podman, the unlimited memlock limit, or an NVIDIA CDI spec is missing (#1577, #1896).";
    allow = "systemctl-user";
  };
  "omarchy-models-launchers" = {
    class = "patch";
    reason = "Preserve user and theme icons when generating or pruning local model launchers (#2085).";
  };
  "omarchy-network-suggest-timezone" = {
    edge = "only";
    class = "patch";
    reason = "Switch ran timedatectl set-timezone under sudo -n, which time.timeZone overrides and no sudoers rule allows; it notifies with the time.timeZone line instead (#1304).";
  };
  "omarchy-network-speedtest" = {
    class = "patch";
    reason = "Its default client path, /usr/lib/omarchy/speedtest from Arch's omarchy-speedtest package, is the store path of pkgs/apps/omarchy-speedtest.nix. OMARCHY_SPEEDTEST_BINARY still overrides it (#1485). Where quattro aborts a Wi-Fi scan with /usr/bin/iw, that is the packaged iw (#2226).";
  };
  "omarchy-openclaw-onboard" = {
    class = "vendor";
    reason = "Vendored unchanged, and read-only: reads MainPID off openclaw-gateway.service with `systemctl --user show`.";
    allow = "systemctl-user";
  };
  "omarchy-pkg-add" = {
    class = "replace";
    reason = "Upstream runs `sudo pacman -S`. Nothing is installed imperatively here, so this prints the nixpkgs name from a build-time table plus the declarative route, and exits non-zero; an input-method engine is asked of omarchy-pkg-present, since it has no command.";
  };
  "omarchy-pkg-aur-add" = {
    class = "replace";
    reason = "Upstream installs from the AUR with yay. There is no AUR on NixOS, so this says where those packages come from instead and exits non-zero.";
  };
  "omarchy-pkg-aur-install" = {
    class = "replace";
    reason = "Upstream shows an fzf picker over `yay -Slqa` and installs the selection with yay. There is no AUR on NixOS, so this says so and points at the Install menu.";
  };
  "omarchy-pkg-drop" = {
    class = "vendor";
    reason = "Vendored unchanged. Reached from live menu rows; its pacman -Qq comes back empty here, so it drops nothing.";
    pacman = "Reached, and inert: `pacman -Qq` answers nothing on NixOS, so the -Rns branch never runs. The remove rows nixarchy has not ported are also kept hidden by the generator (`when = \"false\"`, #1301).";
  };
  "omarchy-pkg-install" = {
    class = "replace";
    reason = "Upstream offers a fuzzy picker over `pacman -Slq` and installs with `pacman -S`. Points at ~/.config/nixarchy/apps.nix and nixarchy-apply, since an imperative install would not survive a rebuild.";
  };
  "omarchy-pkg-missing" = {
    class = "replace";
    reason = "Same reason as omarchy-pkg-present: there is no package database to query, so this asks whether the command is runnable, with the -bin and -stable suffixes stripped. The stock menu does not call this command: its guard batch defines a function of the same name, which #1301 makes answer by the same rule, inside the shell.";
  };
  "omarchy-pkg-present" = {
    class = "replace";
    reason = "Upstream asks `pacman -Q`. There is no package database here, so the closest honest answer is whether the command is runnable, and an engine in presets.json is present if the tree of the fcitx5 on PATH carries its .conf; menu rows needing exactness check the app selection themselves. The stock menu does not call this command: its guard batch defines a function of the same name, which #1301 makes answer by the same rule, inside the shell, and the menu's copy does not need the exception because no menu row names an engine.";
  };
  "omarchy-pkg-remove" = {
    class = "vendor";
    reason = "Vendored unchanged. This row exists only to record why an Arch-only package path is carried and unreachable -- see `pacman` below.";
    pacman = "A menu row modules/apps.nix overrides away, so nothing on this system reaches the pacman path inside it. The remove rows nixarchy has not ported are kept hidden by the generator (`when = \"false\"`, #1301) until #1304 ports them.";
  };
  "omarchy-plugin-clone" = {
    class = "patch";
    reason = "It copies a first-party plugin out of $OMARCHY_PATH with `cp -aL`, which preserves the store's read-only modes, so its staging directory could not be cleaned up and the clone never completed.";
  };
  "omarchy-plymouth-current" = {
    class = "replace";
    reason = "Upstream deduces the splash by comparing /usr/share/plymouth/themes/omarchy/logo.png with each theme's unlock.png, which does not exist here, so it printed nothing. Reads Theme= from plymouthd.conf.";
  };
  "omarchy-plymouth-set" = {
    class = "replace";
    reason = "Upstream stages a recoloured theme into /usr/share with sudo and rebuilds the initramfs with mkinitcpio. The initrd is built from the configuration here, so this names boot.plymouth and exits non-zero.";
  };
  "omarchy-provision-owner" = {
    class = "vendor";
    reason = "The Arch ISO owner unit requires its provisioning-pending marker. Nixarchy installs neither. On pins with TPM2 enrollment, this path also calls the disk-unlock helper, which refuses on NixOS.";
    pacman = "Reads package state and can delegate to the Arch region and mirror setup, on the same unreachable provisioning path.";
    allow = "account-tools boot-write ctl-set etc-write initrd-boot";
  };
  "omarchy-provision-user" = {
    class = "patch";
    reason = "Two edits: `xdg-settings set default-web-browser chromium.desktop` exits 2 under `set -euo pipefail` and aborted provisioning, and the shipped HEY.desktop is installed prefixed as omarchy-HEY.desktop.";
  };
  "omarchy-realtime-repair" = {
    class = "vendor";
    reason = "Vendored unchanged (#1498, quattro 8478247). Installs rtkit and raises the hard RLIMIT_RTTIME of 0 that processes took from a portal started without it. Its callers are a migration and omarchy-upgrade-to-quattro, and nixarchy runs neither; modules/nixos.nix turns security.rtkit.enable on from boot, so the zero never arises on a fresh boot.";
    pacman = "Installs rtkit with pacman. Unreachable here: no migration runs, and security.rtkit.enable stands in for the install.";
    allow = "systemctl-system systemctl-user";
  };
  "omarchy-refresh-applications" = {
    class = "replace";
    reason = "Upstream's cp -f replaces an edited launcher or a home-manager link, and it reruns install/user/mise.sh, whose stubs replaced a home-manager ~/.local/bin entry. Copies only missing launchers and runs no mise.sh (#1319, #1625).";
  };
  "omarchy-refresh-limine" = {
    class = "vendor";
    reason = "Vendored unchanged. Replaces /boot/limine.conf from the package default and runs limine-update and limine-snapper-sync. The bootloader here is generated from boot.loader, so this writes over a file nothing reads.";
    allow = "boot-write";
  };
  "omarchy-refresh-pacman" = {
    class = "vendor";
    reason = "Vendored unchanged. This row exists only to record why an Arch-only package path is carried and unreachable -- see `pacman` below.";
    pacman = "Update, channel, keyring and mirror plumbing. Unreachable here because pkgs/omarchy/nix-bin replaces the entry points the UI calls -- omarchy-update and omarchy-update-available.";
    allow = "etc-write";
  };
  "omarchy-refresh-plymouth" = {
    class = "replace";
    reason = "Upstream copies its theme into /usr/share/plymouth/themes with sudo and runs mkinitcpio. boot.plymouth.themePackages already puts it in the initrd, so this says so rather than failing on a cp.";
  };
  "omarchy-refresh-sddm" = {
    class = "replace";
    reason = "Upstream removes and re-copies the theme into /usr/share/sddm/themes with sudo. This replacement publishes the current theme for greetd and for SDDM on pins that ship the branded theme.";
  };
  "omarchy-reinstall-configs" = {
    class = "vendor";
    reason = "Vendored unchanged, and the etc-write match is a read -- `cp -af /etc/skel/. ~/` -- which is the acceptable over-match the pattern header names. /etc/skel is empty on NixOS, so it copies nothing.";
    allow = "etc-write";
  };
  "omarchy-reinstall-pkgs" = {
    class = "vendor";
    reason = "Vendored unchanged. This row exists only to record why an Arch-only package path is carried and unreachable -- see `pacman` below.";
    pacman = "Update, channel, keyring and mirror plumbing. Unreachable here because pkgs/omarchy/nix-bin replaces the entry points the UI calls -- omarchy-update and omarchy-update-available.";
  };
  "omarchy-reminder" = {
    class = "vendor";
    reason = "Vendored unchanged. Lists and stops the omarchy-reminder-*.timer user units it created itself, under ~/.config/systemd/user, which is the user's own tree rather than the system's.";
    allow = "systemctl-user";
  };
  "omarchy-remove-ai-hermes" = {
    class = "vendor";
    reason = "Vendored unchanged. Stops omarchy-hermes-theme.service on the way out; session state, no configuration.";
    allow = "systemctl-user";
  };
  "omarchy-remove-ai-openclaw" = {
    class = "vendor";
    reason = "Vendored unchanged. Disables the openclaw user units it installed under ~/.config/systemd/user, which is the user's own tree.";
    allow = "systemctl-user";
  };
  "omarchy-remove-app" = {
    class = "vendor";
    reason = "Vendored unchanged. Runs a remover and reports how it went; it reads pacman's package folder only to say how much space came back, and finds none here (#2432).";
    pacman = "It names pacman's local database for the size, and calls nothing.";
    upstreamFile = "bin/omarchy-remove-app";
  };
  "omarchy-voxtype-local" = {
    class = "vendor";
    reason = "Vendored unchanged. Points the person's own Voxtype at a local model and restarts their voxtype user unit; the settings are in ~/.config/voxtype, which is seeded once and theirs (#2432).";
    allow = "systemctl-user";
    upstreamFile = "bin/omarchy-voxtype-local";
  };
  "omarchy-remove-browser" = {
    class = "patch";
    reason = "It writes chromium.desktop as the fallback default browser, a name nixpkgs does not use, and its `|| true` swallowed the failure -- so removing Chrome left a default resolving to nothing. Its Zen fallback compared against zen.desktop, which nixarchy's Zen does not install; it names zen-beta.desktop (#1303).";
    allow = "etc-write";
    pacman = "Runs it only to see whether the other Brave is installed, after omarchy-pkg-drop has already failed here, so neither that nor the delete behind it is reached (#2432).";
    pacmanFile = "bin/omarchy-remove-app";
  };
  "omarchy-remove-dev-env" = {
    class = "replace";
    reason = "Upstream uninstalls language toolchains through mise and pacman. nixarchy ships no mise, so this refuses and names Remove > Development (#1625).";
  };
  "omarchy-remove-gaming-battlenet" = {
    class = "patch";
    reason = "Refuses with NixOS guidance to preserve running Wine processes and the Battle.net prefix.";
  };
  "omarchy-remove-gaming-epic" = {
    class = "patch";
    reason = "Refuses removal before stopping the launcher, dropping its package or deleting Wine prefixes and saves (#2083).";
  };
  "omarchy-remove-gaming-heroic" = {
    class = "patch";
    reason = "Queues the Heroic selection change and preserves the game library and launcher settings.";
  };
  "omarchy-remove-gaming-lutris" = {
    class = "patch";
    reason = "Queues the Lutris selection change and preserves Wine prefixes and umu state.";
  };
  "omarchy-remove-gaming-minecraft" = {
    class = "patch";
    reason = "Queues the Minecraft selection change and preserves worlds and mods.";
  };
  "omarchy-remove-gaming-moonlight" = {
    class = "patch";
    reason = "Queues the Moonlight selection change and preserves paired hosts and settings.";
  };
  "omarchy-remove-gaming-retroarch" = {
    class = "patch";
    reason = "Queues the RetroArch selection change and preserves saves and configuration.";
  };
  "omarchy-remove-gaming-steam" = {
    class = "patch";
    reason = "Queues the Steam selection change and preserves running sessions and game libraries.";
  };
  "omarchy-remove-gaming-xbox-controllers" = {
    class = "patch";
    reason = "Keeps the direct command visible but refuses Arch kernel module and group changes. The menu selects the existing declarative NixOS route.";
  };
  "omarchy-remove-launcher-entry" = {
    class = "patch";
    reason = "Uses the effective XDG data home and delegates bundled web app removal by desktop ID. The package-owned fallback points to apps.nix (#2113).";
    pacman = "A menu row modules/apps.nix overrides away, so nothing on this system reaches the pacman path inside it.";
  };
  "omarchy-remove-preinstalls" = {
    class = "replace";
    reason = "Deletes only unmodified regular-file seeds of shipped web apps or TUIs and byte-identical upstream Hermes wrappers, leaving mise launchers and user-owned files untouched (#1304, #1623, #1625).";
  };
  "omarchy-remove-security-fido2" = {
    upstreamFile = "bin/omarchy-remove-security-fido2";
    class = "patch";
    reason = "Its remove_pam_config seds /etc/pam.d/sudo, a symlink into /etc/static/pam.d that `sed -i` replaces with a stale regular file -- and its grep guard fires for anyone who set u2fAuth declaratively. The script exits 1 before dropping packages or deleting the registration (#1304). Its etc-write match is only the guidance text naming `sudo rm -rf /etc/fido2`; nothing here runs it.";
    allow = "etc-write";
  };
  "omarchy-remove-security-fingerprint" = {
    upstreamFile = "bin/omarchy-remove-security-fingerprint";
    class = "patch";
    reason = "Upstream's PAM edits, lock-file rm, resume hook, lifecycle hook and pkg-drop are cut from the file, because all are wrong or inert on NixOS (#1304). What stays is what the row is named for: fprintd-delete, then rm of /var/lib/fprint/<user>, for the invoking account only, and a real fprintd failure stops before the rm, because the host's files are fprintd's only route to a reader's copy (#1620).";
  };
  "omarchy-remove-security-sshd" = {
    upstreamFile = "bin/omarchy-remove-security-sshd";
    class = "vendor";
    reason = "Vendored unchanged. `systemctl disable --now sshd.service` and a `ufw delete` of the rate limit. services.openssh owns sshd here and there is no ufw, so neither half is the way this is turned off.";
    allow = "systemctl-system ufw";
  };
  "omarchy-remove-security-sudoless-docker" = {
    upstreamFile = "bin/omarchy-remove-security-sudoless-docker";
    class = "patch";
    reason = "`gpasswd -d $USER docker` removes a group membership that users.users.<name>.extraGroups owns on NixOS; prints that route and exits 1 before any write (#1304).";
    allow = "account-tools";
  };
  "omarchy-remove-service-sunshine" = {
    class = "vendor";
    reason = "Vendored unchanged. The undo of omarchy-install-service-sunshine, imperative for the same two reasons: no ufw on this system, and no sunshine module to disable.";
    allow = "systemctl-user ufw";
  };
  "omarchy-remove-service-tailscale" = {
    class = "patch";
    reason = "Asks omarchy-pkg-drop first, which refuses here and names the NixOS option. Upstream first signs out every linked network, deletes its state and disables tailscaled.service, which modules/services/tailscale.nix declares (#2432).";
    allow = "systemctl-system systemctl-user";
  };
  "omarchy-restart-audio" = {
    class = "vendor";
    reason = "Vendored unchanged. Restarts pipewire, pipewire-pulse and wireplumber as user units, which is session state and exactly what a restart command should do.";
    allow = "systemctl-user";
  };
  "omarchy-restart-bluetooth" = {
    class = "vendor";
    reason = "Vendored unchanged. `rfkill unblock bluetooth` and a `rfkill list`: runtime radio state, same as omarchy-bluetooth-power.";
    allow = "rfkill";
  };
  "omarchy-install-t3code-app" = {
    class = "patch";
    reason = "It ran the downloaded AppImage with --appimage-extract. On nixarchy an AppImage runs through appimage-run, which passes that flag to the app instead of extracting, so the install failed. The patch extracts with `appimage-run -x squashfs-root` (#1368).";
  };
  "omarchy-restart-shell" = {
    class = "patch";
    reason = "Resolve the running tree before stopping the shell, then launch the current-system tree through its absolute launcher path. Neither stopping nor relaunching depends on an inherited OMARCHY_PATH or PATH.";
    allow = "systemctl-user";
  };
  "omarchy-restart-terminal" = {
    class = "patch";
    reason = "It found kitty and ghostty with `pgrep -x kitty` and `killall`, which match a process's comm. nixpkgs wraps kitty, so the running process is .kitty-wrapped, and a wrapped ghostty is .ghostty-wrappe (comm is cut at 15 characters). Neither was signalled, so a theme change never reached them (#1370).";
  };
  "omarchy-system-sleep-brcmfmac" = {
    class = "vendor";
    upstreamFile = "bin/omarchy-system-sleep-brcmfmac";
    reason = "Vendored and run by nothing here. Upstream runs it from a hibernate drop-in that install/hardware/apple/fix-brcmfmac-hibernate.sh writes on a MacBookPro12,1 with a 14e4:43ba card; nixarchy installs neither (#2281). On NixOS, nixos-hardware.nixosModules.apple-macbook-pro-12-1 already unloads brcmfmac around hibernation. What that module lacks: upstream cancels the hibernation and notifies when the driver will not unload. checks.hardware-gates fails if any installed unit runs it.";
    allow = "modprobe";
  };
  "omarchy-hw-mt7925-bluetooth-shutdown" = {
    class = "vendor";
    upstreamFile = "bin/omarchy-hw-mt7925-bluetooth-shutdown";
    reason = "Vendored and run by nothing here: only default/systemd/system/omarchy-mt7925-bluetooth-shutdown.service runs it, and nixarchy ships no unit from default/systemd/system (#2281). checks.hardware-gates fails if any installed unit runs it.";
    allow = "modprobe";
  };
  "omarchy-restart-trackpad" = {
    class = "vendor";
    reason = "Vendored unchanged. `modprobe -r intel_quicki2c && modprobe intel_quicki2c` reloads one driver at runtime. That is a reload rather than configuration, and works here as it does upstream.";
    allow = "modprobe";
  };
  "omarchy-restart-wifi" = {
    class = "vendor";
    reason = "Vendored unchanged. `rfkill unblock wifi` and `nmcli radio wifi on`. NetworkManager is the network stack here too, so both calls do what they do upstream.";
    allow = "nmcli-radio rfkill";
  };
  "omarchy-restart-xcompose" = {
    class = "vendor";
    reason = "Vendored unchanged. Stops and starts omarchy-fcitx5.service, a user unit. modules/nixos.nix configures fcitx5, but the restart itself is session state.";
    allow = "systemctl-user";
  };
  "omarchy-retroarch-cores" = {
    class = "new";
    reason = "Not in upstream, which hardcodes /usr/lib/libretro. Resolves the core directory from the retroarch on PATH, because nixpkgs carries the cores inside the wrapper's own store path.";
  };
  "omarchy-setup-security-fido2" = {
    upstreamFile = "bin/omarchy-setup-security-fido2";
    class = "patch";
    reason = "Its setup_pam_config seds NixOS-managed /etc/pam.d files and inserts a bare `pam_u2f.so`, which is inert here. pamu2fcfg registration stays; the PAM step names security.pam.u2f and exits non-zero.";
  };
  "omarchy-setup-security-fingerprint" = {
    upstreamFile = "bin/omarchy-setup-security-fingerprint";
    class = "patch";
    reason = "Same as fido2: setup_pam_config and setup_lock_fingerprint_pam edit NixOS-managed PAM stacks. fprintd-enroll stays; the PAM step names services.fprintd and the fprintAuth options instead. The pacman install becomes the services.fprintd.enable line (#1304).";
  };
  "omarchy-setup-security-fingerprint-enroll" = {
    class = "patch";
    reason = "The panel's root helper uses the trusted NixOS PATH and packaged Omarchy tree after pkexec, and checks for fprintd-enroll instead of installing Arch packages.";
  };
  "omarchy-setup-security-passwordless-login" = {
    # 39d35ba leaves a hidden wrapper under this name that execs the refused omarchy-security-passwordless-login.
    upstreamContains = "MKINITCPIO_DROPIN";
    class = "patch";
    reason = "Refuses Arch's edits to LUKS, mkinitcpio and systemd because NixOS owns disk unlock and the login configuration. The sleep hooks' --active check reports inactive silently.";
  };
  "omarchy-agent-resume" = {
    class = "patch";
    allow = "systemctl-user";
    reason = "Manages its opt-in user service only. The generated unit starts Bash from the current system profile, including on a host without envfs.";
  };
  "omarchy-drive-password" = {
    upstreamFile = "bin/omarchy-luks-tpm2";
    class = "patch";
    reason = "Skips the Arch TPM2 rotation step after changing or recovering a plain LUKS password so the refused helper cannot interrupt completion after a disk write.";
  };
  "omarchy-luks-tpm2" = {
    upstreamFile = "bin/omarchy-luks-tpm2";
    class = "patch";
    reason = "Refuses Arch's TPM2 enrollment and keyslot writes because its PIN unlock depends on the Omarchy splash hook and NixOS owns the initrd. The --active probe reports inactive silently.";
  };
  "omarchy-drive-mount" = {
    upstreamFile = "bin/omarchy-drive-mount";
    class = "patch";
    reason = "Refuses device selection, unlock and mount. Directs users to udiskie for removable drives and NixOS fileSystems for system mounts.";
  };
  "omarchy-drive-unmount" = {
    upstreamFile = "bin/omarchy-drive-unmount";
    class = "patch";
    reason = "Refuses unmount and lock before resolving a device or mountpoint, including declarative mounts under /mnt.";
  };
  "omarchy-drive-unlock" = {
    class = "patch";
    adopted = "745271c";
    reason = "On newer quattro, keep using udiskie with the user's existing device rules. Return nonzero from its password callback because the shell unlocks the drive independently.";
  };
  "omarchy-setup-security-sshd" = {
    upstreamFile = "bin/omarchy-setup-security-sshd";
    class = "vendor";
    reason = "Vendored unchanged. Since v4.5.0-rc3 it enables and (re)starts sshd.service only once a key is authorized, then runs `ufw limit 22/tcp`. services.openssh and networking.firewall are the declarative route, and there is no ufw here for the second half to reach. Its remote-exec match is a false positive: the echo at the end only prints the ssh command to connect with.";
    allow = "remote-exec systemctl-system ufw";
  };
  # #21459 merged each setup/remove pair into omarchy-security-X [--active|--disable] (#2155).
  "omarchy-security-fido2" = {
    upstreamFile = "bin/omarchy-security-fido2";
    class = "patch";
    reason = "The setup/remove pair in one script. setup_pam_config and remove_pam_config sed NixOS-managed /etc/pam.d files, so setup keeps pamu2fcfg registration and then names security.pam.u2f and exits non-zero, and --disable prints the declarative route and exits 1 before dropping packages or deleting the registration (#1304). --active reads the generated sudo stack through a variable. Its etc-write match is the registration's own /etc/fido2 staging and the guidance text; --disable exits before its rm.";
    allow = "etc-write";
  };
  "omarchy-security-fingerprint" = {
    upstreamFile = "bin/omarchy-security-fingerprint";
    class = "patch";
    reason = "The setup/remove pair in one script. Setup keeps fprintd-enroll, with the pacman install turned into the services.fprintd.enable line and nixarchy's read-only PAM helper. --disable keeps the account check and the sudo preflight, then fprintd-delete and rm of /var/lib/fprint/<user> for the invoking account only (#1620); upstream's PAM edits, lock-file rm, resume hook, lifecycle hook and pkg-drop are cut, and its three teardown helpers deleted (#1304). --active reads the generated sudo stack through a variable.";
  };
  "omarchy-security-sudoless-docker" = {
    upstreamFile = "bin/omarchy-security-sudoless-docker";
    class = "patch";
    reason = "The setup/remove pair in one script. `usermod -aG docker` and `gpasswd -d` change a membership users.users.<name>.extraGroups owns on NixOS, and rootless Docker needs no group; both directions print that route and exit 1 before any write (#1304).";
    allow = "account-tools";
  };
  "omarchy-security-ssh-agent" = {
    upstreamFile = "bin/omarchy-security-ssh-agent";
    class = "vendor";
    reason = "Vendored unchanged. On the tag it enables, or with --disable disables, the gcr-ssh-agent socket for this user. Quattro d10a208 makes it switch the user to ssh-tpm-agent, which nixarchy does not ship: its first-run step is emptied and its menu rows hidden (#2184). Its gcr-off path still works.";
    allow = "systemctl-user";
  };
  "omarchy-security-ssh-key" = {
    upstreamFile = "bin/omarchy-security-ssh-key";
    edge = "only";
    class = "vendor";
    reason = "Vendored unchanged (quattro d10a208, #2184). It prints or creates a TPM-bound key with ssh-tpm-keygen, which nixarchy does not ship, so it cannot work here; the menu rows that call it are hidden. Its remote-exec match is `ssh -G github.com`, which only prints the local client configuration.";
    allow = "remote-exec";
  };
  "omarchy-security-sshd" = {
    upstreamFile = "bin/omarchy-security-sshd";
    class = "vendor";
    reason = "Vendored unchanged, as its setup/remove pair was. It enables sshd.service once a key is authorized and runs `ufw limit 22/tcp`, or with --disable undoes both. services.openssh and networking.firewall are the declarative route; the menu rows go to the service catalogue instead (modules/apps.nix), and omarchy-models' share calls it directly. Its remote-exec match is the echo naming the ssh command to connect with.";
    allow = "remote-exec systemctl-system ufw";
  };
  "omarchy-security-secure-boot" = {
    upstreamFile = "bin/omarchy-security-secure-boot";
    class = "patch";
    reason = "The renamed Arch Secure Boot wizard, refused before privileged EFI or key changes as its old name was. NixOS boot configuration is declarative (#2132).";
  };
  "omarchy-security-passwordless-login" = {
    upstreamFile = "bin/omarchy-security-passwordless-login";
    class = "patch";
    reason = "The implementation the old name now execs. Refuses Arch's edits to LUKS, mkinitcpio and systemd because NixOS owns disk unlock and the login configuration; --active, which the sleep lock and lid-close ask, reports inactive silently.";
  };
  "omarchy-setup-security-sudoless-docker" = {
    upstreamFile = "bin/omarchy-setup-security-sudoless-docker";
    class = "patch";
    reason = "`usermod -aG docker $USER` adds a group membership that users.users.<name>.extraGroups owns on NixOS, and rootless Docker needs no group; prints that route and exits 1 before any write (#1304).";
    allow = "account-tools";
  };
  "omarchy-shell" = {
    class = "patch";
    reason = "Resolve the live shell by PID on the caller’s Wayland display through nixarchy-shell-session, independent of stale or collected caller trees. Refuse ambiguous instances rather than sending IPC to an arbitrary shell.";
  };
  "omarchy-shell-config" = {
    class = "patch";
    reason = "refresh_shell_config drops the rescanPlugins fallback (#901). When a shell still rebuilding its bar from the previous save missed the 2 s reloadConfig IPC timeout, upstream fell back to reloading every plugin; the shell applies the write through its own file watch anyway.";
  };
  "omarchy-snapshot" = {
    class = "replace";
    reason = "Upstream drives snapper through limine, which is neither the bootloader here nor packaged, and `@` holds almost no system anyway. Manual create snapshots /home; restore points to its files. A separate root snapshot at boot covers /var/lib, which this command can list but neither creates nor restores.";
  };
  "omarchy-sudo-passwordless" = {
    class = "replace";
    reason = "Upstream writes /etc/sudoers.d/99-omarchy-nopasswd-$USER, a directory /etc/sudoers does not include here, then reports success regardless. Names security.sudo.extraRules and exits non-zero.";
  };
  "omarchy-region-set" = {
    class = "patch";
    reason = "Refuses the Arch edition switch before it writes mirror and provisioning state, edits user seeds, or invokes the upstream update (#1985).";
  };
  "omarchy-cmd-browser-prewarm-stop" = {
    class = "patch";
    reason = "Reports that browser prewarming is disabled without stopping any browser processes (#2132).";
  };
  "omarchy-system" = {
    class = "patch";
    reason = "Schedules the power action before closing windows, so a polkit refusal leaves the session intact and a timed-out dialog is reported (#1659). Current quattro also skips stopping the inactive browser prewarm service (#1985).";
  };
  "omarchy-system-lock" = {
    class = "patch";
    reason = "Ends a running screensaver by its store path, not /usr/lib, which never matched: it survived the lock and covered the lock screen (#2234).";
  };
  "omarchy-system-factory-reset" = {
    class = "replace";
    reason = "Upstream clones the Quattro ISO's @factory snapshot and then re-keys LUKS. This uses the nixarchy installer's @factory/@factory-home baseline, restores /home and /var/lib only, and stops if it is absent.";
  };
  "omarchy-system-factory-reset-finish" = {
    class = "vendor";
    reason = "Vendored unchanged. Runs as root from a sysinit unit and clears machine identity: userdel, the /etc/ssh host keys, NetworkManager connections, the sddm autologin drop-in and /etc/machine-id. Most of those paths are generated on NixOS, and the unit it removes itself from does not exist here.";
    allow = "account-tools etc-write";
  };
  "omarchy-system-reboot-tiny" = {
    class = "patch";
    upstreamFile = "bin/omarchy-system-reboot-tiny";
    reason = "Refuses Tiny before touching reboot markers, audio and Bluetooth services or login settings.";
  };
  "omarchy-system-tiny" = {
    class = "patch";
    upstreamFile = "bin/omarchy-system-tiny";
    reason = "Refuses all Tiny operations before marker, service or login changes. Removing the UWSM take hook keeps the Tiny terminal and theme paths inactive during normal login.";
  };
  "omarchy-agents-core" = {
    class = "built";
    reason = "Upstream's Go program behind the agent usage and account commands, built by pkgs/omarchy/agents-core.nix with its tests. Edited there: sqlite3 and zstd are store paths, the Codex lookup skips this port's dispatch wrappers and never asks mise (agents-core-codex.patch), and the xdg-open stand-in is a script (#2281).";
    upstreamFile = "cmd/omarchy-agents/go.mod";
  };
  "omarchy-computer-core" = {
    class = "built";
    reason = "Upstream's Go program behind the agent's desktop, browser and email tools, built by pkgs/omarchy/computer-core.nix with its tests. Edited there: the AT-SPI helpers and the time zone table are store paths, and an unset XDG_DATA_DIRS falls back to the system profile (#2281).";
    upstreamFile = "cmd/omarchy-computer/go.mod";
    pacman = "A false match in the compiled program: yay is a word on its list of buttons that publish, and a language code. It starts no package manager.";
    pacmanFile = "cmd/omarchy-computer/go.mod";
  };
  "omarchy-boot-mkinitcpio-hooks" = {
    class = "patch";
    reason = "Refuses to edit mkinitcpio's hooks; NixOS builds its initrd from the flake (#2281).";
    upstreamFile = "bin/omarchy-boot-mkinitcpio-hooks";
    allow = "initrd-boot"; # its name, in the refusal
  };
  "omarchy-boot-repair-hooks" = {
    class = "patch";
    reason = "Refuses to repair mkinitcpio's hooks; NixOS builds its initrd from the flake (#2281).";
    upstreamFile = "bin/omarchy-boot-repair-hooks";
  };
  "omarchy-boot-cmdline" = {
    class = "patch";
    edge = "only";
    reason = "Refuses, naming boot.kernelParams. It reads a refused omarchy-boot-backend as Limine, so it would write /etc/limine-entry-tool.d for a bootloader that is not there (#2281).";
    upstreamFile = "bin/omarchy-boot-cmdline";
  };
  "omarchy-hw-msm-psr-sync" = {
    class = "patch";
    reason = "Refuses, naming boot.kernelParams. Upstream writes a kernel parameter for Snapdragon laptops and rebuilds Arch boot images (#2281).";
    upstreamFile = "bin/omarchy-hw-msm-psr-sync";
  };
  "omarchy-update-repo-priority" = {
    class = "patch";
    reason = "Refuses: upstream reorders /etc/pacman.conf as root, and NixOS has none. omarchy-update, its one caller, is replaced (#2281).";
    upstreamFile = "bin/omarchy-update-repo-priority";
    pacman = "Only the refusal's own message names pacman.conf.";
    pacmanFile = "bin/omarchy-update-repo-priority";
  };
  "omarchy-install-ai-service" = {
    class = "patch";
    reason = "Refuses, naming #2467: upstream writes a user unit with a mise and /usr/bin PATH and turns on lingering with sudo. Its menu rows are removed.";
    upstreamFile = "bin/omarchy-install-ai-service";
  };
  "omarchy-remove-ai-service" = {
    class = "patch";
    reason = "Refuses, naming #2467: the service it removes cannot be installed here. Its menu rows are removed.";
    upstreamFile = "bin/omarchy-remove-ai-service";
  };
  "omarchy-update-analyze-logs" = {
    class = "vendor";
    reason = "Vendored unchanged.";
    pacman = "Only looks for a failed-hook line in Omarchy's own update log, which nothing writes here.";
    upstreamContains = "pacman install hook failed";
  };
  "omarchy-theme-core" = {
    class = "built";
    reason = "Upstream's Go theme program, built by pkgs/omarchy/theme-core.nix with its tests. Edited there: the shell limit follows OMARCHY_SHELL_IPC_TIMEOUT (#2303), the Zed setter is called, and an icon theme the person chose stays (#1760). Its /usr and /var/lib paths belong to the splash and login commands, which are replaced here.";
    upstreamFile = "cmd/omarchy-theme/go.mod";
  };
  "omarchy-theme-set" = {
    class = "patch";
    reason = "From quattro f327c2d on it wraps omarchy-theme-core, and gets our 10 s shell limit and the themes path as defaults (#2432). Before that, four edits: `cp -r` from $OMARCHY_THEMES_PATH and from the packaged stills preserves the store's read-only modes, so the next switch cannot clean up; OMARCHY_PACKAGED_THEMES_PATH defaults to the omarchy-themes-backgrounds package instead of Arch's /usr/share/omarchy/themes; omarchy-theme-set-zed is appended, which upstream has no equivalent of; and the #1153 video-backgrounds backport (omacom/omarchy #6792, #12429) adds is_video_path and the staged-background lookups it needs, carried as a patch and deleted by the quattro bump with the rest of it.";
  };
  "omarchy-install-service-google" = {
    class = "patch";
    reason = "Finds Gmail's launcher in the data folder omarchy-webapp-install writes to, which follows XDG_DATA_HOME here (#2432).";
    upstreamFile = "bin/omarchy-install-service-google";
  };
  "omarchy-remove-service-google" = {
    class = "patch";
    reason = "Looks for the launchers in the data folder omarchy-webapp-install writes to, which follows XDG_DATA_HOME here (#2432).";
    upstreamFile = "bin/omarchy-remove-service-google";
  };
  "omarchy-remove-service-microsoft" = {
    class = "patch";
    reason = "Looks for Microsoft web apps in the effective and legacy data homes before delegating removal (#2113).";
  };
  "omarchy-webapp-install" = {
    class = "patch";
    reason = "Writes launchers and icons to the same XDG data home used by the launcher index and removal (#2113).";
  };
  "omarchy-webapp-remove" = {
    class = "patch";
    reason = "Removes user-created launchers or hides a bundled desktop ID in this user's XDG data home (#2113).";
  };
  "omarchy-webapp-remove-all" = {
    class = "patch";
    reason = "Hides bundled launchers per user and preserves local-only behavior for an explicit directory (#2113).";
  };
  "omarchy-theme-set-gnome" = {
    class = "patch";
    reason = "Keeps a user-chosen GTK icon theme while moving Yaru to Adwaita (#1760).";
    adopted = "f327c2d"; # a wrapper there; the same rule is in pkgs/omarchy/theme-core.nix
  };
  "omarchy-theme-set-herdr-machines" = {
    class = "vendor";
    reason = "Vendored unchanged. Runs `bash -l -s` on each herdr machine from the far end's PATH, so no fixed path is involved and the far end may be any OS (#1616).";
    allow = "remote-exec";
  };
  "omarchy-theme-set-browser-policy" = {
    class = "patch";
    reason = "New in 4.0.2, it escalates with sudo or pkexec, pins PATH to FHS directories and installs color.json as root under an /etc/sudoers.d rule naming /usr/bin. The escalation goes; the write is the user's and skips non-writable policy roots when browserThemeUser is unset.";
  };
  "omarchy-theme-set-browser" = {
    class = "patch";
    reason = "Browser accent policy is opt-in through browserThemeUser. Skip root-owned policy directories created by other NixOS browser modules, and recognize canonical user-owned files so repeat theme switches do not rewrite them.";
  };
  "omarchy-theme-set-qt" = {
    class = "patch";
    reason = "Keeps a user-chosen Qt icon theme and leaves store-owned qtengine config alone (#1760).";
  };
  "omarchy-theme-set-vscode" = {
    class = "patch";
    reason = "Cursor was named as `/usr/bin/cursor`, which nixpkgs' code-cursor is not -- it ships bin/cursor. The guard is `command -v`, so an absolute path that does not exist skipped Cursor silently while VS Code, VSCodium and Insiders themed correctly. The Install menu offers Cursor, so this was user-visible with nothing printed. (#653)";
  };
  "omarchy-theme-set-zed" = {
    class = "new";
    reason = "Not in upstream, which ships theme setters for vscode, obsidian and others but none for Zed, pointing at the AUR's omazed instead -- which cannot work on v4. Reads the palette from colors.toml.";
  };
  "omarchy-toggle-crash-capture" = {
    class = "vendor";
    reason = "Vendored unchanged. Starts and stops omarchy-crash-watch.service, a user unit; session state, no configuration.";
    allow = "systemctl-user";
  };
  "omarchy-toggle-hybrid-gpu" = {
    edge = "absent";
    class = "vendor";
    reason = "Vendored unchanged on the tag pin. Quattro ships it as a one-line alias of omarchy-device-gpu-hybrid, which gets the row there. Writes /etc/supergfxd.conf, edits it with `sed -i`, drops a unit override under /etc/systemd/system and enables supergfxd. Nothing here packages supergfxd and /etc/systemd/system is generated, so the whole path is Arch-only.";
    allow = "etc-write systemctl-system";
  };
  "omarchy-update" = {
    class = "replace";
    reason = "Upstream's updater prunes pacman packages, takes a snapper snapshot and refreshes the keyring, demanding 10 GiB before it starts. This moves the flake inputs forward with `nh os switch --update`.";
  };
  "omarchy-update-memory" = {
    class = "patch";
    edge = "only";
    upstreamFile = "bin/omarchy-update-memory";
    reason = "Upstream retunes zram, reclaim, memory floors, Chromium's low-memory policy and the AMD GPU memory kernel argument for the installed RAM, writing /etc and the boot command line with sudo. On NixOS those are configuration (zramSwap.*, boot.kernel.sysctl, boot.kernelParams), so it refuses and names them (#2281).";
  };
  "omarchy-update-aur-pkgs" = {
    class = "vendor";
    reason = "Vendored unchanged. This row exists only to record why an Arch-only package path is carried and unreachable -- see `pacman` below.";
    pacman = "Update, channel, keyring and mirror plumbing. Unreachable here because pkgs/omarchy/nix-bin replaces the entry points the UI calls -- omarchy-update and omarchy-update-available.";
  };
  "omarchy-update-available" = {
    class = "replace";
    reason = "Upstream asks pacman and counts commits behind a git checkout of $OMARCHY_PATH, which here is a store path with no history. The replacement checks the installed flake lock against Nixarchy's release refs in one bounded Git call; the bar lights only for a proven newer release.";
  };
  "omarchy-update-keyring" = {
    class = "vendor";
    reason = "Vendored unchanged. This row exists only to record why an Arch-only package path is carried and unreachable -- see `pacman` below.";
    pacman = "Update, channel, keyring and mirror plumbing. Unreachable here because pkgs/omarchy/nix-bin replaces the entry points the UI calls -- omarchy-update and omarchy-update-available.";
  };
  "omarchy-update-mise" = {
    class = "replace";
    reason = "Upstream runs `mise up` when mise is on PATH. nixarchy ships no mise, so this refuses and names `mise up` for a user's own install (#1625).";
  };
  "omarchy-update-orphan-pkgs" = {
    class = "vendor";
    reason = "Vendored unchanged. This row exists only to record why an Arch-only package path is carried and unreachable -- see `pacman` below.";
    pacman = "Update, channel, keyring and mirror plumbing. Unreachable here because pkgs/omarchy/nix-bin replaces the entry points the UI calls -- omarchy-update and omarchy-update-available.";
  };
  "omarchy-update-pacman-guard" = {
    class = "vendor";
    reason = "Vendored unchanged. This row exists only to record why an Arch-only package path is carried and unreachable -- see `pacman` below.";
    pacman = "Update, channel, keyring and mirror plumbing. Unreachable here because pkgs/omarchy/nix-bin replaces the entry points the UI calls -- omarchy-update and omarchy-update-available. Its whole job is PRINTING advice about pacman, so the word is the output rather than a call.";
  };
  "omarchy-update-restart" = {
    class = "patch";
    reason = "It infers a kernel change from /usr/lib/modules/*/vmlinuz and `pacman -Qo`; the glob matches nothing, so it prompted a reboot every time. Compares /run/booted-system with /run/current-system.";
  };
  "omarchy-update-system-pkgs" = {
    class = "vendor";
    reason = "Vendored unchanged. This row exists only to record why an Arch-only package path is carried and unreachable -- see `pacman` below.";
    pacman = "Update, channel, keyring and mirror plumbing. Unreachable here because pkgs/omarchy/nix-bin replaces the entry points the UI calls -- omarchy-update and omarchy-update-available.";
  };
  "omarchy-update-system-pkgs-when-conflicted" = {
    class = "vendor";
    reason = "Vendored unchanged. This row exists only to record why an Arch-only package path is carried and unreachable -- see `pacman` below.";
    pacman = "Update, channel, keyring and mirror plumbing. Unreachable here because pkgs/omarchy/nix-bin replaces the entry points the UI calls -- omarchy-update and omarchy-update-available.";
  };
  "omarchy-upgrade-to-quattro" = {
    class = "vendor";
    reason = "Vendored unchanged. This row exists only to record why an Arch-only package path is carried and unreachable -- see `pacman` below.";
    pacman = "Update, channel, keyring and mirror plumbing. Unreachable here because pkgs/omarchy/nix-bin replaces the entry points the UI calls -- omarchy-update and omarchy-update-available.";
    allow = "etc-write initrd-boot modprobe systemctl-system systemctl-user ufw";
  };
  "omarchy-upload-log" = {
    class = "vendor";
    reason = "Vendored unchanged. This row exists only to record why an Arch-only package path is carried and unreachable -- see `pacman` below.";
    pacman = "Reads pacman state for display only; nothing is installed or removed.";
  };
  "omarchy-version" = {
    class = "patch";
    reason = "It reads the version from `pacman -Q omarchy` and treats an OMARCHY_PATH outside /usr/share as a git checkout, so it printed a bare `dev`. The build splices the real version in instead.";
    pacman = "Ours, in pkgs/omarchy/nix-bin. The pacman line is heredoc prose or upstream code left dead after an early exit -- neither of which comment-stripping can see.";
  };
  "omarchy-version-channel" = {
    class = "patch";
    reason = "It greps /etc/pacman.conf and the mirrorlist for Omarchy's mirrors to choose stable or edge; with no pacman both fell through to `unknown`. Prints `nixos-version` before the first grep.";
    pacman = "Ours, in pkgs/omarchy/nix-bin. The pacman line is heredoc prose or upstream code left dead after an early exit -- neither of which comment-stripping can see.";
  };
  "omarchy-version-pkgs" = {
    class = "vendor";
    reason = "Vendored unchanged. This row exists only to record why an Arch-only package path is carried and unreachable -- see `pacman` below.";
    pacman = "Reads pacman state for display only; nothing is installed or removed.";
  };
  "omarchy-voxtype-config" = {
    class = "replace";
    reason = "Upstream runs `voxtype configure` in a floating terminal. voxtype is opt-in here, so the bar's Dictation click produced `voxtype: command not found`; this says how to enable it instead.";
  };
  "omarchy-windows-vm" = {
    class = "vendor";
    reason = "Vendored unchanged, and the modprobe match is prose: the two `sudo modprobe kvm-*` lines are inside the help text printed when KVM is unavailable, which comment-stripping cannot see. modules/nixos.nix loads the KVM modules declaratively.";
    allow = "modprobe";
  };
  "nixarchy-shell-session" = {
    class = "new";
    reason = "Resolve the live Quickshell process on the selected Wayland display and publish its tree and PATH to Hyprland, D-Bus and the systemd user manager, and offer a shell restart when a switch activated a different tree.";
    allow = "systemctl-user";
  };
  "omarchy-launch-shell" = {
    class = "patch";
    reason = "Synchronize the desktop environment after each supervised shell launch, including automatic relaunches.";
  };
  "omarchy-system-sleep-facetimehd" = {
    class = "vendor";
    reason = "Vendored unchanged, and unreachable here: it is run by a sleep-unit drop-in that upstream's fix-facetimehd.sh installs from install/hardware, which this port never runs. Where hardware.facetimehd.enable is set, nixpkgs unloads and reloads the driver around sleep itself (powerManagement.powerDownCommands and resumeCommands), so the modprobe in this script is not carried by anything here (#1896).";
    allow = "modprobe";
  };
  "omarchy-system-login" = {
    class = "patch";
    reason = "NixOS owns the login user and autologin settings. Refuse the imperative writer for the Arch greetd configuration.";
  };
  "omarchy-system-login-recover" = {
    class = "patch";
    reason = "NixOS owns the display-manager unit and its recovery. Do not run Arch's seatless restart handler.";
  };
  "omarchy-theme-set-splash" = {
    class = "patch";
    reason = "Publish the current login palette through the Nixarchy greeter theme inbox. The upstream command writes login and boot splash colors through a privileged helper.";
  };
  "omarchy-theme-set-splash-colors" = {
    class = "patch";
    reason = "Refuse the Arch writer for the ESP and root-owned splash files. The Nixarchy publisher handles the login palette, and NixOS owns the boot splash.";
  };
  "omarchy-theme-set-splash-picture" = {
    class = "patch";
    reason = "Refuse the Arch writer that puts a theme's picture into the root-owned login and shutdown screens. NixOS owns both (#2432).";
    upstreamFile = "bin/omarchy-theme-set-splash-picture";
  };
  "omarchy-update-apple-graphics" = {
    class = "patch";
    reason = "NixOS manages the graphics stack. Refuse the Arch Mesa and Vulkan package swap before probing the hardware.";
  };
  "omarchy-update-legacy-mac-check" = {
    class = "patch";
    reason = "NixOS manages package sources in the flake. Refuse the legacy Mac repository advisory before querying pacman-conf.";
  };
  "omarchy-update-boot-splash" = {
    class = "patch";
    reason = "NixOS owns the initrd and its Plymouth theme. Refuse the Arch mkinitcpio and boot rebuild entry point.";
  };
  "omarchy-system-sleep-monitor" = {
    class = "patch";
    reason = "Use the packaged lock helper and re-execute the monitor itself instead of following an inherited tree across rebuilds.";
  };
  "omarchy-system-sleep-lock" = {
    class = "patch";
    pending_allow = "systemctl-user";
    reason = "Use the packaged IPC helper so a long-lived monitor can lock a shell from either generation. The disabled Tiny function body contains a read-only systemctl --user list-units query that older pins lack (#2132).";
  };
  "omarchy-dictation-superwhisper" = {
    class = "vendor";
    reason = "Vendored unchanged. Asks whether superwhisper.service, a user unit, is active before toggling it: session state, no configuration.";
    allow = "systemctl-user";
  };
  "omarchy-install-dictation-hex" = {
    class = "replace";
    reason = "Turns the app on in the app selection and rebuilds. The module declares hex.service, because `systemctl --user enable` would link a store path that a clean-up deletes (#2468).";
  };
  "omarchy-install-dictation-voxtype" = {
    class = "vendor";
    reason = "Vendored unchanged. Enables voxtype.service, a user unit the install writes under the user's own tree.";
    allow = "systemctl-user";
  };
  "omarchy-remove-dictation-hex" = {
    class = "replace";
    reason = "Turns the app off in the app selection and rebuilds, then stops hex.service; a failed rebuild changes nothing else (#2468).";
    allow = "systemctl-user";
  };
  "omarchy-remove-dictation-superwhisper" = {
    class = "replace";
    reason = "Disables the declarative app and, only after a successful rebuild, stops the shortcut bridge, strips Superwhisper's bindings.lua block and clears only its selected backend; a failed rebuild changes nothing else and says how to finish (#1613, #2179).";
    allow = "systemctl-user";
  };
  "omarchy-remove-dictation-voxtype" = {
    class = "vendor";
    reason = "Vendored unchanged. Disables voxtype.service, a user unit installed under the user's own tree.";
    allow = "systemctl-user";
  };
  "omarchy-remove-service-dropbox" = {
    class = "vendor";
    reason = "Vendored unchanged. This row exists only to record why an Arch-only package path is carried and unreachable -- see `pacman` below.";
    pacman = "`pacman -Qqtt libappindicator` only asks whether nothing else needs that library before dropping it. There is no pacman here, so the test is false and the extra drop never runs; Dropbox itself goes through omarchy-pkg-drop.";
  };
  "omarchy-remove-service-ssh-agent" = {
    upstreamFile = "bin/omarchy-remove-service-ssh-agent";
    class = "vendor";
    reason = "Vendored unchanged. Disables the gcr-ssh-agent socket for this user; the enable symlink lives in the user's own tree, as on Arch.";
    allow = "systemctl-user";
  };
  "omarchy-setup-security-ssh-agent" = {
    upstreamFile = "bin/omarchy-setup-security-ssh-agent";
    class = "vendor";
    reason = "Vendored unchanged. Enables the gcr-ssh-agent socket for this user; the enable symlink lives in the user's own tree, as on Arch.";
    allow = "systemctl-user";
  };
  "omarchy-system-lid-inhibit" = {
    class = "vendor";
    reason = "Vendored unchanged. Starts and stops its own transient user unit to hold a lid-switch inhibitor: session state, no configuration.";
    allow = "systemctl-user";
  };
  "omarchy-lifecycle-dispatch" = {
    class = "patch";
    reason = "Patched (#1278 edge): first-run reaches it at every login, so its clean PATH and env -i are pointed at /run/current-system/sw. The /usr left is the aarch64-apple implementation path, which x86_64 never selects.";
    pacman = "Reads a platform package's pacman record, but only aarch64-apple registers any operation: on x86_64 every operation, including first-run's setup-user, is a no-op before that read.";
  };
  "omarchy-provision-hardware" = {
    class = "vendor";
    reason = "Vendored unchanged. Finishes hardware setup an Omarchy image build deferred; reached only from omarchy-apply-hardware, which only the ISO's provisioning service and omarchy-apply-system call. nixarchy runs neither.";
    pacman = "The image build's keyring and package steps, on the same unreachable path.";
    allow = "initrd-boot modprobe";
  };
  "omarchy-update-pacman" = {
    class = "vendor";
    reason = "Vendored unchanged. This row exists only to record why an Arch-only package path is carried and unreachable -- see `pacman` below.";
    pacman = "Called only by omarchy-update-system-pkgs, -refresh-pacman, -reinstall-pkgs and -channel-set. pkgs/omarchy/nix-bin replaces the update entry points and modules/apps.nix overrides the Channel rows, so none reaches it.";
  };
  "omarchy-kernel" = {
    class = "vendor";
    reason = "Vendored unchanged (#1423, quattro be54892). Switches the kernel Limine boots by default, through /etc/default/limine and an initramfs rebuild: Arch-only. Its one caller, the Update > Kernel menu row, shows only when `omarchy-kernel list` prints more than one kernel, and that list reads /usr/lib/modules/*/pkgbase, which NixOS does not have -- so the row never appears and nothing reaches `set`.";
    allow = "initrd-boot";
  };
  "omarchy-device-gpu-hybrid" = {
    class = "vendor";
    reason = "Vendored unchanged (quattro; the old omarchy-toggle-hybrid-gpu moved here). Writes /etc/supergfxd.conf, edits it with `sed -i`, drops a unit override under /etc/systemd/system and enables supergfxd. Since quattro c6945de it also stages through /usr/bin/mktemp, install and mv and writes a sleep hook to /usr/lib/systemd/system-sleep. Nothing here packages supergfxd and /etc/systemd/system is generated, so the whole path is Arch-only; both menu rows that run it are dimmed (modules/apps.nix).";
    allow = "etc-write systemctl-system";
  };
  "omarchy-device-keyboard-toprow" = {
    class = "patch";
    edge = "only";
    reason = "Setting a mode refuses, naming boot.extraModprobeConfig; reading it is upstream's. Upstream writes /etc/modprobe.d and marks a boot rebuild as owed before it calls omarchy-boot-rebuild, which already refused, so a run changed the machine and then failed (#2281).";
    allow = "modprobe"; # the refusal names /etc/modprobe.d
  };
  "omarchy-remove-ai-ollama" = {
    class = "vendor";
    reason = "Vendored unchanged. Reached only by upstream's remove.ai.ollama row, which modules/apps.nix hides: Ollama here is services.ollama under programs.nixarchy.localAi, and disabling its unit by hand would only last until the next switch.";
    allow = "systemctl-system";
  };
  "omarchy-font-cjk" = {
    class = "patch";
    reason = "Patched (#1278 edge): runs its stdlib-only Python helper with nixpkgs' python3, not /usr/bin/python3.";
  };
  "omarchy-hw-platform" = {
    class = "patch";
    reason = "Patched (#1278 edge): re-execs itself under /run/current-system/sw's env and bash with that PATH; /bin/bash and /usr/bin hold nothing here.";
  };
  "omarchy-input-method" = {
    class = "patch";
    reason = "Patched (#1278 edge): runs its stdlib-only Python helper with nixpkgs' python3, not /usr/bin/python3.";
  };
  "omarchy-locale-generate" = {
    class = "patch";
    reason = "Upstream uncomments /etc/locale.gen and runs locale-gen as root. NixOS builds locales with the system (i18n.extraLocales), so this refuses and names nixarchy-language-select (#1289).";
  };
  "omarchy-region" = {
    class = "patch";
    adopted = "efcf615";
    reason = "Setup > Region > Formats, new in quattro. Sources omarchy-locale-session by its $OMARCHY_PATH path rather than from PATH, as omarchy-language does here (#1847). Quattro efcf615 moved the formats to omarchy-region-formats, and this now only reports the install region.";
  };
  "omarchy-region-formats" = {
    class = "patch";
    reason = "omarchy-region's formats half, moved here in quattro efcf615. Sources omarchy-locale-session by its $OMARCHY_PATH path rather than from PATH, as omarchy-language does here (#1847, #1896).";
  };
  "omarchy-locale-session" = {
    class = "patch";
    reason = "Quattro 2eb7eb3 moved omarchy-language's locale generation here, for it and omarchy-region to source. The same #1289 patch follows it: a locale the system has not built is recorded with nixarchy-language-select for the next rebuild, never generated as root at runtime.";
  };
  "omarchy-agent-skills-link" = {
    class = "patch";
    reason = "Links Omarchy's skills into each harness's directory. ~/.codex/skills is left out, as omarchy-provision-user's list was (#1847): Codex also reads ~/.agents/skills and does not merge same-named skills, so it showed every skill twice.";
  };
  "omarchy-language" = {
    class = "patch";
    reason = "Patched (#1278 edge): its Python helper runs with nixpkgs' python3. A locale the system has not built is recorded with nixarchy-language-select for the next rebuild, and the switch stops before LANG changes, instead of running locale-gen as root (#1289).";
  };
  "omarchy-setup-input" = {
    class = "patch";
    reason = "Patched (#1278 edge): runs its stdlib-only Python helper with nixpkgs' python3, not /usr/bin/python3.";
  };
  "omarchy-setup-keyboard" = {
    class = "patch";
    reason = "Patched (#1278 edge): runs its stdlib-only Python helper with nixpkgs' python3, not /usr/bin/python3.";
  };
  "omarchy-theme-set-fcitx5" = {
    class = "patch";
    reason = "Patched (#1278 edge): the packaged fcitx5 theme default points at /run/current-system/sw/share.";
  };
  "omarchy-agent-account-dispatch" = {
    class = "patch";
    reason = "Quattro's account dispatcher is patched by the no-mise carry to route typed agents through the generated Nix dispatch directory instead of mise.";
  };
  "omarchy-install-progress" = {
    class = "patch";
    upstreamFile = "bin/omarchy-install-progress";
    reason = "Upstream runs the install unseen and reads pacman's output into a notification. Here an install names the option to enable, so the command runs in a terminal the person can read (checks.install-progress, #2281).";
  };
  "omarchy-apply-app-setup" = {
    class = "patch";
    upstreamFile = "bin/omarchy-apply-app-setup";
    reason = "Upstream does an app's root setup through a passwordless polkit helper that writes /etc and /usr. It now names the NixOS option, and still starts the Docker databases (checks.install-progress, #2281).";
  };
  "omarchy-sudo-prompt" = {
    class = "patch";
    upstreamFile = "bin/omarchy-sudo-prompt";
    reason = "Uses sudo in a terminal even under Wayland: pkexec resets PATH to directories NixOS does not have. A /usr/bin command that is not there comes from the system profile (#2281).";
  };
  "omarchy-branding-screensaver" = {
    class = "patch";
    upstreamFile = "bin/omarchy-screensaver-run";
    reason = "Names the packaged omarchy-screensaver instead of /usr/lib (#2281).";
  };
  "omarchy-screensaver-run" = {
    class = "patch";
    upstreamFile = "bin/omarchy-screensaver-run";
    reason = "Compiles shader screensavers with qsb from qt6.qtshadertools instead of /usr/lib/qt6/bin (#2281).";
  };
  "omarchy-cursors" = {
    class = "patch";
    upstreamFile = "bin/omarchy-cursors";
    reason = "Runs on a Python with cairo and librsvg, and looks for cursor themes in the system and user profiles instead of /usr/share/icons (#2281).";
  };
  "omarchy-security-tpm" = {
    class = "patch";
    upstreamFile = "shell/plugins/panels/disklock/Panel.qml";
    reason = "Disk Lock always opens the terminal, where omarchy-luks-tpm2 points to the NixOS initrd configuration. Upstream's panel asks for the password, then fails as root on an Arch PATH (#2281).";
  };
  "omarchy-install-browser" = {
    class = "patch";
    upstreamContains = "pacman -Si";
    reason = "Upstream asks pacman whether its repository has the browser, else takes the AUR route. Here every browser goes to omarchy-pkg-add-curated, which names what to enable (#2281).";
  };
  "omarchy-studio-launch" = {
    class = "patch";
    upstreamFile = "bin/omarchy-studio-launch";
    reason = "Starts its local server with the packaged Node.js; upstream expects one on PATH, which no NixOS machine is sure to have (#2281).";
  };
  "omarchy-games-vibes-launch" = {
    class = "patch";
    upstreamContains = "setsid node ";
    reason = "Starts its local server with the packaged Node.js; upstream expects one on PATH, which no NixOS machine is sure to have (#2281).";
  };
  "omarchy-pkg-add-curated" = {
    class = "patch";
    reason = "Quattro's passwordless polkit helper invokes Arch pacman and bypasses the Nix package guard. It now delegates to omarchy-pkg-add, which points at declarative packages and stops a caller when one is absent.";
  };
  "omarchy-boot-rebuild" = {
    class = "patch";
    reason = "Refuses Arch mkinitcpio and Limine/systemd-boot image writes; NixOS builds its boot images from the flake.";
  };
  "omarchy-boot-switch" = {
    class = "patch";
    reason = "Refuses Arch's Limine-to-systemd-boot conversion; NixOS owns its bootloader through the flake.";
  };
  "omarchy-boot-sync" = {
    class = "patch";
    reason = "Refuses Arch boot-store and ESP writes; NixOS builds boot entries declaratively.";
  };
  "omarchy-boot-sync-initcpio" = {
    class = "patch";
    reason = "Refuses Arch initcpio hook updates; NixOS builds its initrd from the flake.";
  };
  "omarchy-boot-partitions" = {
    class = "patch";
    reason = "Refuses to select an ESP or XBOOTLDR partition for Arch boot operations.";
  };
  "omarchy-boot-backend" = {
    class = "patch";
    reason = "Refuses Arch bootloader detection, which reads an Arch snapper marker; NixOS's bootloader is configured in the flake.";
  };
  "omarchy-setup-security-secure-boot" = {
    upstreamFile = "bin/omarchy-setup-security-secure-boot";
    edge = "only";
    class = "patch";
    reason = "Refuses the Arch Secure Boot wizard before privileged EFI or key changes. NixOS boot configuration is declarative (#2132).";
  };
  "omarchy-setup-security-secure-boot-resume" = {
    class = "patch";
    reason = "Refuses the Arch Secure Boot continuation before queuing actions or opening the wizard (#2132).";
  };
  "omarchy-camera-guard" = {
    class = "vendor";
    allow = "systemctl-user";
    pacman = "The --needed version probe reads Arch's libcamera version with pacman; the user guard unit is not installed by Nixarchy.";
    reason = "Restarts Omarchy's user camera relay on libcamera failures. Nixarchy does not install the relay or guard user units, so there is no service to restart.";
  };
  "omarchy-camera-tuning" = {
    class = "vendor";
    allow = "systemctl-user";
    reason = "Writes per-user camera relay tuning and creates, enables and restarts its user units when run. Nixarchy installs neither the units nor the hardware tuning files by default, and declines migration 1796092766, which would turn it on (#2155).";
  };
  "omarchy-rollcall" = {
    class = "patch";
    allow = "rfkill";
    reason = "Reports failed NixOS systemd units from store fragments, instead of looking only under Arch's /usr/lib/systemd/system; rfkill only reads radio state.";
  };
  "omarchy-theme-bg-boot-intro" = {
    class = "patch";
    reason = "Reads the stock themes' stills from the omarchy-themes-backgrounds package instead of Arch's /usr/share/omarchy/themes fallback.";
  };
  "omarchy-update-qualcomm-device-trees" = {
    class = "vendor";
    allow = "initrd-boot";
    reason = "Refreshes Snapdragon device trees in Arch's /etc/kernel/uki.conf before rebuilding a UKI. Nixarchy targets no such host and NixOS owns its kernel and boot image declaratively.";
  };
}
