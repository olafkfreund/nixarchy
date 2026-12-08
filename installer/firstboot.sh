# nixarchy-firstboot -- create the account on a machine from the VM image.
#
# Runs on tty1 from nixarchy-firstboot.service (modules/firstboot.nix) until
# @marker@ exists. The questions are the installer's own functions, extracted
# from installer/install.sh at build time (@ask@). The login screen will not
# start before the marker, and the marker is written only once the rebuilt
# system has the account, so no path from here ends at a desktop or a shell
# with nobody to log in as.

# Paths are spliced in at build time, so shellcheck cannot follow them here.
# No `set -x`, ever: a password hash passes through here.
# shellcheck source=./gum-env.sh disable=SC1091
source @gumenv@
# shellcheck source=./lib/ui.sh disable=SC1091
source @ui@
export UI_LOGO_WIDE=@logo@
export UI_LOGO_COMPACT=@logocompact@
export UI_LOGO=@logo@
export UI_KEYMAPS=@keymaps@
export TZDIR=@tzdata@/share/zoneinfo
ui_palette
# shellcheck disable=SC1091
source @ask@

marker=@marker@
flake=/etc/nixos
log=/var/log/nixarchy-firstboot.log

# The installer's system users are spliced in at build time; here they are on
# the machine. A uid under 1000, or nobody, is not a name a person may take.
RESERVED_USERS=$(awk -F: '$3 < 1000 || $3 >= 65534 { printf "%s ", $1 }' /etc/passwd)
export RESERVED_USERS

# Recovery belongs to disk encryption, which the image does not use.
ask_recovery() { :; }

# Escape or a failed prompt: nothing has been written yet, so start over. The
# service restarts on failure; tty1 is never left without a question on it.
ui_abort() {
  ui_left ""
  ui_left "\e[1mNothing was changed. Starting again...\e[0m"
  sleep 2
  exit 1
}

keymap="" username="" hostname="" timezone="" password_hash=""
xkb_layout=us xkb_variant=""

while :; do
  ask_keymap
  ask_identity
  ui_screen "Ready to set up this machine..."
  ui_left "User:      $username"
  ui_left "Hostname:  $hostname"
  ui_left "Timezone:  $timezone"
  ui_left "Keyboard:  $keymap"
  echo
  gum confirm --padding "$(ui_gum_pad)" "Create the account and start the desktop?" && break
done

# The machine's one host directory takes the chosen name: the directory name
# is the hostname, and `nh os switch` looks the configuration up by it.
personalise() {
  local current
  current=$(find "$flake/hosts" -mindepth 1 -maxdepth 1 -type d -printf '%f\n')
  [ "$(wc -l <<<"$current")" = 1 ] && [ -n "$current" ] || {
    echo "nixarchy-firstboot: expected one machine under $flake/hosts, found: ${current:-none}" >&2
    return 1
  }
  if [ "$current" != "$hostname" ]; then
    mv "$flake/hosts/$current" "$flake/hosts/$hostname" || return 1
  fi
  printf '{\n  username = "%s";\n  timezone = "%s";\n  keymap = "%s";\n  xkblayout = "%s";\n  xkbvariant = "%s";\n}\n' \
    "$username" "$timezone" "$keymap" "$xkb_layout" "$xkb_variant" \
    >"$flake/hosts/$hostname/account.nix" || return 1
  git -C "$flake" add -A || return 1

  # Outside the repository, root-owned: the same place and mode the installer uses.
  (umask 077 && mkdir -p /var/lib/nixarchy && printf '%s\n' "$password_hash" >/var/lib/nixarchy/password.hash) || return 1
  chown 0:0 /var/lib/nixarchy/password.hash || return 1
  chmod 0600 /var/lib/nixarchy/password.hash || return 1

  mkdir -p /etc/nixarchy && printf '%s\n' "$hostname" >/etc/nixarchy/hostname || return 1
  hostnamectl set-hostname "$hostname" || true
}

# The rebuild, then the account it was for, then the marker -- in that order.
provision() {
  local passwd uid gid
  personalise || return 1
  echo "Building the system for $username. This takes a few minutes and needs no network."
  nixos-rebuild switch --offline --flake "$flake#$hostname" 2>&1 | tee -a "$log" || return 1
  passwd=$(getent passwd "$username") || {
    echo "nixarchy-firstboot: the rebuild finished but $username does not exist." >&2
    return 1
  }
  uid=$(cut -d: -f3 <<<"$passwd")
  gid=$(cut -d: -f4 <<<"$passwd")
  chown -R "$uid:$gid" "$flake" || return 1
  touch "$marker.tmp" && mv "$marker.tmp" "$marker"
}

until provision; do
  echo
  ui_left "\e[31mSetting up did not finish.\e[0m The log is $log."
  ui_left "No login exists yet, so nothing is lost by trying again."
  # A no ends this run; the service starts the questions again.
  gum confirm --padding "$(ui_gum_pad)" "Try again with the same answers?" || exit 1
done

unset password_hash
ui_left "Starting the desktop..."
systemctl start --no-block display-manager.service
