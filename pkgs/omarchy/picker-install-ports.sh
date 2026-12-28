# Sourced from omarchy's installPhase (#2281): edits for what 237a63e added, each
# only where the source has the file. The store paths come in as derivation
# attributes, so they cost the install phase nothing.
bin=$out/share/omarchy/bin

# Game Vibes and the studios start a server with whatever node is on PATH; no
# NixOS machine is sure to have one.
for launcher in omarchy-studio-launch omarchy-games-vibes-launch; do
  if [ -e "$bin/$launcher" ] && grep -q 'setsid node ' "$bin/$launcher"; then
    substituteInPlace "$bin/$launcher" --replace-fail 'setsid node ' "setsid ${studioNode:?} "
  fi
done

if [ -e "$bin/omarchy-screensaver-run" ]; then
  substituteInPlace "$bin/omarchy-branding-screensaver" \
    --replace-fail '/usr/lib/omarchy-screensaver/omarchy-screensaver force' "${nativeScreensaver:?} force"
  substituteInPlace "$bin/omarchy-screensaver-run" \
    --replace-fail '/usr/lib/qt6/bin/qsb' "${shaderCompiler:?}"
fi

if [ -e "$bin/omarchy-install-progress" ]; then
  install -m755 "${installProgress:?}" "$bin/omarchy-install-progress"
fi

if [ -e "$bin/omarchy-cursors" ]; then
  substituteInPlace "$bin/omarchy-cursors" \
    --replace-fail '#!/usr/bin/python3' "#!${cursorPython:?}" \
    --replace-fail 'Path("/usr/local/share/icons"), Path("/usr/share/icons")' \
      'Path("/run/current-system/sw/share/icons"), Path(f"/etc/profiles/per-user/{HOME.name}/share/icons")'
  substituteInPlace "$out/share/omarchy/default/cursors/render.py" \
    --replace-fail '/usr/share/icons/Adwaita/cursors' "${adwaitaCursors:?}"
  # Nobody's cursor changes until they pick one.
  sed -i '/# A new account starts on Kite/,/^  fi$/d' "$out/share/omarchy/install/user/theme.sh"
  if grep -qi kite "$out/share/omarchy/install/user/theme.sh"; then
    echo "install/user/theme.sh still seeds a cursor" >&2
    exit 1
  fi
  cursors=$(HOME=$TMPDIR OMARCHY_PATH=$out/share/omarchy "$cursorPython" -EsB "$bin/omarchy-cursors" list)
  grep -qi kite <<< "$cursors"
fi

if [ -e "$bin/omarchy-apply-app-setup" ]; then
  install -m755 "${appSetup:?}" "$bin/omarchy-apply-app-setup"
  # Its policy names /usr/bin, and nothing here runs as root through it.
  rm "$out/share/omarchy/default/polkit/org.omarchy.apply-app-setup.policy"
  # pkexec resets PATH, so in a terminal these go through sudo. Callers name
  # /usr/bin, where NixOS has only env; the system profile has the rest.
  map='[[ ${1:-} != /usr/bin/* || -x $1 ]] || set -- "/run/current-system/sw/bin/${1##*/}" "${@:2}"'
  if grep -q 'type -P' "$bin/omarchy-sudo-prompt"; then
    # Bare names come from the system's own folder and nowhere else: never the caller's PATH.
    substituteInPlace "$bin/omarchy-sudo-prompt" \
      --replace-fail 'program=${1:-}' "$map"'
program=${1:-}' \
      --replace-fail 'PATH=/usr/bin:/usr/sbin type -P' 'PATH=/run/current-system/sw/bin type -P'
    map=
  fi
  substituteInPlace "$bin/omarchy-sudo-prompt" \
    --replace-fail 'if [[ -n ${WAYLAND_DISPLAY:-}' "${map:+$map
}"'if [[ ! -t 0 && -n ${WAYLAND_DISPLAY:-}'
  # The extension is declared, so a browser restart loads nothing.
  sed -i '/^# The browser only picks up the extension when it starts/,$d' "$bin/omarchy-install-service-1password"
fi

# The disk lock panel asks for the password, then runs as root on an Arch PATH
# and fails without a word. The terminal shows omarchy-luks-tpm2's guidance.
if grep -qs 'omarchy.disklock open' "$bin/omarchy-security-tpm"; then
  substituteInPlace "$bin/omarchy-security-tpm" \
    --replace-fail 'if [[ $(omarchy-shell omarchy.disklock open 2>/dev/null) != "ok" ]]; then' 'if true; then'
fi

# Upstream signs every linked network out and deletes its state, then asks pacman, which
# always refuses here (#2432). Ask first.
substituteInPlace "$bin/omarchy-remove-service-tailscale" \
  --replace-fail 'echo "Removing Tailscale..."' 'echo "Removing Tailscale..."
omarchy-pkg-drop tailscale || exit'

# omarchy-webapp-install writes to the person's data folder, wherever that is (#2432).
for f in omarchy-install-service-google omarchy-remove-service-google; do
  [ -e "$bin/$f" ] || continue
  substituteInPlace "$bin/$f" \
    --replace-fail $'\nset -e\n' $'\nset -e\n\n# shellcheck source=/dev/null\nsource \''"${launcherAliases:?}"$'\'\napps=$(desktop_data_home)/applications\n' \
    --replace-fail '$HOME/.local/share/applications' '$apps'
done
if [ -e "$bin/omarchy-install-service-google" ]; then
  sed -i '/^  "\(install\|remove\)\.service\.google"/s|\$HOME/\.local/share/applications|${XDG_DATA_HOME:-$HOME/.local/share}/applications|g' \
    "$out/share/omarchy/default/omarchy/omarchy-menu.jsonc"
fi

# pacman's answer picks between Omarchy's repository and the AUR; here it is
# always the first, whose command names what to enable.
if grep -q 'pacman -Si' "$bin/omarchy-install-browser"; then
  substituteInPlace "$bin/omarchy-install-browser" \
    --replace-fail 'pacman -Si "$1" &>/dev/null' 'true'
fi
unset bin launcher cursors f
