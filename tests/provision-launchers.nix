{ pkgs, ... }:
# First login adds only missing launchers; it replaces nothing (#1319).
#
# Upstream's omarchy-provision-user:126 -> omarchy-refresh-applications cp -f'd the
# launchers and ran install/user/mise.sh (also in all.sh:14, removed in #1625). A copy
# at the store's 444 once left files the next run could not rewrite, which aborted
# provisioning under set -euo pipefail before finalize-user was marked. The fix is to
# skip existing files, and this check runs the refresh call twice. See
# docs/internals/tests/desktop.md#provision-launchers-runs-two-calls-not-provisioning.
let
  shipped = pkgs.nixarchy-omarchy or pkgs.omarchy;
in
pkgs.runCommand "nixarchy-provision-launchers"
  {
    nativeBuildInputs = [
      pkgs.bash
      pkgs.coreutils
      pkgs.diffutils
      pkgs.findutils
      pkgs.gawk
      pkgs.gnugrep
      pkgs.gnused
      pkgs.jq
      pkgs.nodejs
    ];
    visibilityTest = ./2096-launcher-visibility.cjs;
    tree = "${shipped}/share/omarchy";
    packagedShare = "${shipped}/share";
    cli = "${shipped}/bin/omarchy";
    refresh = "${shipped}/share/omarchy/bin/omarchy-refresh-applications";
    upstreamInstall = "${shipped.src}/bin/omarchy-webapp-install";
    shell = pkgs.runtimeShell;
  }
  ''
    set -euo pipefail
    export LC_ALL=C
    real_home=$HOME
    export HOME=$TMPDIR/home
    export XDG_DATA_HOME=$HOME/.local/share
    export XDG_STATE_HOME=$HOME/.local/state
    export XDG_CONFIG_HOME=$HOME/.config
    export XDG_CACHE_HOME=$HOME/.cache
    export OMARCHY_PATH=$tree
    export XDG_DATA_DIRS=$TMPDIR/no-system-apps

    A=$HOME/.local/share/applications
    B=$HOME/.local/bin
    HM=$TMPDIR/hm
    mkdir -p "$A" "$B" "$HM" "$XDG_STATE_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME"

    # Stubs: record the call and succeed. alacritty makes omarchy-cmd-present
    # true, so the Alacritty.desktop branch runs.
    mkdir -p "$TMPDIR/stubs"
    for n in update-desktop-database gtk-update-icon-cache omarchy-install-hermes-cli alacritty; do
      printf '#!%s\necho "%s $*" >> "$TMPDIR/calls"\nexit 0\n' "$shell" "$n" > "$TMPDIR/stubs/$n"
    done
    chmod +x "$TMPDIR"/stubs/*
    export PATH=$TMPDIR/stubs:$tree/bin:$PATH

    # Fixture. Read-only, differing Home Manager targets: cp -f writes through a
    # link whose target is writable, so a writable twin could not go red.
    sed 's|https://launchpad.37signals.com|https://example.org/bc|' "$tree/applications/Basecamp.desktop" > "$A/Basecamp.desktop"
    sed 's|^Name=.*|Name=Zoom (mine)|' "$tree/applications/Zoom.desktop" > "$HM/Zoom.desktop"
    chmod 444 "$HM/Zoom.desktop"
    ln -s "$HM/Zoom.desktop" "$A/Zoom.desktop"
    cp --no-preserve=mode "$tree/applications/YouTube.desktop" "$A/YouTube.desktop"
    chmod 444 "$A/YouTube.desktop"
    printf '#!/bin/bash\nexec /opt/claude "$@"\n' > "$HM/claude"
    chmod 555 "$HM/claude"
    ln -s "$HM/claude" "$B/claude"

    state() {
      (cd "$TMPDIR" && find home hm "$@" \( -type f -o -type l \) -print0 | sort -z) |
        while IFS= read -r -d "" p; do
          if [ -L "$TMPDIR/$p" ]; then
            printf '%s\tL %s\n' "$p" "$(readlink "$TMPDIR/$p")"
          else
            printf '%s\tF %s\n' "$p" "$(sha256sum <"$TMPDIR/$p" | cut -d" " -f1)"
          fi
        done
    }
    # D/C/A<TAB>path, one per line, sorted: deleted, changed, added.
    compare() {
      awk -F '\t' 'NR == FNR { b[$1] = $2; next } { a[$1] = $2 }
        END {
          for (p in b) if (!(p in a)) print "D\t" p; else if (b[p] != a[p]) print "C\t" p
          for (p in a) if (!(p in b)) print "A\t" p
        }' "$1" "$2" | sort
    }
    pick() { grep "^$1"$'\t' "$2" | cut -f2- || true; }  # paths of one kind, one per line
    join() { paste -sd' ' || true; }

    fails=()
    fail() { fails+=("$1"); }
    report() {
      if [ "''${#fails[@]}" -gt 0 ]; then
        printf 'FAIL: %s\n' "''${fails[@]}" >&2
        exit 1
      fi
    }

    # First login's writer, in provision-user's order; $1 labels the logs.
    provision() {
      local rc=0 line
      bash "$refresh" > "$1-refresh.log" 2>&1 || rc=$?
      [ "$rc" -eq 0 ] || fail "refresh exited $rc ($1)"
      # The script has no set -e and ends in an if, so its status hides a failed cp.
      line=$(grep -E 'cp:|Permission denied' "$1-refresh.log" | head -n1 || true)
      [ -z "$line" ] || fail "refresh printed a copy error ($1): $line"
    }

    if command -v mise >/dev/null; then fail "a mise is on this check's PATH"; fi
    if grep -q 'user/mise\.sh' "$tree/install/user/all.sh"; then fail "all.sh still runs mise.sh"; fi
    names=$(grep -o 'OMARCHY_INSTALL/[^"]*' "$tree/install/user/all.sh") || fail "all.sh names nothing"
    while IFS= read -r n; do
      [ -e "$tree/install/''${n#OMARCHY_INSTALL/}" ] || fail "all.sh names a missing file: $n"
    done <<<"$names"

    # ---- Dirty home, first run ----
    state > before
    provision first
    state > after
    compare before after > delta

    [ -z "$(pick D delta)" ] || fail "deleted files: $(pick D delta | join)"
    pick C delta | grep 'Basecamp.desktop$' >/dev/null && fail "Basecamp.desktop changed"
    changed=$(pick C delta | join)
    [ -z "$changed" ] || fail "changed files it should not touch: $changed"
    [ "$(readlink "$A/Zoom.desktop" || true)" = "$HM/Zoom.desktop" ] || fail "Zoom.desktop is no longer a link"
    [ "$(readlink "$B/claude" || true)" = "$HM/claude" ] || fail ".local/bin/claude is no longer a link"

    want=$(
      {
        for f in "$tree"/applications/*.desktop; do
          n=''${f##*/}
          case $n in
            Basecamp.desktop | Zoom.desktop | YouTube.desktop) ;;
            *) printf 'home/.local/share/applications/%s\n' "$n" ;;
          esac
        done
        printf 'home/.local/share/applications/Alacritty.desktop\n'
      } | sort
    )
    got=$(pick A delta)
    missing=$(comm -13 <(printf '%s\n' "$got") <(printf '%s\n' "$want") | join)
    extra=$(comm -13 <(printf '%s\n' "$want") <(printf '%s\n' "$got") | join)
    [ -z "$missing" ] || fail "not seeded: $missing"
    [ -z "$extra" ] || fail "wrote unexpected files: $extra"

    for f in "$tree"/applications/*.desktop; do
      n=''${f##*/}
      case $n in Basecamp.desktop | Zoom.desktop | YouTube.desktop) continue ;; esac
      cmp -s "$f" "$A/$n" || fail "$n differs from its source"
    done
    cmp -s "$tree/default/alacritty/Alacritty.desktop" "$A/Alacritty.desktop" || fail "Alacritty.desktop differs from its source"

    # ---- Second run: must change nothing ----
    state > before
    provision second
    state > after
    compare before after > delta
    again=$(sed 's/\t/ /' delta | join)
    [ -z "$again" ] || fail "second run changed: $again"

    # A relative data directory cannot provide the canonical entry.
    scan=$tree/shell/services/desktop-entries.sh
    mkdir -p relative-data-dir/applications
    cp "$tree/applications/YouTube.desktop" relative-data-dir/applications/omarchy-YouTube.desktop
    for mode in absent relative; do
      export HOME=$TMPDIR/clean-$mode
      export XDG_STATE_HOME=$HOME/.local/state
      export XDG_CONFIG_HOME=$HOME/.config
      export XDG_CACHE_HOME=$HOME/.cache
      unset XDG_DATA_HOME XDG_DATA_DIRS
      if [ "$mode" = relative ]; then
        export XDG_DATA_HOME=relative-data-home
        export XDG_DATA_DIRS=relative-data-dir
      fi
      A=$HOME/.local/share/applications
      mkdir -p "$HOME"
      provision "clean-$mode"
      for f in "$tree"/applications/*.desktop "$tree/default/alacritty/Alacritty.desktop"; do
        n=''${f##*/}
        cmp -s "$f" "$A/$n" || fail "clean home missing $n ($mode XDG_DATA_HOME)"
      done
      XDG_DATA_DIRS=$packagedShare bash "$scan" Hyprland > "clean-$mode-aliases"
      grep -Fx $'stock-alias\tomarchy-YouTube\tYouTube' "clean-$mode-aliases" >/dev/null ||
        fail "scanner missed YouTube in the default data home ($mode XDG_DATA_HOME)"
    done
    test ! -e relative-data-home || fail "refresh wrote to relative XDG_DATA_HOME"

    # Installed profile: refresh must use its canonical IDs. A legacy alias is
    # eligible for display filtering only if its bytes are still the stock ones.
    export HOME=$TMPDIR/installed
    export XDG_DATA_HOME=$TMPDIR/redirected
    export XDG_DATA_DIRS=$packagedShare
    A=$XDG_DATA_HOME/applications
    mkdir -p "$A" "$HOME"
    for name in YouTube HEY "Activity Monitor" Herdr; do
      test -f "$packagedShare/applications/omarchy-$name.desktop" ||
        fail "missing fixture canonical desktop: $name"
    done
    provision installed
    for name in YouTube HEY "Activity Monitor" Herdr; do
      [[ ! -e "$A/$name.desktop" && ! -e "$HOME/.local/share/applications/$name.desktop" ]] ||
        fail "installed refresh seeded the stock alias: $name"
    done
    state installed redirected > before
    provision installed-again
    state installed redirected > after
    cmp -s before after || fail "second installed refresh changed files"
    test ! -s installed-again-refresh.log || fail "second installed refresh printed output"

    for name in YouTube HEY "Activity Monitor" Herdr; do
      cp --no-preserve=mode "$tree/applications/$name.desktop" "$A/$name.desktop"
    done
    printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Herdr' 'Exec=herdr' > "$A/herdr.desktop"
    ln -s "$tree/applications/Zoom.desktop" "$A/Zoom.desktop"
    cp --no-preserve=mode "$tree/applications/omarchy-terminal.desktop" "$A/omarchy-terminal.desktop"
    bash "$scan" Hyprland > aliases
    for name in YouTube HEY "Activity Monitor" Herdr; do
      line=$(printf 'stock-alias\tomarchy-%s\t%s' "$name" "$name")
      grep -Fx "$line" aliases >/dev/null || fail "scanner missed the exact stock alias: $name"
      cmp -s "$tree/applications/$name.desktop" "$A/$name.desktop" ||
        fail "scanner modified the legacy file: $name"
    done
    for name in herdr Zoom omarchy-terminal; do
      if awk -F '\t' -v id="$name" '$1 == "stock-alias" && $3 == id { found = 1 } END { exit !found }' aliases; then
        fail "scanner suppressed a modified, linked or same-ID desktop: $name"
      fi
    done
    test -L "$A/Zoom.desktop" || fail "scanner changed the managed Zoom link"

    mkdir -p "$TMPDIR/precedence/applications"
    sed '/^\[Desktop Entry\]$/a Hidden=true' "$tree/applications/YouTube.desktop" > "$TMPDIR/precedence/applications/omarchy-YouTube.desktop"
    sed 's/^Name=.*/Name=Herdr (mine)/' "$tree/applications/Herdr.desktop" > "$A/Herdr.desktop"
    XDG_DATA_DIRS="$TMPDIR/precedence:$packagedShare" bash "$scan" Hyprland > overridden
    if grep -F "$(printf 'stock-alias\tomarchy-YouTube\tYouTube')" overridden >/dev/null; then
      fail "scanner ignored the effective canonical override"
    fi
    if grep -E $'^stock-alias\t[^\t]+\tHerdr$' overridden >/dev/null; then
      fail "scanner suppressed edited Herdr.desktop"
    fi

    game="$A/Game Vibes.desktop"
    game_alias=$'stock-alias\tomarchy-Game Vibes\tGame Vibes'
    # Match the exact upstream file copied by migration 1795080474, before the class was added.
    sed '/^StartupWMClass=/d' "$tree/applications/Game Vibes.desktop" > historical-game-vibes
    printf '%s\n' '7c3ef58ae5818abc4a725680c16bc7e5397235f4ee9dab63227437c266d3c740  historical-game-vibes' |
      sha256sum --status -c - || fail "historical Game Vibes fixture differs from upstream"
    cp historical-game-vibes "$game"
    bash "$scan" Hyprland > game-aliases
    grep -Fxq "$game_alias" game-aliases || fail "scanner missed the historical Game Vibes alias"
    cmp -s historical-game-vibes "$game" || fail "scanner changed the historical launcher"

    XDG_DATA_DIRS="$TMPDIR/empty" bash "$scan" Hyprland > game-no-canonical
    if grep -Fxq "$game_alias" game-no-canonical; then
      fail "scanner suppressed the only Game Vibes launcher"
    fi
    sed '/^\[Desktop Entry\]$/a Hidden=true' "$tree/applications/Game Vibes.desktop" \
      > "$TMPDIR/precedence/applications/omarchy-Game Vibes.desktop"
    XDG_DATA_DIRS="$TMPDIR/precedence:$packagedShare" bash "$scan" Hyprland > game-overridden
    if grep -Fxq "$game_alias" game-overridden; then
      fail "scanner suppressed Game Vibes despite a hidden canonical override"
    fi
    sed 's/^Name=Game Vibes$/Name=game Vibes/' historical-game-vibes > "$game"
    bash "$scan" Hyprland > game-edited
    if grep -Fxq "$game_alias" game-edited; then
      fail "scanner suppressed an edited Game Vibes launcher"
    fi
    ln -sfnT "$PWD/historical-game-vibes" "$game"
    bash "$scan" Hyprland > game-linked
    if grep -Fxq "$game_alias" game-linked || [ ! -L "$game" ]; then
      fail "scanner suppressed or changed a managed Game Vibes link"
    fi

    node "$visibilityTest" "$tree/shell/services"

    # Quick Launcher's Remove App dispatch, with an installed canonical row
    # and no user launchers. The old command returned 0 and left it visible.
    export HOME=$TMPDIR/removal-home XDG_DATA_HOME=$TMPDIR/removal-data
    export XDG_CONFIG_HOME=$HOME/.config XDG_STATE_HOME=$HOME/.local/state XDG_CACHE_HOME=$HOME/.cache
    export OMARCHY_REMOVE_NOTIFY=false
    A=$XDG_DATA_HOME/applications
    mkdir -p "$A" "$HOME"
    youtube=$A/omarchy-YouTube.desktop
    scan_entries() {
      bash "$scan" Hyprland > "$1" || fail "scanner failed ($1)"
    }
    expect_hidden() {
      grep -Fxq "$(printf 'hidden\t%s' "$2")" "$1" || fail "$2 remains visible ($1)"
    }
    expect_unhidden() {
      if grep -Fxq "$(printf 'hidden\t%s' "$2")" "$1"; then
        fail "$2 was unexpectedly hidden ($1)"
      fi
    }
    expect_absent() {
      [[ ! -e $1 && ! -L $1 ]] || fail "expected no entry at $1"
    }
    run_command() {
      local label=$1 rc=0
      shift
      "$@" > "$label.log" 2>&1 || rc=$?
      if (( rc != 0 )); then
        cat "$label.log" >&2
        fail "$label exited $rc"
      fi
    }

    menu_row=$(node -e '
      const fs = require("node:fs")
      const { parseMenuJsonc } = require(process.argv[1])
      const row = parseMenuJsonc(fs.readFileSync(process.argv[2], "utf8")).find(row => row.id === "remove.webapp")
      if (!row?.when || !row?.action) process.exit(1)
      console.log(row.when + "\n" + row.action)
    ' "$tree/shell/plugins/menu/MenuModel.js" "$tree/default/omarchy/omarchy-menu.jsonc") ||
      fail "shipped menu has no conditional Web App removal action"
    menu_when=$(head -n1 <<< "$menu_row")
    menu_action=$(tail -n1 <<< "$menu_row")
    [[ -n $menu_when ]] && bash -c "$menu_when" || fail "Web App removal menu is hidden for a stock-only user"

    scan_entries stock-only-before
    expect_unhidden stock-only-before omarchy-YouTube
    : > "$TMPDIR/calls"
    run_command stock-quick "$tree/bin/omarchy-remove-launcher-entry" omarchy-YouTube.desktop YouTube
    scan_entries stock-only-after
    expect_hidden stock-only-after omarchy-YouTube
    grep -Fxq "update-desktop-database $A" "$TMPDIR/calls" || fail "Quick Launcher did not refresh the redirected index"
    [[ -f $youtube && ! -L $youtube ]] && grep -Fxq 'Hidden=true' "$youtube" &&
      grep -Fxq '[Desktop Entry]' "$youtube" && grep -Fxq 'Type=Application' "$youtube" ||
      fail "Quick Launcher did not write a regular YouTube override"
    if [[ -f $youtube ]] && grep -Eq '^Exec=.*(omarchy-launch-webapp|omarchy-webapp-handler)' "$youtube"; then
      fail "YouTube override still launches a web app"
    fi
    expect_absent "$A/YouTube.desktop"
    expect_absent "$HOME/.local/share/applications"
    # A second account still resolves the packaged launcher.
    HOME=$TMPDIR/other-user-home XDG_DATA_HOME=$TMPDIR/other-user-data scan_entries other-user
    expect_unhidden other-user omarchy-YouTube
    cmp -s "$tree/applications/YouTube.desktop" "$packagedShare/applications/omarchy-YouTube.desktop" ||
      fail "installed YouTube launcher changed"
    report

    cp "$youtube" youtube-override
    youtube_stamp=$(stat -c '%i %y' "$youtube")
    expect_youtube_override() {
      [[ -f $youtube && ! -L $youtube ]] && cmp -s youtube-override "$youtube" &&
        [[ $(stat -c '%i %y' "$youtube") == "$youtube_stamp" ]] || fail "YouTube override changed ($1)"
    }

    default_apps=$HOME/.local/share/applications
    icons=$XDG_DATA_HOME/icons/hicolor/256x256/apps
    mkdir -p "$default_apps" "$A/nested" "$icons"
    printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=YouTube' 'Exec=example-native' > native-youtube
    cp native-youtube "$default_apps/omarchy-YouTube.desktop"
    stock_icon=$HOME/.local/share/icons/hicolor/256x256/apps/youtube.png
    mkdir -p "$(dirname "$stock_icon")"
    printf 'user icon\n' > "$stock_icon"
    cp "$stock_icon" "$icons/youtube.png"
    cp "$tree/applications/Basecamp.desktop" "$HM/Basecamp.desktop"
    chmod 444 "$HM/Basecamp.desktop"
    state removal-home > removal-home-before
    run_command repeat-canonical "$cli" webapp remove omarchy-YouTube
    run_command repeat-raw "$cli" webapp remove YouTube
    expect_youtube_override repeat
    state removal-home > removal-home-after
    cmp -s removal-home-before removal-home-after || fail "repeat removal touched the default data home"

    cp --no-preserve=mode "$tree/applications/HEY.desktop" "$A/HEY.desktop"
    cp native-youtube "$A/NativeYouTube.desktop"
    printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Custom' 'Exec=omarchy-launch-webapp https://example.test' > custom-webapp
    cp custom-webapp "$A/nested/Custom Web.desktop"
    touch "$icons/custom-web.png"
    ln -s "$HM/Basecamp.desktop" "$A/omarchy-Basecamp.desktop"
    ln -s "$packagedShare/applications/omarchy-Discord.desktop" "$A/Discord.desktop"
    sed 's/^Name=.*/Name=My Zoom/' "$tree/applications/Zoom.desktop" > edited-zoom
    cp edited-zoom "$A/Zoom.desktop"
    legacy_desktop="$default_apps/Legacy Web.desktop"
    legacy_icon=$(dirname "$stock_icon")/legacy-web.png
    seed_legacy_webapp() {
      cp custom-webapp "$legacy_desktop"
      touch "$legacy_icon"
    }
    expect_legacy_removed() {
      expect_absent "$legacy_desktop"
      expect_absent "$legacy_icon"
    }
    seed_legacy_webapp
    scan_entries mixed-before
    grep -Fxq $'stock-alias\tomarchy-HEY\tHEY' mixed-before || fail "fixture did not start with an exact HEY alias"

    # Record the actual candidates, then return one of the offered IDs.
    printf '%s\n' "#!$shell" 'shift' 'for choice in "$@"; do' \
      '  [[ $choice != -- ]] || break' '  printf "%s\n" "$choice"' 'done > "$TMPDIR/webapp-choices"' \
      'grep -Fx -- "$PICK_WEBAPP" "$TMPDIR/webapp-choices"' > "$TMPDIR/stubs/omarchy-menu-select"
    chmod +x "$TMPDIR/stubs/omarchy-menu-select"
    PICK_WEBAPP=omarchy-HEY run_command picker bash -c "$menu_action"
    [[ $(grep -Fxc omarchy-HEY "$TMPDIR/webapp-choices") == 1 ]] || fail "picker did not list HEY under its canonical ID once"
    grep -Fxq 'Custom Web' "$TMPDIR/webapp-choices" || fail "picker omitted the nested custom web app"
    grep -Fxq 'Legacy Web' "$TMPDIR/webapp-choices" || fail "picker omitted a web app created under the default data home"
    if grep -Exq 'HEY|omarchy-YouTube|NativeYouTube|omarchy-Basecamp' "$TMPDIR/webapp-choices"; then
      fail "picker offered a duplicate alias, hidden entry, native app or managed canonical link"
    fi
    scan_entries picker-after
    expect_hidden picker-after omarchy-HEY
    expect_absent "$A/HEY.desktop"
    PICK_WEBAPP='Legacy Web' run_command picker-legacy bash -c "$menu_action"
    expect_legacy_removed
    seed_legacy_webapp
    run_command direct-legacy "$cli" webapp remove 'Legacy Web'
    expect_legacy_removed

    protected_status=0
    "$cli" webapp remove omarchy-Basecamp > protected.log 2>&1 || protected_status=$?
    [[ $protected_status == 1 ]] || fail "direct removal of the managed canonical ID exited $protected_status"
    run_command edited-alias "$cli" webapp remove omarchy-Zoom
    cmp -s edited-zoom "$A/Zoom.desktop" || fail "bundled removal changed an edited alias"
    scan_entries edited-after
    expect_hidden edited-after omarchy-Zoom
    expect_unhidden edited-after Zoom
    run_command native-name "$cli" webapp remove NativeYouTube
    cmp -s native-youtube "$A/NativeYouTube.desktop" || fail "single removal changed the same-display-name native launcher"
    state removal-home removal-data > absent-before
    run_command absent-name "$cli" webapp remove 'Xbox Cloud Gaming'
    test -s absent-name.log || fail "absent direct name did not report the outcome"
    state removal-home removal-data > absent-after
    cmp -s absent-before absent-after || fail "absent direct name changed user files"

    run_command nested-local "$cli" webapp remove 'Custom Web'
    expect_absent "$A/nested/Custom Web.desktop"
    expect_absent "$icons/custom-web.png"
    run_command raw-local "$cli" webapp remove Zoom
    expect_absent "$A/Zoom.desktop"
    cp --no-preserve=mode "$tree/applications/WhatsApp.desktop" "$default_apps/WhatsApp.desktop"
    run_command raw-stock "$cli" webapp remove WhatsApp
    expect_absent "$default_apps/WhatsApp.desktop"
    scan_entries raw-stock-after
    expect_hidden raw-stock-after omarchy-WhatsApp

    source_icon=$packagedShare/icons/hicolor/256x256/apps/youtube.png
    run_command install-local "$cli" webapp install 'New Web' https://example.test "$source_icon"
    grep -q '^Exec=omarchy-launch-webapp ' "$A/New Web.desktop" || fail "installer did not write the redirected desktop entry"
    cmp -s "$source_icon" "$icons/new-web.png" || fail "installer did not copy the icon to the redirected data home"
    expect_absent "$default_apps/New Web.desktop"
    expect_absent "$(dirname "$stock_icon")/new-web.png"

    cp custom-webapp "$A/Microsoft Word.desktop"
    cp custom-webapp "$default_apps/Microsoft Teams.desktop"
    run_command microsoft-local "$tree/bin/omarchy-remove-service-microsoft"
    expect_absent "$A/Microsoft Word.desktop"
    expect_absent "$default_apps/Microsoft Teams.desktop"

    if [[ -e $tree/bin/omarchy-remove-service-google ]]; then
      cp custom-webapp "$A/Google Docs.desktop"
      run_command google-remove "$tree/bin/omarchy-remove-service-google"
      expect_absent "$A/Google Docs.desktop"
      # The installer adds a keyword to the launcher omarchy-webapp-install wrote.
      mkdir google-stub
      printf '#!%s\n' ${pkgs.runtimeShell} > google-stub/omarchy-webapp-install
      chmod +x google-stub/omarchy-webapp-install
      cp custom-webapp "$A/Gmail.desktop"
      mkdir google-home
      HOME=$PWD/google-home PATH=$PWD/google-stub:$PATH bash "$tree/bin/omarchy-install-service-google" > google-install.log 2>&1 ||
        fail "installing Google's apps failed: $(cat google-install.log)"
      grep -qx 'Keywords=Google;' "$A/Gmail.desktop" || fail "Google's keyword went elsewhere"
      expect_absent "$PWD/google-home/.local/share"
      rm "$A/Gmail.desktop"
    fi

    explicit_dir=$TMPDIR/explicit-apps
    mkdir -p "$explicit_dir"
    cp custom-webapp "$explicit_dir/Explicit.desktop"
    cp native-youtube "$explicit_dir/NativeYouTube.desktop"
    seed_legacy_webapp
    state removal-home removal-data > explicit-before
    run_command explicit-bulk "$cli" webapp remove all "$explicit_dir"
    expect_absent "$explicit_dir/Explicit.desktop"
    cmp -s native-youtube "$explicit_dir/NativeYouTube.desktop" || fail "explicit bulk changed a native launcher"
    state removal-home removal-data > explicit-after
    cmp -s explicit-before explicit-after || fail "explicit bulk changed files outside its directory"
    scan_entries explicit-after-scan
    expect_unhidden explicit-after-scan omarchy-X

    # A list of names to keep: bundled apps go by upstream's name, X for omarchy-X (#2432).
    if grep -qF -- '--keep-listed' "$tree/bin/omarchy-webapp-remove-all"; then
      find "$A" "$default_apps" "$tree/applications" "$packagedShare/applications" -maxdepth 1 -name '*.desktop' -printf '%f\n' |
        sed 's/\.desktop$//; s/^omarchy-//' | grep -vxF 'New Web' | sort -u > keep-list
      grep -qxF X keep-list || fail "the keep list does not name X"
      run_command keep-listed "$cli" webapp remove all --keep-listed "$PWD/keep-list"
      expect_absent "$A/New Web.desktop"
      scan_entries keep-after
      expect_unhidden keep-after omarchy-X
      [[ -e $A/omarchy-Basecamp.desktop ]] || fail "a listed app was removed"
    fi

    run_command default-bulk "$cli" webapp remove all
    scan_entries bulk-after
    expect_hidden bulk-after omarchy-X
    expect_hidden bulk-after omarchy-YouTube
    expect_hidden bulk-after omarchy-Discord
    expect_unhidden bulk-after omarchy-Basecamp
    expect_unhidden bulk-after NativeYouTube
    expect_youtube_override bulk
    expect_absent "$A/New Web.desktop"
    expect_absent "$icons/new-web.png"
    expect_legacy_removed
    cmp -s "$stock_icon" "$icons/youtube.png" || fail "bundled removal changed the redirected icon"
    cmp -s native-youtube "$A/NativeYouTube.desktop" || fail "bulk removal changed a native launcher"
    [[ $(readlink "$A/omarchy-Basecamp.desktop") == "$HM/Basecamp.desktop" ]] &&
      cmp -s "$tree/applications/Basecamp.desktop" "$HM/Basecamp.desktop" || fail "bulk changed the managed canonical launcher"
    [[ $(readlink "$A/Discord.desktop") == "$packagedShare/applications/omarchy-Discord.desktop" ]] ||
      fail "bulk removed or replaced the managed raw alias"

    provision after-removal
    scan_entries refresh-after
    expect_hidden refresh-after omarchy-YouTube
    expect_hidden refresh-after omarchy-HEY
    expect_hidden refresh-after omarchy-X
    expect_youtube_override refresh
    expect_absent "$A/YouTube.desktop"
    expect_absent "$A/HEY.desktop"
    expect_absent "$A/X.desktop"
    if grep -Fxq $'stock-alias\tomarchy-YouTube\tYouTube' refresh-after; then
      fail "refresh restored the removed YouTube alias"
    fi
    state removal-home > removal-home-after
    cmp -s removal-home-before removal-home-after || fail "redirected operations touched the default data home or stock icon"

    # A relative XDG_DATA_HOME cannot shadow the canonical desktop ID.
    mkdir -p relative-remove-data/applications
    cp native-youtube relative-remove-data/applications/omarchy-YouTube.desktop
    HOME=$TMPDIR/relative-remove-home XDG_DATA_HOME=relative-remove-data \
      run_command relative-quick "$tree/bin/omarchy-remove-launcher-entry" omarchy-YouTube YouTube
    HOME=$TMPDIR/relative-remove-home XDG_DATA_HOME=relative-remove-data scan_entries relative-after
    expect_hidden relative-after omarchy-YouTube
    test -f "$TMPDIR/relative-remove-home/.local/share/applications/omarchy-YouTube.desktop" ||
      fail "relative XDG_DATA_HOME did not fall back to the default directory"
    cmp -s native-youtube relative-remove-data/applications/omarchy-YouTube.desktop ||
      fail "Quick Launcher touched the relative data directory"

    # Profile entries survive hiding and remain available to other users.
    export HOME=$TMPDIR/profile-home XDG_DATA_HOME=$TMPDIR/profile-data
    export XDG_CONFIG_HOME=$HOME/.config XDG_STATE_HOME=$HOME/.local/state XDG_CACHE_HOME=$HOME/.cache
    export XDG_DATA_DIRS=$TMPDIR/profile-first:$TMPDIR/profile-provider:$packagedShare
    A=$XDG_DATA_HOME/applications
    profile_first=$TMPDIR/profile-first/applications
    profile_provider=$TMPDIR/profile-provider/applications
    profile_menu=$TMPDIR/profile-menu
    profile_icons=$TMPDIR/profile-provider/icons/hicolor/256x256/apps
    user_icons=$XDG_DATA_HOME/icons/hicolor/256x256/apps
    mkdir -p "$HOME" "$A" "$profile_first" "$profile_provider" "$profile_icons" "$user_icons" \
      "$profile_menu/launcher-files" "$profile_menu/nested-files"
    sed 's/^Name=.*/Name=Profile Display Name/' custom-webapp > "$profile_provider/Profile Web.desktop"
    printf 'Icon=profile-web\n' >> "$profile_provider/Profile Web.desktop"
    printf 'provider icon\n' > "$profile_icons/profile-web.png"
    printf 'user icon\n' > "$user_icons/profile-web.png"
    for id in YouTube ProfileBulk ProfileShadow ProfileDangling; do
      cp custom-webapp "$profile_provider/$id.desktop"
    done
    sed 's/^Exec=/Exec=env WEBAPP_FIXTURE=1 /' custom-webapp > "$profile_provider/ProfileEnv.desktop"
    ln -s "$TMPDIR/missing-profile-target" "$A/ProfileDangling.desktop"
    for key in Hidden NoDisplay; do
      cp custom-webapp "$profile_provider/Profile$key.desktop"
      printf '%s=true\n' "$key" >> "$profile_provider/Profile$key.desktop"
    done
    cp native-youtube "$profile_first/ProfileShadow.desktop"
    ln -s launcher-files "$profile_menu/applications"
    ln -s ../nested-files "$profile_menu/launcher-files/sub"
    ln -s "$profile_provider/Profile Web.desktop" "$profile_menu/nested-files/Linked Web.desktop"
    cp custom-webapp "$profile_menu/launcher-files/ProfilePicker.desktop"
    state profile-first profile-provider profile-menu > profiles-before

    expect_profile_hidden() {
      local marker=$A/$2.desktop
      [[ -f $marker && ! -L $marker ]] && grep -Fxq 'Hidden=true' "$marker" ||
        fail "missing regular profile marker for $2 ($1)"
      expect_hidden "$1" "$2"
    }

    cp "$profile_provider/Profile Web.desktop" "$A/Profile Web.desktop"
    rm "$A/Profile Web.desktop"
    scan_entries profile-quick-before
    expect_unhidden profile-quick-before 'Profile Web'
    run_command profile-quick "$tree/bin/omarchy-remove-launcher-entry" 'Profile Web.desktop' 'Profile Display Name'
    scan_entries profile-quick-after
    expect_profile_hidden profile-quick-after 'Profile Web'
    expect_absent "$A/Profile Display Name.desktop"
    report

    if "$tree/bin/omarchy-remove-launcher-entry" ProfileMissing.desktop 'Missing Profile App' > profile-quick-missing.log 2>&1; then
      fail "Quick Launcher accepted an unknown desktop ID"
    fi
    expect_absent "$A/ProfileMissing.desktop"

    run_command profile-env "$tree/bin/omarchy-remove-launcher-entry" ProfileEnv.desktop 'Wrapped Profile Web'
    scan_entries profile-env-after
    expect_profile_hidden profile-env-after ProfileEnv

    run_command profile-raw "$cli" webapp remove YouTube
    scan_entries profile-raw-after
    expect_profile_hidden profile-raw-after YouTube
    expect_unhidden profile-raw-after omarchy-YouTube
    expect_absent "$A/omarchy-YouTube.desktop"

    cp custom-webapp "$explicit_dir/Explicit.desktop"
    state profile-home profile-data > profile-explicit-before
    run_command profile-explicit-bulk "$cli" webapp remove all "$explicit_dir"
    expect_absent "$explicit_dir/Explicit.desktop"
    state profile-home profile-data > profile-explicit-after
    cmp -s profile-explicit-before profile-explicit-after || fail "explicit bulk changed profile user files"
    scan_entries profile-explicit-after
    expect_unhidden profile-explicit-after ProfileBulk
    expect_unhidden profile-explicit-after omarchy-YouTube

    run_command profile-default-bulk "$cli" webapp remove all
    scan_entries profile-bulk-after
    expect_profile_hidden profile-bulk-after ProfileBulk
    expect_hidden profile-bulk-after omarchy-YouTube
    expect_unhidden profile-bulk-after ProfileShadow
    expect_hidden profile-bulk-after ProfileHidden
    expect_hidden profile-bulk-after ProfileNoDisplay
    for id in ProfileShadow ProfileHidden ProfileNoDisplay; do
      expect_absent "$A/$id.desktop"
    done
    [[ -L $A/ProfileDangling.desktop && $(readlink "$A/ProfileDangling.desktop") == "$TMPDIR/missing-profile-target" ]] ||
      fail "bulk removal changed a dangling user launcher link"
    if bash -c "$menu_when"; then
      fail "Web App removal menu offered hidden or shadowed profile web apps"
    fi

    export XDG_DATA_DIRS=$XDG_DATA_DIRS:$TMPDIR/profile-menu
    bash -c "$menu_when" || fail "Web App removal menu omitted the remaining profile web apps"
    run_command profile-quick-nested "$tree/bin/omarchy-remove-launcher-entry" 'sub-Linked Web.desktop' 'Profile Display Name'
    scan_entries profile-nested-after
    expect_profile_hidden profile-nested-after 'sub-Linked Web'
    expect_absent "$A/Linked Web.desktop"
    PICK_WEBAPP=ProfilePicker run_command profile-picker bash -c "$menu_action"
    scan_entries profile-picker-after
    expect_profile_hidden profile-picker-after ProfilePicker
    if grep -Fxq -e ProfileShadow -e ProfileHidden -e ProfileNoDisplay -e 'sub-Linked Web' "$TMPDIR/webapp-choices"; then
      fail "picker offered a hidden or shadowed profile web app"
    fi
    if bash -c "$menu_when"; then
      fail "Web App removal menu stayed visible after hiding the last profile web app"
    fi

    HOME=$TMPDIR/other-user-home XDG_DATA_HOME=$TMPDIR/other-user-data scan_entries profile-other-user
    for id in 'Profile Web' YouTube ProfileBulk 'sub-Linked Web' ProfilePicker; do
      expect_unhidden profile-other-user "$id"
    done
    state profile-first profile-provider profile-menu > profiles-after
    cmp -s profiles-before profiles-after || fail "removal changed profile desktop files, links or icons"
    [[ $(cat "$user_icons/profile-web.png") == 'user icon' ]] || fail "profile removal changed the user icon"

    # A web app goes to XDG_DATA_HOME, and nowhere in a home that keeps its data elsewhere (#2281).
    webapp() { HOME=$TMPDIR/web-home XDG_DATA_HOME=$TMPDIR/web-data bash "$tree/bin/omarchy-webapp-install" "$1" https://example.invalid firefox; }
    web=$TMPDIR/web-data/applications
    mkdir -p "$TMPDIR/web-home" "$web"
    webapp 'Test App' > webapp.log 2>&1 || fail "the web app installer failed: $(cat webapp.log)"
    grep -qx 'Name=Test App' "$web/Test App.desktop" || fail "the web app launcher is not in XDG_DATA_HOME"
    [ -z "$(find "$TMPDIR/web-home" -mindepth 1)" ] || fail "the web app installer wrote to the home: $(find "$TMPDIR/web-home" -mindepth 1)"
    # Upstream's own script says whether this pin refuses, so losing it in ours is red.
    if grep -q refuse_symlinked_launcher "$upstreamInstall"; then
      echo mine > "$TMPDIR/web-target"
      ln -s "$TMPDIR/web-target" "$web/Linked.desktop"
      if webapp Linked > webapp.log 2>&1; then fail "the web app installer replaced a linked launcher"; fi
      grep -qF "Refusing to overwrite a symlink: $web/Linked.desktop" webapp.log || fail "a linked launcher failed for another reason: $(cat webapp.log)"
      [ "$(readlink "$web/Linked.desktop")" = "$TMPDIR/web-target" ] && [ "$(cat "$TMPDIR/web-target")" = mine ] || fail "a refused web app still changed the linked launcher"
    fi

    [ ! -e "$real_home" ] || fail "wrote outside the fixture: $real_home"
    for l in first-refresh.log second-refresh.log clean-{absent,relative}-refresh.log installed{,-again}-refresh.log after-removal-refresh.log; do
      if [ "''${#fails[@]}" -gt 0 ]; then echo "--- $l" >&2; cat "$l" >&2; fi
    done
    report
    echo "provision: dirty home untouched, $(printf '%s\n' "$want" | wc -l) seeded, second run changed nothing"
    echo "removal: packaged launcher, menu picker, single and bulk CLI, scanner and refresh agree"

    touch $out
  ''
