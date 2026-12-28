# shellcheck shell=bash disable=SC2154 # home-links-quattro supplies migrationPackage and legacyTile.
# shellcheck disable=SC2015,SC2016 # Compound assertions report either failure; race scripts expand variables when invoked.
# Sourced by home-links-quattro with its disposable home and snapshot helpers.
setup_icons() {
  new_case
  current="$HOME/.local/state/omarchy/current"
  apps="$XDG_DATA_HOME/applications"
  links="$XDG_DATA_HOME/icons/hicolor/scalable/apps"
  set_dir="$HOME/.config/omarchy/icons/test-set"
  fallbacks="$XDG_STATE_HOME/omarchy/agent-local/icons"
  mkdir -p "$current" "$apps" "$links" "$set_dir" "$fallbacks"
  echo test-set > "$current/icons.name"
  cp --no-preserve=mode "$legacyTile" "$fallbacks/omarchy-models-local.svg"
  for vendor in local custom foreign; do
    echo '<svg><!-- selected --></svg>' > "$set_dir/omarchy-models-$vendor.svg"
  done
  tile="$links/omarchy-models-local.svg"
  cp --no-preserve=mode "$legacyTile" "$tile"
}

refresh() (
  if [[ $layout == defaults ]]; then unset XDG_DATA_HOME XDG_STATE_HOME; fi
  bash -euo pipefail "$script" || exit "$?"
  [[ ! -e $TMPDIR/bulk-called ]] || die 'migration invoked bulk launcher helper'
)

migration_cases() {
  local id=1796124612 script="$migrationPackage/scripts/1796124612.sh"
  echo "Testing packaged icon migration $id"
  setup_icons
  mv "$XDG_DATA_HOME/icons" "$HOME/dotfiles"
  ln -s "$HOME/dotfiles" "$XDG_DATA_HOME/icons"
  run_unchanged "ancestor-link-$id" refresh
  [[ ! -L $tile ]] && cmp "$tile" "$legacyTile" || fail "ancestor-link-$id" "legacy target changed"

  setup_icons
  mv "$apps" "$HOME/managed-apps"
  ln -s "$HOME/managed-apps" "$apps"
  run_unchanged "apps-link-$id" refresh
  setup_icons
  mkdir "$HOME/managed-rendered"
  ln -s "$HOME/managed-rendered" "$current/icons"
  run_unchanged "rendered-dir-link-$id" refresh
  setup_icons
  ln -s "$HOME/missing-icon" "$links/omarchy-models-custom.svg"
  run_unchanged "dangling-icon-$id" refresh
  for target in revision dangling; do
    setup_icons
    echo 'managed revision' > "$HOME/revision"
    ln -s "$HOME/$target" "$current/icons.revision"
    run_unchanged "revision-link-$id" refresh
  done
  setup_icons
  mkdir "$current/icons"
  echo managed > "$HOME/rendered-target"
  ln -s "$HOME/rendered-target" "$current/icons/omarchy-models-local.svg"
  run_unchanged "rendered-entry-link-$id" refresh
  setup_icons
  echo managed > "$HOME/rendered-target"
  ln -s "$HOME/rendered-target" "$current/.icons.lock"
  run_unchanged "lock-link-$id" refresh
  setup_icons
  mv "$current" "$HOME/managed-current"
  ln -s "$HOME/managed-current" "$current"
  run_unchanged "current-link-$id" refresh
  setup_icons
  # The writer takes the first lock. Change the set once its rendered file exists.
  real_flock=$(type -P flock)
  printf '%s\n' "#!$(type -P bash)" 'set -eu' '"$REAL_FLOCK" "$@"' \
    'if [[ -f $RENDERED ]]; then mv "$SOURCE_ICON" "$HOME/removed-source"; fi' > "$TMPDIR/bin/flock"
  chmod +x "$TMPDIR/bin/flock"
  REAL_FLOCK="$real_flock" RENDERED="$current/icons/omarchy-models-local.svg" SOURCE_ICON="$set_dir/omarchy-models-local.svg" refresh
  rm "$TMPDIR/bin/flock"
  [[ -f $HOME/removed-source ]] || fail "$id" "set change was not injected"
  [[ ! -L $tile ]] && cmp "$legacyTile" "$tile" || fail "availability-$id" "tile replaced after source disappeared"

  setup_icons
  printf '%s\n' "#!$(type -P bash)" 'set -eu' '"$REAL_FLOCK" "$@"' \
    'if [[ -f $RENDERED ]]; then mv "$RENDERED" "$HOME/removed-render"; fi' > "$TMPDIR/bin/flock"
  chmod +x "$TMPDIR/bin/flock"
  REAL_FLOCK="$real_flock" RENDERED="$current/icons/omarchy-models-local.svg" refresh
  rm "$TMPDIR/bin/flock"
  [[ -f $HOME/removed-render && -f $fallbacks/omarchy-models-local.svg ]] || fail "$id" "render removal was not injected"
  [[ ! -L $tile ]] && cmp "$legacyTile" "$tile" || fail "$id" "tile replaced without rendered icon"

  setup_icons
  # Replace the inode with another owned regular file after hashing the legacy bytes.
  real_sha=$(type -P sha256sum)
  printf '%s\n' "#!$(type -P bash)" 'set -eu' '"$REAL_SHA" "$@"' \
    'if [[ /proc/self/fd/0 -ef $TILE && ! -e $HOME/swapped ]]; then mv "$HOME/edit" "$TILE"; touch "$HOME/swapped"; fi' > "$TMPDIR/bin/sha256sum"
  chmod +x "$TMPDIR/bin/sha256sum"
  echo custom > "$HOME/edit"
  REAL_SHA="$real_sha" TILE="$tile" refresh
  rm "$TMPDIR/bin/sha256sum"
  [[ -f $HOME/swapped ]] || fail "$id" "tile swap was not injected"
  [[ ! -L $tile && $(cat "$tile") == custom ]] || fail "identity-$id" "concurrent edit replaced"

  setup_icons
  entry="$apps/omarchy-models-demo.desktop"
  cat > "$entry" <<'ENTRY'
[Desktop Entry]
Version=1.0
Name=My model
Comment=Start a coding agent on My model, running on this machine
Exec=omarchy-agent --local-model demo --app-id=org.omarchy.local.demo
Icon=omarchy-models-local
StartupWMClass=org.omarchy.local.demo
Terminal=false
Type=Application
Categories=Development;
X-Omarchy-Dock-Click=new
ENTRY
  sed '/^Icon=/a X-Omarchy-Titlebar-Icon=omarchy-models-local-logo' "$entry" > "$HOME/expected"
  chmod 640 "$entry"
  custom_entry="$apps/omarchy-models-other.desktop"
  sed -e 's/demo/other/g' -e 's/^Exec=.*/Exec=my-agent/' "$entry" > "$custom_entry"
  cp "$custom_entry" "$HOME/custom-entry"
  custom_tile="$links/omarchy-models-custom.svg"
  sed 's@</svg>@<!-- custom --></svg>@' "$legacyTile" > "$custom_tile"
  cp "$custom_tile" "$HOME/custom-tile"
  cp --no-preserve=mode "$legacyTile" "$links/omarchy-models-unsupported.svg"
  printf 'unknown launcher\n' > "$apps/omarchy-models-unknown.desktop"
  icon=$(sed -n 's/^Icon=//p' "$entry")
  launcher_tile="$links/$icon.svg"
  fallback="$fallbacks/$icon.svg"
  rm "$fallback"
  refresh
  [[ -f $launcher_tile && ! -L $launcher_tile ]] && cmp "$launcher_tile" "$legacyTile" ||
    fail "fallback-absent-$id" "regular legacy tile was replaced"
  echo original > "$current/icons.name"
  omarchy-theme-set-icons
  [[ -f $launcher_tile && ! -L $launcher_tile ]] && cmp "$launcher_tile" "$legacyTile" ||
    fail "fallback-absent-$id" "launcher icon did not survive the switch to original"
  cp --no-preserve=mode "$legacyTile" "$fallback"
  cp --no-preserve=mode --remove-destination "$legacyTile" "$tile"
  refresh
  [[ ! -L $tile ]] && cmp "$tile" "$legacyTile" || fail "$id" "original tile changed"
  [[ $(cat "$current/icons.name") == original ]] || fail "$id" "original selection changed"
  echo test-set > "$current/icons.name"

  foreign=$tile
  fakeroot bash -euo pipefail -c '
    chown 4242 "$1"
    [[ ! -O $1 && $(stat -c %u "$1") == 4242 ]]
    bash -euo pipefail "$2"
    [[ ! -L $1 && $(stat -c %u "$1") == 4242 ]] && cmp "$1" "$3"
  ' _ "$foreign" "$script" "$legacyTile" || fail "foreign-owner-$id" "foreign legacy tile changed"
  refresh
  [[ $(readlink "$tile") == "$current/icons/${tile##*/}" ]] && cmp "$tile" "$set_dir/omarchy-models-local.svg" || fail "$id" "replacement does not resolve"
  echo original > "$current/icons.name"
  omarchy-theme-set-icons
  [[ $(readlink "$launcher_tile") == "$fallback" ]] && cmp "$launcher_tile" "$legacyTile" ||
    fail "fallback-present-$id" "original did not relink the launcher icon to its fallback"
  echo test-set > "$current/icons.name"
  cmp "$entry" "$HOME/expected" && [[ $(stat -c %a "$entry") == 640 ]] || fail "$id" "generated launcher"
  cmp "$custom_entry" "$HOME/custom-entry" || fail "$id" "custom Exec changed"
  cmp "$custom_tile" "$HOME/custom-tile" || fail "$id" "custom SVG changed"
  [[ $(cat "$apps/omarchy-models-unknown.desktop") == "unknown launcher" ]] || fail "$id" "unknown launcher changed"
  [[ ! -L $links/omarchy-models-unsupported.svg ]] && cmp "$links/omarchy-models-unsupported.svg" "$legacyTile" || fail "$id" "unsupported tile changed"
  refresh
  [[ -f $current/.icons.lock && -O $current/.icons.lock && -s $current/icons.revision && $(cat "$current/icons.name") == test-set ]] || fail "$id" "theme refresh or selection"
  cmp "$current/icons/omarchy-models-local.svg" "$set_dir/omarchy-models-local.svg" || fail "$id" "selected icon was not rendered"
  snapshot | grep -vF "$current/icons.revision" > "$TMPDIR/icons-before"
  refresh
  snapshot | grep -vF "$current/icons.revision" > "$TMPDIR/icons-after"
  cmp "$TMPDIR/icons-before" "$TMPDIR/icons-after" || fail "$id" "second run changed icon state"
}

# This entry point belongs exclusively to the Nix builder.
builder=${NIX_BUILD_TOP:?}
[[ $builder == /* && $builder != / && $(realpath -e "$builder") == "$builder" &&
   $TMPDIR == "$builder" && $legacyTile == /nix/store/* && -f $legacyTile ]] || exit 1
fixture=$(mktemp -d "$builder/model-icons.XXXXXXXX")
helper="$OMARCHY_PATH/bin/omarchy-models-launchers"
[[ -x $helper ]] || exit 1
if [[ -n $upstreamHash ]]; then
  printf '%s  %s\n' "$upstreamHash" "$upstreamHelper" | sha256sum -c -
fi
printf '%s  %s\n' e78a6037a7341ddcd04061e51df1d7f9069565972cf4a77c8bbd263764792570 "$legacyTile" | sha256sum -c -
unset DBUS_SESSION_BUS_ADDRESS DISPLAY WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE
export PATH="$modelTools"
die() { echo "FAILED model-icons/$modelShape/$layout: $*" >&2; exit 1; }

new_case() {
  local root command
  export PATH="$modelTools"
  [[ $fixture == "$builder"/model-icons.* && $(realpath -e "$fixture") == "$fixture" ]] || exit 1
  root=$(mktemp -d "$fixture/case.XXXXXXXX")
  [[ $(realpath -e "$root") == "$root" && $root == "$fixture"/case.* ]] || exit 1
  export TMPDIR="$root" HOME="$root/home" TMP="$root" TEMP="$root"
  export XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache"
  export XDG_DATA_HOME="$HOME/.local/share" XDG_STATE_HOME="$HOME/.local/state"
  if [[ $layout == redirected ]]; then
    export XDG_DATA_HOME="$HOME/custom-data" XDG_STATE_HOME="$HOME/custom-state"
  fi
  export XDG_DATA_DIRS="$root/data-dirs" XDG_CONFIG_DIRS="$root/config-dirs" XDG_RUNTIME_DIR="$root/run"
  export OMARCHY_MIGRATION_STATE="$root/migrations"
  export PATH="$root/bin:$modelTools"
  reset_home
  outside="$root/dotfiles"
  mkdir -m700 "$root/bin" "$outside" "$XDG_RUNTIME_DIR" "$XDG_DATA_DIRS" "$XDG_CONFIG_DIRS"
  mkdir -p "$OMARCHY_MIGRATION_STATE"
  printf '%s\n' sentinel > "$outside/sentinel"
  printf '%s\n' "#!$(type -P bash)" '[[ $* == "status --json" ]] || exit 99' \
    'if [[ -v PROBE_LOCKS ]]; then' \
    '  [[ /proc/self/fd/9 -ef $PROBE_LOCKS && ! /proc/self/fd/7 -ef $HOME/.local/state/omarchy/current/.icons.lock ]] || exit 90' \
    '  flock -n -E 91 "$PROBE_LOCKS" true; [[ $? == 91 ]] || exit 92' 'fi' \
    'echo called >> "$TMPDIR/status-calls"' 'cat "$TMPDIR/status"' 'exit "${STATUS_RC:-0}"' > "$root/bin/omarchy-models"
  printf '%s\n' "#!$(type -P bash)" 'exit 0' > "$root/bin/update-desktop-database"
  printf '%s\n' "#!$(type -P bash)" 'touch "$TMPDIR/bulk-called"; exit 98' > "$root/bin/omarchy-models-launchers"
  chmod +x "$root/bin/"*
  if [[ $modelShape == fallback ]]; then
    for command in omarchy-theme-set-icons omarchy-icons-current omarchy-theme-set-templates; do
      [[ -x $OMARCHY_PATH/bin/$command ]] || die "missing $command"
      ln -s "$OMARCHY_PATH/bin/$command" "$root/bin/$command"
    done
    # The two setters are wrappers around this where it exists (#2432).
    [[ ! -e $OMARCHY_PATH/bin/omarchy-theme-core ]] || ln -s "$OMARCHY_PATH/bin/omarchy-theme-core" "$root/bin/"
  fi
  apps="$XDG_DATA_HOME/applications"
  links="$XDG_DATA_HOME/icons/hicolor/scalable/apps"
  current="$HOME/.local/state/omarchy/current"
  state="$XDG_STATE_HOME/omarchy/agent-local"
  fallbacks="$state/icons"
  tiles="$links"
  if [[ $modelShape == fallback ]]; then tiles="$fallbacks"; fi
  public="$links/omarchy-models-local.svg"
  generated="$tiles/omarchy-models-local.svg"
  echo '{"models":{}}' > "$root/status"
}

# Unset these in the process being tested so its default expressions really run.
# 60 s, not 10: a loaded hosted runner took longer than 10 on edge run 48996277173.
launch() (
  if [[ $layout == defaults ]]; then unset XDG_DATA_HOME XDG_STATE_HOME; fi
  timeout "${1:-60}" "$helper"
)

one_model() {
  jq -n --arg vendor "$1" '{models:{alpha:{name:"Alpha", vendor:$vendor}}}' > "$TMPDIR/status"
}

check_generated_digests() {
  local logo vendor tile digest count=0
  local -a vendors=() unrecorded=()
  new_case
  for logo in "$OMARCHY_PATH"/shell/plugins/agents/assets/*.svg; do
    vendor=${logo##*/}
    vendor=${vendor%.svg}
    [[ $vendor =~ ^[a-z0-9-]+$ ]] || die "invalid icon vendor $vendor"
    vendors+=("$vendor")
  done
  (( ${#vendors[@]} > 0 )) || die 'no vendor logo assets'
  printf '%s\n' "${vendors[@]}" |
    jq -Rn '{models: ([inputs | {key: ("model-" + .), value: {vendor: .}}] | from_entries)}' > "$TMPDIR/status"
  launch 60
  for vendor in "${vendors[@]}"; do
    tile=$tiles/omarchy-models-$vendor.svg
    if [[ ! -e $tile && ! -L $tile ]]; then
      grep -Fxq 'Icon=omarchy-agent' "$apps/omarchy-models-model-$vendor.desktop" || die "missing generated tile or default icon for $vendor"
      continue
    fi
    [[ -f $tile && ! -L $tile ]] || die "invalid generated tile $vendor"
    digest=$(sha256sum < "$tile")
    grep -Fxq "${digest%% *}  $vendor.svg" "$OMARCHY_PATH/lib/legacy-model-icons.sha256" || { unrecorded+=("${digest%% *}  $vendor.svg"); continue; }
    count=$((count + 1))
  done
  (( ${#unrecorded[@]} == 0 )) || die "unrecorded generated tiles: ${unrecorded[*]}"
  (( count > 0 )) || die 'no generated vendor tiles checked'
}
empty_models() { echo '{"models":{}}' > "$TMPDIR/status"; }
absent() { [[ ! -e $1 && ! -L $1 ]] || die "expected absent: $1"; }
regular() { [[ -f $1 && ! -L $1 ]] && cmp "$1" "$2" || die "regular file changed: $1"; }

desktop() {
  local recipe=$1 name=$2 icon="omarchy-models-$3"
  {
    printf '%s\n' '[Desktop Entry]' 'Version=1.0' "Name=$name" \
      "Comment=Start a coding agent on $name, running on this machine" \
      "Exec=omarchy-agent --local-model $recipe --app-id=org.omarchy.local.$recipe" "Icon=$icon"
    if [[ $modelShape == fallback ]]; then echo "X-Omarchy-Titlebar-Icon=$icon-logo"; fi
    printf '%s\n' "StartupWMClass=org.omarchy.local.$recipe" 'Terminal=false' 'Type=Application' \
      'Categories=Development;' 'X-Omarchy-Dock-Click=new'
  } > "$TMPDIR/expected"
  regular "$apps/omarchy-models-$recipe.desktop" "$TMPDIR/expected"
}

# Include literal links, owner, mode, link count and bytes. Never read a FIFO.
inventory() {
  find "$@" -printf '%y %m %n %u %p %l\n' | sort
  find "$@" -type f -print0 | sort -z | xargs -0 -r sha256sum
}

lifecycle() {
  new_case
  cat > "$TMPDIR/status" <<'JSON'
{"models":{"alpha":{"name":"Alpha"},"beta":{"name":"Beta","kind":"text","vendor":"local"},
"image":{"kind":"image"},"pending":{"unit":"installing"},"gone":{"unit":"removing"},"../bad":{}}}
JSON
  PROBE_LOCKS="$state/launchers.lock" launch
  [[ -s $TMPDIR/status-calls ]] || die "packaged helper missed status stub"
  desktop alpha Alpha local
  desktop beta Beta local
  [[ $(find "$apps" -name '*.desktop' | wc -l) == 2 ]] || die "unexpected launcher"
  absent "$XDG_DATA_HOME/bad.desktop"
  regular "$generated" "$legacyTile"
  if [[ $modelShape == fallback ]]; then
    [[ $(readlink "$public") == "$generated" ]] || die 'wrong public target'
  fi
  touch -d @1 "$generated"
  one_model local
  launch
  [[ $(stat -c %Y "$generated") != 1 ]] || die 'shared local tile never refreshed'
  absent "$apps/omarchy-models-beta.desktop"
  desktop alpha Alpha local
  cmp "$public" "$legacyTile"

  inventory "$HOME" "$outside" > "$TMPDIR/before"
  for failure in rc json shape; do
    case $failure in
      rc) empty_models; export STATUS_RC=8 ;;
      json) echo '{' > "$TMPDIR/status" ;;
      shape) echo '{"models":[]}' > "$TMPDIR/status" ;;
    esac
    local rc=0 calls
    calls=$(wc -l < "$TMPDIR/status-calls")
    launch || rc=$?
    [[ $rc != 0 && $rc != 124 && $(wc -l < "$TMPDIR/status-calls") == "$((calls + 1))" ]] ||
      die "failed to reject $failure after reading status"
    unset STATUS_RC
    inventory "$HOME" "$outside" > "$TMPDIR/after"
    diff -u "$TMPDIR/before" "$TMPDIR/after"
  done
  empty_models
  if [[ $modelShape == fallback ]]; then
    # At the actual unlink, its referent must still exist.
    export LAUNCH_LOCK="$state/launchers.lock" ICON_LOCK="$current/.icons.lock"
    export PUBLIC_TILE="$public" FALLBACK_TILE="$generated" REAL_RM
    REAL_RM=$(type -P rm)
    printf '%s\n' "#!$(type -P bash)" 'set -eu' 'for arg; do' \
      '  if [[ $(realpath -ms -- "$arg" 2>/dev/null || :) == "$PUBLIC_TILE" ]]; then' \
      '    [[ /proc/self/fd/9 -ef $LAUNCH_LOCK && /proc/self/fd/7 -ef $ICON_LOCK ]]' \
      '    for lock in "$LAUNCH_LOCK" "$ICON_LOCK"; do' \
      '      if flock -n -E 91 "$lock" true; then exit 93; else [[ $? == 91 ]]; fi' '    done' \
      '    [[ -f $FALLBACK_TILE ]] && touch "$TMPDIR/public-first"' '  fi' 'done' \
      'exec "$REAL_RM" "$@"' > "$TMPDIR/bin/rm"
    chmod +x "$TMPDIR/bin/rm"
  fi
  launch
  absent "$public"
  absent "$generated"
  absent "$apps/omarchy-models-alpha.desktop"
  if [[ $modelShape == fallback ]]; then [[ -f $TMPDIR/public-first ]] || die 'public unlink order'; fi
  launch

  new_case
  vendor="fixture-no-logo"
  absent "$OMARCHY_PATH/shell/plugins/agents/assets/$vendor.svg"
  one_model "$vendor"
  launch
  candidate="$tiles/omarchy-models-$vendor.svg"
  regular "$candidate" "$legacyTile"
  touch -d @1 "$candidate"
  launch
  regular "$candidate" "$legacyTile"
  [[ $(stat -c %Y "$candidate") != 1 ]] || die 'no-logo tile never refreshed'
  empty_models
  launch
  absent "$candidate"
  absent "$links/omarchy-models-$vendor.svg"
}

protected_cases() {
  local kind name target location active
  for kind in custom wrong-vendor hardlink foreign fifo selected relative other-vendor dangling store dotfiles public-custom fallback-custom tmp; do
    new_case
    mkdir -p "$links" "$tiles" "$current/icons"
    name=omarchy-models-qwen.svg
    location="$tiles/$name"
    target="$outside/sentinel"
    case $kind in
      custom) sed 's@</svg>@<!-- mine --></svg>@' "$legacyTile" > "$location" ;;
      wrong-vendor) cp --no-preserve=mode "$legacyTile" "$location" ;;
      hardlink|foreign)
        one_model qwen
        launch
        if [[ $kind == hardlink ]]; then ln "$location" "$outside/hard"; fi ;;
      fifo) mkfifo "$location" ;;
      tmp) location="$location.tmp"; ln -s "$target" "$location" ;;
      public-custom) location="$links/$name"; cp "$target" "$location" ;;
      fallback-custom)
        [[ $modelShape == fallback ]] || continue
        cp "$target" "$location"
        ln -s "$location" "$links/$name" ;;
      *)
        location="$links/$name"
        case $kind in
          selected) target="$current/icons/$name"; cp --no-preserve=mode "$legacyTile" "$target" ;;
          relative)
            mkdir -p "$fallbacks"
            target=$(realpath --relative-to="$links" "$fallbacks/$name")
            if [[ $modelShape == fallback ]]; then one_model qwen; launch; rm "$location"; fi ;;
          other-vendor) mkdir -p "$fallbacks"; target="$fallbacks/omarchy-models-another.svg"; cp "$outside/sentinel" "$target" ;;
          dangling) target="$outside/missing" ;;
          store) target="$legacyTile" ;;
        esac
        ln -s "$target" "$location" ;;
    esac
    # The local sibling must independently be created and pruned.
    echo '{"models":{"alpha":{"name":"Alpha","vendor":"qwen"},"beta":{"name":"Beta","vendor":"qwen"},"control":{}}}' > "$TMPDIR/status"
    inventory "$location" "$outside" > "$TMPDIR/before"
    for active in yes no; do
      if [[ $active == no ]]; then empty_models; fi
      if [[ $kind == foreign ]]; then
        fakeroot bash -euc '
          chown 4242 "$1"
          [[ ! -O $1 && $(stat -c %u "$1") == 4242 ]]
          timeout 60 "$2"
          [[ $(stat -c %u "$1") == 4242 ]]
        ' _ "$location" "$helper"
      else
        launch
      fi
      inventory "$location" "$outside" > "$TMPDIR/after"
      diff -u "$TMPDIR/before" "$TMPDIR/after" || die "$kind ($active)"
      if [[ $kind == other-vendor ]]; then regular "$target" "$outside/sentinel"; fi
      if [[ $kind == fallback-custom ]]; then [[ $(readlink "$links/$name") == "$location" ]] || die "$kind"; fi
      if [[ $active == yes ]]; then
        regular "$generated" "$legacyTile"
        if [[ $kind == selected ]]; then regular "$target" "$legacyTile"; fi
        if [[ $kind == relative && $modelShape == fallback ]]; then
          printf '%s  %s\n' ef0573f4829884744d3327524590983dad135b09c6f6027464ddd3865c9176c6 "$location" | sha256sum -c -
        fi
        if [[ -f $links/$name ]]; then desktop alpha Alpha qwen; desktop beta Beta qwen; fi
      else
        absent "$generated"
        if [[ $kind == selected ]]; then regular "$target" "$legacyTile"; fi
      fi
    done
  done
}

parent_and_lock_cases() {
  local parent target phase lock leaf
  local -a parents=(public) locks=(launcher)
  if [[ $modelShape == fallback ]]; then parents+=(fallback state current); locks+=(icons); fi
  for parent in "${parents[@]}"; do
    for target in writable store; do
      for phase in missing populated; do
        [[ $target != store || $phase == missing ]] || continue
        new_case
        one_model local
        case $parent in
          public) leaf="$XDG_DATA_HOME/icons" ;;
          state) leaf="$XDG_STATE_HOME/omarchy" ;;
          fallback) leaf="$fallbacks" ;;
          current) leaf="$HOME/.local/state/omarchy" ;;
        esac
        if [[ $phase == populated ]]; then
          launch
          mv "$leaf" "$outside/tree"
          empty_models
        else
          mkdir -p "$(dirname "$leaf")" "$outside/tree"
        fi
        absent "$leaf"
        if [[ $target == store ]]; then ln -s "$storeDir" "$leaf"; else ln -s "$outside/tree" "$leaf"; fi
        inventory "$outside" "$leaf" > "$TMPDIR/before"
        launch
        inventory "$outside" "$leaf" > "$TMPDIR/after"
        diff -u "$TMPDIR/before" "$TMPDIR/after" || die "$parent/$target/$phase"
      done
    done
  done
  for lock in "${locks[@]}"; do
    for target in sentinel missing; do
      new_case
      one_model local
      launch
      leaf="$state/launchers.lock"
      if [[ $lock == icons ]]; then leaf="$current/.icons.lock"; fi
      rm "$leaf"
      ln -s "$outside/$target" "$leaf"
      empty_models
      inventory "$HOME" "$outside" > "$TMPDIR/before"
      launch
      inventory "$HOME" "$outside" > "$TMPDIR/after"
      diff -u "$TMPDIR/before" "$TMPDIR/after" || die "$lock lock/$target"
    done
  done
}

# Inject during inspection or staging, while the caller can still revalidate.
race_cases() {
  local mutation
  local -a mutations=(arrival replace prune parent)
  if [[ $modelShape == fallback ]]; then mutations+=(public-arrival public-prune referent-prune); fi
  for mutation in "${mutations[@]}"; do
    new_case
    one_model local
    launch
    export WATCH="$generated" CHANGE="$generated" TILE_DIR="$tiles" SWAP_MODE="$mutation"
    case $mutation in
      arrival) rm "$generated" ;;
      prune|referent-prune|public-prune) empty_models ;;
      public-arrival) rm "$public"; export CHANGE="$public" ;;
    esac
    if [[ $mutation == public-prune ]]; then export CHANGE="$public"; fi
    cp "$outside/sentinel" "$TMPDIR/replacement"
    if [[ $mutation == arrival || $mutation == parent ]]; then
      export REAL_STAT
      REAL_STAT=$(type -P stat)
      # Inspecting the staging inode gives us a hook after mkstemp opened it.
      printf '%s\n' "#!$(type -P bash)" 'set -eu' '"$REAL_STAT" "$@"' \
        'if [[ $# == 4 && $4 == ./.omarchy-model-* && . -ef $TILE_DIR && ! -e $TMPDIR/injected ]]; then' \
        '  if [[ $SWAP_MODE == parent ]]; then' \
        '    mv "$TILE_DIR" "$TMPDIR/original-dir"; ln -s "$TMPDIR/dotfiles" "$TILE_DIR"' \
        '  else mv "$TMPDIR/replacement" "$CHANGE"; fi' \
        '  touch "$TMPDIR/injected"' 'fi' > "$TMPDIR/bin/stat"
      chmod +x "$TMPDIR/bin/stat"
    else
      export REAL_SHA
      REAL_SHA=$(type -P sha256sum)
      # Public creation and referent validation happen after the initial fallback hash.
      printf '%s\n' "#!$(type -P bash)" 'set -eu' '"$REAL_SHA" "$@"' \
        'if [[ /proc/self/fd/0 -ef $WATCH && ! -e $TMPDIR/injected ]]; then' \
        '  if [[ $SWAP_MODE == public-arrival || $SWAP_MODE == referent-prune ]]; then' \
        '    if [[ ! -e $TMPDIR/first-hash ]]; then touch "$TMPDIR/first-hash"; exit 0; fi' \
        '  fi' '  mv -fT "$TMPDIR/replacement" "$CHANGE"; touch "$TMPDIR/injected"' 'fi' > "$TMPDIR/bin/sha256sum"
      chmod +x "$TMPDIR/bin/sha256sum"
    fi
    if [[ $mutation == parent ]]; then
      original_inode=$(stat -c %d:%i "$generated")
    fi
    inventory "$outside" > "$TMPDIR/before"
    launch
    [[ -f $TMPDIR/injected ]] || die "injection missed $mutation"
    inventory "$outside" > "$TMPDIR/after"
    diff -u "$TMPDIR/before" "$TMPDIR/after"
    if [[ $mutation == parent ]]; then
      [[ $(readlink "$tiles") == "$outside" ]] || die "$mutation redirected parent"
      regular "$TMPDIR/original-dir/${generated##*/}" "$legacyTile"
      [[ $(stat -c %d:%i "$TMPDIR/original-dir/${generated##*/}") == "$original_inode" ]] || die "$mutation replaced detached tile"
    else
      regular "$CHANGE" "$outside/sentinel"
    fi
    if [[ $mutation == referent-prune ]]; then
      [[ $(readlink "$public") == "$generated" ]] || die 'unlinked after referent changed'
    fi
    [[ -z $(find "$TMPDIR" -name '.omarchy-model-*' -o -name '*.tmp') ]] || die "$mutation left staging file"
  done
}

migration_boundaries() {
  local script="$migrationPackage/scripts/1796124612.sh" variant fallback sibling path
  for variant in empty linked custom wrong-vendor wrong-tile pre-redraw fallback-swap directory-swap desktop-link desktop-swap; do
    setup_icons
    fallback="$fallbacks/${tile##*/}"
    # Generate a genuine qwen control without ever making qwen an alias for local.
    echo '{"models":{"alpha":{"vendor":"qwen"},"local":{}}}' > "$TMPDIR/status"
    launch
    sibling="$links/omarchy-models-qwen.svg"
    cp --remove-destination "$fallbacks/${sibling##*/}" "$sibling"
    cp "$set_dir/${tile##*/}" "$set_dir/${sibling##*/}"
    case $variant in
      empty) : > "$fallback" ;;
      linked) rm "$fallback"; ln -s "$legacyTile" "$fallback" ;;
      custom) cat "$outside/sentinel" > "$fallback" ;;
      wrong-vendor) cat "$sibling" > "$fallback" ;;
      wrong-tile) cat "$sibling" > "$tile" ;;
      pre-redraw)
        cat "$outside/sentinel" > "$fallback"
        rm "$tile"; ln -s "$fallback" "$tile"
        run_unchanged "custom-fallback-before-redraw" refresh
        continue ;;
      fallback-swap|directory-swap)
        export WATCH="$fallback" TILE="$tile" SWAP_MODE="$variant" REAL_SHA
        REAL_SHA=$(type -P sha256sum)
        printf '%s\n' "#!$(type -P bash)" 'set -eu' '"$REAL_SHA" "$@"' \
          'if [[ /proc/self/fd/0 -ef $WATCH && ! -e $TMPDIR/injected ]]; then' \
          '  if [[ $SWAP_MODE == fallback-swap ]]; then' \
          '    mv "$TMPDIR/edit" "$WATCH"' \
          '  else mv "${TILE%/*}" "$TMPDIR/old"; ln -s "$TMPDIR/dotfiles" "${TILE%/*}"; fi' \
          '  touch "$TMPDIR/injected"' 'fi' > "$TMPDIR/bin/sha256sum"
        chmod +x "$TMPDIR/bin/sha256sum"
        cp "$outside/sentinel" "$TMPDIR/edit" ;;
      desktop-link|desktop-swap)
        path="$apps/omarchy-models-alpha.desktop"
        sed -i '/^X-Omarchy-Titlebar-Icon=/d' "$path"
        if [[ $variant == desktop-link ]]; then
          mv "$path" "$outside/desktop"
          ln -s "$outside/desktop" "$path"
          cp "$outside/desktop" "$TMPDIR/expected"
        else
          export ENTRY_PATH="$path" REAL_CHMOD
          REAL_CHMOD=$(type -P chmod)
          printf '%s\n' "#!$(type -P bash)" 'set -eu' '"$REAL_CHMOD" "$@"' \
            'for arg; do if [[ ${arg#--reference=} -ef $ENTRY_PATH ]]; then' \
            '  mv "$TMPDIR/edit" "$ENTRY_PATH"; touch "$TMPDIR/injected"; fi; done' > "$TMPDIR/bin/chmod"
          "$REAL_CHMOD" +x "$TMPDIR/bin/chmod"
          cp "$outside/sentinel" "$TMPDIR/edit"
        fi ;;
    esac
    inventory "$outside" > "$TMPDIR/before"
    refresh
    inventory "$outside" > "$TMPDIR/after"
    diff -u "$TMPDIR/before" "$TMPDIR/after"
    case $variant in
      directory-swap)
        [[ -f $TMPDIR/injected && $(readlink "$links") == "$outside" ]] || die "$variant"
        regular "$TMPDIR/old/${tile##*/}" "$legacyTile"
        continue ;;
      fallback-swap)
        [[ -f $TMPDIR/injected ]] || die "$variant missed"
        regular "$fallback" "$outside/sentinel" ;;
      desktop-link)
        [[ $(readlink "$path") == "$outside/desktop" ]] || die "$variant"
        regular "$outside/desktop" "$TMPDIR/expected" ;;
      desktop-swap)
        [[ -f $TMPDIR/injected ]] || die "$variant missed"
        regular "$path" "$outside/sentinel" ;;
    esac
    if [[ $variant == wrong-tile ]]; then
      regular "$tile" "$fallbacks/${sibling##*/}"
    elif [[ $variant != desktop-* ]]; then
      regular "$tile" "$legacyTile"
    fi
    [[ $(readlink "$sibling") == "$current/icons/${sibling##*/}" ]] || die "$variant missed eligible sibling"
  done
}

layout=redirected
check_generated_digests
for layout in redirected defaults; do
  lifecycle
  protected_cases
  parent_and_lock_cases
  race_cases
  if [[ $modelMigrationPresent == 1 ]]; then
    [[ $modelShape == fallback ]] || die 'migration 1796124612 needs the fallback helper'
    [[ -f $migrationPackage/scripts/1796124612.sh ]] || die 'missing migration 1796124612'
    migration_cases
    migration_boundaries
  else
    absent "$migrationPackage/scripts/1796124612.sh"
  fi
  (( ${#fails[@]} == 0 )) || exit 1
  echo "PASS model-icons $modelShape $layout"
done
