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
      btrfs mount umount mkinitcpio ukify sbsign systemd-sbsign snapper \
      limine-snapper-restore omarchy-boot-backend omarchy-boot-switch gum; do
      stub "$name" 'echo "''${0##*/} $*" >> calls; exit 97'
    done
    stub findmnt '[[ ''${!#} == /boot ]] && echo "vfat $PWD/boot/esp"'
    stub lsblk '[[ "$*" == "-dno PARTTYPE $PWD/boot/esp" ]] && echo c12a7328-f81f-11d2-ba4b-00a0c93ec93b'

    if [[ $requireBootCommands == 1 ]]; then
      for name in omarchy-boot-partitions omarchy-update-secure-bootloader; do
        [[ -f "$upstream/$name" ]] || die "missing upstream $name"
      done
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
      if "$shipped/$name" "$@" > stdout 2> stderr; then die "$name unexpectedly succeeded"; fi
      [[ ! -s calls && ! -s stdout ]] && grep -Fq "$guidance" stderr || die "$name lost its refusal"
    }
    boot_refusal() { refuse 'configure the NixOS bootloader in your flake' "$@"; }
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
    if present omarchy-boot-sync; then
      OMARCHY_BOOT_ESP=$PWD/boot OMARCHY_BOOT_XBOOTLDR=$PWD/boot boot_refusal omarchy-boot-sync sync
      boot_refusal omarchy-boot-sync windows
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
    echo 'packaged boot refusals and native recovery routes passed'
    touch "$out"
  ''
