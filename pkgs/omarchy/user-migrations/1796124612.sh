# shellcheck shell=bash disable=SC2154 # The packaged iconGuard supplies apps, links and current.
# shellcheck source=/dev/null
source @modelLib@/model-icon-guards.sh || exit 1
fallbacks="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/agent-local/icons"
[[ ! -e $current/icons.name || -f $current/icons.name ]] || exit 0
selection=$(omarchy-icons-current --id) || exit 0
[[ $selection =~ ^[a-z0-9_][a-z0-9._+-]*$ ]] || exit 0

# Match the writer's overlay order, including templates and cloned sets.
selected_source() {
  local name=$1 dir src chosen=''
  for dir in "$OMARCHY_PATH/icons/$selection" "$HOME/.config/omarchy/icons/$selection"; do
    for src in "$dir/$name"{,.tpl}; do
      [[ -f $src && ( ! -L $src || ! -e $dir/.git ) ]] && chosen=$src
    done
  done
  [[ -n $chosen && -r $chosen ]] && printf '%s\n' "$chosen"
}

source_state() {
  local src
  src=$(selected_source "$1") && stat -Lc '%n %d:%i:%s:%y:%z' -- "$src"
}

generated_tile() {
  local file=$1 name=$2 vendor sum original
  [[ $name =~ ^omarchy-models-([a-z0-9-]+)\.svg$ ]] || return 1
  vendor=${BASH_REMATCH[1]}
  regular "$file" && [[ -s $file ]] && original=$(identity "$file") &&
    pin_regular "$file" 4 && [[ $file -ef /proc/self/fd/4 ]] &&
    sum=$(sha256sum <&4) && grep -Fxq -- "${sum%% *}  $vendor.svg" @modelLib@/legacy-model-icons.sha256 &&
    [[ $(identity "$file") == "$original" ]]
}

declare -A sources=()
# The writer can replace a fallback link before the conversion loop ever sees it.
safe_dir "$apps" && safe_dir "$links" && safe_dir "$current" || exit 0
absent "$current/icons" || safe_dir "$current/icons" || exit 0
[[ $fallbacks == /* && $(realpath -m -- "$fallbacks") == "$fallbacks" ]] && ! store_owned "$fallbacks" || exit 0
for file in "$current/icons"/*.svg; do
  [[ $(stat -c %h -- "$file") == 1 ]] || exit 0
done
for file in "$links"/*.svg; do
  name=${file##*/}
  fallback="$fallbacks/$name"
  if [[ -L $file ]]; then
    # readlink in the writer strips trailing newlines. Refuse lookalike targets.
    target=$(readlink -- "$file") || exit 0
    if [[ $target == "$fallback" || $target == "$current/icons/$name" ]]; then
      links_to "$file" "$target" && [[ $(stat -c '%u:%h' -- "$file") == "$EUID:1" ]] || exit 0
      # A template can fail to render. The writer may then restore the fallback.
      src=$(selected_source "$name") || src=''
      if [[ $target == "$fallback" ]] || { [[ $src != *.svg ]] && ! absent "$fallback"; }; then
        safe_dir "$fallbacks" && generated_tile "$fallback" "$name" &&
          safe_dir "$fallbacks" && safe_dir "$links" && links_to "$file" "$target" || exit 0
      fi
    fi
  elif [[ $name == omarchy-models-* ]] && state=$(source_state "$name"); then
    sources[$name]=$state
  fi
done
safe_paths && exec {current_fd}<"$current" && [[ $current -ef /proc/self/fd/$current_fd ]] || exit 0
lock="$current/.icons.lock"
lock_fd=
if ! absent "$lock"; then
  regular "$lock" && pin_regular "$lock" 4 && exec {lock_fd}<&4 && [[ $lock -ef /proc/self/fd/$lock_fd ]] || exit 0
fi
omarchy-theme-set-icons || exit 0
safe_paths && [[ $current -ef /proc/self/fd/$current_fd ]] && regular "$lock" &&
  { [[ -z ${lock_fd:-} ]] || [[ $lock -ef /proc/self/fd/$lock_fd ]]; } &&
  pin_regular "$lock" 4 && open_lock "$current" .icons.lock 7 && [[ /proc/self/fd/4 -ef /proc/self/fd/7 ]] || exit 0

convert_tile() (
  local name=$1 tile="./$1" rendered="$current/icons/$1" fallback="$fallbacks/$1"
  local original rendered_id fallback_id
  [[ -n ${sources[$name]:-} ]] && safe_dir "$links" && cd -P -- "$links" && [[ . -ef $links ]] &&
    safe_dir "$current/icons" && exec 8<"$current/icons" &&
    safe_dir "$fallbacks" && exec 5<"$fallbacks" || exit 0
  rendered_ok() {
    [[ -f $rendered && -O $rendered && -s $rendered && ! -L $rendered && $(stat -c %h -- "$rendered") == 1 ]]
  }
  rendered_ok && rendered_id=$(identity "$rendered") &&
    regular "$tile" && original=$(identity "$tile") &&
    regular "$fallback" && fallback_id=$(identity "$fallback") &&
    generated_tile "$tile" "$name" && generated_tile "/proc/self/fd/5/$name" "$name" &&
    [[ $(omarchy-icons-current --id) == "$selection" && $(source_state "$name") == "${sources[$name]}" ]] &&
    safe_dir "$current/icons" && [[ $current/icons -ef /proc/self/fd/8 && $current/.icons.lock -ef /proc/self/fd/7 ]] &&
    rendered_ok && [[ $(identity "$rendered") == "$rendered_id" ]] &&
    safe_dir "$fallbacks" && [[ $fallbacks -ef /proc/self/fd/5 ]] &&
    regular "$fallback" && [[ $(identity "$fallback") == "$fallback_id" ]] &&
    safe_dir "$links" && [[ . -ef $links ]] && regular "$tile" && [[ $(identity "$tile") == "$original" ]] &&
    ln -sfT -- "$rendered" "$tile" || :
)
for file in "$links"/omarchy-models-*.svg; do convert_tile "${file##*/}"; done

add_titlebar() (
  local entry=$1 recipe name icon app_id original tmp
  safe_dir "$apps" && cd -P -- "$apps" && [[ . -ef $apps ]] || exit 0
  entry=./${entry##*/}
  ! store_owned "$entry" && regular "$entry" && original=$(identity "$entry") &&
    pin_regular "$entry" 4 && [[ $entry -ef /proc/self/fd/4 ]] || exit 0
  recipe=${entry##*/omarchy-models-}
  recipe=${recipe%.desktop}
  [[ $recipe =~ ^[a-z0-9][a-z0-9._-]*$ ]] || exit 0
  name=$(sed -n '3s/^Name=//p' /proc/self/fd/4) || exit 0
  icon=$(sed -n '6s/^Icon=//p' /proc/self/fd/4) || exit 0
  [[ -n $name && ! $name =~ [[:cntrl:]] && ( $icon =~ ^omarchy-models-[a-z0-9-]+$ || $icon == omarchy-agent ) ]] || exit 0
  app_id="org.omarchy.local.$recipe"
  cmp -s /proc/self/fd/4 - <<ENTRY || exit 0
[Desktop Entry]
Version=1.0
Name=$name
Comment=Start a coding agent on $name, running on this machine
Exec=omarchy-agent --local-model $recipe --app-id=$app_id
Icon=$icon
StartupWMClass=$app_id
Terminal=false
Type=Application
Categories=Development;
X-Omarchy-Dock-Click=new
ENTRY
  safe_dir "$apps" && [[ . -ef $apps ]] && new_sibling || exit 0
  sed "/^Icon=/a X-Omarchy-Titlebar-Icon=$icon-logo" /proc/self/fd/4 > /proc/self/fd/6 &&
    chmod --reference=/proc/self/fd/4 -- /proc/self/fd/6 &&
    safe_dir "$apps" && regular "$entry" && regular "$tmp" &&
    [[ . -ef $apps && $tmp -ef /proc/self/fd/6 && $entry -ef /proc/self/fd/4 && $(identity "$entry") == "$original" ]] &&
    mv -fT -- "$tmp" "$entry" || :
)
for entry in "$apps"/omarchy-models-*.desktop; do add_titlebar "$entry"; done
