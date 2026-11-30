#!/usr/bin/env bash
# What to change before adding nixarchy to a machine you already run.
#
# Reads the running system and prints the configuration it would need. Changes
# nothing: every conflict nixarchy can cause is an evaluation failure, so the
# cost of finding out the hard way is a failed rebuild rather than a broken
# machine -- but a failed rebuild with five errors in it is a bad first
# impression, and they are all knowable in advance.
#
# Deliberately inspects the live system rather than evaluating a flake: this
# has to be useful *before* nixarchy is an input, and `nix run` on a flake that
# is not yet imported anywhere is the only entry point a new user has.
set -uo pipefail

sw=/run/current-system/sw
sessions=$sw/share/wayland-sessions
config_home=${XDG_CONFIG_HOME:-$HOME/.config}

bold=$(printf '\033[1m')
dim=$(printf '\033[2m')
warn=$(printf '\033[33m')
ok=$(printf '\033[32m')
off=$(printf '\033[0m')

say() { printf '%s\n' "$*"; }
finding() { printf '  %s%s%s %s\n' "$2" "$1" "$off" "$3"; }

# Every line that has to go into their configuration, collected as we go and
# printed together at the end -- a snippet to paste beats a list of prose
# instructions to translate.
declare -a snippet=()
declare -a notes=()

# ---- a binary that cannot find its libraries -----------------------------
# "libGL.so.1: cannot open shared object file" is the most confusing error a
# NixOS newcomer meets: a prebuilt binary -- a pip wheel, an npm native
# module, a downloaded tool -- looking for an ordinary Linux library that
# programs.nix-ld.libraries does not carry. The error names a file every
# other distro has, and nothing on the machine says why it is missing here.
#
# ldd rather than reading DT_NEEDED by hand, because ldd resolves
# transitively -- the missing library is often a dependency of a dependency.
# NIX_LD_LIBRARY_PATH goes first on LD_LIBRARY_PATH so ldd answers the
# question the runtime will: nix-ld's loader prepends exactly that variable.

# The nixpkgs attribute for the sonames people actually hit. Deliberately
# short: a wrong mapping is worse than "go look it up", so only entries that
# are stable across nixpkgs go in.
lib_pkg() {
  case "$1" in
    libGL.so* | libEGL.so* | libOpenGL.so* | libGLX.so*) echo "libGL" ;;
    libstdc++.so* | libgcc_s.so*) echo "stdenv.cc.cc.lib" ;;
    libz.so*) echo "zlib" ;;
    libssl.so* | libcrypto.so*) echo "openssl" ;;
    libX11.so*) echo "xorg.libX11" ;;
    libasound.so*) echo "alsa-lib" ;;
    libpulse.so*) echo "libpulseaudio" ;;
    *) echo "" ;;
  esac
}

# LINK_BAD tells the scan loop below whether this file produced a warning;
# a function under errexit cannot use its return status for that without
# every call site growing an `|| true` that also swallows real failures.
LINK_BAD=0
link_check() { # <file> <verbose>  verbose=1 also reports health and non-answers
  local f=$1 verbose=${2:-} name interp ldd_out missing
  LINK_BAD=0
  name=${f##*/}

  if [ ! -r "$f" ]; then
    if [ -n "$verbose" ]; then finding "$name is not readable" "$warn" "$f"; fi
    return 0
  fi
  case "$(head -c4 "$f" 2>/dev/null | od -An -tx1 | tr -d ' \n')" in
    7f454c46) ;;
    *)
      if [ -n "$verbose" ]; then
        finding "$name is not an ELF binary" "$ok" "a script, probably -- nothing for this check to say"
      fi
      return 0
      ;;
  esac

  interp=$(patchelf --print-interpreter "$f" 2>/dev/null) || interp=""
  if [ -z "$interp" ]; then
    # No PT_INTERP: statically linked, needs no loader and no libraries.
    if [ -n "$verbose" ]; then finding "$name is statically linked" "$ok" "needs no libraries"; fi
    return 0
  fi

  if [ ! -e "$interp" ]; then
    LINK_BAD=1
    finding "$name asks for $interp, which does not exist" "$warn" ""
    say "     A prebuilt Linux binary starts through that loader, and NixOS has"
    say "     one there only when nix-ld provides it:"
    say "       programs.nix-ld.enable = true;"
    say "     nixarchy defaults this ON, so if it is missing, your own"
    say "     configuration turned it off."
    return 0
  fi

  ldd_out=$(LD_LIBRARY_PATH="${NIX_LD_LIBRARY_PATH:-}${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
    ldd "$f" 2>&1) || true
  missing=$(awk '/=> not found/ { print $1 }' <<<"$ldd_out" | sort -u) || missing=""

  if [ -z "$missing" ]; then
    if grep -q "not a dynamic executable" <<<"$ldd_out"; then
      # An interpreter is set but ldd cannot read the file -- another
      # architecture, usually. "Cannot answer" is the answer; reporting fine
      # here would be a green light, not a check.
      LINK_BAD=1
      finding "$name could not be checked" "$warn" "ldd cannot read it -- built for another architecture?"
      return 0
    fi
    if [ -n "$verbose" ]; then finding "$name finds all its libraries" "$ok" ""; fi
    return 0
  fi

  LINK_BAD=1
  finding "$name cannot load: $(tr '\n' ' ' <<<"$missing")" "$warn" ""
  say "     It resolves libraries through nix-ld, and these are not in"
  say "     programs.nix-ld.libraries. In your configuration:"
  local mapped="" unknown="" so p
  while IFS= read -r so; do
    [ -n "$so" ] || continue
    p=$(lib_pkg "$so")
    if [ -n "$p" ]; then
      case " $mapped " in *" $p "*) ;; *) mapped="$mapped $p" ;; esac
    else
      unknown="$unknown $so"
    fi
  done <<<"$missing"
  if [ -n "$mapped" ]; then
    say "       programs.nix-ld.libraries = with pkgs; [$mapped ];"
  fi
  if [ -n "$unknown" ]; then
    say "     For$unknown: find the package that carries it --"
    say "       nix-locate lib/<name>            # from nix-index"
    say "     or search the file name at search.nixos.org, and add that package"
    say "     to the same list."
  fi
  say "     Then rebuild and ${bold}log out and back in${off}: NIX_LD_LIBRARY_PATH is set"
  say "     at login, so a running session keeps the old list."
  return 0
}

# `nixarchy-doctor <file-or-command>...` answers only this question, for
# exactly the files named -- the one mode that can reach into a venv or a
# node_modules, which the report's default scope below cannot.
if [ $# -gt 0 ]; then
  say ""
  say "${bold}Can these binaries find their libraries?${off}"
  for f in "$@"; do
    if [ ! -e "$f" ]; then
      resolved=$(command -v "$f" 2>/dev/null) || resolved=""
      if [ -n "$resolved" ]; then
        f=$resolved
      else
        finding "$f does not exist" "$warn" "not a path, and not on PATH"
        continue
      fi
    fi
    link_check "$f" 1
  done
  say ""
  exit 0
fi

say ""
say "${bold}nixarchy: what this machine needs${off}"
say "${dim}Reading the running system. Nothing is modified.${off}"
say ""

# ---- Hyprland ------------------------------------------------------------
# programs.hyprland.package is the one option nixarchy sets outright rather
# than with mkDefault: nixpkgs defines it at mkDefault priority, so matching
# that ties instead of yielding. Anyone who already sets it therefore collides.
say "${bold}Compositor${off}"
if [ -e "$sessions/hyprland.desktop" ]; then
  # No `... | grep | head` here. writeShellApplication runs this under
  # `set -euo pipefail`, and `head -1` exiting first sends SIGPIPE up the
  # pipeline, which pipefail turns into a failure and errexit turns into a
  # dead script -- this one stopped after printing "Compositor". It survived
  # by luck on a workstation where grep finished before head closed the pipe.
  hypr_bin=$(sed -n 's/^Exec=//p' "$sessions/hyprland.desktop" | awk '{print $1}')
  # Read from the store path rather than by running the binary: Hyprland
  # --version wants more of a session than this has, and answered "unknown
  # version" on a machine whose Hyprland was plainly installed. The path
  # carries it: /nix/store/...-hyprland-0.56.0+date=...
  hypr_ver=$(
    awk 'match($0, /hyprland-[0-9]+\.[0-9]+\.[0-9]+/) {
           print substr($0, RSTART + 9, RLENGTH - 9); exit
         }' <<<"$hypr_bin"
  )
  finding "Hyprland already configured" "$warn" "(${hypr_ver:-unknown version})"
  say "     nixarchy pins its own Hyprland and does not defer, so this collides."
  snippet+=(
    "  # You already set programs.hyprland.package; nixarchy sets it too, and"
    "  # neither defers. Keep yours -- anything from 0.55 satisfies nixarchy."
    "  programs.hyprland.package = lib.mkForce pkgs.hyprland;"
    "  programs.hyprland.portalPackage = lib.mkForce pkgs.xdg-desktop-portal-hyprland;"
  )
  case "$hypr_ver" in
    "" ) notes+=("Could not read your Hyprland version; nixarchy needs >= 0.55.") ;;
    0.5[0-4]* | 0.[0-4]* )
      notes+=("Your Hyprland ${hypr_ver} is older than the 0.55 Lua API Omarchy is written against. Nixarchy will refuse to evaluate until you move up, or drop the mkForce and take its pin.") ;;
  esac
else
  finding "No Hyprland yet" "$ok" "nixarchy brings its own"
fi
say ""

# ---- the greeter ---------------------------------------------------------
say "${bold}Display manager${off}"
# NixOS puts sddm, gdm, lightdm and ly behind one display-manager.service and
# names the actual greeter only in its ExecStart -- so asking for sddm.service
# told a machine running SDDM that it had no display manager at all. greetd
# does get a unit of its own.
found_dm=""
# is-active as well as is-enabled: a NixOS display-manager.service can report
# "static", which is not an enabled state, and asking only is-enabled reported
# "No display manager" on a machine that was greeting through SDDM right then.
dm_on() { systemctl is-enabled "$1" >/dev/null 2>&1 || systemctl is-active "$1" >/dev/null 2>&1; }

# Set at build time; a variable, so shellcheck does not read a constant comparison.
default_backend="@displaymanagerbackend@"
if dm_on greetd.service; then
  found_dm=greetd
elif dm_on display-manager.service; then
  # The whole unit, not just ExecStart: NixOS wraps the greeter, so the name
  # can be in an Environment= or a script path rather than the exec line, and
  # matching only ExecStart left this reporting "a display manager" on a
  # machine plainly running SDDM.
  exec_line=$(systemctl cat display-manager.service 2>/dev/null || true)
  for dm in sddm gdm lightdm ly; do
    case "$exec_line" in
      *"$dm"*)
        found_dm=$dm
        break
        ;;
    esac
  done
  [ -n "$found_dm" ] || found_dm="a display manager"
fi
if [ "$found_dm" = greetd ] && [ -e /etc/pam.d/nixarchy-greetd ]; then
  finding "greetd is greeting" "$ok" "managed by nixarchy"
elif [ "$found_dm" = sddm ]; then
  finding "SDDM is greeting" "$ok" "nixarchy can manage it"
  if [ "$default_backend" = greetd ]; then
    snippet+=('  programs.nixarchy.displayManagerBackend = "sddm";')
  fi
elif [ -n "$found_dm" ]; then
  finding "$found_dm is greeting" "$warn" ""
  say "     Two display managers is not a working configuration."
  snippet+=(
    "  # $found_dm already greets. Keep it as your display manager."
    "  # Your greeter picks up the \"Omarchy\" session from wayland-sessions."
    "  programs.nixarchy.displayManager = false;"
  )
elif [ "$default_backend" = greetd ]; then
  finding "No display manager" "$ok" "nixarchy enables greetd"
  say "     Set programs.nixarchy.user to your normal local desktop account."
else
  finding "No display manager" "$ok" "nixarchy enables SDDM"
fi
say ""

# ---- the Hyprland config -------------------------------------------------
# The seed never overwrites a file the user owns, so an existing hyprland.lua
# is kept and Omarchy's is not installed. The session entry is what makes that
# survivable, and it is on by default -- this is here to say so, because the
# failure it prevents is silent.
say "${bold}Hyprland config${off}"
if [ -e "$config_home/hypr/hyprland.lua" ]; then
  if [ -L "$config_home/hypr/hyprland.lua" ]; then
    finding "$config_home/hypr/hyprland.lua is managed" "$warn" "(a symlink -- home-manager, probably)"
  else
    finding "$config_home/hypr/hyprland.lua exists" "$warn" "(your own file)"
  fi
  say "     nixarchy will not overwrite it, so Omarchy's own config is not"
  say "     installed. Log in through the ${bold}Omarchy${off} session instead: it runs"
  say "     Hyprland against Omarchy's config with --config and needs no file"
  say "     of yours. It is registered by default."
  notes+=("Both sessions share ~/.config/hypr/{monitors,input,bindings,looknfeel,autostart}.lua. Omarchy's bootstrap builds Hyprland's Lua module path from \$HOME/.config and nothing else, so only the entry point differs. Editing those changes both.")
else
  finding "No Hyprland config" "$ok" "Omarchy's is installed as-is"
fi
say ""

# ---- the boot splash -----------------------------------------------------
# nixarchy sets boot.plymouth.theme to its own, with mkDefault. Anyone who
# already chose one keeps it and needs no mkForce -- but they will not get
# nixarchy's splash either, and finding that out at the next boot rather than
# here is the sort of surprise this script exists to prevent.
#
# "nixarchy's", not "Omarchy's": the theme DIRECTORY is still called omarchy,
# because boot.plymouth.theme names the directory and renaming it means moving
# themePackages with it -- but every image it draws is drawn by
# pkgs/omarchy/nixarchy-logo.py and nixarchy-plymouth-chrome.py, and
# Name= in omarchy.plymouth is nixarchy. See #46.
say "${bold}Boot splash${off}"
plymouth_theme=$( (grep -h '^Theme=' /etc/plymouth/plymouthd.conf 2>/dev/null |
  head -1 | cut -d= -f2) || true)
if [ -n "$plymouth_theme" ]; then
  finding "Plymouth is showing '$plymouth_theme'" "$warn" ""
  say "     nixarchy defaults boot.plymouth.theme to its own splash, so yours"
  say "     wins and nothing collides. To take nixarchy's instead:"
  say "       programs.nixarchy.bootSplash = \"force\";"
  notes+=("Your Plymouth theme '${plymouth_theme}' is kept -- nixarchy only defaults its own. programs.nixarchy.bootSplash = \"force\" takes nixarchy's instead; mkForce on boot.plymouth.theme alone fails the build, because themePackages stays yours and the named theme is then missing from it.")
else
  finding "No Plymouth theme set" "$ok" "you get nixarchy's splash"
fi
say ""

# ---- is the running session actually on the installed build? -------------
# A rebuild cannot change the environment of a graphical session that is
# already running. OMARCHY_PATH and PATH are set at login and keep pointing at
# whichever store path was current then, so every omarchy-* command the session
# runs -- every keybinding, every menu row -- comes from the old package until
# the user logs out and back in.
#
# On Arch this cannot happen: the files live at a fixed /usr/share/omarchy that
# is overwritten in place, so a running session picks up a new version
# immediately. Here the path itself changes, which is why this needs saying.
#
# It cost an evening to find. A web-app keybinding kept failing after the bug
# behind it had been fixed and the system rebuilt, because the session was
# still executing the previous build's copy of the script.
if [ -n "${OMARCHY_PATH:-}" ] && [ -e "$sw/bin/omarchy" ]; then
  say "${bold}Session${off}"
  installed=$(readlink -f "$sw/bin/omarchy" | sed 's|/bin/omarchy$||')
  # Resolved through the session's own tree rather than compared to it. Since
  # #210 OMARCHY_PATH is a per-configuration mirror of the package -- the same
  # tree with the generated menu defaults in it -- so its path is legitimately
  # not the package's, while bin/ inside it still symlinks straight back. Left
  # as a literal comparison, this told every machine it was running an older
  # build.
  # `|| true`, because this is the one section whose whole subject is a path
  # that may no longer exist: a session started before a GC still names the
  # collected build. readlink -f fails on it, pipefail carries that, and
  # errexit killed the doctor here -- at the exact finding it was written to
  # print -- taking the Graphics snippet and everything after it with it.
  session=$(readlink -f "$OMARCHY_PATH/bin/omarchy" 2>/dev/null |
    sed 's|/bin/omarchy$||') || true
  if [ "${session:-$OMARCHY_PATH}" != "$installed" ]; then
    finding "This session is running an older build" "$warn" ""
    say "     ${dim}session:   $OMARCHY_PATH${off}"
    say "     ${dim}installed: $installed${off}"
    say "     Log out and back in. A rebuild cannot change a running session's"
    say "     environment, so until you do, every keybinding and menu row still"
    say "     runs the old package -- including anything you just fixed."
    notes+=("Your session's OMARCHY_PATH points at an older store path than the installed package. Log out and back in; until then every omarchy-* command the desktop runs comes from the previous build, which is the usual reason a fix 'did not work'.")
  else
    finding "Session is on the installed build" "$ok" ""
  fi
  say ""
fi

# ---- snapper configured against a layout that cannot hold a snapshot -----
# Only ever true on a machine the nixarchy installer built: services.snapper is
# set in installer/host.nix, which nothing but a generated flake imports. Such
# a machine pulls the current host.nix at its next rebuild -- but its
# disk-config.nix is a verbatim copy in its own repo, made at install time, and
# a copy made before @snapshots existed does not grow one. disko runs once.
#
# So snapper is configured, its timers fire, and nothing is snapshotted: the
# NixOS module does not create the `.snapshots` directories itself
# (nixpkgs#34595, PR #368449 unmerged). The owner has a safety net in the menu
# and none on the disk, which is worse than having neither, and they find out
# at the moment they reach for it.
#
# Read from /proc/self/mountinfo rather than findmnt: this script's runtime
# inputs are systemd, sed, grep, awk and coreutils, and util-linux is not among
# them.
mounted_btrfs() {
  awk -v target="$1" '
    { for (i = 7; i <= NF; i++) if ($i == "-") { if ($5 == target && $(i + 1) == "btrfs") found = 1 } }
    END { exit !found }
  ' /proc/self/mountinfo
}

# Keyed on the snapper configs installer/host.nix declares, so this stays
# silent on every machine that has no snapper -- which is every machine reading
# this report to decide whether to adopt nixarchy.
if [ -d /etc/snapper/configs ] && [ -n "$(ls -A /etc/snapper/configs 2>/dev/null)" ]; then
  declare -a no_snapshots=()
  [ ! -e /etc/snapper/configs/root ] || mounted_btrfs /.snapshots || no_snapshots+=(/.snapshots)
  [ ! -e /etc/snapper/configs/home ] || mounted_btrfs /home/.snapshots || no_snapshots+=(/home/.snapshots)

  say "${bold}Snapshots${off}"
  if [ ${#no_snapshots[@]} -gt 0 ]; then
    finding "snapper is configured and snapshotting nothing" "$warn" ""
    say "     ${dim}not a mounted subvolume: ${no_snapshots[*]}${off}"
    say "     Snapper writes into those and cannot create them. This machine was"
    say "     installed before the disk layout declared them, so the timers have"
    say "     been running against a layout with nowhere to put a snapshot."
    say "     Nothing is lost -- but nothing was kept. The fix, in this order:"
    say ""
    root_source=$(awk '$5 == "/" { for (i = 7; i <= NF; i++) if ($i == "-") { print $(i + 2); exit } }' /proc/self/mountinfo)
    say "       ${dim}sudo mount -o subvol=/ ${root_source:-<your root device>} /mnt${off}"
    say "       ${dim}sudo btrfs subvolume create /mnt/@snapshots${off}"
    say "       ${dim}sudo btrfs subvolume create /mnt/@home-snapshots${off}"
    say "       ${dim}sudo umount /mnt${off}"
    say ""
    say "     Then declare them in ${bold}/etc/nixos/disk-config.nix${off} -- your copy, which"
    say "     nothing but you maintains -- inside its ${dim}subvolumes${off} block:"
    say ""
    say "       ${dim}\"@snapshots\" = { mountpoint = \"/.snapshots\"; mountOptions = [ \"noatime\" ]; };${off}"
    say "       ${dim}\"@home-snapshots\" = { mountpoint = \"/home/.snapshots\"; mountOptions = [ \"noatime\" ]; };${off}"
    say ""
    say "     and rebuild -- ${dim}nh os switch${off} -- which is what mounts them. That"
    say "     order matters: a mount unit for a subvolume that does not exist"
    say "     fails at boot. ${dim}omarchy snapshot${off} prints the same fix and refuses"
    say "     to pretend until it is done."
    notes+=("snapper is configured on this machine but ${no_snapshots[*]} is not a mounted btrfs subvolume, so every snapshot it has 'taken' went nowhere. The subvolumes are created by hand once -- disko ran at install time only -- and declared in your own disk-config.nix so the next reinstall keeps them.")
  else
    finding "snapper has its subvolumes" "$ok" "/home is being snapshotted"
  fi
  say ""
fi

# ---- $TMPDIR on a tmpfs too small for what nix unpacks into it -----------
# Nix builds in $TMPDIR. When that is a tmpfs it is RAM, and running out of it
# surfaces as ENOSPC -- which sends you to `df /`, which reports the disk, which
# is fine. Observed on a 251 GiB machine with a 32 GiB /tmp: cef-binary,
# ctranslate2, aerion and gnome-initial-setup all died with "No space left on
# device" while / had 289 GiB free, and nix's own hint ("build failure may have
# been caused by lack of free disk space") closed off the only line of enquiry
# it offered. Nothing in the output says tmpfs, RAM, /tmp or $TMPDIR.
#
# nixarchy sets nothing about /tmp and must not: boot.tmp.* is the machine's
# memory policy, the same reasoning that keeps the bootloader untouched. An
# installer-built machine has boot.tmp.useTmpfs = false -- the nixpkgs default
# -- and never sees this. So this names it and stops.
#
# /proc/self/mountinfo rather than findmnt, for the same reason mounted_btrfs
# reads it: util-linux is not in this script's runtimeInputs. It also answers
# the question the option cannot -- boot.tmp.useTmpfs is not the only way /tmp
# becomes a tmpfs, and what is mounted is what nix will write into.
tmp_dir=${TMPDIR:-/tmp}

# The mount a path is on is the longest mountpoint that prefixes it. mountinfo's
# optional fields are variable in number and end at a lone "-", so fstype and
# super options are only addressable relative to that separator.
read -r tmp_fstype tmp_opts <<<"$(
  awk -v target="$tmp_dir" '
    {
      sep = 0
      for (i = 7; i <= NF; i++) if ($i == "-") { sep = i; break }
      if (!sep) next
      mp = $5
      pfx = (mp == "/") ? "/" : mp "/"
      if (index(target "/", pfx) == 1 && length(mp) >= length(best)) {
        best = mp; fstype = $(sep + 1); opts = $(sep + 3)
      }
    }
    END { print fstype, opts }
  ' /proc/self/mountinfo
)"

if [ "$tmp_fstype" = tmpfs ]; then
  mem_kb=$(awk '/^MemTotal:/ { print $2 }' /proc/meminfo)
  # A tmpfs mounted with no size= is half of RAM and prints no size= at all,
  # so an empty match here is a real answer rather than a parse failure.
  tmp_kb=$(sed -n 's/.*size=\([0-9]*\)k.*/\1/p' <<<"$tmp_opts")
  [ -n "$tmp_kb" ] || tmp_kb=$((mem_kb / 2))

  # 64 GiB, and the gap it sits in is where the number comes from: 32 GiB is
  # the size that demonstrably failed on a desktop rebuild with parallel
  # unpacks, 128 GiB is the size that fixed the same rebuild, and 64 is the
  # only power of two between them. Anything at or below the known-bad size has
  # to fire; a machine already set generously has to stay quiet, or this
  # becomes a warning people learn to scroll past.
  #
  # The threshold is deliberately not "any tmpfs /tmp". A tmpfs /tmp is a
  # normal NixOS choice and on its own predicts nothing.
  # Half of RAM, rounded up to the next power of two. `tmpfsSize = "125G"`
  # reads like a measurement someone took, and it is not one: tmpfs allocates
  # lazily, so this is a ceiling and overshooting half of RAM costs nothing
  # until something fills it. Rounding up rather than down is also what
  # reproduces the value that actually fixed the machine this came from --
  # 251 GiB of RAM, and 128G.
  want_gib=64
  while [ $((want_gib * 1048576)) -lt $((mem_kb / 2)) ]; do
    want_gib=$((want_gib * 2))
  done

  if [ "$tmp_kb" -lt 67108864 ]; then
    say "${bold}Build space${off}"
    finding "$tmp_dir is a $(awk -v k="$tmp_kb" 'BEGIN { printf (k < 10485760 ? "%.1f" : "%.0f"), k / 1048576 }') GiB tmpfs" "$warn" ""
    say "     Nix builds in \$TMPDIR, and here that is ${bold}RAM${off} -- not the filesystem"
    say "     ${dim}df${off} reports on. A desktop rebuild unpacks several large sources at"
    say "     once (cef-binary alone is ~1.9 GiB unpacked) and ${dim}max-jobs = auto${off} runs"
    say "     a dozen of them concurrently. This has failed as ${dim}No space left on"
    say "     ${dim}device${off} on a machine with 289 GiB free on its root disk, with"
    say "     nothing in the error naming tmpfs, RAM or \$TMPDIR."
    say ""
    if [ $((mem_kb / 2)) -ge 67108864 ]; then
      say "     Now, without a reboot -- tmpfs allocates lazily, so a bigger size is"
      say "     a ceiling and not a reservation:"
      say ""
      say "       ${dim}sudo mount -o remount,size=${want_gib}G $tmp_dir${off}"
      say ""
      say "     Then one of these, in your own configuration:"
      say ""
      say "       ${dim}boot.tmp.tmpfsSize = \"${want_gib}G\";${off}"
      say "       ${dim}boot.tmp.useTmpfs = false;${off}   # /tmp on disk, the nixpkgs default"
      say ""
      say "     Either needs a ${bold}reboot${off}: a switch does not remount $tmp_dir."
    else
      say "     Half this machine's RAM is only $((mem_kb / 2097152)) GiB, so there is no ceiling"
      say "     worth raising to. Put it on disk instead:"
      say ""
      say "       ${dim}boot.tmp.useTmpfs = false;${off}   # the nixpkgs default"
      say ""
      say "     That needs a ${bold}reboot${off}: a switch does not remount $tmp_dir."
    fi
    say ""
    say "     Exporting TMPDIR before the rebuild does ${bold}not${off} move the build --"
    say "     nixos-rebuild and nh hand the work to nix-daemon, which has its own"
    say "     environment. The daemon-level version of that is:"
    say ""
    say "       ${dim}systemd.services.nix-daemon.environment.TMPDIR = \"/var/tmp\";${off}"
    say ""
    say "     ${dim}nixarchy sets none of this. It is your machine's memory policy.${off}"
    notes+=("$tmp_dir is a tmpfs, so nix builds into RAM rather than the disk df reports on. It is sized below what a desktop closure needs when max-jobs runs large unpacks in parallel, and the failure mode is ENOSPC on a machine with hundreds of gigabytes free -- an error that names neither tmpfs nor \$TMPDIR. Raise boot.tmp.tmpfsSize, or set boot.tmp.useTmpfs = false; both need a reboot, and nixarchy will not choose for you.")
    say ""
  fi
fi

# ---- the default browser, and whether the menu can change it -------------
# Setup > Default browser runs omarchy-default-browser, which ends in
#
#   env -u BROWSER xdg-settings set default-web-browser "$desktop_id" || exit 1
#
# On a machine where mimeapps.list is a store symlink -- which is what
# xdg.mimeApps in Home Manager produces, and the right way to declare this --
# xdg-settings writes "Read-only file system" to stderr and STILL EXITS 0. The
# `|| exit 1` never fires, the menu reports success, and the default does not
# change. Nothing is broken and nothing says so, which is the only reason this
# is worth a section: the failure is silent, and the fix lives in a file the
# menu cannot reach.
#
# Only the two paths xdg-utils actually consults are checked. ~/.local/share/
# mimeapps.list is NOT one of them -- it looks plausible and is never read.
say "${bold}Default browser${off}"
managed_mime=""
for f in "$config_home/mimeapps.list" \
  "${XDG_DATA_HOME:-$HOME/.local/share}/applications/mimeapps.list"; do
  if [ -L "$f" ] && case "$(readlink -f "$f")" in /nix/store/*) true ;; *) false ;; esac; then
    managed_mime="$f"
    break
  fi
done

if [ -n "$managed_mime" ]; then
  finding "${managed_mime/#$HOME/\~} is store-managed" "$warn" "(home-manager, probably)"
  say "     That is the correct way to declare it, and it means ${bold}Setup >${off}"
  say "     ${bold}Default browser${off} cannot change it: xdg-settings fails on the"
  say "     read-only file, exits 0 anyway, and the menu reports success while"
  say "     nothing happens. Set it where it is declared instead:"
  say "       xdg.mimeApps.defaultApplications.\"x-scheme-handler/https\" = \"firefox.desktop\";"
  notes+=("Your mimeapps.list is a store symlink, so 'omarchy default browser' and any 'xdg-settings set' report success and change nothing. Declare the handler in xdg.mimeApps.defaultApplications; it is the same setting, in the place that survives a rebuild.")
else
  current_browser=$(env -u BROWSER xdg-settings get default-web-browser 2>/dev/null || true)
  if [ -n "$current_browser" ]; then
    finding "Default browser is $current_browser" "$ok" "the menu can change it"
  else
    finding "No default browser set" "$warn" ""
    say "     Web app keybindings -- Email, Calendar -- resolve the browser"
    say "     through it, and fall back to chromium without one."
  fi
fi

# $BROWSER makes `xdg-settings get` skip the mime database entirely: it treats
# the value as a command name and returns the first .desktop under
# ~/.local/share/applications whose Exec matches. A Chrome user has one of
# those per installed web app, so this reliably answers with whichever web app
# sorts first. Observed on a real machine: it named a Lidarr web app, and every
# web app keybinding opened that instead of a browser.
if [ -n "${BROWSER:-}" ]; then
  browser_via_env=$(xdg-settings get default-web-browser 2>/dev/null || true)
  browser_via_mime=$(env -u BROWSER xdg-settings get default-web-browser 2>/dev/null || true)
  if [ -n "$browser_via_env" ] && [ "$browser_via_env" != "$browser_via_mime" ]; then
    finding "\$BROWSER=$BROWSER is shadowing it" "$warn" ""
    say "     xdg-settings answers ${bold}$browser_via_env${off} with it set, and"
    say "     ${bold}${browser_via_mime:-nothing}${off} without. Scripts that forget"
    say "     ${dim}env -u BROWSER${off} get the first one -- usually a web app, not a"
    say "     browser. Unset BROWSER; tools that want it fall back to xdg-open."
    notes+=("\$BROWSER is set, and xdg-settings resolves it by scanning ~/.local/share/applications for the first Exec that matches -- which on a machine with Chrome web apps is one of those, not a browser. Changing its value does not help: google-chrome.desktop's own Exec is the same binary. Unset it.")
  fi
fi
say ""

# ---- can you actually update this machine? -------------------------------
#
# The single most likely thing to be wrong on a machine installed before this
# was fixed, and the one the user meets first: `omarchy update` rewrites
# flake.lock through `nh os switch --update`, unprivileged, so a root-owned
# flake directory refuses the very first update (#356).
#
# Checked here because the refusal happens at the moment somebody wants to
# update, which is the worst moment to start reading about ownership. The
# doctor can say it in advance and name the one command that fixes it.
say "${bold}Updates${off}"
flake_dir="${NIXARCHY_FLAKE:-/etc/nixos}"
if [ ! -d "$flake_dir" ]; then
  finding "No flake directory at $flake_dir" "$warn" ""
  say "     ${dim}Set programs.nixarchy.flake, or export NIXARCHY_FLAKE.${off}"
elif [ -w "$flake_dir" ]; then
  finding "$flake_dir is yours" "$ok" "omarchy update can write the lock"
else
  finding "$flake_dir is not writable by ${USER:-$(id -un)}" "$warn" ""
  say "     Updating rewrites flake.lock, so the directory has to be yours."
  say "     ${bold}omarchy update offers to fix this for you${off}, or:"
  say ""
  say "       sudo chown -R ${USER:-$(id -un)} $flake_dir"
  say ""
  say "     ${dim}Machines installed before this was fixed are all like this.${off}"
fi

# The other half of the same question, and the one nobody diagnoses correctly
# on their own. nix opens the flake through libgit2, which refuses a
# repository owned by somebody else -- and reports it as "could not find a
# flake.nix file", which sends people looking for a missing file that is
# right there. git and libgit2 exempt root when SUDO_UID names the owner, so
# `sudo nixos-rebuild` is fine; root WITHOUT sudo is not, which is every root
# systemd unit and any rescue nixos-install from a live ISO.
#
# Current nixarchy ships the safe.directory entry that settles this. A
# machine that predates it has a user-owned flake and no entry, so this looks
# for the entry rather than for the ownership.
#
# Read with grep rather than `git config --system`: git is not among this
# script's runtimeInputs, so it would depend on the caller's PATH. On a machine
# without git, the missing command would be reported as a missing safe.directory
# entry. Adding git just to read one line is the worse trade.
if [ -d "$flake_dir/.git" ] && [ -O "$flake_dir" ] && [ "$(id -u)" -ne 0 ]; then
  if grep -qs "directory *= *\"\?$flake_dir\"\?\$" /etc/gitconfig; then
    finding "root can read $flake_dir" "$ok" "safe.directory is set system-wide"
  else
    finding "No system safe.directory for $flake_dir" "$warn" ""
    say "     $flake_dir is yours, and root without sudo -- a systemd unit, or"
    say "     nixos-install from a rescue ISO -- cannot open it. nix reports"
    say "     that as \"could not find a flake.nix file\", which is misleading."
    say "     ${dim}Rebuild on current nixarchy: it ships the entry itself.${off}"
  fi
fi

# How far this machine's package set has drifted from the one this nixarchy
# was built and tested against.
#
# Worth saying because the two are deliberately independent -- nixpkgs is a
# root input of the machine's flake and nixarchy follows it, so `omarchy
# update --system` moves the package set and leaves the desktop alone. That is
# the point, and it also means a machine can end up running a combination
# nothing has ever built. Nixarchy tests against exactly one nixpkgs.
#
# Reported, never enforced. A drift is not a fault: following nixpkgs directly
# is a supported thing to do and the rebuild is its own safety net -- a build
# that fails changes nothing, and a bad activation is one rollback away. What
# this buys is that somebody debugging a strange failure learns their package
# set is four months from the tested one BEFORE they go looking in the wrong
# place.
#
# The tested figure is spliced in at build time (@nixpkgstested@). It cannot
# be read at runtime: nixarchy follows the machine's nixpkgs, so on the
# installed system both names resolve to the same lock node and the question
# answers itself trivially and uselessly.
# ---- which channel this machine follows (#532) ---------------------------
#
# Reported before the drift figure below, because it changes what that figure
# MEANS: a stable machine is not drifting from the tested nixpkgs, it is on a
# different branch of it, and comparing timestamps across branches answers a
# question nobody asked.
#
# Read from flake.nix rather than flake.lock, the same way nixarchy-channel
# does and for its reason: the URL is what an update will resolve to, the lock
# is only where it last landed. A machine mid-edit should be reported as what
# it is about to become.
if [ -r "$flake_dir/flake.nix" ]; then
  chan_url=$(sed -nE "s/^[[:space:]]*nixpkgs\.url[[:space:]]*=[[:space:]]*\"([^\"]+)\".*/\1/p" \
    "$flake_dir/flake.nix" | head -1)
  case "$chan_url" in
    *nixos-unstable*)
      finding "This machine follows unstable" "$ok" "what nixarchy is tested against"
      ;;
    *nixos-[0-9][0-9].[0-9][0-9]*)
      finding "This machine follows stable" "$warn" "$chan_url"
      say "     Nixarchy is developed and tested against UNSTABLE. Stable is a"
      say "     real answer, not a supported one -- fewer people run it here and"
      say "     CI proves only that it EVALUATES, never that it boots."
      say "     ${dim}nixarchy channel   shows both, and switches between them.${off}"
      ;;
    "")
      : # No nixpkgs.url line. A reshaped flake is the owner's; say nothing.
      ;;
    *)
      finding "This machine follows neither channel" "$warn" "$chan_url"
      say "     nixpkgs points somewhere of your own, which is allowed and"
      say "     untested here."
      ;;
  esac
fi

# ---- which Omarchy this machine runs (#1278) ----------------------------
#
# A separate question from the nixpkgs one above, answered on different lines of
# the flake. Asked of nixarchy-channel rather than parsed again here: a second
# reader of flake.nix is a second thing to drift, and the command already knows
# every shape it refuses. It lives in the Omarchy tree rather than in
# runtimeInputs, so it is looked for on the machine's PATH and the line is
# omitted where it is absent -- the doctor also runs before nixarchy is.
if [ -r "$flake_dir/flake.nix" ] && command -v nixarchy-channel >/dev/null 2>&1; then
  om_chan=$(nixarchy-channel omarchy --current 2>/dev/null || true)
  case "$om_chan" in
    stable | edge)
      finding "omarchy-channel: $om_chan" "$ok" ""
      ;;
    dev)
      # The command's own report prints the checkout on its "omarchy" line.
      om_path=$(nixarchy-channel omarchy 2>/dev/null | sed -n 's/^  omarchy  *//p' | head -1 || true)
      finding "omarchy-channel: dev" "$dim" "your checkout at ${om_path:-unknown}"
      say "     Only COMMITTED changes in it are built."
      ;;
    custom)
      finding "omarchy-channel: custom" "$warn" "the nixarchy input points somewhere of your own"
      say "     ${dim}nixarchy channel omarchy   shows what it points at.${off}"
      ;;
  esac
fi

# Packages taken from the other channel, and what they cost.
#
# Worth its own line because the cost is invisible and large: two channels
# share NOTHING in the store, even at identical versions -- measured, btop at
# the same version is 0 shared paths and 51 MB duplicated, vlc 3.0.23-2 is
# 1.5 GB. Somebody wondering where several gigabytes went should be able to
# ask rather than guess.
if [ -r "$flake_dir/apps.nix" ]; then
  other_count=$(grep -c '#@pkg-other ' "$flake_dir/apps.nix" 2>/dev/null || true)
  if [ "${other_count:-0}" -gt 0 ]; then
    finding "$other_count package(s) come from the other channel" "$warn" ""
    say "     Each carries its whole closure: the two channels share no store"
    say "     paths, even where the version is identical."
    grep -oE '#@pkg-other [A-Za-z0-9_.-]+$' "$flake_dir/apps.nix" 2>/dev/null |
      sed 's/^#@pkg-other /       /' || true
  fi
fi
say ""

tested_nixpkgs=@nixpkgstested@
if [ -r "$flake_dir/flake.lock" ]; then
  mine=$(jq -r '
    (.nodes.root.inputs.nixpkgs // empty) as $n
    | if $n then .nodes[$n].locked.lastModified // empty else empty end
  ' "$flake_dir/flake.lock" 2>/dev/null || true)

  if [ -n "$mine" ] && [ "$tested_nixpkgs" -gt 0 ] 2>/dev/null; then
    drift_days=$(((mine - tested_nixpkgs) / 86400))
    ahead=$drift_days
    [ "$ahead" -lt 0 ] && ahead=$((-ahead))

    if [ "$ahead" -le 30 ]; then
      finding "Your nixpkgs is close to the tested one" "$ok" "${ahead}d apart"
    elif [ "$drift_days" -gt 0 ]; then
      finding "Your nixpkgs is ${ahead}d NEWER than the tested one" "$warn" ""
      say "     That is allowed and often fine -- following nixpkgs directly is"
      say "     the point of it being your own input. But this combination is"
      say "     one nixarchy has not built, so if something here is strange,"
      say "     this is worth knowing before you look anywhere else."
      say "     ${dim}omarchy update --nixarchy takes a nixarchy built nearer to it.${off}"
    else
      finding "Your nixpkgs is ${ahead}d OLDER than the tested one" "$warn" ""
      say "     Your packages are behind what this nixarchy was built against."
      say "     ${dim}omarchy update --system moves the package set on its own.${off}"
    fi
  fi
fi
say ""

# ---- things nixarchy defers on -------------------------------------------
say "${bold}Services${off}"
if systemctl is-enabled tlp.service >/dev/null 2>&1; then
  finding "TLP is managing power" "$warn" ""
  say "     nixarchy leaves power-profiles-daemon off; NixOS forbids both."
  say "     ${dim}omarchy powerprofiles stops working. Nothing else does.${off}"
else
  finding "No TLP" "$ok" "power-profiles-daemon is enabled"
fi

if systemctl is-active pulseaudio.service >/dev/null 2>&1 ||
  systemctl --user is-active pulseaudio.service >/dev/null 2>&1; then
  finding "PulseAudio is the sound server" "$warn" ""
  say "     ${bold}This one nixarchy cannot fix.${off} NixOS enables PipeWire for any"
  say "     graphical session and asserts the two conflict -- a bare"
  say "     programs.hyprland.enable fails the same way. Move to PipeWire"
  say "     first, or nixarchy will not evaluate."
else
  finding "PipeWire" "$ok" ""
fi

# Unit names as systemd spells them, not lowercased: NetworkManager.service is
# capitalised, and lowercasing it returned not-found -- which this reported as
# "NetworkManager is off here" on a machine where it was enabled.
# ---- graphics ------------------------------------------------------------
# Three faults on one laptop in one day, all from nothing here looking at the
# GPU: a recorder that cannot encode, an environment variable pinning libva to
# a decode-only driver, and an unconfigured hybrid.
#
# sysfs rather than lspci, for the same reason the Bluetooth check below reads
# /sys/class/bluetooth: it is already there, needs no package, and works on a
# machine that has adopted nothing. It also hands over the PCI address in the
# form the conversion needs -- lspci would have to be parsed back out of.
say "${bold}Graphics${off}"

igpu="" igpu_addr="" dgpu="" dgpu_addr=""
# The path is a variable so the check can point it at fixtures. sysfs is the
# one input here that cannot be faked any other way, and a GPU rule nobody can
# test is a GPU rule nobody should trust -- checks.install's VM has no GPU at
# all, so this is the only way these branches are ever exercised.
: "${NIXARCHY_SYSFS_PCI:=/sys/bus/pci/devices}"
for d in "$NIXARCHY_SYSFS_PCI"/*/; do
  [ -r "$d/class" ] && [ -r "$d/vendor" ] || continue
  # 0x03xxxx is a display controller. Anything else is not a GPU.
  case "$(cat "$d/class")" in 0x03*) ;; *) continue ;; esac
  case "$(cat "$d/vendor")" in
    0x10de) dgpu="NVIDIA" dgpu_addr=$(basename "$d") ;;
    0x8086) igpu="Intel"  igpu_addr=$(basename "$d") ;;
    0x1002) [ -n "$igpu" ] || { igpu="AMD" igpu_addr=$(basename "$d"); } ;;
  esac
done

# 0000:01:00.0 -> PCI:1:0:0. Hexadecimal in sysfs and in lspci, DECIMAL in Nix,
# which nixos-gpu/SKILL.md flags as a trap because it is one -- and is the whole
# argument for a tool doing this instead of a person reading it off a screen.
# printf %d on an 0x-prefixed string is bash's own hex conversion.
pci_nix() {
  local rest=${1#*:} bus dev fn
  bus=${rest%%:*} rest=${rest#*:} dev=${rest%%.*} fn=${rest#*.}
  printf 'PCI:%d:%d:%d' "0x$bus" "0x$dev" "0x$fn"
}

# Can it ENCODE, which is a different question from whether VAAPI works.
#
# A driver that opens and returns 0 still cannot record if every profile it
# reports is VAEntrypointVLD -- VLD is decode. nvidia-vaapi-driver is an NVDEC
# wrapper and is decode-only by design, so `va_openDriver() returns 0` was the
# reassuring half of a report from a machine that could not record at all.
# Overridable for the same reason NIXARCHY_SYSFS_PCI is: writeShellApplication
# PREPENDS its runtimeInputs to PATH, so a stub earlier in PATH never wins and
# the check silently measured libva-utils' own vainfo finding no driver. Every
# fixture then looked "decode only", including the one that can encode.
: "${NIXARCHY_VAINFO:=vainfo}"
va=$("$NIXARCHY_VAINFO" 2>/dev/null) || true
va_driver=$(printf '%s' "$va" | sed -n 's/.*Driver version: //p') || true
enc=$(printf '%s' "$va" | grep -c 'VAEntrypointEncSlice' 2>/dev/null) || enc=0

if [ -z "$igpu$dgpu" ]; then
  say "  ${dim}No PCI display controller here -- a VM, or a framebuffer.${off}"
elif [ -z "$va_driver" ]; then
  # On the DRIVER line, not on emptiness. `[ -z "$va" ]` was unreachable: real
  # vainfo writes "Trying display: wayland" to STDOUT before it opens anything,
  # and keeps writing it when va_openDriver() fails. Measured with the pinned
  # binary the doctor actually runs:
  #
  #   LIBVA_DRIVER_NAME=nosuchdrv vainfo 2>/dev/null
  #   -> "Trying display: wayland", exit 3, 23 bytes on stdout
  #
  # So $va was never empty, this branch never fired, and a machine with NO
  # driver fell through to "This driver cannot encode -- decode only" and was
  # told about nvidia-vaapi-driver it may not have. The one branch written for
  # those users was the one they could not reach.
  #
  # `Driver version:` is printed only once a driver has actually opened, so an
  # empty $va_driver is the honest test -- and it still covers vainfo being
  # absent entirely, where both are empty.
  finding "No VAAPI driver answered" "$warn" "video will decode and encode on the CPU"
  if [ "$igpu" = Intel ]; then
    snippet+=("  hardware.graphics.extraPackages = with pkgs; [ intel-media-driver ];")
  fi
  notes+=("Nothing answered vainfo. On Intel that is usually intel-media-driver, which mesa does not ship; AMD gets one from mesa already.")
elif [ "$enc" -gt 0 ]; then
  finding "Video encoding available" "$ok" "${va_driver:-a VAAPI driver}"
else
  finding "This driver cannot encode" "$warn" "${va_driver:-VAAPI}, decode only"
  notes+=("vainfo reports no VAEntrypointEncSlice, so screen recording and any encoder that wants the GPU will fail. nvidia-vaapi-driver is decode-only by design; Intel's iHD, from intel-media-driver, does encode.")
  # Only where it can help. The note above hedges in prose, but the SNIPPET is
  # what people paste, and on an NVIDIA-only desktop intel-media-driver is a
  # package for hardware that is not there. $igpu is already known.
  if [ "$igpu" = Intel ]; then
    snippet+=("  hardware.graphics.extraPackages = with pkgs; [ intel-media-driver ];")
  fi
fi

# And the variable that hides all of the above. Set to a decode-only driver, it
# stops libva ever trying the one that could encode -- which is exactly what
# happened on the machine this section was written for.
if [ -n "${LIBVA_DRIVER_NAME:-}" ]; then
  if [ "$enc" -eq 0 ] && [ -n "$va" ]; then
    finding "LIBVA_DRIVER_NAME is pinning libva" "$warn" "to '$LIBVA_DRIVER_NAME', which cannot encode"
    notes+=("LIBVA_DRIVER_NAME='$LIBVA_DRIVER_NAME' stops libva trying any other driver. Unset it and run vainfo again before adding packages -- the encoder may already be installed and simply never reached.")
  else
    finding "LIBVA_DRIVER_NAME is set" "$ok" "'$LIBVA_DRIVER_NAME'"
  fi
fi

# Hybrid. Both GPUs present and no prime configuration is the browser-crashing,
# battery-eating default, and the bus IDs are the part nobody gets right by hand.
if [ -n "$igpu" ] && [ -n "$dgpu" ]; then
  finding "Hybrid graphics" "$warn" "$igpu + $dgpu, no PRIME configuration read"
  ibus=$(pci_nix "$igpu_addr") nbus=$(pci_nix "$dgpu_addr")
  snippet+=("")
  snippet+=("  # $igpu + $dgpu. Bus IDs read from sysfs and converted to decimal.")
  snippet+=("  hardware.nvidia.prime = {")
  snippet+=("    offload.enable = true;")
  snippet+=("    offload.enableOffloadCmd = true;   # gives you \`nvidia-offload <cmd>\`")
  if [ "$igpu" = Intel ]; then
    snippet+=("    intelBusId = \"$ibus\";")
  else
    snippet+=("    amdgpuBusId = \"$ibus\";")
  fi
  snippet+=("    nvidiaBusId = \"$nbus\";")
  snippet+=("  };")
  snippet+=("  # Or sync mode instead -- dGPU drives everything: best performance,")
  snippet+=("  # worst battery. The two are mutually exclusive; pick one.")
  snippet+=("  #   hardware.nvidia.prime.sync.enable = true;")
  notes+=("offload is written above because it is the better default on a laptop, but it IS a choice: offload for battery, sync for performance. Read both before rebuilding.")
elif [ -n "$dgpu" ]; then
  finding "Discrete $dgpu only" "$ok" "no hybrid setup needed"
elif [ -n "$igpu" ]; then
  # The case that printed NOTHING. `dgpu` is only ever set for 0x10de, so an
  # AMD or Intel machine with no NVIDIA card -- which includes every AMD
  # desktop, this one among them -- fell past both branches above and the
  # Graphics section named no GPU at all. It reported on a VAAPI driver for
  # hardware it never mentioned.
  #
  # "single" rather than "integrated": the vendor tells us who made it, not
  # whether it is on the CPU package. Calling a discrete Radeon "integrated"
  # would be a confident wrong answer, and the honest one costs nothing.
  finding "Single $igpu GPU" "$ok" "no hybrid setup needed"
fi

# ---- wireless ------------------------------------------------------------
# Two users in one week could not see wlan0 at all -- not in nmtui, not after
# rfkill unblock, not after restarting NetworkManager. One asked whether we
# should ship iwctl. We should not, and that is the point of this section: if
# there is no netdev, every wireless UI shows the same nothing, because they
# all ask the kernel and the kernel has no interface to give. iwctl would have
# been a second way to see the same absence, and the hour spent installing it
# is an hour not spent on the driver.
#
# So the question worth answering is not "which tool" but "which of the three
# is it": no PCI device, a device with no driver bound, or a driver bound with
# no interface. Those have three different fixes and the user cannot tell them
# apart from nmtui. sysfs can, and it is the same walk the Graphics section
# above already does.
say "${bold}Wireless${off}"

# A wireless netdev is any interface with a `wireless` directory -- cfg80211
# creates it for every driver that registers a wiphy, so this is the one test
# that does not need a vendor table.
: "${NIXARCHY_SYSFS_NET:=/sys/class/net}"

# The Broadcom advice below has to print the RUNNING kernel's version, because
# the permittedInsecurePackages entry it recommends contains it. Overridable
# for the same reason the sysfs roots above are: the test pins it rather than
# asserting on whatever kernel the VM happens to boot.
: "${NIXARCHY_KERNEL_RELEASE:=$(uname -r)}"
wlan=""
for n in "$NIXARCHY_SYSFS_NET"/*/; do
  [ -d "$n/wireless" ] || [ -e "$n/phy80211" ] || continue
  wlan="$(basename "$n")"
  break
done

# PCI class 0x0280 is "network controller, other", which is where wifi lives.
# 0x0200 is ethernet and is not this section's problem. The driver symlink is
# the load-bearing part: present means a module claimed the card, absent means
# this kernel has nothing for it.
wifi_vendor="" wifi_id="" wifi_bound=""
for d in "$NIXARCHY_SYSFS_PCI"/*/; do
  [ -r "$d/class" ] && [ -r "$d/vendor" ] || continue
  case "$(cat "$d/class")" in 0x0280*) ;; *) continue ;; esac
  wifi_vendor="$(cat "$d/vendor")"
  [ -r "$d/device" ] && wifi_id="$(cat "$d/device")"
  [ -e "$d/driver" ] && wifi_bound="$(basename "$(readlink -f "$d/driver")")"
  break
done

# Only the vendors whose fix DIFFERS. Intel, MediaTek and Atheros ship their
# firmware in the redistributable set the ISO already enables, so naming them
# is how the user learns their card is not the problem. Broadcom and Realtek
# are the two that need something the default does not give, and they need
# different somethings -- which is the whole reason this is a table and not a
# sentence.
case "$wifi_vendor" in
  0x8086) wifi_make="Intel" ;;
  0x14e4) wifi_make="Broadcom" ;;
  0x10ec) wifi_make="Realtek" ;;
  0x14c3) wifi_make="MediaTek" ;;
  0x168c | 0x1969 | 0x17cb) wifi_make="Qualcomm/Atheros" ;;
  0x1814) wifi_make="Ralink" ;;
  "") wifi_make="" ;;
  *) wifi_make="PCI vendor $wifi_vendor" ;;
esac

if [ -n "$wlan" ]; then
  finding "Wireless interface $wlan is up" "$ok" "${wifi_make:+$wifi_make, }driver ${wifi_bound:-in-kernel}"
elif [ -z "$wifi_vendor" ]; then
  # Says nothing about USB dongles on purpose. This walks PCI, so a USB card
  # is invisible here, and "you have no wifi card" would be a confident wrong
  # answer on a machine that has one on the other bus.
  say "  ${dim}No PCI wireless card here. A desktop, a VM, or a USB adapter --"
  say "  which this check does not see, because it reads the PCI bus.${off}"
elif [ -z "$wifi_bound" ]; then
  finding "A $wifi_make wireless card with no driver" "$warn" "device $wifi_id"
  say "     Nothing in this kernel claimed it, so no interface exists and every"
  say "     wireless tool -- nmtui, iwctl, wpa_cli -- will show the same nothing."
  case "$wifi_make" in
    Broadcom)
      # Firmware first, and it is genuinely first: every recent Broadcom card
      # is FullMAC and served by the in-tree brcmfmac, which needs only the
      # blob. Leading with the out-of-tree driver would send someone after an
      # unmaintained module for a card the kernel already supports.
      notes+=("Broadcom wireless needs firmware outside the redistributable set. hardware.enableAllFirmware pulls in b43 and brcm, and needs nixpkgs.config.allowUnfree. TRY THIS FIRST -- it is in-tree, maintained, and it is the answer for every recent Broadcom card.")
      snippet+=("  hardware.enableAllFirmware = true; # Broadcom wireless; needs allowUnfree")

      # And only then the old chips. Upstream Omarchy ships broadcom-wl-dkms
      # for exactly these; this port does not, and #446 is where that decision
      # lives. What the doctor can do is name the driver, the security cost,
      # and the one string nobody can guess.
      notes+=("If firmware leaves it dead, this is one of the old chips -- BCM4360, BCM4352, BCM43142, BCM4331 -- that only Broadcom's out-of-tree wl driver supports. nixpkgs has it as config.boot.kernelPackages.broadcom_sta. Treat it as a LAST RESORT: it is unmaintained, and it carries CVE-2019-9501 and CVE-2019-9502 -- heap overflows a crafted wifi packet can turn into remote code execution, on the one interface that faces networks you do not control.")
      # The maintenance trap, which is the part that actually bites people: the
      # allowlist entry names the kernel, so it is correct until the next
      # kernel bump and then fails the rebuild with an error about an insecure
      # package, saying nothing about wifi.
      notes+=("Two things about broadcom_sta that are not guessable. nixpkgs refuses to build it until you name it in permittedInsecurePackages, and THAT STRING CONTAINS THE KERNEL VERSION -- so it goes stale on every kernel bump and your next rebuild fails complaining about an insecure package rather than about wireless. On this machine today it is broadcom-sta-6.30.223.271-63-$NIXARCHY_KERNEL_RELEASE; when a rebuild refuses, the error names the string it wants, so paste that one rather than editing this by hand. And wl binds by PCI CLASS, not by device id -- its only modalias is pci:v*d*sv*sd*bc02sc80i* -- so it takes the card from b43 and brcmsmac whether or not you meant it to, which is why they have to be blacklisted rather than merely left alone.")
      snippet+=("  # Last resort, and only if enableAllFirmware left it dead -- read the notes.")
      snippet+=("  # boot.extraModulePackages = [ config.boot.kernelPackages.broadcom_sta ];")
      snippet+=("  # boot.blacklistedKernelModules = [ \"b43\" \"bcma\" \"brcmsmac\" \"ssb\" ];")
      snippet+=("  # nixpkgs.config.permittedInsecurePackages = [ \"broadcom-sta-6.30.223.271-63-$NIXARCHY_KERNEL_RELEASE\" ];")
      ;;
    Realtek)
      notes+=("Several Realtek cards (8821CE, 8852BE, 8852BU) have no in-tree driver and need an out-of-tree module. nixpkgs packages them under config.boot.kernelPackages -- rtl8821ce, rtl8852bu, rtw88 -- and which one is right depends on device $wifi_id, not on the vendor.")
      snippet+=("  # boot.extraModulePackages = [ config.boot.kernelPackages.rtl8821ce ]; # match to $wifi_id")
      ;;
    *)
      notes+=("A $wifi_make card with no driver bound usually means the module is newer than this kernel. boot.kernelPackages is already linuxPackages_latest here, so the next nixpkgs bump is the fix, and journalctl -b -k will name the module it wanted.")
      ;;
  esac
else
  # Driver bound, no interface: the module loaded and then failed, and on
  # wireless that is almost always the firmware blob it asked for and did not
  # get. dmesg says exactly which file, which beats any guess this can make.
  finding "$wifi_make driver $wifi_bound loaded, but no interface" "$warn" "device $wifi_id"
  say "     The module claimed the card and then did not register an interface."
  say "     That is nearly always a missing firmware file, and the kernel log"
  say "     names it:"
  say "       journalctl -b -k | grep -i firmware"
  notes+=("$wifi_bound bound but registered no wiphy. If the log names a file the redistributable firmware set does not carry, hardware.enableAllFirmware = true (with nixpkgs.config.allowUnfree) is the next thing to try; if it names a file NEWER than nixpkgs' linux-firmware, only a nixpkgs bump fixes it.")
fi
say ""

# ---- nixos-hardware ------------------------------------------------------
# Omarchy's reputation for running on anything is ~35 scripts under
# install/hardware/, gated on DMI strings and PCI ids. We do not write those:
# nixos-hardware carries 439 machine modules maintained by people who own the
# machines. The installer picks the generic ones automatically; this section
# exists for the two things it deliberately will not pick.
say "${bold}Hardware modules${off}"

# The installer's own detector, verbatim -- not a second copy of the rules.
hw_mods=$("@hardwaremodules@" 2>/dev/null) || true
if [ -n "$hw_mods" ]; then
  say "  ${dim}Detected: $(printf '%s' "$hw_mods" | tr '\n' ' ')${off}"
fi

# NVIDIA, which the installer will not choose for you.
#
# The split is a device-ID RANGE, not a name: 0x1e00 and up (Turing onward)
# take the open driver, 0x1340..0x1e00 (Maxwell..Volta) need the legacy 580
# series. Omarchy draws the same line in bin/omarchy-hw-nvidia-gsp, and reads
# sysfs rather than lspci for a reason worth repeating: lspci reads PCI config
# space and resumes a runtime-suspended GPU to do it.
if [ -n "$dgpu_addr" ]; then
  nv_id=$(cat "$NIXARCHY_SYSFS_PCI/$dgpu_addr/device" 2>/dev/null || echo 0)
  if [ "$((nv_id))" -ge $((0x1e00)) ]; then
    finding "NVIDIA $nv_id takes the open driver" "$ok" "Turing or newer"
    snippet+=("  hardware.nvidia.open = true;")
  elif [ "$((nv_id))" -ge $((0x1340)) ]; then
    finding "NVIDIA $nv_id needs the legacy driver" "$warn" "Maxwell to Volta"
    snippet+=("  hardware.nvidia.package =")
    snippet+=("    config.boot.kernelPackages.nvidiaPackages.legacy_580;")
    notes+=("This GPU predates the open kernel modules. nvidiaPackages.legacy_580 is the last series that supports it, and it pins you to whatever kernel that driver builds against -- which is the usual reason a machine cannot follow linuxPackages_latest.")
  else
    finding "NVIDIA $nv_id is older than the 580 series" "$warn" "nouveau only"
    notes+=("Neither the open modules nor legacy_580 covers this card. nouveau is what is left, and Omarchy's own fix for it is to turn off hardware cursors -- cursor.no_hardware_cursors in the Hyprland config -- because the nouveau cursor plane corrupts under Wayland.")
  fi
  # The bus ids and the offload block are computed in the Graphics section
  # above; this only adds the module that goes with them.
  snippet+=("  # and in hosts/<name>/nixarchy-hardware.nix:")
  snippet+=("  #   inputs.nixos-hardware.nixosModules.common-gpu-nvidia")
fi

# The honest limit, said out loud rather than left for someone to discover.
#
# 412 of the 439 modules are machine-specific and key on DMI product strings
# with no machine-readable table anywhere, so nothing here matches them for
# you: importing dell-xps-13-9310 onto a 9315 is a machine that boots wrong in
# a way nobody traces back to us. And the database is not complete -- there are
# thirteen ThinkPad T14 modules and NO T15, and no ThinkBook at all -- so
# "find yours" and "there may not be one" are both true.
if [ -r /sys/class/dmi/id/product_name ]; then
  say "  ${dim}This machine reports itself as:${off}"
  say "    $(cat /sys/class/dmi/id/sys_vendor 2>/dev/null) $(cat /sys/class/dmi/id/product_name 2>/dev/null)"
  say "  ${dim}Search that at github.com/NixOS/nixos-hardware and add any match"
  say "  to hosts/<name>/nixarchy-hardware.nix. Many machines have no module,"
  say "  and the generic ones above are then the whole story.${off}"
fi
say ""

# ---- what a laptop or a shared machine will want to know ----------------
say "${bold}Worth turning on${off}"
if [ -d /sys/class/bluetooth ] && [ -n "$(ls -A /sys/class/bluetooth 2>/dev/null)" ]; then
  finding "This machine has Bluetooth" "$ok" "nixarchy enables the service"
else
  say "  ${dim}No Bluetooth radio here; nixarchy enables the service anyway,"
  say "  which costs nothing on a machine without one.${off}"
fi

# The input group is the one thing upstream's installer does that needs a name,
# and the module cannot guess it -- so the doctor is where a user finds out.
if id -nG 2>/dev/null | tr ' ' '\n' | grep -qx input; then
  finding "You are in the input group" "$ok" "dictation and controllers can read their devices"
else
  finding "You are not in the input group" "$warn" ""
  say "     Omarchy's dictation tools and controllers need it. nixarchy adds"
  say "     it for the user you name:"
  say "       programs.nixarchy.user = \"${USER:-$(id -un)}\";"
fi
say ""

say "  ${dim}programs.nixarchy.browserThemeUser = \"${USER:-$(id -un)}\" tints Chromium with"
say "  the current theme. Off by default: it hands that user the browsers'"
say "  policy directories, which on a shared machine is policy for everyone."
say "  Light and dark already follow the theme without it.${off}"

case "$(basename "${SHELL:-unknown}")" in
  bash | zsh | fish)
    finding "Omarchy's shell chain covers $(basename "${SHELL:-unknown}")" "$ok" ""
    ;;
  *)
    finding "Your shell is $(basename "${SHELL:-unknown}")" "$warn" ""
    say "     The chain reaches bash, zsh and fish. You would keep the menus"
    say "     and the desktop, and lose the aliases and functions."
    ;;
esac

# devenv, and specifically the rebuild-vs-session gap the README documents.
# The hook line lands in /etc/bashrc (or /etc/zshrc, or fish's config) at
# rebuild time; a shell that was already open when that happened has neither
# read it nor picked up the package. The symptom is `cd` into a project doing
# nothing at all, which reads as devenv being broken rather than as the
# session being older than the configuration.
#
# This runs in its own process, so it cannot see whether the parent shell has
# the hook function defined. What it CAN see is the pair that actually
# disagrees: the rc the current system installed, against the PATH this
# session inherited.
devenv_rc=""
case "$(basename "${SHELL:-unknown}")" in
  bash) devenv_rc=/etc/bashrc ;;
  zsh) devenv_rc=/etc/zshrc ;;
  fish) devenv_rc=/etc/fish/config.fish ;;
esac
if [ -n "$devenv_rc" ] && [ -r "$devenv_rc" ] && grep -q 'devenv hook' "$devenv_rc"; then
  if command -v devenv >/dev/null 2>&1; then
    finding "devenv activates in $(basename "${SHELL:-unknown}")" "$ok" "cd into a devenv allow'ed project"
  else
    finding "devenv is selected but not on this session's PATH" "$warn" ""
    say "     ${devenv_rc} has the activation hook, so the rebuild landed."
    say "     This shell started before it. Log out and back in; until then"
    say "     cd into a project does nothing and says nothing."
    notes+=("devenv is in your configuration but not in this session. The hook is guarded, so a stale shell stays silent rather than erroring at every prompt -- which also means nothing tells you to log out. This is that.")
  fi
fi
say ""

# ---- prebuilt binaries in the one place this can honestly look -----------
# The scope is ~/.local/bin and nothing else, because that is where pipx, uv,
# npm -g and "curl | install" put user-installed binaries -- and because a
# claim to have scanned every venv and node_modules on the machine would be
# false. The narrow scope is stated in the output either way, with the arg
# form as the escape: `nixarchy-doctor <path>` reaches what this does not.
#
# The directory is a variable for the same reason NIXARCHY_SYSFS_PCI is: no
# CI machine has a broken wheel in its real ~/.local/bin, so the check pins
# the scope at a fixture or these branches are never exercised.
say "${bold}Prebuilt binaries${off}"
: "${NIXARCHY_LDD_SCAN:=$HOME/.local/bin}"
elf_seen=0 elf_broken=0
if [ -d "$NIXARCHY_LDD_SCAN" ]; then
  for f in "$NIXARCHY_LDD_SCAN"/*; do
    [ -f "$f" ] || continue
    case "$(head -c4 "$f" 2>/dev/null | od -An -tx1 | tr -d ' \n')" in
      7f454c46) ;;
      *) continue ;;
    esac
    elf_seen=$((elf_seen + 1))
    link_check "$f" ""
    elf_broken=$((elf_broken + LINK_BAD))
  done
fi
if [ "$elf_seen" -eq 0 ]; then
  say "  ${dim}No ELF binaries in ${NIXARCHY_LDD_SCAN/#$HOME/\~}, the one place this looks."
  say "  A pip wheel or an npm module elsewhere is out of its sight -- ask about"
  say "  one directly:  nixarchy-doctor <path-or-command>${off}"
elif [ "$elf_broken" -eq 0 ]; then
  finding "All $elf_seen prebuilt binaries in ${NIXARCHY_LDD_SCAN/#$HOME/\~} find their libraries" "$ok" ""
  say "  ${dim}Only that directory was scanned. For a venv or a node module:"
  say "  nixarchy-doctor <path-or-command>${off}"
else
  notes+=("A binary in ${NIXARCHY_LDD_SCAN/#$HOME/\~} cannot find a shared library. The runtime error it produces -- 'cannot open shared object file' -- names the library and never the fix; the fix is programs.nix-ld.libraries, printed above.")
fi
say ""

for unit in docker.service NetworkManager.service; do
  # Docker's default here is ROOTLESS, so the system docker.service is off on a
  # stock machine and its absence says nothing. The daemon is a *user* unit of
  # the same name; without this arm the doctor reported "docker is off here" on
  # every correctly configured desktop.
  # XDG_RUNTIME_DIR first, and it is not belt-and-braces: `systemctl --user`
  # with no user bus to talk to is a host-environment read whose answer depends
  # on whether a session exists, which is exactly the kind of thing that makes
  # a check pass on one runner and fail on the next. A rootless daemon only
  # means anything where there IS a user session.
  if [ "$unit" = docker.service ] && [ -n "${XDG_RUNTIME_DIR:-}" ] \
     && systemctl --user is-enabled docker.service >/dev/null 2>&1; then
    continue
  fi
  if ! systemctl is-enabled "$unit" >/dev/null 2>&1; then
    say "  ${dim}${unit%.service} is off here; nixarchy defaults it on but defers to you.${off}"
  fi
done
say ""

# ---- what you already have -----------------------------------------------
# The question nixarchy could not answer before: of the applications Omarchy
# offers, which are already on this machine?
#
# It matters in both directions. Selecting one you already have writes a second
# declaration for something your own configuration installs -- harmless in Nix,
# but confusing, and the Install menu used to offer it as though you had
# nothing. And a NixOS user evaluating this repo mostly wants to know how much
# of it they would be adopting versus already running.
#
# Answered by looking for the command on PATH, which is the same evidence the
# menu uses, so what this prints and what the menu dims agree. The table is
# generated at build time from data/apps.nix.
say "${bold}Omarchy apps you already have${off}"
already=()
while IFS=$'\t' read -r binary label; do
  [ -n "$binary" ] || continue
  if command -v "$binary" >/dev/null 2>&1; then
    already+=("$label")
  fi
done <<'APPS'
@apps@
APPS

if [ ${#already[@]} -gt 0 ]; then
  say "  ${dim}${#already[@]} of them, and nixarchy will not install a second copy:${off}"
  printf '    %s\n' "${already[@]}"
  say ""
  say "  ${dim}Their Install rows show dimmed rather than offering to add what you"
  say "  already run. Selecting one anyway is allowed -- it just means nixarchy"
  say "  manages it too, and your own declaration still wins.${off}"
else
  say "  ${dim}None of them, so nothing here overlaps with what you run today.${off}"
fi
say ""

# ---- a plugin of ours standing behind one of yours (#959) ----------------
# Only ever reports on a machine that ALREADY runs nixarchy: it reads the
# manifest activation writes, and prints nothing when there is none. That
# silence is deliberate -- doctor's primary reader has never had nixarchy
# installed and must not be shown a section about it.
#
# The failure this exists for: a real directory at a declared plugin's id is
# left alone, correctly, because it may be a working copy. When it is a clone
# of the SAME plugin we ship, it holds its version through every pin bump, and
# the only signal was one line in the activation journal. On razer that meant a
# green deploy of plugin 0.3.0 running 0.2.0.
#
# VERSIONS, not commits, and that is a real limit rather than a shortcut. There
# is no commit to compare: the module has a store path, and the revision lives
# in the flake lock. Both sides carry a manifest.json version already, it needs
# no git and no network, and a shallow clone answers as well as a full one.
# What it cannot do is tell two diverged branches apart at the same version --
# it says "same version", never "identical".
#
# It reports and does not decide. A clone NEWER than ours is somebody working,
# not a fault: a rule that moved it aside would have destroyed 28 commits on
# this maintainer's own machine.
plugin_manifest="$config_home/omarchy/plugins/.nixarchy-managed"
if [ -f "$plugin_manifest" ] && grep -q '^!' "$plugin_manifest" 2>/dev/null; then
  said_plugin_header=no
  while IFS=$'\t' read -r marked ourver; do
    case "$marked" in !?*) ;; *) continue ;; esac
    pid=${marked#!}
    pdir="$config_home/omarchy/plugins/$pid"
    [ -d "$pdir" ] || continue

    if [ "$said_plugin_header" = no ]; then
      say "${bold}Plugins of yours that nixarchy is not replacing${off}"
      said_plugin_header=yes
    fi

    yourver=$(jq -r '.version // "?"' "$pdir/manifest.json" 2>/dev/null || echo "?")

    if [ "$yourver" = "?" ] || [ "$ourver" = "?" ]; then
      finding "$pid" "$dim" "your own directory. nixarchy declares this id and is not managing it."
      notes+=("$pid: a directory of yours stands in for a plugin nixarchy declares, so it will not follow a pin bump.")
    elif [ "$yourver" = "$ourver" ]; then
      finding "$pid" "$dim" "yours and nixarchy's are both $yourver."
      notes+=("$pid: the same version today, and it will NOT follow the next pin bump -- the drift starts silently, with nothing to see.")
    elif [ "$(printf '%s\n%s\n' "$yourver" "$ourver" | sort -V | tail -1)" = "$yourver" ]; then
      finding "$pid" "$ok" "yours is $yourver, newer than nixarchy's $ourver. Nothing to do."
    else
      finding "$pid" "$warn" "yours is $yourver; nixarchy ships $ourver."
      say "     nixarchy is not replacing your directory, so this machine runs $yourver."
      say "     If you did not mean to keep it:"
      say "       ${bold}mv $pdir $pdir.mine${off}"
      say "       ${bold}systemctl --user restart home-manager-$USER${off}"
    fi
  done < "$plugin_manifest"
  [ "$said_plugin_header" = yes ] && say ""
fi

# ---- the snippet ---------------------------------------------------------
say "${bold}Add this to your configuration${off}"
say ""
say "  programs.nixarchy.enable = true;"
if [ ${#snippet[@]} -gt 0 ]; then
  printf '%s\n' "${snippet[@]}"
fi
say ""
say "  ${dim}# and, for the user who will run the desktop:${off}"
say "  home-manager.users.<you> = {"
say "    imports = [ inputs.nixarchy.homeManagerModules.nixarchy ];"
say "    programs.nixarchy.enable = true;"
say "  };"
say ""

if [ ${#notes[@]} -gt 0 ]; then
  say "${bold}Worth knowing${off}"
  for n in "${notes[@]}"; do
    say "  - $n"
  done
  say ""
fi

say "${dim}Nixarchy also adds two binary caches. Without them, enabling it means"
say "compiling a compositor. programs.nixarchy.binaryCaches = false to decline.${off}"
say ""
