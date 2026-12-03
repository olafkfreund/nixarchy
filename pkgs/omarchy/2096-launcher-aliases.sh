#!/usr/bin/env bash

desktop_data_home() {
  if [[ ${XDG_DATA_HOME:-} == /* ]]; then
    printf '%s\n' "$XDG_DATA_HOME"
  else
    printf '%s\n' "$HOME/.local/share"
  fi
}

canonical_desktop_name() {
  case "$1" in
    foot.desktop | imv.desktop | mpv.desktop) return 1 ;;
    omarchy-*) printf '%s\n' "$1" ;;
    *) printf 'omarchy-%s\n' "$1" ;;
  esac
}

canonical_matches_stock() {
  local stock=$1 canonical=$2 data_home=$3 dir file
  local -a data_dirs=()
  IFS=: read -r -a data_dirs <<< "${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
  for dir in "$data_home" "${data_dirs[@]}" "$HOME/.nix-profile/share"; do
    [[ $dir == /* ]] || continue
    file=$dir/applications/$canonical
    [[ -f $file ]] || continue
    '@cmp@' -s -- "$stock" "$file"
    return $?
  done
  return 1
}

emit_stock_aliases() {
  local stock_dir=$1 data_home stock raw canonical legacy
  data_home=$(desktop_data_home)
  for stock in "$stock_dir"/*.desktop; do
    raw=${stock##*/}
    legacy=$data_home/applications/$raw
    [[ -f $legacy && ! -L $legacy ]] || continue
    canonical=$(canonical_desktop_name "$raw") || continue
    [[ $canonical != "$raw" ]] || continue
    '@cmp@' -s -- "$stock" "$legacy" || continue
    canonical_matches_stock "$stock" "$canonical" "$data_home" || continue
    printf 'stock-alias\t%s\t%s\n' "${canonical%.desktop}" "${raw%.desktop}"
  done
}
