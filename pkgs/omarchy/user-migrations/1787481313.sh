# Move Retro 82 to Afterglow, the theme that replaces it. Quiet when there is
# nothing to do: activation runs it at every switch.

# Dated before 1787481315 so a 4.0 upgrade gets here before that swaps a removed
# theme for the default.
# Home Manager activation runs this too, before it replaces a vanished theme
# with the default (modules/home.nix, #2281). At login it then finds nothing to do.
[[ -d $OMARCHY_PATH/themes/afterglow && ! -d $OMARCHY_PATH/themes/retro-82 ]] || exit 0
. "$OMARCHY_PATH/lib/nixarchy-store-owned.sh"

# A folder is Home Manager's when it, or anything in it, is a link into the store.
managed() {
  local link
  ! store_owned "$1" || return 0
  while IFS= read -r -d '' link; do
    ! store_owned "$link" || return 0
  done < <(find "$1" -type l -print0)
  return 1
}

current="$HOME/.local/state/omarchy/current"
themes="$HOME/.config/omarchy/themes"
backgrounds="$HOME/.config/omarchy/backgrounds"

active=$(cat "$current/theme.name" 2>/dev/null || true)
wallpaper=$(readlink -f "$current/background" 2>/dev/null || true)
linked=$wallpaper
moved=""

# A Retro 82 of the user's own, with a palette and wallpapers, works without the
# bundled one and stays. Only a bundled wallpaper on screen has to go.
own="$themes/retro-82"
if [[ ( -f $own/colors.toml || -f $own/alacritty.toml ) && -d $own/backgrounds ]]; then
  if [[ $active == "retro-82" && $wallpaper == */current/theme/backgrounds/* && ! -f $own/backgrounds/${wallpaper##*/} ]]; then
    OMARCHY_THEME_WAIT=1 OMARCHY_RELOAD_SKIP_REPLACED=1 omarchy-theme-set retro-82
  fi
  exit 0
fi

# Overrides and backgrounds the user added to Retro 82 carry over to Afterglow.
for dir in "$themes" "$backgrounds"; do
  if [[ -d $dir/retro-82 && ! -e $dir/afterglow && ! -L $dir/afterglow ]]; then
    if managed "$dir/retro-82"; then
      echo "$dir/retro-82 is Home Manager's, so it stays. Rename it to afterglow in your configuration." >&2
      continue
    fi
    # The link resolves every folder above it, so a linked ~/.config must too.
    from=$(readlink -f -- "$dir/retro-82")
    mv "$dir/retro-82" "$dir/afterglow" || exit 1
    echo "Moved $dir/retro-82 to afterglow, the theme that replaces it"
    wallpaper=${wallpaper/#"$from/"/"$dir/afterglow/"}
    moved=1
  fi
done

if [[ $active == "retro-82" ]]; then
  # A wallpaper of the user's own stays on screen; a bundled one gives way to the boat.
  if [[ ! -f $wallpaper ]] || [[ $wallpaper == */current/theme/backgrounds/* && ! -f $themes/afterglow/backgrounds/${wallpaper##*/} ]]; then
    wallpaper="$current/theme/backgrounds/0-the-forgotten-boat.webp"
  fi

  mkdir -p "$HOME/.local/state/omarchy/theme-backgrounds"
  record="$HOME/.local/state/omarchy/theme-backgrounds/afterglow"
  # A run that moved the folders but could not switch leaves a dangling link, and
  # its record is the only trace of the person's wallpaper.
  if [[ -n $linked || ! -s $record ]]; then
    printf '%s\n' "$wallpaper" >"$record"
  fi
fi

if [[ $active == "retro-82" || ( $active == "afterglow" && -n $moved ) ]]; then
  OMARCHY_THEME_WAIT=1 OMARCHY_RELOAD_SKIP_REPLACED=1 omarchy-theme-set afterglow
fi
