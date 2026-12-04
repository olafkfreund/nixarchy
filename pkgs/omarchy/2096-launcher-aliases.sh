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

is_webapp() {
  [[ -f $1 && ! -L $1 ]] && grep -qE '^Exec=.*(omarchy-launch-webapp|omarchy-webapp-handler)' -- "$1"
}

webapp_marker() {
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Removed web app' 'Exec=false' 'Hidden=true' 'X-Nixarchy-Removed-WebApp=true'
}

is_webapp_marker() {
  [[ -f $1 && ! -L $1 ]] && webapp_marker | '@cmp@' -s -- - "$1"
}

is_stock_copy() {
  [[ -f $2 && ! -L $2 ]] && '@cmp@' -s -- "$1" "$2"
}

report_webapp_conflict() {
  printf 'Kept %s. Move this launcher or update its managing configuration before removing the bundled web app.\n' "$1" >&2
}

remove_bundled_webapp() (
  local stock=$1 apps=$2 raw=${1##*/} canonical target tmp
  canonical=$(canonical_desktop_name "$raw") || return 1
  target=$apps/$canonical
  if [[ -e $target || -L $target ]]; then
    if ! is_webapp_marker "$target"; then
      report_webapp_conflict "$target"
      return 1
    fi
  else
    mkdir -p -- "$apps" || return 1
    tmp=$(mktemp -- "$apps/.removed-webapp.XXXXXXXX") || return 1
    trap 'rm -f -- "$tmp"' EXIT
    webapp_marker > "$tmp" || return 1
    # Publish a complete override only if the ID is free, including dangling links.
    ln -T -- "$tmp" "$target" || is_webapp_marker "$target" || return 1
  fi
  if [[ $raw != "$canonical" ]]; then
    local dir
    for dir in "$apps" "$HOME/.local/share/applications"; do
      if is_stock_copy "$stock" "$dir/$raw"; then
        rm -f -- "$dir/$raw" || return 1
      fi
    done
  fi
)
