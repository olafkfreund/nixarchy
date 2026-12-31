# Sourced from the install phase on edge only (#1964): quattro's boot image
# commands operate on Arch's Limine, UKI and mkinitcpio state, so they refuse.
# Each edit is guarded: edge's fallback pin (3642699) lacks these files or their /usr paths.
bin=$out/share/omarchy/bin
refuse_with() {
  local message=$1 name header
  shift
  for name in "$@"; do
    [ -e "$bin/$name" ] || continue
    # Keep upstream's `# omarchy:` header: `omarchy commands --check` reads it.
    header=$(grep '^# omarchy:' "$bin/$name" | grep -v '^# omarchy:requires-sudo=' || true)
    printf '%s\n' '#!/usr/bin/env bash' "$header" "echo '$name $message' >&2" 'exit 1' > "$bin/$name"
  done
}
# omarchy-boot-cmdline reads "no backend" as Limine, so it would write without the others (#2281).
refuse_with 'manages Arch boot images; configure the NixOS bootloader in your flake instead.' \
  omarchy-boot-backend omarchy-boot-rebuild omarchy-boot-switch omarchy-boot-sync omarchy-boot-sync-initcpio \
  omarchy-update-secure-bootloader omarchy-boot-partitions omarchy-boot-mkinitcpio-hooks \
  omarchy-boot-repair-hooks
refuse_with 'sets kernel parameters for an Arch bootloader; set boot.kernelParams in your flake instead.' \
  omarchy-boot-cmdline omarchy-hw-msm-psr-sync
# Without an argument it only reads the mode, which works here: just the setters refuse.
toprow=$bin/omarchy-device-keyboard-toprow
if [ -e "$toprow" ]; then
  sed -i '/^# omarchy:requires-sudo=/d' "$toprow"
  substituteInPlace "$toprow" --replace-fail $'\nparam() {\n' $'\nif [[ -n $state ]]; then
  echo "omarchy-device-keyboard-toprow writes /etc/modprobe.d; set boot.extraModprobeConfig in your flake instead." >&2
  exit 1
fi

param() {\n'
fi
refuse_with 'has nothing to do: NixOS has no pacman.conf.' omarchy-update-repo-priority
refuse_with 'writes a user service; set programs.nixarchy.services.agent-remote.claude.enable or .codex.enable in your flake instead.' \
  omarchy-install-ai-service omarchy-remove-ai-service
[ ! -e "$bin/omarchy-rollcall" ] || substituteInPlace "$bin/omarchy-rollcall" \
  --replace-fail '[[ $fragment == /usr/lib/systemd/system/* ]]' '[[ $fragment == /nix/store/* ]]'
if grep -qs /usr/share/omarchy/themes "$bin/omarchy-theme-bg-boot-intro"; then
  # $packagedThemes is the derivation attribute omarchy-theme-set's default also gets.
  substituteInPlace "$bin/omarchy-theme-bg-boot-intro" --replace-fail '/usr/share/omarchy/themes' "$packagedThemes"
fi
