# Preserve command metadata while directing the Arch login and splash writers
# to the NixOS configuration that owns those settings.
greeter_bin=$1
commands=(omarchy-system-login omarchy-system-login-recover omarchy-update-boot-splash)
# Quattro rc2 removed the two login-theme writers together.
if [[ -e "$greeter_bin/omarchy-theme-set-login" || -e "$greeter_bin/omarchy-theme-set-login-colors" ]]; then
  commands+=(omarchy-theme-set-login-colors)
  port_theme_set_login=1
fi
for command in "${commands[@]}"; do
  target=$greeter_bin/$command
  grep -q '^# omarchy:summary=' "$target"
  sed -n '1p; /^# omarchy:/p' "$target" >"$target.port"
  {
    cat "$target.port"
    printf '%s\n' 'echo "Configure the login screen and boot splash through your NixOS configuration." >&2' 'exit 1'
  } >"$target"
  rm "$target.port"
done

if [[ ${port_theme_set_login:-} ]]; then
  target=$greeter_bin/omarchy-theme-set-login
  grep -q '^# omarchy:summary=' "$target"
  sed -n '1p; /^# omarchy:/p' "$target" >"$target.port"
  {
    cat "$target.port"
    printf '%s\n' 'if command -v nixarchy-greeter-sync >/dev/null; then' '  nixarchy-greeter-sync >/dev/null' 'fi'
  } >"$target"
  rm "$target.port"
fi
