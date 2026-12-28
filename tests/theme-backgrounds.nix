# The stock themes' stills reach a theme switch (#2246).
#
# Omarchy 4.6 moved the stills out of its tree into omarchy-themes-backgrounds,
# which omarchy-theme-set reads from OMARCHY_PACKAGED_THEMES_PATH, defaulting to
# Arch's /usr/share/omarchy/themes. With nothing there, every stock theme fell
# back to the generated omarchy.png. This runs the shipped omarchy-theme-set
# headless, as Home Manager's first-run seeding does, with that variable unset,
# so the default baked into the package is what is under test.
#
# Two switches, because the second is the one a read-only staged file breaks:
# `cp -r` from the store keeps 0444/0555 modes, so every staged file must be
# writable. Measured breaks: without the default, Tokyo Night has no staged
# background; without --no-preserve=mode, 1-winding-road.webp is staged 0444.
{
  pkgs,
  omarchy,
  backgrounds,
}:

pkgs.runCommand "nixarchy-theme-backgrounds"
  {
    nativeBuildInputs = [
      pkgs.jq
      pkgs.util-linux
    ];
  }
  ''
    tree=${omarchy}/share/omarchy
    packaged=${backgrounds}/share/omarchy/themes
    unset OMARCHY_PACKAGED_THEMES_PATH
    export HOME=$PWD/home XDG_RUNTIME_DIR=$PWD/run OMARCHY_PATH=$tree OMARCHY_THEME_HEADLESS=1
    export PATH=${omarchy}/bin:$PATH
    mkdir -p "$HOME" "$XDG_RUNTIME_DIR"
    state=$HOME/.local/state/omarchy/current
    from=$packaged
    # The Go program replaces a file by renaming over it, which needs only a writable folder (#2432).
    replaced=()
    [ ! -e "$tree/bin/omarchy-theme-core" ] || replaced=(-type d)

    fail() {
      echo "FAIL: $*" >&2
      exit 1
    }

    switch() {
      local name=$1 slug=$2 rc=0 bg still ro
      omarchy-theme-set "$name" > log 2>&1 || rc=$?
      [ "$rc" = 0 ] || { cat log >&2; fail "omarchy-theme-set '$name' exited $rc"; }
      [ "$(cat "$state/theme.name" 2>/dev/null)" = "$slug" ] || { cat log >&2; fail "'$name' was not staged"; }
      [ -e "$state/background" ] || fail "'$name' left no background, not even a generated one"
      bg=$(readlink -f "$state/background")
      still=''${bg##*/}
      case $bg in
        "$state/theme/backgrounds/"*) ;;
        *) fail "'$name' background $bg is outside the staged theme" ;;
      esac
      [ "$still" != omarchy.png ] || fail "'$name' got the generated omarchy.png: no packaged still reached it"
      cmp -s "$bg" "$from/$slug/backgrounds/$still" || fail "'$name' background $still is not the one in $from"
      ro=$(find "$state/theme" "''${replaced[@]}" ! -perm -u+w -print -quit)
      [ -z "$ro" ] || fail "'$name' staged something read-only, which the next switch cannot replace: $ro"
      echo "ok  $name -> $still"
    }

    switch "Tokyo Night" tokyo-night
    switch "Catppuccin" catppuccin
    # The person's own theme, replacing one that came from the store.
    from=$HOME/.config/omarchy/themes
    mkdir -p "$from/my-own/backgrounds"
    cp --no-preserve=mode "$tree/themes/nord/colors.toml" "$from/my-own/"
    cp --no-preserve=mode "$tree/themes/nord/preview.png" "$from/my-own/backgrounds/1-own.png"
    switch "my-own" my-own

    # shellcheck disable=SC2154  # Nix supplies out to the builder.
    touch "$out"
  ''
