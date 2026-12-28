# Sourced from omarchy's installPhase: $1 fingerprint guidance, $2 upstream
# agent-local `use` block, $3 our preflight, $4 hostname guidance, $5 Bluetooth patch, $6 coreutils true, $7 iw, $8 the `use` block of a pin whose Voice sets up through polkit. Each patch knows every text a pin
# can carry (the tag, older edge pins, the current one) and fails loudly on any
# other, because a skipped patch reads as a working script.
# Why: docs/internals/pkgs/patching.md#quattro-script-ports

# Queue the same app selections as the Remove menu without touching game data.
for game in heroic lutris minecraft moonlight retroarch steam; do
  delegate "omarchy-remove-gaming-$game" "exec nixarchy-app-disable $game"
done
delegate omarchy-remove-gaming-battlenet 'echo "Manage Battle.net in your NixOS configuration." >&2
exit 1'
for action in install remove; do
  name=omarchy-$action-gaming-epic
  if [ -e "${src:?}/bin/$name" ]; then
    delegate "$name" 'echo "Manage game software declaratively in your NixOS configuration." >&2
exit 1'
  fi
done

tree=$out/share/omarchy
if [ -f "${src:?}/etc/sudoers.d/omarchy-bluetooth" ]; then
  patch -d "$tree" -p1 --forward --fuzz=0 --no-backup-if-mismatch < "$5"
fi

# The screensaver runs from the store, so the lock's pkill and the idle debugger match its store path, not /usr/lib (#2234).
for f in bin/omarchy-system-lock bin/omarchy-debug-idle shell/plugins/services/idle/Service.qml; do
  substituteInPlace "$tree/$f" --replace-fail '[/]usr/lib/omarchy-screensaver/omarchy-screensaver' "${screensaverPattern:?}"
done
# The idle inhibit helper imports gi, which only this python carries (#2235).
substituteInPlace "$tree/shell/plugins/services/idle/Service.qml" --replace-fail '"/usr/bin/python3"' "\"${idleHelperPython:?}\""
# So does the keyboard widget's input method reader, new in f327c2d (#2432).
if grep -qF '"/usr/bin/python3"' "$tree/shell/Commons/InputMethodState.qml" 2>/dev/null; then
  substituteInPlace "$tree/shell/Commons/InputMethodState.qml" --replace-fail '"/usr/bin/python3"' "\"${idleHelperPython:?}\""
fi
# A .frag names qsb only in the comment on how it was compiled.
if grep -rlF --exclude='*.frag' -e usr/lib/omarchy-screensaver -e usr/lib/qt6/bin/qsb -e '"/usr/bin/python3"' "$tree/bin" "$tree/shell"; then
  echo "the files above still find the screensaver or python by an Arch path (#2234, #2235)" >&2
  exit 1
fi

# The elsewhen panel says time.timeZone owns the zone, as the menu does (#1304); exit 1 keeps its "not applied" path (#2349).
# \\" is a JS escape that leaves bash its \".
elsewhen=$tree/shell/plugins/panels/elsewhen/Model.js
tzset='sudo -n /usr/bin/omarchy-apply-timezone "$1"'
grep -qF "$tzset" "$elsewhen" || tzset='sudo -n timedatectl set-timezone "$1"'
substituteInPlace "$elsewhen" --replace-fail "$tzset" \
  'omarchy-notification-send "Timezone is part of your configuration: set time.timeZone = \\"$1\\"; then Apply changes"; exit 1'

for name in omarchy-install-gaming-xbox-controllers omarchy-remove-gaming-xbox-controllers; do
  if [ -e "$tree/bin/$name" ]; then
    delegate "$name" 'echo "Manage Xbox controller drivers with hardware.xpadneo.enable and hardware.bluetooth.enable in your NixOS configuration." >&2
exit 1'
  fi
done

for name in omarchy-apply-bluetooth-privacy omarchy-network-wifi-powersave; do
  if [ -e "$tree/bin/$name" ]; then
    delegate "$name" 'echo "Manage Bluetooth privacy (hardware.bluetooth.settings.General.Privacy) or Wi-Fi power saving through your NixOS configuration." >&2
exit 1'
  fi
done

for name in omarchy-update-apple-graphics omarchy-update-legacy-mac-check; do
  if [ -e "$tree/bin/$name" ]; then
    delegate "$name" 'echo "Manage Apple graphics drivers and package sources through your NixOS configuration." >&2
exit 1'
  fi
done

if [ -e "$tree/bin/omarchy-install-flatpak" ]; then
  delegate omarchy-install-flatpak 'echo "Enable services.flatpak.enable in your NixOS configuration." >&2
exit 1'
fi

menu=$tree/default/omarchy/omarchy-menu.jsonc
# 39d35ba renamed the wizard omarchy-security-secure-boot; the resume helper kept its name.
for name in omarchy-security-secure-boot omarchy-setup-security-secure-boot omarchy-setup-security-secure-boot-resume; do
  [ -e "$tree/bin/$name" ] || continue
  delegate "$name" 'echo "Configure Secure Boot through the NixOS bootloader in your flake." >&2
exit 1'
done
if [ -e "$src/bin/omarchy-setup-security-secure-boot" ] || [ -e "$src/bin/omarchy-security-secure-boot" ]; then
  row=$(grep -F '"setup.security.secure-boot":' "$menu")
  substituteInPlace "$menu" --replace-fail "$row" ""
fi
login=$tree/default/uwsm/default
for name in omarchy-system-reboot-tiny omarchy-system-tiny; do
  [ -e "$src/bin/$name" ] || continue
  delegate "$name" 'echo "Tiny is unavailable on NixOS. Use your normal login or select another NixOS generation." >&2
exit 1'
  action=$name
  [ "$name" != omarchy-system-tiny ] || action="$name on"
  row=$(grep -F '"system.tiny":' "$menu" | grep -F "\"action\":\"$action\"")
  substituteInPlace "$menu" --replace-fail "$row" "" --replace-fail '"ctrl":"system.tiny",' ''
  # Both known blocks, matched whole, so an unfamiliar one stops the build (8351a14 added the battery probe).
  block="if $name take; then
  export OMARCHY_TINY=1
fi"
  if grep -qF OMARCHY_TINY_BATTERY "$login"; then
    block="if $name take; then
  export OMARCHY_TINY=1
  # Asked here, not from Hyprland's config, which mustn't wait on a command.
  if omarchy-battery-present; then
    export OMARCHY_TINY_BATTERY=1
  fi
fi"
  fi
  substituteInPlace "$login" --replace-fail "$block" ""
done
for file in "$menu" "$login"; do
  [ -f "$file" ] || continue
  if grep -E 'system[.-]tiny|system-reboot-tiny|OMARCHY_TINY|omarchy-tiny' "$file" |
    grep -Ev '^[[:space:]]*(#|//)'; then
    echo "$file: unrecognized Tiny startup or menu reference" >&2
    exit 1
  fi
done

usage=$tree/bin/omarchy-agent-usage-agy
if [ -e "$usage" ] && grep -qF 'symlink_to("/usr/bin/true")' "$usage"; then
  substituteInPlace "$usage" --replace-fail '"/usr/bin/true"' "\"$6\""
fi

fp=$out/share/omarchy/bin/omarchy-security-fingerprint
[ -e "$fp" ] || fp=$out/share/omarchy/bin/omarchy-setup-security-fingerprint
if grep -qF 'if omarchy-pkg-missing "${packages[@]}"; then' "$fp"; then
  substituteInPlace "$fp" \
    --replace-fail 'libfprint_owner=$(pacman -Qqo /usr/lib/libfprint-2.so.2 2>/dev/null || true)' 'libfprint_owner=' \
    --replace-fail 'if omarchy-pkg-missing "${packages[@]}"; then' 'if ! command -v fprintd-enroll >/dev/null 2>&1; then' \
    --replace-fail '  sudo pacman -S --needed --noconfirm --ask 4 -- "${packages[@]}"' "$(cat "$1")"
else
  substituteInPlace "$fp" \
    --replace-fail 'if omarchy-pkg-missing libfprint-git fprintd usbutils; then' 'if ! command -v fprintd-enroll >/dev/null 2>&1; then' \
    --replace-fail '  sudo pacman -S --needed --noconfirm --ask 4 -- libfprint-git fprintd usbutils' "$(cat "$1")"
fi

wifi=$out/share/omarchy/install/user/first-run/wifi.sh
if grep -qF 'checkupdates --nocolor >/dev/null 2>&1 || status=$?' "$wifi"; then
  substituteInPlace "$wifi" --replace-fail 'checkupdates --nocolor >/dev/null 2>&1 || status=$?' 'status=2'
elif grep -q checkupdates "$wifi"; then
  echo "wifi.sh: checkupdates appears in a form this patch does not know" >&2
  exit 1
fi

# The tag ships omarchy-models; edge before ebd2974 ships omarchy-agent-local.
for name in omarchy-models omarchy-agent-local; do
  f=$out/share/omarchy/bin/$name
  [ -e "$f" ] || continue
  use=$(cat "$2")
  # quattro 5827a9b lets Voice set up through polkit too (#2281).
  if grep -qF 'OMARCHY_GRAPHICAL_AUTH' "$f"; then use=$(cat "$8"); fi
  ours=$(sed "s/omarchy-agent-local/$name/g" "$3")
  # quattro 9be588d lets `use --help` reach the engine; keep that guard (#2281).
  guarded='if [[ ${1:-} == "use" ]] && ! asking_for_help "${@:2}"; then'
  if grep -qF "$guarded" "$f"; then
    use=${use/'if [[ ${1:-} == "use" ]]; then'/"$guarded"}
    ours=${ours/'if [[ ${1:-} == "use" ]] && ! agent_local_preflight; then'/'if [[ ${1:-} == "use" ]] && ! asking_for_help "${@:2}" && ! agent_local_preflight; then'}
  fi
  substituteInPlace "$f" --replace-fail "$use" "$ours"
done

# quattro efcf615's Setup > Network > Hostname runs hostnamectl; the hostname
# here is networking.hostName, so it says so before asking for a name (#1896).
hn=$out/share/omarchy/bin/omarchy-setup-hostname
if [ -e "$hn" ]; then
  substituteInPlace "$hn" --replace-fail 'name=${1:-}' "$(cat "$4")" \
    --replace-fail 'sudo hostnamectl set-hostname "$name"' ': # nixarchy: networking.hostName, never hostnamectl (#1896)'
fi

# Upstream names sddm.service; on NixOS SDDM is display-manager.service (#1905).
f=$out/share/omarchy/bin/omarchy-system-sddm-recover
# Absent under the tag and edge before ebd2974; drop-ins without it mean a rename.
if [ ! -e "$f" ] && [ -e $out/share/omarchy/etc/systemd/system/systemd-suspend.service.d/10-omarchy-sddm-recover.conf ]; then
  echo "omarchy-system-sddm-recover: the sleep drop-ins ship but the script does not" >&2
  exit 1
fi
# A restart ends a live session, so only a probe that read every line and found
# no seat may cause one: a failed or unreadable probe leaves the greeter alone (#1908).
patchSddmRecover() {
  substituteInPlace "$1" \
  --replace-fail 'is-active --quiet sddm.service' 'is-active --quiet display-manager.service' \
  --replace-fail 'restart --no-block sddm.service' 'restart --no-block display-manager.service' \
  --replace-fail "if awk '\$4 ~ /^seat/ { found=1; exit } END { exit !found }' <<<\"\$sessions\"; then
  exit 0
fi" \
    "verdict=\$(awk 'NF == 0 { next } NF < 4 || \$2 !~ /^[0-9]+\$/ || \$4 !~ /^(seat|-\$)/ { bad = 1 } \$4 ~ /^seat/ { seat = 1 }
  END { print (bad ? \"unreadable\" : seat ? \"seated\" : \"seatless\") }' <<<\"\$sessions\") || exit 0
[ \"\$verdict\" = seatless ] || exit 0"
}
[ ! -e "$f" ] || patchSddmRecover "$f"

# quattro 94a8c3c's aarch64 detectors call /usr/bin/uname, absent here, so they
# could never match; the store's uname is on every script's PATH.
for hw in $out/share/omarchy/bin/omarchy-hw-aarch64-*; do
  if grep -sqF '$(/usr/bin/uname -m)' "$hw"; then
    substituteInPlace "$hw" --replace-fail '$(/usr/bin/uname -m)' '$(uname -m)'
  fi
done

# NixOS knows whether the activated kernel differs from the booted one.
f=$out/share/omarchy/bin/omarchy-update-restart
if grep -Fq 'for kernel in "$kernel_modules_path"/*/modules.builtin; do' "$f"; then
  substituteInPlace "$f" \
    --replace-fail 'for kernel in "$kernel_modules_path"/*/modules.builtin; do' \
    'for kernel in /run/current-system/kernel; do' \
    --replace-fail 'if [[ -f $kernel ]] && pacman -Qo "$kernel" &>/dev/null; then' \
    'if [[ -e $kernel ]]; then
  if [[ "$(readlink -f /run/booted-system/kernel)" == "$(readlink -f "$kernel")" ]]; then
    kernel_updated=false
  fi
  continue
fi
if false; then'
else
  substituteInPlace "$f" \
    --replace-fail "$(printf '%s\n' 'if [[ -f $kernel_modules_path/$running_kernel/modules.builtin ]] &&' '    pacman -Qo -- "$kernel_modules_path/$running_kernel/modules.builtin" &>/dev/null; then')" \
    "$(printf '%s\n' 'if [[ -e /run/current-system/kernel ]] &&' '    [[ "$(readlink -f /run/booted-system/kernel)" == "$(readlink -f /run/current-system/kernel)" ]]; then')"
fi

f=$out/share/omarchy/bin/omarchy-launch-webapp
launcher=uwsm-app
[ -e "$src/bin/omarchy-system-session" ] && launcher=omarchy-launch-app
if grep -Fq "exec setsid $launcher -- \$browser_exec" "$f"; then
  substituteInPlace "$f" \
    --replace-fail "exec setsid $launcher -- \$browser_exec" \
    "exec setsid $launcher -- \"\$browser_exec\""
else
  grep -Fq "exec setsid $launcher -- \"\$browser_exec\"" "$f" || {
    echo 'omarchy-launch-webapp browser exec changed' >&2
    exit 1
  }
fi

patch_reaper_guard() {
  local scanReturn scanGuard
  scanReturn=$(printf '%s\n' '        Qt.callLater(shell.reloadPlugins)' '        return' '      }')
  scanGuard=$(printf '%s\n' \
    '      if (shell.pluginRegistry.lastScanSkipped) {' \
    '        if (shell.pluginReloading) return' \
    '        if (shell.pluginRescanPending) {' \
    '          shell.pluginRescanPending = false' \
    '          Qt.callLater(shell.rescanPlugins)' \
    '        }' \
    '        return' \
    '      }')
  substituteInPlace "$out/share/omarchy/shell/shell.qml" \
    --replace-fail "$scanReturn" "$scanReturn"$'\n'"$scanGuard"
}

# rc1's fingerprint panel runs this helper as root through pkexec, which clears
# the environment: give it a trusted NixOS PATH and the packaged tree, and the
# fprintd preflight instead of pacman (#1975).
enroll=$out/share/omarchy/bin/omarchy-setup-security-fingerprint-enroll
if [ -e "$enroll" ]; then
  substituteInPlace "$enroll" \
    --replace-fail 'export PATH=/usr/local/sbin:/usr/local/bin:/usr/bin:/usr/sbin:/bin:/sbin' \
      'export PATH=/run/wrappers/bin:/run/current-system/sw/bin' \
    --replace-fail 'export OMARCHY_PATH=/usr/share/omarchy' \
      "export OMARCHY_PATH=$out/share/omarchy" \
    --replace-fail 'libfprint_owner=$(pacman -Qqo /usr/lib/libfprint-2.so.2 2>/dev/null || true)' 'libfprint_owner=' \
    --replace-fail 'if omarchy-pkg-missing "${packages[@]}" >&2; then' \
      'if ! command -v fprintd-enroll >/dev/null 2>&1; then' \
    --replace-fail 'pacman -S --needed --noconfirm --ask 4 -- "${packages[@]}" </dev/null >&2 || fail packages' \
      'echo "Enable the reader first: services.fprintd.enable = true; then rebuild and run this again." >&2; fail packages'
fi

# quattro a596c92 runs the SSE4.2 check for the distro's agent at /usr/bin; ours
# is the system profile's, the same Bun build. The lookup also skips agent-dispatch,
# as it skips account dispatchers, so a shim is never taken for the agent (#2226).
for f in omarchy-agent omarchy-install-ai-cli; do
  if grep -qF '"/usr/bin/$agent"' "$tree/bin/$f"; then
    substituteInPlace "$tree/bin/$f" \
      --replace-fail '== "/usr/bin/$agent"' '== "/run/current-system/sw/bin/$agent"' \
      --replace-fail 'grep -vFm1 /omarchy/agent-accounts/bin/' 'grep -vEm1 "/omarchy/agent-accounts/bin/|/agent-dispatch/"'
  fi
done
# nixpkgs builds Pi for Node, not as a Bun executable, so that check does not apply to it.
if grep -qF 'pi | local | claude' "$tree/bin/omarchy-agent-cpu-supported"; then
  substituteInPlace "$tree/bin/omarchy-agent-cpu-supported" \
    --replace-fail 'pi | local | claude' 'claude'
fi
# The speed test's root branch runs iw by path to abort a Wi-Fi scan (#2226).
if grep -qF /usr/bin/iw "$tree/bin/omarchy-network-speedtest"; then
  substituteInPlace "$tree/bin/omarchy-network-speedtest" --replace-fail /usr/bin/iw "$7"
fi
# time.timeZone owns the timezone, so the suggestion's Switch says where to set it, as omarchy-menu-timezone does (#1304).
if [ -f "$tree/bin/omarchy-network-suggest-timezone" ]; then
  # quattro 2346d40 sets it through omarchy-apply-timezone (#2281).
  tzline='  if sudo -n timedatectl set-timezone "$4"; then'
  grep -qF "$tzline" "$tree/bin/omarchy-network-suggest-timezone" || tzline='  if sudo -n /usr/bin/omarchy-apply-timezone "$4"; then'
  substituteInPlace "$tree/bin/omarchy-network-suggest-timezone" --replace-fail "$tzline" \
    '  omarchy-notification-send "Timezone is part of your configuration: set time.timeZone = \"$4\"; then Apply changes"
  exit 0
  if false; then'
fi
# The timezone menu says where time.timeZone lives (#1304); quattro 2346d40 calls omarchy-apply-timezone (#2281).
tzmenu=$out/share/omarchy/bin/omarchy-menu-timezone
tzline='sudo timedatectl set-timezone "$timezone"'
grep -qF "$tzline" "$tzmenu" || tzline='sudo /usr/bin/omarchy-apply-timezone "$timezone"'
substituteInPlace "$tzmenu" --replace-fail "$tzline" "$(cat "${timezoneGuidance:?}")"
# The native session's user units (#2258). A manifest, not the whole etc/systemd/user:
# that directory also holds policies data/etc-overlay.nix declines (app-models.slice, session.slice.d).
# app-graphical.slice is linked by modules/nixos.nix, because uwsm ships one too (#2272).
if [ -e "$src/bin/omarchy-system-session" ]; then
  for unit in omarchy-hyprland.service omarchy-session.target omarchy-session-shutdown.target \
    omarchy-sleep-lock.service.d/10-omarchy-session.conf app-@autostart.service.d/10-omarchy.conf \
    app-flatpak-.scope.d/10-omarchy-session.conf app-.scope.d/10-omarchy.conf; do
    install -Dm444 "$src/etc/systemd/user/$unit" "$out/lib/systemd/user/$unit"
  done
  # Tailscale bridges' templates: [Install] stays, for systemctl --user enable <unit>@<name> (#2350).
  for unit in omarchy-tailscale-bridge@.service omarchy-tailscale-bridge-receive@.service; do
    if [ -e "$src/default/systemd/user/$unit" ]; then
      install -Dm444 "$src/default/systemd/user/$unit" "$out/lib/systemd/user/$unit"
    fi
  done
  # `enable` resolves /etc/systemd/user and saves this build's store path, which a collection deletes.
  # Why: docs/internals/modules/nixos.md, the bridge paragraph (#2350)
  bridge=$tree/bin/omarchy-tailscale-bridge
  if [ -e "$bridge" ]; then
    substituteInPlace "$bridge" \
      --replace-fail 'systemctl --user enable --now $(units "$name")' 'enable_units "$name"' \
      --replace-fail 'socket() { echo' 'enable_units() {
  local dir="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user" unit template wants link
  for unit in $(units "$1"); do
    template="${unit%%@*}@.service" wants=default.target.wants
    [[ $template == *-receive@.service ]] && wants=graphical-session.target.wants
    # Only the links `enable` wrote, to a build of this package: anything of the user stays.
    for link in "$dir/$unit" "$dir/$wants/$unit"; do
      [[ $(readlink "$link") != /nix/store/*-omarchy-*/share/systemd/user/"$template" ]] || rm -f "$link" || return 1
    done
    mkdir -p "$dir/$wants" || return 1
    ln -s "/etc/systemd/user/$template" "$link" 2>/dev/null ||
      [[ $(readlink "$link") == "/etc/systemd/user/$template" ]] ||
      { echo "$link is not a link this command made. Move it away and try again." >&2; return 1; }
  done
  # shellcheck disable=SC2046
  systemctl --user daemon-reload && systemctl --user start $(units "$1")
}
socket() { echo'
    # A file Home Manager owns resolves into the read-only store: leave it and say so (#2386).
    substituteInPlace "$bridge" \
      --replace-fail 'write_ssh_config() {' 'left_alone() {
  printf "%s\n%s\n" "$1" "$2" >&2
  notify --body-text "$2" "$1"
}

# The form Home Manager writes: an entry of an Include above every Host and Match.
ssh_includes_bridges() {
  awk -v want="${SSH_INCLUDE#Include }" '"'"'
    tolower($1) == "host" || tolower($1) == "match" { exit }
    tolower($1) == "include" { for (i = 2; i <= NF; i++) if ($i == want) found = 1 }
    END { exit !found }'"'"' "$1"
}

write_ssh_config() {' \
      --replace-fail '  if [[ ! -f $config ]] || ! grep -qxF "$SSH_INCLUDE" "$config"; then' '  if [[ -f $config && ! -w $(dirname "$config") ]]; then
    [[ -z $(bridges) ]] || ssh_includes_bridges "$config" || left_alone "ssh does not know the bridge: ~/.ssh/config is read-only." \
      "If it is not included already, add this to your Home Manager configuration: programs.ssh.includes = [ \"${SSH_INCLUDE#Include }\" ];"
    return 0
  fi
  if [[ ! -f $config ]] || ! grep -qxF "$SSH_INCLUDE" "$config"; then' \
      --replace-fail '    file=$(readlink -f "$CONFIG_HOME/$file")' '    local link="$CONFIG_HOME/$file"
    file=$(readlink -f "$link")
    if [[ ! -w $(dirname "$file") ]]; then
      [[ -z $rules ]] || left_alone "A browser does not open the bridge websites: $link is read-only." \
        "Home Manager manages it, so it was left alone. ssh and git are not affected."
      continue
    fi'
  fi
  # The hooks run from the store, not the profile: a stopping session must not run the next generation's bash.
  # ExecStart's start-hyprland is replaced by the module's drop-in (modules/nixos.nix).
  bash=$(command -v bash)
  sed -i -e "s|/usr/share/omarchy|$out/share/omarchy|g" -e 's|/usr/bin/|/run/current-system/sw/bin/|g' \
    -e "s|=/bin/bash |=$bash |g" -e "s|=-/bin/bash |=-$bash |g" \
    $(find "$out/lib/systemd/user" -type f)
fi
