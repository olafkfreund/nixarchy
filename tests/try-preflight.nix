{
  pkgs,
  tryScript,
  tryApp,
}:
# The `try` front door's preflight, driven with an environment that lies.
#
# `nix run .#try` is the first thing a stranger types, on a machine nobody
# here has seen: no /dev/kvm, or /dev/kvm without the group; too little RAM;
# a dry-run that says "source build" because a cache prompt was declined; a
# qcow2 left behind by a ctrl-C. Each of those must produce a sentence naming
# the number measured and the way out -- and a preflight nobody has seen fail
# is a preflight nobody knows works, so every refusal below is exercised
# here, cheaply, with the same stub idiom tests/installer-store-space.nix
# uses against a lying df.
#
# No VM is booted and no network is touched: every asserted path exits before
# the script would reach nix or qemu. What this deliberately cannot prove --
# that the qemu invocation itself brings up a bootable UEFI window -- is the
# same class of gap microvm-template documents: the happy path needs a
# machine with KVM and a display, which a sandboxed derivation is not.
#
# Two layers:
#   1. the probe functions, sourced from installer/try.sh raw
#      (NIXARCHY_TRY_SOURCED=1 stops main) and fed stubbed TRY_* paths and a
#      lying df;
#   2. the BUILT app end to end -- which also makes the check depend on the
#      package, so "the app evaluates and its script passes shellcheck"
#      (writeShellApplication's own checkPhase) is asserted by construction.
pkgs.runCommand "nixarchy-try-preflight" { nativeBuildInputs = [ pkgs.zstd ]; } ''
  test -x ${tryApp}/bin/nixarchy-try

  cp ${tryScript} try.sh
  cat > t.sh <<'EOF'
  set -u
  NIXARCHY_TRY_SOURCED=1
  . ./try.sh

  fails=0
  ok() { echo "  ok      $1"; }
  no() { echo "  FAILED  $1"; [ -s msg ] && sed 's/^/            /' msg; fails=$((fails + 1)); }

  # ---- KVM: existence is not the answer; openability is -------------------
  [ "$(TRY_KVM_DEV=/does/not/exist detect_kvm)" = none ] \
    && ok "no /dev/kvm -> none" || no "no /dev/kvm -> none"
  touch kvmfile && chmod 000 kvmfile
  [ "$(TRY_KVM_DEV=$PWD/kvmfile detect_kvm)" = nogroup ] \
    && ok "unopenable /dev/kvm -> nogroup" || no "unopenable /dev/kvm -> nogroup"
  chmod 600 kvmfile
  [ "$(TRY_KVM_DEV=$PWD/kvmfile detect_kvm)" = kvm ] \
    && ok "openable /dev/kvm -> kvm" || no "openable /dev/kvm -> kvm"

  explain_kvm none 2>msg
  grep -q 'SLOWER' msg && grep -q 'real hardware is not' msg \
    && ok "TCG fallback is loud, and blames the VM not nixarchy" \
    || no "TCG fallback is loud, and blames the VM not nixarchy"
  explain_kvm nogroup 2>msg
  grep -q "kvm' group" msg && grep -q 'usermod -aG kvm' msg \
    && ok "group refusal names the group and the command" \
    || no "group refusal names the group and the command"

  # ---- RAM: refuse with numbers, never OOM mid-boot -----------------------
  printf 'MemTotal: 4096 kB\nMemAvailable: %s kB\n' $((2048 * 1024)) > meminfo
  if TRY_MEMINFO=$PWD/meminfo check_ram 8192 2>msg; then
    no "2 GB free vs 8 GB wanted refuses"
  else
    grep -q '2048 MB' msg && grep -q '8192 MB' msg && grep -q -- '--memory' msg \
      && ok "RAM refusal carries both numbers and the way out" \
      || no "RAM refusal carries both numbers and the way out"
  fi
  if TRY_MEMINFO=$PWD/meminfo check_ram 1024 2>msg; then
    ok "2 GB free vs 1 GB wanted proceeds"
  else
    no "2 GB free vs 1 GB wanted proceeds"
  fi
  # Tolerance: a meminfo it cannot read must not invent a refusal.
  : > meminfo
  if TRY_MEMINFO=$PWD/meminfo check_ram 8192 2>msg; then
    ok "unreadable meminfo proceeds"
  else
    no "unreadable meminfo proceeds"
  fi

  # ---- disk: a lying df, exactly as installer-store-space does ------------
  df() { printf 'Type Avail\n%s %sM\n' "$FS" "$AVAIL"; }
  FS=tmpfs AVAIL=999999
  if check_disk /somewhere 100 "the target disk" 2>msg; then
    no "tmpfs refuses however much df claims"
  else
    grep -q 'RAM, not disk' msg \
      && ok "tmpfs refusal says RAM, not disk" \
      || no "tmpfs refusal says RAM, not disk"
  fi
  FS=ext4 AVAIL=100
  if check_disk /somewhere 24576 "the target disk" 2>msg; then
    no "100 MB free vs 24576 MB needed refuses"
  else
    grep -q '24576 MB' msg && grep -q '100 MB' msg \
      && ok "disk refusal carries both numbers" \
      || no "disk refusal carries both numbers"
  fi
  FS=ext4 AVAIL=999999
  if check_disk /somewhere 24576 "the target disk" 2>msg; then
    ok "room on a real filesystem proceeds"
  else
    no "room on a real filesystem proceeds"
  fi
  unset -f df

  # ---- the flakeref the image comes from ----------------------------------
  [ "$(resolve_ref abc123)" = "github:olafkfreund/nixarchy/abc123" ] \
    && ok "a committed rev resolves to a pinned github ref" \
    || no "a committed rev resolves to a pinned github ref"
  if resolve_ref "" 2>msg; then
    no "a dirty build refuses to guess an image"
  else
    grep -q 'uncommitted' msg && grep -q 'github:olafkfreund/nixarchy#try' msg \
      && ok "a dirty build refuses, naming the published front door" \
      || no "a dirty build refuses, naming the published front door"
  fi

  # ---- the release fallback's parse, on a JSON shaped like the real one ---
  # An old release can carry both offline parts and a network image. The
  # network image is the only one this front door may select.
  cat > rel.json <<'P'
  { "tag_name": "v9.9.9-9",
    "assets": [
      { "name": "nixarchy-v9.9.9-9.iso.part-ab",
        "browser_download_url": "https://example.invalid/nixarchy-v9.9.9-9.iso.part-ab" },
      { "name": "nixarchy-v9.9.9-9.iso.part-aa",
        "browser_download_url": "https://example.invalid/nixarchy-v9.9.9-9.iso.part-aa" },
      { "name": "nixarchy-v9.9.9-9-net.iso",
        "browser_download_url": "https://example.invalid/nixarchy-v9.9.9-9-net.iso" },
      { "name": "SHA256SUMS",
        "browser_download_url": "https://example.invalid/SHA256SUMS" } ] }
  P
  [ "$(release_tag rel.json)" = "v9.9.9-9" ] \
    && ok "the release tag parses" || no "the release tag parses"
  [ "$(release_urls rel.json iso-net)" = "https://example.invalid/nixarchy-v9.9.9-9-net.iso" ] \
    && ok "an old release selects its network image" \
    || no "an old release selects its network image"
  [ "$(release_urls rel.json iso-net | wc -l)" -eq 1 ] \
    && ok "offline parts do not join the network image selection" \
    || no "offline parts do not join the network image selection"
  [ "$(release_urls rel.json sums)" = "https://example.invalid/SHA256SUMS" ] \
    && ok "the checksum file is found" || no "the checksum file is found"

  # A cached image still needs this run's checksum. The network is a stub;
  # stale cached sums must never be consulted.
  CACHE_DIR=$PWD/cache GH_API=https://example.invalid/api
  mkdir -p "$CACHE_DIR"
  printf aabb > complete.iso
  hash=$(sha256sum complete.iso | awk '{print $1}')
  printf '%s  nixarchy-v9.9.9-9-net.iso\n' "$hash" > fresh-sums
  check_disk() { :; }
  curl() {
    local url= out= next=false arg
    printf '%s\n' "$*" >> curl-args
    for arg in "$@"; do
      if [ "$next" = true ]; then out=$arg; next=false; continue; fi
      case "$arg" in -o) next=true ;; https://*) url=$arg ;; esac
    done
    case "$url" in
      */api) cp rel.json "$out" ;;
      */SHA256SUMS) [ "''${FAIL_SUMS:-false}" = true ] && return 1; cp fresh-sums "$out" ;;
      *-net.iso) [ "''${FAIL_IMAGE:-false}" = true ] && return 1; cat complete.iso ;;
      *) return 1 ;;
    esac
  }
  cp complete.iso "$CACHE_DIR/nixarchy-v9.9.9-9-net.iso"
  if path=$(fetch_release iso-net 2>msg) && [ "$path" = "$CACHE_DIR/nixarchy-v9.9.9-9-net.iso" ]; then
    ok "valid cache is hashed against fresh sums"
  else no "valid cache is hashed against fresh sums"; fi
  printf stale > "$CACHE_DIR/nixarchy-v9.9.9-9-net.iso"
  if path=$(fetch_release iso-net 2>msg) && cmp -s complete.iso "$path"; then
    ok "corrupt cache is deleted and replaced with verified bytes"
  else no "corrupt cache is deleted and replaced with verified bytes"; fi
  grep -F 'SHA256SUMS' curl-args > checksum-curl
  grep -F -- '-net.iso' curl-args > iso-curl
  grep -Fq -- "--proto =https --proto-redir =https" checksum-curl \
    && grep -Fq -- "--proto =https --proto-redir =https" iso-curl \
    && ok "checksum and ISO redirects stay on HTTPS" || no "checksum or ISO fetch permits HTTP"
  printf stale > "$CACHE_DIR/nixarchy-v9.9.9-9-net.iso"
  cp fresh-sums "$CACHE_DIR/SHA256SUMS"
  FAIL_SUMS=true
  if fetch_release iso-net >msg 2>&1; then no "stale sums never authorize a cached ISO"
  else ok "stale sums never authorize a cached ISO"; fi
  unset FAIL_SUMS
  printf '%s  other.iso\n' "$hash" > fresh-sums
  if fetch_release iso-net >msg 2>&1; then no "missing checksum entry refuses"
  else ok "missing checksum entry refuses"; fi
  printf '%s  nixarchy-v9.9.9-9-net.iso\n' "$hash" > fresh-sums
  FAIL_IMAGE=true
  if fetch_release iso-net >msg 2>&1; then no "failed replacement refuses"
  elif [ -e "$CACHE_DIR/nixarchy-v9.9.9-9-net.iso" ]; then no "failed replacement left corrupt cache"
  else ok "failed replacement removes corrupt cache"; fi
  unset FAIL_IMAGE

  # ---- the download-or-build decision, on plans nix really prints ---------
  cat > plan.build <<'P'
  these 431 derivations will be built:
    /nix/store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-nixarchy-v4.0.2.iso.drv
    /nix/store/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb-squashfs.img.drv
  P
  [ "$(classify_plan plan.build)" = build ] \
    && ok "an image in the build list -> build" || no "an image in the build list -> build"

  cat > plan.fetch <<'P'
  these 12 paths will be fetched (1.87 GiB download, 5.61 GiB unpacked):
    /nix/store/cccccccccccccccccccccccccccccccc-nixarchy-v4.0.2.iso
  P
  [ "$(classify_plan plan.fetch)" = "fetch (1.87 GiB download, 5.61 GiB unpacked)" ] \
    && ok "a fetch plan -> fetch, with nix's sizes" || no "a fetch plan -> fetch, with nix's sizes"

  : > plan.ready
  [ "$(classify_plan plan.ready)" = ready ] \
    && ok "an empty plan -> ready" || no "an empty plan -> ready"
  echo 'some other nix message entirely' > plan.noise
  [ "$(classify_plan plan.noise)" = ready ] \
    && ok "an unparseable plan -> ready, never a refusal" \
    || no "an unparseable plan -> ready, never a refusal"
  cat > plan.small <<'P'
  these 2 derivations will be built:
    /nix/store/dddddddddddddddddddddddddddddddd-something-tiny.drv
  P
  [ "$(classify_plan plan.small)" = ready ] \
    && ok "two stray drvs are not a source build" || no "two stray drvs are not a source build"

  [ "$(plan_unpacked_mb '(1.87 GiB download, 5.61 GiB unpacked)')" -ge 5744 ] \
    && ok "unpacked GiB parses into MB" || no "unpacked GiB parses into MB"

  # The real main path, ending at a QEMU argv stub rather than a VM.
  printf '#!/bin/sh\nprintf "%%s\\n" "$@" > qemu-args\n' > qemu-stub
  chmod +x qemu-stub
  QEMU=$PWD/qemu-stub QEMU_IMG=$(command -v true)
  OVMF_VARS=$PWD/ovmf-vars
  : > "$OVMF_VARS"
  : > "$DISK"
  detect_kvm() { echo none; }
  check_ram() { :; }
  check_disk() { :; }
  ( main --boot --vnc ) >main.out 2>&1
  grep -Fx 'virtio-blk-pci,drive=hd0,serial=nixarchy-try-target,bootindex=0' qemu-args >/dev/null \
    && ok "--boot passes the target serial to QEMU" || no "--boot lost the target serial"

  rm -f "$DISK" "$VARS"
  mkdir -p fixture/iso
  : > fixture/iso/test.iso
  resolve_ref() { echo fixture; }
  classify_plan() { echo ready; }
  nix() {
    printf '%s\n' "$*" >> nix-args
    case " $* " in
      *' --dry-run '*) : ;;
      *) echo "$PWD/fixture" ;;
    esac
  }
  # Its own TMPDIR, so a temp file the run leaves behind is visible: the
  # success path execs QEMU, and an exec'd shell never runs an EXIT trap (#1274).
  mkdir tmp-main
  ( TMPDIR=$PWD/tmp-main main --vnc ) >main.out 2>&1
  grep -Fq 'fixture#iso-net' nix-args \
    && ok "the default builds the network image" || no "the default did not select the network image"
  grep -Fx 'virtio-blk-pci,drive=hd0,serial=nixarchy-try-target,bootindex=1' qemu-args >/dev/null \
    && ok "install passes the target serial to QEMU" || no "install lost the target serial"
  [ -z "$(ls -A tmp-main)" ] \
    && ok "the dry-run's temp file is gone once QEMU is exec'd" \
    || no "the dry-run's temp file outlived the exec: $(ls -A tmp-main)"

  # ---- --image: every part verified, then the joined file -----------------
  # The release serves the parts and SHA256SUMS-vm, never the joined file.
  # Every refusal must come before QEMU, so qemu-args must not reappear.
  printf 'nixarchy vm disk %s\n' $(seq 400) > raw.qcow2
  mkdir good
  zstd -q -o good/nixarchy-v9.9.9-9-vm.qcow2.zst raw.qcow2
  (cd good && split -n 3 nixarchy-v9.9.9-9-vm.qcow2.zst nixarchy-v9.9.9-9-vm.qcow2.zst.part- \
    && sha256sum nixarchy-v9.9.9-9-vm.qcow2.zst.part-* nixarchy-v9.9.9-9-vm.qcow2.zst > SHA256SUMS-vm \
    && rm nixarchy-v9.9.9-9-vm.qcow2.zst)
  [ "$(ls good | wc -l)" -eq 4 ] || no "the image fixture is three parts and the sums"
  cat > rel-vm.json <<'P'
  { "tag_name": "v9.9.9-9",
    "assets": [
      { "name": "SHA256SUMS-vm",
        "browser_download_url": "https://example.invalid/SHA256SUMS-vm" } ] }
  P
  curl() {
    local url= dest= next=false arg
    for arg in "$@"; do
      if [ "$next" = true ]; then dest=$arg; next=false; continue; fi
      case "$arg" in -o) next=true ;; https://*) url=$arg ;; esac
    done
    case "$url" in
      */api) cp rel-vm.json "$dest" ;;
      *) [ -f "serve/''${url##*/}" ] || return 22; cp "serve/''${url##*/}" "$dest" ;;
    esac
  }
  reset_image() { rm -rf serve "$CACHE_DIR" "$IMAGE" qemu-args; cp -r good serve; }

  reset_image
  printf install > "$DISK"
  printf stale > "$IMAGE_VARS"
  printf pristine > "$OVMF_VARS"
  ( main --image --vnc ) >main.out 2>&1
  if cmp -s raw.qcow2 "$IMAGE" \
    && grep -Fx "id=hd0,if=none,format=qcow2,file=$IMAGE" qemu-args >/dev/null \
    && grep -Fx "if=pflash,format=raw,file=$IMAGE_VARS" qemu-args >/dev/null \
    && grep -Fx 'virtio-blk-pci,drive=hd0,serial=nixarchy-try-target,bootindex=0' qemu-args >/dev/null \
    && ! grep -Fq cdrom qemu-args \
    && [ "$(cat "$IMAGE_VARS")" = pristine ] && [ "$(cat "$DISK")" = install ]; then
    ok "a multipart image is verified, joined and booted alone with fresh vars"
  else cp main.out msg; no "a multipart image is verified, joined and booted alone with fresh vars"; fi

  reset_image; rm serve/nixarchy-v9.9.9-9-vm.qcow2.zst.part-ab
  if ( main --image --vnc ) >msg 2>&1; then no "a missing part refuses"
  elif grep -q 'part-ab, named in SHA256SUMS-vm, could not be downloaded' msg \
    && [ ! -e qemu-args ] && [ ! -e "$IMAGE" ]; then ok "a missing part refuses before QEMU"
  else no "a missing part refuses before QEMU"; fi

  reset_image; printf x >> serve/nixarchy-v9.9.9-9-vm.qcow2.zst.part-ab
  if ( main --image --vnc ) >msg 2>&1; then no "a corrupt part refuses"
  elif grep -q 'part-ab did not match SHA256SUMS-vm' msg \
    && [ ! -e qemu-args ] && [ ! -e "$IMAGE" ]; then ok "a corrupt part refuses before QEMU"
  else no "a corrupt part refuses before QEMU"; fi

  # Every part valid, the joined digest wrong: parts from two builds look so.
  reset_image
  sed -i "/qcow2.zst$/s/^[0-9a-f]*/$(printf other | sha256sum | cut -d' ' -f1)/" serve/SHA256SUMS-vm
  if ( main --image --vnc ) >msg 2>&1; then no "a wrong joined digest refuses"
  elif grep -q 'joined image did not match SHA256SUMS-vm, though every part did' msg \
    && [ ! -e qemu-args ] && [ ! -e "$IMAGE" ]; then ok "a wrong joined digest refuses before QEMU"
  else no "a wrong joined digest refuses before QEMU"; fi
  # The built app below runs in this directory and must find no disks.
  rm -f "$DISK" "$VARS" "$IMAGE" "$IMAGE_VARS"

  exit $fails
  EOF
  echo "--- probe functions, against a stubbed environment"
  bash t.sh

  # ---- the built app end to end, on its refusal paths ---------------------
  # Each exits before nix or qemu would run, so no network and no KVM are
  # needed here -- which is the point: these are the paths a sandbox CAN see.
  echo "--- the built app"
  app=${tryApp}/bin/nixarchy-try

  $app --help > help.out
  grep -q -- '--image' help.out
  grep -q -- '--net' help.out && grep -q 'nix run github:olafkfreund/nixarchy#try' help.out
  echo "  ok      --help reads as instructions, not as a stack trace"

  if $app --frobnicate 2>msg; then exit 1; fi
  grep -q 'unknown option' msg && grep -q -- '--help' msg
  echo "  ok      an unknown flag refuses and points at --help"

  if $app --memory 2048 2>msg; then exit 1; fi
  grep -q '4096' msg
  echo "  ok      --memory below the floor refuses with the floor"

  if $app --image --fresh 2>msg; then exit 1; fi
  grep -q 'boots its own disk' msg
  echo "  ok      --image refuses --fresh rather than wiping either disk"
  grep -q '${pkgs.zstd}/bin' $app
  echo "  ok      the app carries zstd for --image"

  if $app --boot 2>msg; then exit 1; fi
  grep -q 'no nixarchy-try.qcow2' msg
  echo "  ok      --boot with nothing installed says so"

  # A leftover disk -- a ctrl-C'd install, or simply a second run -- is
  # never silently reused as fresh, and never silently destroyed.
  mkdir leftover && cd leftover && touch nixarchy-try.qcow2
  if $app 2>msg; then exit 1; fi
  grep -q -- '--fresh' msg && grep -q -- '--boot' msg
  echo "  ok      a leftover disk refuses with both ways out"
  cd ..

  # No KVM plus a meminfo claiming 1 GB: the warning and the refusal both
  # fire from the real script, in order, before anything heavier runs. The
  # KVM device is stubbed away explicitly -- nix's sandbox passes the host's
  # real /dev/kvm through when it has one, so "the sandbox has no KVM" is
  # not a fact this check may lean on.
  mkdir starved && cd starved
  printf 'MemAvailable: %s kB\n' $((1024 * 1024)) > meminfo
  if TRY_KVM_DEV=/does/not/exist TRY_MEMINFO=$PWD/meminfo $app 2>msg; then exit 1; fi
  grep -q 'SLOWER' msg
  grep -q -- '--memory' msg
  echo "  ok      no KVM warns, 1 GB of RAM refuses, in one run"
  cd ..

  echo "the front door refuses in sentences, on every machine it was shown"
  touch $out
''
