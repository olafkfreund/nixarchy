#!/usr/bin/env bash
# Try nixarchy in a virtual machine, from any Linux, with no Nix installed.
#
# Why: installer/AGENTS.md#try-nixarchy-sh
#
#   ./try-nixarchy.sh            download the net image and install into a VM
#   ./try-nixarchy.sh --full     refused: the full image is gone
#   ./try-nixarchy.sh --boot     boot what you already installed
#   ./try-nixarchy.sh --fresh    wipe the disk and install again
#   ./try-nixarchy.sh --image    boot the release's ready-to-boot VM image
#   ./try-nixarchy.sh --help     the rest
#
# Needs qemu and curl from your distribution, and nothing else. `nix run
# github:olafkfreund/nixarchy#try` is the better front door if you HAVE nix --
# it resolves the image from the commit you asked for rather than from the
# latest release, and this script cannot.
set -uo pipefail

REPO=${NIXARCHY_REPO:-olafkfreund/nixarchy}
# /releases rather than /releases/latest: see installer/try.sh. Releases
# are pre-releases until verified on hardware, and /releases/latest hides
# those, so it would 404 on a repo whose only releases are experimental.
API=${NIXARCHY_API:-https://api.github.com/repos/$REPO/releases?per_page=1}
WORK=${NIXARCHY_TRY_DIR:-$PWD}
DISK="$WORK/nixarchy-try.qcow2"
VARS="$WORK/OVMF_VARS.fd"
DISK_GB=${NIXARCHY_TRY_DISK:-64}
# Keep equal to installer/install.sh's MIN_DISK_GIB; checks.try-nixarchy compares them.
MIN_DISK_GB=32
MEM_MB=${NIXARCHY_TRY_MEM:-8192}
CPUS=${NIXARCHY_TRY_CPUS:-4}

bold=$(printf '\033[1m'); dim=$(printf '\033[2m')
red=$(printf '\033[31m'); off=$(printf '\033[0m')
say() { printf '%s\n' "$*"; }
die() { printf '%s%s%s\n' "$red" "$*" "$off" >&2; exit 1; }

boot_only=false fresh=false image=false
while (($#)); do
  case "$1" in
    --full) die "The full image is gone. Run without --full for the network image." ;;
    --boot) boot_only=true; shift ;;
    --fresh) fresh=true; shift ;;
    --image) image=true; shift ;;
    --memory) MEM_MB=${2:?--memory needs a number in MB}; shift 2 ;;
    -h | --help)
      sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'
      say ""
      say "Environment: NIXARCHY_TRY_DIR (where the disk and image live),"
      say "  NIXARCHY_TRY_MEM (MB, default $MEM_MB), NIXARCHY_TRY_DISK (GB,"
      say "  default $DISK_GB), NIXARCHY_TRY_CPUS (default $CPUS)."
      exit 0
      ;;
    *) die "Unknown option: $1 -- try --help" ;;
  esac
done
if $image; then
  { $boot_only || $fresh; } && die "--image boots its own disk; --boot and --fresh act on the install disk.
Use --image alone. To download the image again, delete $WORK/nixarchy-vm.qcow2."
  # Its own disk and firmware variables, never the install disk's.
  DISK="$WORK/nixarchy-vm.qcow2" VARS="$WORK/nixarchy-vm-OVMF_VARS.fd"
fi
[[ $DISK_GB =~ ^[0-9]+$ ]] || die "NIXARCHY_TRY_DISK=$DISK_GB must be a whole number of GB."
# --boot creates no disk, so the creation size cannot refuse it.
$boot_only || $image || (( DISK_GB >= MIN_DISK_GB )) || die "NIXARCHY_TRY_DISK=$DISK_GB is under the installer's $MIN_DISK_GB GB minimum."

# ---------------------------------------------------------------------------
# Refuse early, in sentences, naming the number and the way out.
# ---------------------------------------------------------------------------

# Named per distribution because "install qemu" is not one command anywhere,
# and a person who has to search for it is a person who stops here.
need() {
  command -v "$1" >/dev/null 2>&1 && return 0
  say "${red}$1 is not installed.${off}"
  say ""
  say "  Debian/Ubuntu   sudo apt install $2"
  say "  Fedora          sudo dnf install $3"
  say "  Arch            sudo pacman -S $4"
  say "  openSUSE        sudo zypper install $3"
  exit 1
}
need qemu-system-x86_64 qemu-system-x86 qemu-system-x86 qemu-full
need qemu-img qemu-utils qemu-img qemu-full
need curl curl curl curl
need sha256sum coreutils coreutils coreutils
if $image; then need zstd zstd zstd zstd; fi

# UEFI firmware, which every distribution puts somewhere different and none of
# them puts on PATH. The machine boots UEFI-only -- systemd-boot, an ESP -- so
# without this there is nothing to find the bootloader the installer writes.
#
# Overridable, because a distribution this list has not met -- or firmware
# built by hand -- is a worse reason to stop than a missing package.
OVMF_CODE=${NIXARCHY_TRY_OVMF_CODE:-} OVMF_VARS=${NIXARCHY_TRY_OVMF_VARS:-}
[ -n "$OVMF_CODE" ] && [ -n "$OVMF_VARS" ] || for pair in \
  "/usr/share/OVMF/OVMF_CODE_4M.fd:/usr/share/OVMF/OVMF_VARS_4M.fd" \
  "/usr/share/OVMF/OVMF_CODE.fd:/usr/share/OVMF/OVMF_VARS.fd" \
  "/usr/share/edk2/ovmf/OVMF_CODE.fd:/usr/share/edk2/ovmf/OVMF_VARS.fd" \
  "/usr/share/edk2/x64/OVMF_CODE.4m.fd:/usr/share/edk2/x64/OVMF_VARS.4m.fd" \
  "/usr/share/edk2-ovmf/x64/OVMF_CODE.fd:/usr/share/edk2-ovmf/x64/OVMF_VARS.fd" \
  "/usr/share/qemu/ovmf-x86_64-code.bin:/usr/share/qemu/ovmf-x86_64-vars.bin"; do
  c=${pair%%:*}; v=${pair##*:}
  if [ -r "$c" ] && [ -r "$v" ]; then OVMF_CODE=$c; OVMF_VARS=$v; break; fi
done
if [ -z "$OVMF_CODE" ]; then
  say "${red}No UEFI firmware (OVMF) found.${off}"
  say ""
  say "nixarchy installs UEFI-only, so a BIOS VM has nothing to boot."
  say ""
  # NixOS keeps OVMF in the store, not /usr/share, so the search above finds
  # nothing on the one distribution that has a better answer anyway. Sending a
  # NixOS user to `apt install ovmf` is the least useful thing this could say.
  if [ -e /etc/NIXOS ] || command -v nix >/dev/null 2>&1; then
    say "${bold}You have nix. Use the front door instead -- it needs none of this:${off}"
    say ""
    say "  nix run github:$REPO#try"
    say ""
    say "It resolves the image from the commit you ask for, brings its own"
    say "qemu and firmware, and refuses in sentences the way this does."
  else
    say "  Debian/Ubuntu   sudo apt install ovmf"
    say "  Fedora          sudo dnf install edk2-ovmf"
    say "  Arch            sudo pacman -S edk2-ovmf"
    say "  openSUSE        sudo zypper install qemu-ovmf-x86_64"
  fi
  exit 1
fi

# KVM is a warning, not a refusal: it still runs without it, several times
# slower. Saying nothing would leave somebody wondering why an install that
# takes minutes here is taking an hour for them.
ACCEL="tcg" CPUOPT="max"
if [ -w /dev/kvm ]; then
  ACCEL="kvm" CPUOPT="host"
elif [ -e /dev/kvm ]; then
  say "${bold}/dev/kvm exists but is not writable by you.${off}"
  say "  Usually: sudo usermod -aG kvm $USER   (then log out and back in)"
  say "  Continuing without it -- expect this to be several times slower."
  say ""
else
  say "${bold}No /dev/kvm on this machine.${off}"
  say "  A VM inside a VM often has none. Continuing without it, slowly."
  say ""
fi

# Memory. The installer builds a system; 4 GB is where it starts to struggle
# and 2 GB is where it fails in ways that look like something else.
total_mb=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo 2>/dev/null || echo 0)
if [ "$total_mb" -gt 0 ] && [ "$MEM_MB" -gt $((total_mb - 1024)) ]; then
  die "Asked for ${MEM_MB}MB of guest memory; this machine has ${total_mb}MB.
Leave at least 1GB for the host: --memory $((total_mb - 2048))"
fi
[ "$MEM_MB" -lt 3072 ] && say "${bold}${MEM_MB}MB is below the 4GB the install wants. Expect trouble.${off}"

mkdir -p "$WORK" || die "Cannot write to $WORK"
avail_gb=$(df -BG --output=avail "$WORK" 2>/dev/null | tail -1 | tr -dc '0-9')
avail_gb=${avail_gb:-0}
image_gb=2
want_gb=$((DISK_GB + image_gb))
if ! $boot_only && [ "$avail_gb" -gt 0 ] && [ "$avail_gb" -lt "$want_gb" ]; then
  die "$WORK has ${avail_gb}GB free; this needs about ${want_gb}GB (a ${DISK_GB}GB
disk plus the image). Set NIXARCHY_TRY_DIR to somewhere with room."
fi

# ---------------------------------------------------------------------------
# The image
# ---------------------------------------------------------------------------

run_vm() {
  local -a args=(
    -machine "q35,accel=$ACCEL" -cpu "$CPUOPT"
    -m "$MEM_MB" -smp "$CPUS"
    -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE"
    -drive "if=pflash,format=raw,file=$VARS"
    -drive "file=$DISK,if=none,id=target,format=qcow2"
    -device "virtio-blk-pci,drive=target,serial=nixarchy-try-no-nix"
    -netdev "user,id=n0" -device "virtio-net-pci,netdev=n0"
    -device virtio-vga -device qemu-xhci -device usb-tablet
    -name "nixarchy"
  )
  [ -n "${1:-}" ] && args+=(-cdrom "$1" -boot order=d)
  # No display is not a failure: serve the screen over VNC rather than dying,
  # which is what a headless host or an ssh session needs.
  if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
    args+=(-display "gtk" )
  else
    say "${bold}No display. Serving the VM over VNC on 127.0.0.1:5900.${off}"
    say "  Connect with any VNC client, e.g.  vncviewer 127.0.0.1:5900"
    say ""
    args+=(-display "vnc=127.0.0.1:0")
  fi
  say "${dim}qemu-system-x86_64 ${args[*]}${off}"
  say ""
  qemu-system-x86_64 "${args[@]}"
}

# A fresh copy of the firmware variables per disk: they hold the boot entries
# the installer writes, and a read-only or shared VARS file loses them.
[ -f "$VARS" ] || cp "$OVMF_VARS" "$VARS"

if $boot_only; then
  [ -f "$DISK" ] || die "No $DISK to boot. Run without --boot to install first."
  say "${bold}Booting the machine you installed.${off}"
  run_vm ""
  exit $?
fi

if $fresh && [ -f "$DISK" ]; then
  rm -f "$DISK" "$VARS"
  cp "$OVMF_VARS" "$VARS"
  say "Wiped $DISK."
fi

if ! $image && [ -f "$DISK" ]; then
  info=$(qemu-img info "$DISK" 2>/dev/null) || info=""
  bytes=$(printf '%s\n' "$info" | sed -n 's/^[[:space:]]*virtual size:.*(\([0-9][0-9]*\) bytes).*$/\1/p' | head -1)
  if [[ $bytes =~ ^[0-9]+$ ]] && (( bytes < MIN_DISK_GB * 1024 * 1024 * 1024 )); then
    die "$DISK is $((bytes / 1024 / 1024 / 1024)) GB, under the installer's $MIN_DISK_GB GB minimum. --fresh wipes it and creates a $DISK_GB GB disk.
  --boot   start the machine you installed into it
  --fresh  wipe it and install again"
  fi
  die "$DISK already exists.
  --boot   start the machine you installed into it
  --fresh  wipe it and install again"
fi

if $image && [ -f "$DISK" ]; then
  say "${bold}Booting the VM image already here, $DISK.${off}"
  say "  Delete it to download a fresh one."
  run_vm ""
  exit $?
fi

say "${bold}Finding the latest nixarchy release...${off}"
json=$(curl -fsSL "$API") || die "Could not reach $API. Are you online?"
tag=$(printf '%s' "$json" | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -1)
[ -n "$tag" ] || die "Could not read a release tag from $API."
say "  $tag"

base="https://github.com/$REPO/releases/download/$tag"
fetch() {
  local name=$1
  [ -f "$WORK/$name" ] && { say "  have $name"; return 0; }
  say "  downloading $name"
  curl -fL --progress-bar -o "$WORK/$name.part" "$base/$name" ||
    die "Download failed: $base/$name"
  mv "$WORK/$name.part" "$WORK/$name"
}

# --image: every part SHA256SUMS-vm names, each verified, then the joined
# file verified too -- parts that each match can still be the wrong image.
if $image; then
  rm -f "$WORK/SHA256SUMS-vm" "$VARS"
  fetch SHA256SUMS-vm
  sums="$WORK/SHA256SUMS-vm"
  want_of() { awk -v name="$1" '$2 == name || $2 == "*" name { print $1 }' "$sums"; }
  # Names become paths and URLs, so only plain file names are accepted.
  joined=$(awk '{ n = $2; sub(/^\*/, "", n) } n ~ /^[A-Za-z0-9._-]+\.qcow2\.zst$/ { print n }' "$sums" | head -1)
  parts=$(awk '{ n = $2; sub(/^\*/, "", n) } n ~ /^[A-Za-z0-9._-]+\.qcow2\.zst\.part-[a-z]+$/ { print n }' "$sums" | sort)
  [ -n "$joined" ] && [ -n "$parts" ] || die "SHA256SUMS-vm names no image and parts; refusing the image."
  while IFS= read -r p; do
    if [ -f "$WORK/$p" ] && [ "$(sha256sum "$WORK/$p" | cut -d' ' -f1)" = "$(want_of "$p")" ]; then
      say "  have $p"; continue
    fi
    say "  downloading $p"
    curl -fL --progress-bar -o "$WORK/$p.tmp" "$base/$p" || {
      rm -f "$WORK/$p.tmp"
      die "Part $p, named in SHA256SUMS-vm, could not be downloaded:
  $base/$p
The image is incomplete without it, so nothing was joined or booted."
    }
    [ "$(sha256sum "$WORK/$p.tmp" | cut -d' ' -f1)" = "$(want_of "$p")" ] || {
      rm -f "$WORK/$p.tmp"
      die "$p does not match SHA256SUMS-vm, so it was deleted. Run this again;
if it fails a second time, say so on the issue tracker."
    }
    mv "$WORK/$p.tmp" "$WORK/$p"
  done <<<"$parts"
  rm -f "$WORK/$joined.tmp"
  while IFS= read -r p; do
    cat "$WORK/$p" >>"$WORK/$joined.tmp" || die "Could not join $p."
  done <<<"$parts"
  if [ "$(sha256sum "$WORK/$joined.tmp" | cut -d' ' -f1)" != "$(want_of "$joined")" ]; then
    rm -f "$WORK/$joined.tmp"
    while IFS= read -r p; do rm -f "$WORK/$p"; done <<<"$parts"
    die "The joined image does not match SHA256SUMS-vm, though every part did.
It and its parts were deleted. If this repeats, say so on the issue tracker."
  fi
  say "${bold}Checksums verified; decompressing to $DISK...${off}"
  zstd -d -q -f -o "$DISK.tmp" "$WORK/$joined.tmp" || {
    rm -f "$DISK.tmp" "$WORK/$joined.tmp"
    die "Decompressing the image failed; nothing was booted."
  }
  rm -f "$WORK/$joined.tmp"
  mv -n "$DISK.tmp" "$DISK"
  # Another launch published first: boot that disk, not a second copy over it.
  rm -f "$DISK.tmp"
  # Fresh firmware variables for a new image.
  cp "$OVMF_VARS" "$VARS"
  say "${bold}Starting the VM image.${off} Its first boot asks for your user."
  run_vm ""
  exit $?
fi

fetch SHA256SUMS
iso="nixarchy-$tag-net.iso"
fetch "$iso"

# Verified against the release's own checksums. A truncated download does not
# announce itself -- it boots halfway and fails as something else entirely.
say "${bold}Checking the image against the release's checksums...${off}"
# Asserted as an explicit ": OK" for this exact file, rather than by the exit
# status of a pipeline. `sha256sum -c ... | grep "$iso"` matches the FAILED
# line just as happily as the OK one, and only refuses at all because pipefail
# happens to carry sha256sum's status out of the pipe -- which is one `set`
# away from silently accepting a corrupt image.
verdict=$(cd "$WORK" && sha256sum -c --ignore-missing SHA256SUMS 2>/dev/null |
  grep -F "$iso:" || true)
case "$verdict" in
  *": OK") say "  $verdict" ;;
  *)
    die "$iso does not match the published checksum.

  ${verdict:-it is not listed in SHA256SUMS at all}

Delete $WORK/$iso and run this again. If it fails a second time, say so on
the issue tracker rather than booting it -- a mismatch is either a truncated
download or an image that is not the one the release published."
    ;;
esac
say ""

qemu-img create -f qcow2 "$DISK" "${DISK_GB}G" >/dev/null ||
  die "Could not create $DISK"

say "${bold}Starting the installer.${off}"
say "  The net image downloads the desktop as it installs, so this VM needs"
say "  the network it already has through qemu's user networking."
say "  When the install finishes, close the window and run:  $0 --boot"
say ""
run_vm "$WORK/$iso"
