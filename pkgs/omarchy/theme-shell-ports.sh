# Sourced by the install phase for a source whose theme commands are Bash.
# theme-core-ports.sh is its counterpart for the compiled ones (#2432).

# A theme switch hands the new wallpaper over in one shell call under a 2 s
# limit, outside and inside omarchy-shell; past it, theme-set falls back to
# colours only and the old wallpaper stays up (#2303).
# Why: docs/internals/pkgs/patching.md#theme-set-copies-from-the-store-writable
# The Zed setter is appended after obsidian so --replace-fail catches an upstream -zed.
# Why: docs/internals/pkgs/patching.md#zed-theme-setter-has-no-upstream-equivalent
substituteInPlace $out/share/omarchy/bin/omarchy-theme-set \
  --replace-fail '  timeout 2 omarchy-shell "$@" >/dev/null 2>&1' '  OMARCHY_SHELL_IPC_TIMEOUT="${OMARCHY_SHELL_IPC_TIMEOUT:-10s}" timeout "${OMARCHY_SHELL_IPC_TIMEOUT:-10s}" omarchy-shell "$@" >/dev/null 2>&1' \
  --replace-fail \
    'cp -r "$OMARCHY_THEMES_PATH/$THEME_NAME/"* "$NEXT_THEME_PATH/"' \
    'cp -r --no-preserve=mode "$OMARCHY_THEMES_PATH/$THEME_NAME/"* "$NEXT_THEME_PATH/"' \
  --replace-fail ':-/usr/share/omarchy/themes}' ":-$packagedThemes}" \
  --replace-fail 'cp -r --update=none' 'cp -r --no-preserve=mode --update=none' \
  --replace-fail \
    '  omarchy-theme-set-obsidian
' \
    '  omarchy-theme-set-obsidian
  omarchy-theme-set-zed
'

# A theme the user chose stays; gsettings quotes its value, so strip the quotes (\047).
substituteInPlace $out/share/omarchy/bin/omarchy-theme-set-gnome \
  --replace-fail 'set_if_changed icon-theme "Adwaita"' \
    'current=$(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null | tr -d "\047" || true)
case $current in
  Yaru* | Adwaita | hicolor | "") set_if_changed icon-theme "Adwaita" ;;
esac'

# Why: docs/internals/pkgs/patching.md#the-browser-theme-policy-and-why-402-broke-it
substituteInPlace $out/share/omarchy/bin/omarchy-theme-set-browser \
  --replace-fail 'saw_any=false' \
  "$(cat $browserWritable)"$'\nsaw_any=false' \
  --replace-fail "stat -c '%U:%G %a'" "stat -c '%u %a'" \
  --replace-fail 'root:root 644' '$EUID 644'
