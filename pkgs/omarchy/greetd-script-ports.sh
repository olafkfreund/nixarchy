# Preserve command metadata while directing the Arch login and splash writers
# to the NixOS configuration that owns those settings.
greeter_bin=$1
theme_command=omarchy-theme-set-login
if [ -e "$greeter_bin/omarchy-theme-set-splash" ]; then
  theme_command=omarchy-theme-set-splash
fi
for command in omarchy-system-login omarchy-system-login-recover "$theme_command-colors" "$theme_command-picture" omarchy-update-boot-splash; do
  target=$greeter_bin/$command
  # New in quattro f327c2d (#2432).
  if [ "$command" = "$theme_command-picture" ] && [ ! -e "$target" ]; then continue; fi
  grep -q '^# omarchy:summary=' "$target"
  sed -n '1p; /^# omarchy:/p' "$target" >"$target.port"
  {
    cat "$target.port"
    printf '%s\n' 'echo "Configure the login screen and boot splash through your NixOS configuration." >&2' 'exit 1'
  } >"$target"
  rm "$target.port"
done

target=$greeter_bin/$theme_command
grep -q '^# omarchy:summary=' "$target"
sed -n '1p; /^# omarchy:/p' "$target" >"$target.port"
{
  cat "$target.port"
  printf '%s\n' 'if command -v nixarchy-greeter-sync >/dev/null; then' '  nixarchy-greeter-sync >/dev/null' 'fi'
} >"$target"
rm "$target.port"
