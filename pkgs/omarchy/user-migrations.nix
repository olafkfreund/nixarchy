{
  lib,
  runCommand,
  jq,
  glib,
  omarchy,
  omarchy-nvim-config,
}:
let
  isEdge = import ./is-quattro.nix lib omarchy.version;
  ledger = builtins.toFile "nixarchy-user-migrations.json" (
    builtins.toJSON (
      lib.filterAttrs (
        _: r: !(lib.isAttrs r && (r.edge or "" == "only" && !isEdge || r.edge or "" == "absent" && isEdge))
      ) (import ../../data/user-migrations.nix)
    )
  );
  tree = "${omarchy}/share/omarchy";
  superwhisperGuard = ''
    . ${tree}/lib/nixarchy-store-owned.sh
    if ! jq -es 'length == 1 and (.[0] | type == "object")' "$superwhisper_prefs" >/dev/null 2>&1; then
      echo "$superwhisper_prefs is not a JSON object, so it is left alone." >&2
      exit 0
    fi
    # The link into the store can be any folder above the file.
    held() {
      local path=$1
      while [[ $path == /*/* ]]; do
        ! store_owned "$path" || return 0
        path=$(dirname -- "$path")
      done
      return 1
    }
    if held "$superwhisper_prefs" || [[ ! -w $(dirname -- "$(readlink -f -- "$superwhisper_prefs")") ]]; then
      echo "$superwhisper_prefs is read-only or Home Manager's. Set keepMicrophoneReady to false in your configuration to let the sound chip sleep." >&2
      exit 0
    fi
  '';
  iconGuard = ''
    . ${tree}/lib/nixarchy-store-owned.sh
    data="''${XDG_DATA_HOME:-$HOME/.local/share}"
    apps="$data/applications"
    links="$data/icons/hicolor/scalable/apps"
    current="$HOME/.local/state/omarchy/current"
    shopt -s nullglob
    safe_paths() {
      local dir file
      for dir in "$apps" "$data/icons" "$data/icons/hicolor" "$data/icons/hicolor/scalable" "$links" "$current"; do
        [[ -d $dir && -w $dir && $(realpath -e -- "$dir") == "$dir" ]] && ! store_owned "$dir" || return 1
      done
      dir="$current/icons"
      [[ ! -L $dir && ( ! -e $dir || ( -d $dir && -w $dir ) ) ]] || return 1
      for file in "$current/icons.revision" "$current/.icons.lock"; do
        [[ ! -L $file && ( ! -e $file || ( -f $file && -O $file && -w $file && $(stat -c %h -- "$file") == 1 ) ) ]] || return 1
      done
      # The theme writer replaces rendered entries and relinks dangling hicolor entries.
      for file in "$dir"/*.svg; do [[ -f $file && -O $file && ! -L $file ]] || return 1; done
      for file in "$links"/*.svg; do [[ ! -L $file || -e $file ]] || return 1; done
    }
    safe_paths || exit 0
  '';
in
runCommand "nixarchy-user-migrations"
  {
    nativeBuildInputs = [ jq ];
  }
  ''
    set -euo pipefail
    mkdir -p "$out/scripts"
    : > "$out/list"
    jq -r 'del(.predates) | to_entries[] | select(.value.decision | IN("ported", "partial")) | [.key, .value.run, (.value.edge // "-")] | @tsv' ${ledger} | sort > rows
    while IFS=$'\t' read -r id run edge; do
      [[ $id =~ ^[0-9]+$ && -n $run ]] || { echo "invalid migration row: $id" >&2; exit 1; }
      # An older edge pin (edge's fallback) lacks a newer pin's migrations (#1896).
      if [[ $edge == only && ! -f ${tree}/migrations/$id.sh ]]; then
        echo "edge-only migration this pin does not have yet: $id"
        continue
      fi
      case $run in
        bar)
          case $id in
            1790042972|1791968925|1791969355) continue ;; # The legacy bar ports run before the list.
            1795200237|1795380483) script=bar ;;
            *) echo "no bar port defined for $id" >&2; exit 1 ;;
          esac
          ;;
        upstream)
          script=${tree}/migrations/$id.sh
          test -f "$script"
          ;;
        port)
          case $id in
            1791479273)
              script=${omarchy}/bin/omarchy-migrate-dictation-default
              test -f "$script"
              ;;
            1787481313) script=${tree}/lib/nixarchy-retro-82.sh ;; # activation runs it first (#2281)
            1787481315)
              script=$out/scripts/$id.sh
              cp ${./user-migrations/1787481315.sh} "$script"
              ;;
            1794397144)
              script=$out/scripts/$id.sh
              cp ${./user-migrations/1794397144.sh} "$script"
              substituteInPlace "$script" \
                --replace-fail '@gsettings@' '${glib}/bin/gsettings' \
                --replace-fail '@jq@' '${jq}/bin/jq' \
                --replace-fail '@helper@' '${tree}/lib/nixarchy-store-owned.sh'
              ;;
            *) echo "no port defined for $id" >&2; exit 1 ;;
          esac
          ;;
        edited)
          script=$out/scripts/$id.sh
          cp "${tree}/migrations/$id.sh" "$script"
          chmod u+w "$script"
          case $id in
            1794839007)
              # The local-model engine is opt-in here (services.agent-local); without it the
              # launchers script exits 1, and a failed migration stops every later one (#1847).
              # Quattro ebd2974 adopted the skip (omarchy-cmd-present omarchy-local-ai).
              if grep -q '^omarchy-agent-local-launchers$' "$script"; then
                substituteInPlace "$script" --replace-fail 'omarchy-agent-local-launchers' \
                  'command -v omarchy-local-ai >/dev/null || exit 0
              omarchy-agent-local-launchers'
              else
                grep -q 'if omarchy-cmd-present omarchy-local-ai; then' "$script" || exit 1
              fi
              ;;
            1786719479)
              block=$(sed -n '/^if omarchy-cmd-missing agy &&/,/^fi$/p' "$script")
              [[ $block == *'omarchy-mise-install antigravity-cli agy'* ]] || exit 1
              substituteInPlace "$script" --replace-fail "$block" ""
              ;;
            1788129995)
              substituteInPlace "$script" \
                --replace-fail 'omarchy-pkg-add omasnap' "" \
                --replace-fail 'omarchy-pkg-drop satty tensaku' ""
              ;;
            1791723398)
              substituteInPlace "$script" \
                --replace-fail '/usr/share/omarchy-nvim/config' '${omarchy-nvim-config}/share/omarchy-nvim' \
                --replace-fail 'omarchy-pkg-present omarchy-nvim || exit 0' \
                  '[[ ''${NIXARCHY_NEOVIM:-} != off ]] || exit 0
                   [[ -f $config/plugin/after/transparency.lua ]] || exit 0
                   case $(sha256sum <"$config/plugin/after/transparency.lua") in
                     bd833dc094e3546b5fad512e61cfb09f3032c2a4461c23be7bd90851de80688e* | \
                       6e31b917f13e16514ac94ff9270d47f24e76509a3e559ca85116a5aa2d61306a* | \
                       33d29360df84ed48c70606580749536520384ec64afe650151d4e26e7922b410*) ;;
                     *) exit 0 ;;
                   esac'
              ;;
            1792902457)
              substituteInPlace "$script" --replace-fail 'omarchy-pkg-add qtengine' ""
              ;;
            1794165002)
              substituteInPlace "$script" \
                --replace-fail 'omarchy-pkg-add papers' "" \
                --replace-fail 'omarchy-pkg-drop evince' ""
              block=$(sed -n '/^if \[\[ -f \$user_mimeapps \]\] && grep -q/,/^fi$/p' "$script")
              [[ $block == *"sed --follow-symlinks -i 's/org\\.gnome\\.Evince\\.desktop/org.gnome.Papers.desktop/g' \"\$user_mimeapps\""* ]] || exit 1
              substituteInPlace "$script" --replace-fail "$block" 'if [[ -L $user_mimeapps ]]; then
                if [[ -e $user_mimeapps && -r $user_mimeapps && $(<"$user_mimeapps") == *org.gnome.Evince.desktop* ]]; then
                  echo "nixarchy: $user_mimeapps is a link, left alone; it still names Evince"
                fi
              elif [[ -f $user_mimeapps && -w $user_mimeapps && $(<"$user_mimeapps") == *org.gnome.Evince.desktop* ]]; then
                sed -i '"'"'s/org\.gnome\.Evince\.desktop/org.gnome.Papers.desktop/g'"'"' "$user_mimeapps"
              fi'
              ;;
            1794330979)
              if grep -q '^removing=()$' "$script"; then
                # Quattro checks reverse dependencies before removing Nautilus;
                # package management is already owned by the NixOS module.
                block=$(sed -n '/^# Nautilus goes/,/^  user_mimeapps=/p' "$script")
                [[ $block == *'sudo pacman -Rn --noconfirm "''${removing[@]}"'* ]] || exit 1
                substituteInPlace "$script" --replace-fail "$block" 'user_mimeapps="$HOME/.config/mimeapps.list"'
                block=$(sed -n '/^  shell_json=/,$p' "$script")
                [[ $block == *'sed --follow-symlinks -i'* && $block == *'fi' ]] || exit 1
                substituteInPlace "$script" --replace-fail "$block" ""
              else
              substituteInPlace "$script" \
                --replace-fail 'omarchy-pkg-add folio' "" \
                --replace-fail ${
                  if isEdge then
                    ''
                      'nautilus_packages=()
                      for package_name in nautilus nautilus-python nautilus-dropbox sushi; do
                        pacman -Qq "$package_name" &>/dev/null && nautilus_packages+=("$package_name")
                      done
                      if ((''${#nautilus_packages[@]})); then
                        sudo pacman -Rn --noconfirm "''${nautilus_packages[@]}"
                      fi' ''
                  else
                    "'omarchy-pkg-drop nautilus nautilus-python nautilus-dropbox sushi' "
                }""
              fi
              substituteInPlace "$script" --replace-fail '# A dock that still pins Nautilus pins Files instead.' ""
              block=$(sed -n '/^[[:space:]]*if \[\[ -f \$user_mimeapps \]\] && grep -q/,/^[[:space:]]*fi$/p' "$script")
              [[ $block == *"sed --follow-symlinks -i 's/org\\.gnome\\.Nautilus\\.desktop/folio.desktop/g' \"\$user_mimeapps\""* ]] || exit 1
              substituteInPlace "$script" --replace-fail "$block" 'if [[ -L $user_mimeapps ]]; then
                if [[ -e $user_mimeapps && -r $user_mimeapps && $(<"$user_mimeapps") == *org.gnome.Nautilus.desktop* ]]; then
                  echo "nixarchy: $user_mimeapps is a link, left alone; it still names Nautilus"
                fi
              elif [[ -f $user_mimeapps && -w $user_mimeapps && $(<"$user_mimeapps") == *org.gnome.Nautilus.desktop* ]]; then
                sed -i '"'"'s/org\.gnome\.Nautilus\.desktop/folio.desktop/g'"'"' "$user_mimeapps"
              fi'
              if ! grep -q '^removing=()$' "${tree}/migrations/$id.sh"; then
                block=$(sed -n '/^shell_json=/,/^fi$/p' "$script")
                [[ $block == *"sed --follow-symlinks -i 's/\"org\\.gnome\\.Nautilus\"/\"folio\"/' \"\$shell_json\""* ]] || exit 1
                substituteInPlace "$script" --replace-fail "$block" ""
              fi
              ;;
            1794341736)
              substituteInPlace "$script" --replace-fail 'user_mimeapps="$HOME/.config/mimeapps.list"' 'user_mimeapps="$HOME/.config/mimeapps.list"
              if [[ -L $user_mimeapps ]]; then
                echo "nixarchy: $user_mimeapps is a link, left alone"
                exit 0
              fi
              [[ ! -e $user_mimeapps || ( -f $user_mimeapps && -w $user_mimeapps ) ]] || exit 0'
              ;;
            1794387387)
              substituteInPlace "$script" \
                --replace-fail 'if [[ -f $bindings ]] && grep -qxF "$legacy" "$bindings"; then' \
                  '. @helper@
              if [[ -f $bindings ]] && ! store_owned "$bindings" && grep -qxF "$legacy" "$bindings"; then' \
                --replace-fail '@helper@' '${tree}/lib/nixarchy-store-owned.sh'
              ;;
            1794774234)
              # Omaview, imv and mpv-mpris come from the runtime list, not a package manager (#1793).
              substituteInPlace "$script" \
                --replace-fail 'omarchy-pkg-add omaview' "" \
                --replace-fail 'omarchy-pkg-drop imv mpv-mpris' ""
              ;;
            1796128215)
              # A settings file Home Manager links through the store cannot take agy's temp file; failing here stops every later migration.
              substituteInPlace "$script" --replace-fail \
                'if omarchy-install-ai-cli --check agy; then' \
                '. ${tree}/lib/nixarchy-store-owned.sh
              if omarchy-install-ai-cli --check agy && ! store_owned "''${AGY_DIR:-$HOME/.gemini/antigravity-cli}/settings.json"; then'
              ;;
            1795961905|1795963011)
              # A launcher that is a link is left alone: appending through one into the store
              # fails, and a failed migration stops every later one (#1985).
              if [[ $id == 1795961905 ]]; then
                substituteInPlace "$script" --replace-fail \
                  'if [[ -f $desktop_file ]] && grep' 'if [[ -f $desktop_file && ! -L $desktop_file ]] && grep'
              else
                substituteInPlace "$script" --replace-fail \
                  '[[ -f $installed ]] || continue' '[[ -f $installed && ! -L $installed ]] || continue'
              fi
              ;;
            1796121281|1796123140)
              substituteInPlace "$script" --replace-fail \
                ${lib.escapeShellArg (
                  lib.removeSuffix "\n" ''
                    if [[ -f $installed ]] && key=$(grep -m1 '^X-Omarchy-Titlebar-Icon=' "$shipped") && ! grep -q '^X-Omarchy-Titlebar-Icon=' "$installed"; then
                      KEY=$key awk '!done && /^Icon=/ { print; print ENVIRON["KEY"]; done = 1; next } { print }' "$installed" >"$installed.omarchy-migrate" &&
                        cat "$installed.omarchy-migrate" >"$installed"
                      rm -f "$installed.omarchy-migrate"
                    fi
                  ''
                )} \
                ${lib.escapeShellArg ''
                  . ${tree}/lib/nixarchy-store-owned.sh
                  edit_launcher() (
                    dir=$(dirname -- "$installed")
                    cd -P -- "$dir" || exit 0
                    file=./''${installed##*/}
                    eligible() {
                      [[ $(realpath -e -- "$dir") == "$dir" && . -ef $dir && -w . && -f $file && -O $file && ! -L $file ]] && ! store_owned "$file"
                    }
                    identity() { stat -c '%d:%i:%s:%y:%z' -- "$file"; }
                    eligible && original=$(identity) || exit 0
                    key=$(grep -m1 '^X-Omarchy-Titlebar-Icon=' "$shipped") || exit 0
                    grep -q '^Icon=' "$file" || exit 0
                    if grep -q '^X-Omarchy-Titlebar-Icon=' "$file"; then
                      exit 0
                    else
                      [[ $? == 1 ]] || exit 0
                    fi
                    tmp=$(mktemp -- "$file.XXXXXXXX") || exit 0
                    trap 'rm -f -- "$tmp"' EXIT
                    KEY=$key awk '!done && /^Icon=/ { print; $0 = ENVIRON["KEY"]; done = 1 } { printf "%s%s", $0, RT }' "$file" > "$tmp" &&
                      chmod --reference="$file" -- "$tmp" &&
                      eligible && [[ $(identity) == "$original" ]] &&
                      mv -fT -- "$tmp" "$file" || :
                  )
                  edit_launcher
                ''} \
                --replace-fail 'omarchy-theme-set-icons || true' ${lib.escapeShellArg ''
                  (
                    ${iconGuard}
                    omarchy-theme-set-icons
                  ) || true
                ''}
              ;;
            1796064502)
              substituteInPlace "$script" \
                --replace-fail 'applications="$HOME/.local/share/applications"' '. ${tree}/lib/nixarchy-store-owned.sh
              applications="$HOME/.local/share/applications"' \
                --replace-fail '[[ -f $launcher && ! -L $launcher ]] || continue' \
                  '[[ -f $launcher && -O $launcher && ! -L $launcher ]] && ! store_owned "$launcher" || continue' \
                --replace-fail 'omarchy-default-agent --installed "$agent" 2>/dev/null && continue' \
                  'if omarchy-default-agent --installed "$agent" 2>/dev/null; then
                continue
              else
                [[ $? == 1 ]] || continue
              fi'
              ;;
            1796068910|1796068911)
              # Use the shell writer without the dock CLI's normalization of unrelated keys.
              sed -i '2,$d' "$script"
              printf '%s\n' ${lib.escapeShellArg ''
                . ${tree}/bin/omarchy-shell-config
                . ${tree}/lib/nixarchy-store-owned.sh
                CONFIG_FILE="''${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/shell.json"
                [[ -f $CONFIG_FILE && -r $CONFIG_FILE && -w $CONFIG_FILE && -O $CONFIG_FILE && ! -L $CONFIG_FILE ]] || exit 0
                ! store_owned "$CONFIG_FILE" && [[ -w $(dirname "$CONFIG_FILE") ]] || exit 0
                jq -es 'length == 1 and (.[0] | type == "object" and ((has("dock") | not) or (.dock | type == "object")))' "$CONFIG_FILE" >/dev/null 2>&1 || exit 0
              ''} >> "$script"
              if [[ $id == 1796068910 ]]; then
                printf '%s\n' ${lib.escapeShellArg ''
                  jq -e '.bar.position == "bottom" and (.dock // {} | has("position") | not)' "$CONFIG_FILE" >/dev/null 2>&1 || exit 0
                  commit '.dock.position = "right"'
                ''} >> "$script"
              else
                printf '%s\n' ${lib.escapeShellArg ''
                  jq -e '.dock // {} | (has("visibility") or has("autohide")) | not' "$CONFIG_FILE" >/dev/null || exit 0
                  if [[ $(omarchy-hyprland-workspace-layout-default) == floating ]]; then
                    commit '.dock.visibility = "first-app"'
                  else
                    commit '.dock.visibility = "hidden"'
                  fi
                ''} >> "$script"
              fi
              ;;
            1796124612)
              printf '%s\n' ${lib.escapeShellArg iconGuard} > "$script"
              cat ${./user-migrations/1796124612.sh} >> "$script"
              substituteInPlace "$script" --replace-fail '@modelLib@' '${tree}/lib'
              ;;
            1796126326)
              substituteInPlace "$script" --replace-fail 'omarchy-theme-set-icons' ${
                lib.escapeShellArg (iconGuard + "omarchy-theme-set-icons || exit 0")
              }
              ;;
            1796213685)
              substituteInPlace "$script" --replace-fail 'omarchy-theme-set-icons || true' ${
                lib.escapeShellArg (iconGuard + "omarchy-theme-set-icons || true")
              }
              ;;
            1797249403)
              # Files Home Manager owns, and preferences jq cannot read, fail upstream's
              # script at every login, and a failed migration stops every later one (#2398).
              substituteInPlace "$script" \
                --replace-fail '[[ -f $superwhisper_prefs ]] || exit 0' ${
                  lib.escapeShellArg (
                    ''
                      [[ -f $superwhisper_prefs ]] || exit 0
                    ''
                    + superwhisperGuard
                  )
                } \
                --replace-fail 'if [[ -L $wp_link ]]; then' \
                  'if [[ -L $wp_link && -w $(dirname -- "$wp_link") ]] && ! held "$(dirname -- "$wp_link")"; then'
              ;;
            *) echo "no edit defined for $id" >&2; exit 1 ;;
          esac
          ;;
        *) echo "unknown migration run for $id: $run" >&2; exit 1 ;;
      esac
      printf '%s\t%s\n' "$id" "$script" >> "$out/list"
    done < rows
  ''
