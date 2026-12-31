{
  pkgs,
  omarchy,
  omarchySrc,
}:
pkgs.runCommand "quattro-boot-refusals"
  {
    nativeBuildInputs = [ pkgs.jq ];
    upstream = "${omarchySrc}/bin";
    shipped = "${omarchy}/share/omarchy/bin";
    upstreamTimestamp = omarchySrc.lastModified or 0;
    edgeTimestamp =
      if pkgs.lib.hasPrefix "edge-" omarchy.version then omarchySrc.lastModified or 0 else 0;
    # Quattro 35a994f3 ships both commands. Use the pin date so a rename cannot skip the check.
    requireBootCommands =
      import ../pkgs/omarchy/is-quattro.nix pkgs.lib omarchy.version
      && (omarchySrc.lastModified or 0) >= 1796209741;
  }
  ''
    set -euo pipefail
    export HOME=$PWD/home XDG_STATE_HOME=$PWD/home/state
    export OMARCHY_BOOT_STORE=$PWD/store OMARCHY_BOOT_FSTAB=$PWD/fstab
    export NIXARCHY_MANAGED_MARKER=$PWD/unmanaged NIXARCHY_FLAKE=$PWD/flake
    mkdir -p "$XDG_STATE_HOME" "$OMARCHY_BOOT_STORE" boot stubs "$NIXARCHY_FLAKE"
    echo 'phase=trial' > store/state
    echo 'fixture EFI image' > boot/esp
    printf '%s /boot vfat defaults 0 0\n' "$PWD/boot/esp" > fstab
    echo '{"nodes":{"nixarchy":{"original":{}}}}' > "$NIXARCHY_FLAKE/flake.lock"
    export PATH=$PWD/stubs:$PATH
    stub() {
      printf '%s\n' '#!${pkgs.runtimeShell}' "$2" > "stubs/$1"
      chmod +x "stubs/$1"
    }
    die() { echo "$*" >&2; cat calls >&2; exit 1; }
    : > calls
    for name in sudo pkexec bootctl efibootmgr reboot systemctl omarchy-system script \
      btrfs mount umount cryptsetup systemd-cryptenroll mkinitcpio ukify sbsign systemd-sbsign snapper \
      limine-snapper-restore omarchy-boot-backend omarchy-boot-switch gum \
      pacman pacman-conf vercmp omarchy-update-pacman omarchy-i18n \
      omarchy-update-apple-graphics omarchy-update-legacy-mac-check; do
      stub "$name" 'echo "''${0##*/} $*" >> calls; exit 97'
    done
    stub omarchy-hw-aarch64-apple 'echo apple >> calls; exit 0'
    stub findmnt '[[ ''${!#} == /boot ]] && echo "vfat $PWD/boot/esp"'
    stub lsblk '[[ "$*" == "-dno PARTTYPE $PWD/boot/esp" ]] && echo c12a7328-f81f-11d2-ba4b-00a0c93ec93b'

    if [[ $requireBootCommands == 1 ]]; then
      [[ -f "$upstream/omarchy-boot-partitions" ]] || die 'missing upstream omarchy-boot-partitions'
      # Quattro df5acf71 moved the old helper into the Secure Boot wizard.
      if (( upstreamTimestamp < 1796396769 )); then
        [[ -f "$upstream/omarchy-update-secure-bootloader" ]] || die 'missing upstream omarchy-update-secure-bootloader'
      fi
    fi

    present() {
      if [[ -f "$upstream/$1" ]]; then
        [[ -x "$shipped/$1" ]] || die "missing packaged $1"
        return 0
      fi
      [[ ! -e "$shipped/$1" ]] || die "unexpected packaged $1"
      return 1
    }
    refuse() {
      local guidance=$1 name=$2
      shift 2
      local status=0
      "$shipped/$name" "$@" > stdout 2> stderr || status=$?
      [[ $status == 1 ]] || die "$name exited $status, expected 1"
      [[ ! -s calls && ! -s stdout ]] && grep -Fq "$guidance" stderr || die "$name lost its refusal"
    }
    apple_refusal() {
      local name=$1 onset=$2
      if (( edgeTimestamp >= onset )); then
        [[ -f "$upstream/$name" ]] || die "missing upstream $name"
      fi
      if present "$name"; then
        refuse 'through your NixOS configuration' "$name"
        grep -Fxq '# omarchy:hidden=true' "$shipped/$name" &&
          grep -Fxq "$(grep '^# omarchy:summary=' "$upstream/$name")" "$shipped/$name" &&
          ! grep -q '^# omarchy:requires-sudo=' "$shipped/$name" || die "$name has incorrect command metadata"
      fi
    }
    apple_refusal omarchy-update-apple-graphics 1796338377
    apple_refusal omarchy-update-legacy-mac-check 1796338741
    boot_refusal() { refuse 'configure the NixOS bootloader in your flake' "$@"; }
    # 39d35ba renamed the wizard omarchy-security-secure-boot; the resume helper kept its name (#2155).
    wizard=omarchy-security-secure-boot
    [[ -f "$upstream/$wizard" ]] || wizard=omarchy-setup-security-secure-boot
    for name in "$wizard" omarchy-setup-security-secure-boot-resume; do
      if [[ $requireBootCommands == 1 ]] || (( edgeTimestamp >= 1796393495 )); then
        [[ -f "$upstream/$name" ]] || die "missing upstream $name"
        [[ -x "$shipped/$name" ]] || die "missing packaged $name"
      fi
      if present "$name"; then
        ! grep -q '^# omarchy:requires-sudo=' "$shipped/$name" &&
          grep -Fxq "$(grep '^# omarchy:summary=' "$upstream/$name")" "$shipped/$name" ||
          die "$name has incorrect command metadata"
        if [[ $name == *-resume ]]; then
          grep -Fxq '# omarchy:hidden=true' "$shipped/$name" || die "$name is visible"
        fi
        refuse 'Configure Secure Boot through the NixOS bootloader' "$name"
      fi
    done
    if grep -Fq '"setup.security.secure-boot":' "$shipped/../default/omarchy/omarchy-menu.jsonc"; then
      die 'Arch Secure Boot is reachable from the packaged menu'
    fi
    if present omarchy-boot-partitions; then
      expected=$(printf '/boot\t/boot\t%s\t%s' "$PWD/boot/esp" "$PWD/boot/esp")
      actual=$(bash "$upstream/omarchy-boot-partitions" --devices --expect /boot /boot)
      [[ $actual == "$expected" ]] || die 'oracle did not recognize the fixture ESP'
      boot_refusal omarchy-boot-partitions
      boot_refusal omarchy-boot-partitions --fstab "$PWD/fstab" --devices
      boot_refusal omarchy-boot-partitions --expect /boot /boot
    fi
    if present omarchy-update-secure-bootloader; then boot_refusal omarchy-update-secure-bootloader; fi
    for name in omarchy-boot-backend omarchy-boot-switch omarchy-boot-sync omarchy-boot-rebuild omarchy-boot-sync-initcpio; do
      if present "$name"; then boot_refusal "$name"; fi
    done
    if present omarchy-boot-switch; then boot_refusal omarchy-boot-switch confirm; fi
    # Quattro 3592a45 (#2281). `present` asks upstream's source, so a dropped refusal shows.
    for name in omarchy-boot-mkinitcpio-hooks omarchy-boot-repair-hooks; do
      if present "$name"; then boot_refusal "$name"; fi
    done
    printf '[core]\n[omarchy]\n' > pacman.conf
    if present omarchy-update-repo-priority; then
      OMARCHY_PACMAN_CONF=$PWD/pacman.conf refuse 'NixOS has no pacman.conf' omarchy-update-repo-priority
      printf '[core]\n[omarchy]\n' | cmp - pacman.conf || die 'pacman.conf was rewritten'
    fi
    if present omarchy-hw-msm-psr-sync; then refuse 'set boot.kernelParams' omarchy-hw-msm-psr-sync hp-omnibook-ultra-14-psr; fi
    for name in omarchy-install-ai-service omarchy-remove-ai-service; do
      if present "$name"; then
        for agent in claude codex; do refuse 'set programs.nixarchy.services.agent-remote.claude.enable or .codex.enable' "$name" "$agent"; done
      fi
    done
    if [[ $requireBootCommands == 1 ]] && present omarchy-boot-cmdline; then
      mkdir limine cmdline
      echo limine > limine/fred.conf
      echo cmdline > cmdline/fred.conf
      export OMARCHY_BOOT_LIMINE_DROPINS=$PWD/limine OMARCHY_BOOT_CMDLINE_DIR=$PWD/cmdline
      for action in 'set fred fred=on' 'set new new=1' 'unset fred' 'get fred'; do
        # shellcheck disable=SC2086 # split on purpose
        refuse 'set boot.kernelParams' omarchy-boot-cmdline $action
      done
      if present omarchy-apply-gpu-memory; then
        # An Intel GPU on xe with 64 GB, the machine that raises the limit.
        mkdir -p pci/0000:00:02.0 drivers/xe
        echo 0x030000 > pci/0000:00:02.0/class
        echo 0x8086 > pci/0000:00:02.0/vendor
        ln -s "$PWD/drivers/xe" pci/0000:00:02.0/driver
        echo 'MemTotal: 67108864 kB' > meminfo
        stub getconf 'echo 4096'
        PATH=$PATH:$shipped OMARCHY_PCI_DEVICES_PATH=$PWD/pci OMARCHY_MEMINFO=$PWD/meminfo \
          OMARCHY_AMD_GPU_MEMORY_CONF=$PWD/limine/amd-gpu-memory.conf \
          refuse 'set boot.kernelParams' omarchy-apply-gpu-memory
      fi
      [[ $(ls limine cmdline | tr '\n' ' ') == 'cmdline: fred.conf  limine: fred.conf ' ]] || die 'a kernel parameter file came or went'
      [[ $(cat limine/fred.conf cmdline/fred.conf) == limine$'\n'cmdline ]] || die 'a kernel parameter file changed'
      unset OMARCHY_BOOT_LIMINE_DROPINS OMARCHY_BOOT_CMDLINE_DIR
    fi
    if [[ $requireBootCommands == 1 ]] && present omarchy-device-keyboard-toprow; then
      refuse 'set boot.extraModprobeConfig' omarchy-device-keyboard-toprow fnkeys
      # Reading the mode still works (#2281).
      mkdir -p sys/hid_apple/parameters none
      echo 2 > sys/hid_apple/parameters/fnmode
      stub omarchy-hw-aarch64-apple 'exit 1'
      mode=$(OMARCHY_SYS_MODULE=$PWD/sys OMARCHY_MODPROBE_DIR=$PWD/none "$shipped/omarchy-device-keyboard-toprow") || die "reading the top row's mode failed"
      [[ $mode == fnkeys ]] || die "the top row's mode reads as '$mode', not fnkeys"
    fi
    if present omarchy-boot-sync; then
      OMARCHY_BOOT_ESP=$PWD/boot OMARCHY_BOOT_XBOOTLDR=$PWD/boot boot_refusal omarchy-boot-sync sync
      boot_refusal omarchy-boot-sync windows
    fi
    if present omarchy-luks-tpm2; then
      for arg in --active "" __rotate; do
        status=0
        "$shipped/omarchy-luks-tpm2" ''${arg:+"$arg"} > stdout 2> stderr || status=$?
        [[ $status == 1 ]] || die "omarchy-luks-tpm2 $arg exited $status, expected 1"
        [[ ! -s calls && ! -s stdout ]] || die "omarchy-luks-tpm2 $arg wrote output or called a writer"
        if [[ $arg == --active ]]; then
          [[ ! -s stderr ]] || die 'omarchy-luks-tpm2 --active printed output'
        else
          grep -Fq 'Configure TPM2 disk unlock through your NixOS initrd configuration.' stderr ||
            die "omarchy-luks-tpm2 $arg lost its refusal guidance"
        fi
      done
      if grep -q disklock "$shipped/omarchy-security-tpm"; then
        # Its panel would fail without a word; the terminal shows the guidance (#2281).
        mkdir -p disklock
        printf '#!%s\necho ok\n' "$BASH" > disklock/omarchy-shell
        printf '#!%s\necho "$*" > disklock/opened\n' "$BASH" > disklock/omarchy-launch-floating-terminal-with-presentation
        chmod +x disklock/omarchy-*
        PATH=$PWD/disklock:$PATH "$shipped/omarchy-security-tpm" --interactive || die 'Disk Lock did not open'
        [[ $(cat disklock/opened 2> /dev/null) == omarchy-security-tpm ]] || die 'Disk Lock opened the panel, not the terminal'
      fi
      present omarchy-drive-password || die 'missing upstream omarchy-drive-password'
      if grep -Fq 'sync_tpm2_passphrase "$new" || return 1' "$shipped/omarchy-drive-password"; then
        die 'omarchy-drive-password still rotates TPM2 after a password change'
      fi
      if grep -Fq 'sync_tpm2_passphrase "$password" || return 1' "$shipped/omarchy-drive-password"; then
        die 'omarchy-drive-password still rotates TPM2 after password recovery'
      fi
    fi
    stub omarchy-cmd-missing '! command -v "$1" >/dev/null'
    stub snapper 'echo "snapper $*" >> calls'
    stub gum '[[ $1 == choose ]] || exit 97; cat >/dev/null'
    "$shipped/omarchy-snapshot" restore || die 'snapshot lost its native restore route'
    [[ $(cat calls) == "snapper --config home list --columns number,date,description" ]] || die 'snapshot lost its native restore route'
    : > calls
    if "$shipped/omarchy-system-factory-reset" > stdout 2> stderr; then die 'reset on unmanaged machine'; fi
    grep -Fq 'nixarchy-rollback' stderr || die 'factory reset lost generation recovery guidance'
    [[ ! -s calls ]] || die 'unexpected reset operation'
    if present omarchy-update-boot-splash; then
      refuse 'through your NixOS configuration' omarchy-update-boot-splash
      theme=omarchy-theme-set-login
      if present omarchy-theme-set-splash; then theme=omarchy-theme-set-splash; fi
      refuse 'through your NixOS configuration' "$theme-colors" aabbcc bbccdd ccddee ddeeff
      if present "$theme-picture"; then
        for screen in unlock shutdown; do
          refuse 'through your NixOS configuration' "$theme-picture" "$screen" picture.png aabbcc
          refuse 'through your NixOS configuration' "$theme-picture" "$screen"
        done
      fi
      stub nixarchy-greeter-sync 'echo greeter >> calls'
      "$shipped/$theme"
      [[ $(cat calls) == greeter ]] || die "$theme lost its greeter publisher"
      : > calls
    fi
    stub nixarchy-branch-guard 'exit 0'
    stub nixarchy-channel 'echo stable'
    stub nh 'printf "%s\n" "$@" >> calls'
    "$shipped/omarchy-update" <<< y || die 'updater lost its native rebuild route'
    printf '%s\n' os switch --update "$NIXARCHY_FLAKE" | cmp - calls || die 'updater lost its native rebuild route'
    echo 'fixture EFI image' | cmp - boot/esp
    [[ $(ls -A boot) == esp && $(ls -A store) == state ]]
    grep -Fxq 'phase=trial' store/state
    if (( edgeTimestamp >= 1796329184 )); then
      grep -qF 'OMARCHY_SYSTEM_BIN_DIR=' "$upstream/omarchy" || die 'upstream shifted its command router'
    fi
    if grep -qF 'OMARCHY_SYSTEM_BIN_DIR=' "$upstream/omarchy"; then
      grep -Fq 'OMARCHY_SYSTEM_BIN_DIR-/run/current-system/sw/bin' "$shipped/omarchy" ||
        die 'router lost its default system profile'
      mkdir router-dev router-system
      cp "$shipped/omarchy" router-dev/
      ln -s "$shipped/omarchy-boot-partitions" router-system/
      printf '%s\n' '#!${pkgs.runtimeShell}' '# omarchy:summary=Independent fixture helper' 'echo router-probe' \
        > router-system/omarchy-router-probe
      chmod +x router-system/omarchy-router-probe
      cp router-system/omarchy-router-probe router-system/omarchy-router-extra
      unset OMARCHY_PACKAGED_BIN_DIR
      export OMARCHY_SYSTEM_BIN_DIR=$PWD/router-system
      ./router-dev/omarchy commands --all --json > routes
      jq -e 'any(.commands[]; .binary == "omarchy-router-probe") and
             any(.commands[]; .binary == "omarchy-router-extra") and
             all(.commands[]; .binary != "omarchy-boot-partitions")' routes ||
        die 'router exposed a retired packaged helper or lost an independent helper'
      [[ $(./router-dev/omarchy router probe) == router-probe ]] ||
        die 'router lost secondary helper dispatch'
      if OMARCHY_SYSTEM_BIN_DIR= ./router-dev/omarchy router probe > stdout 2> stderr; then
        die 'router ignored explicitly disabled secondary discovery'
      fi
    fi
    echo 'packaged boot refusals and native recovery routes passed'
    touch "$out"
  ''
