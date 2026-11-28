# Preserve command metadata while directing the Arch login and splash writers
# to the NixOS configuration that owns those settings.
greeter_bin=$out/share/omarchy/bin
for command in omarchy-system-login omarchy-system-login-recover omarchy-theme-set-login-colors omarchy-update-boot-splash; do
  target=$greeter_bin/$command
  grep -q '^# omarchy:summary=' "$target"
  sed -n '1p; /^# omarchy:/p' "$target" >"$target.port"
  {
    cat "$target.port"
    printf '%s\n' 'echo "Configure the login screen and boot splash through your NixOS configuration." >&2' 'exit 1'
  } >"$target"
  rm "$target.port"
done

target=$greeter_bin/omarchy-theme-set-login
grep -q '^# omarchy:summary=' "$target"
sed -n '1p; /^# omarchy:/p' "$target" >"$target.port"
{
  cat "$target.port"
  printf '%s\n' 'if command -v nixarchy-greeter-sync >/dev/null; then' '  nixarchy-greeter-sync >/dev/null' 'fi'
} >"$target"
rm "$target.port"
