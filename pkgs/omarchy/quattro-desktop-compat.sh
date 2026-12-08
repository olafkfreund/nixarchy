# shellcheck shell=bash
# Sourced by the install phase with the Bash and jq executable paths.
# shellcheck disable=SC2154
# 39d35ba moved the implementation to omarchy-security-passwordless-login and left
# the old name as a hidden wrapper that execs it, so refusing the new one covers both.
login=$out/share/omarchy/bin/omarchy-security-passwordless-login
[ -f "$login" ] || login=$out/share/omarchy/bin/omarchy-setup-security-passwordless-login
if [ -f "$login" ]; then
  # shellcheck disable=SC2016
  printf '%s\n' "#!$1" \
    '# omarchy:summary=Passwordless login is configured through NixOS' \
    '[[ "${1:-}" == --active ]] && exit 1' \
    'echo "Passwordless login is configured through your NixOS configuration." >&2' \
    'exit 1' > "$login"
  printf '%s\n' 'import qs.Ui' 'BarIndicator { visible: false }' \
    > "$out/share/omarchy/shell/plugins/bar/indicators/PasswordlessLogin.qml"
  substituteInPlace "$out/share/omarchy/shell/plugins/bar/widgets/Indicators.qml" \
    --replace-fail '"PasswordlessLogin", ' ""
fi
"$2" 'del(.barWidget.schema[].options[]? | select(.value == "PasswordlessSudo" or .value == "PasswordlessLogin"))' \
  "$out/share/omarchy/shell/plugins/bar/widgets/Indicators.manifest.json" > indicators.manifest.tmp
cat indicators.manifest.tmp > "$out/share/omarchy/shell/plugins/bar/widgets/Indicators.manifest.json"
if grep -Eq 'Passwordless(Sudo|Login)' "$out/share/omarchy/shell/plugins/bar/widgets/Indicators.manifest.json"; then
  echo "A passwordless indicator is still offered in Indicators.manifest.json" >&2
  exit 1
fi

if [ -f "${src:?}/bin/omarchy-luks-tpm2" ]; then
  # shellcheck disable=SC2016
  delegate omarchy-luks-tpm2 '[[ ${1:-} == --active ]] && exit 1
echo "Configure TPM2 disk unlock through your NixOS initrd configuration." >&2
exit 1'
  # shellcheck disable=SC2016
  substituteInPlace "$out/share/omarchy/bin/omarchy-drive-password" \
    --replace-fail '  sync_tpm2_passphrase "$new" || return 1' "" \
    --replace-fail '  sync_tpm2_passphrase "$password" || return 1' ""
fi

# udiskie still reads existing device rules and is on the Nixarchy runtime PATH.
autostart="$out/share/omarchy/default/hypr/autostart.lua"
if grep -qF 'o.launch("omarchy-drive-automount")' "$autostart"; then
  substituteInPlace "$autostart" \
    --replace-fail 'o.launch("omarchy-drive-automount")' \
    "o.launch(\"udiskie --automount --no-notify --no-tray --password-prompt 'omarchy-drive-unlock {device_file}'\")"
  # A failed password prompt tells udiskie the shell handles the unlock.
  printf '\nexit 1\n' >> "$out/share/omarchy/bin/omarchy-drive-unlock"
fi
for name in omarchy-drive-mount omarchy-drive-unmount; do
  if [ -f "$out/share/omarchy/bin/$name" ]; then
    delegate "$name" 'echo "Use udiskie-mount or udiskie-umount for removable drives. Configure system mounts with fileSystems in your NixOS configuration." >&2
exit 1'
  fi
done
if [ -f "$out/share/omarchy/bin/omarchy-agent-resume" ]; then
  substituteInPlace "$out/share/omarchy/bin/omarchy-agent-resume" \
    --replace-fail 'ExecStart=/bin/bash' 'ExecStart=/run/current-system/sw/bin/bash'
fi
