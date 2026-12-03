{ pkgs, ... }:
# First login adds only missing launchers; it replaces nothing (#1319).
#
# Upstream's omarchy-provision-user:126 -> omarchy-refresh-applications cp -f'd the
# launchers and ran install/user/mise.sh (also in all.sh:14, removed in #1625). A copy
# at the store's 444 once left files the next run could not rewrite, which aborted
# provisioning under set -euo pipefail before finalize-user was marked. The fix is to
# skip existing files, and this check runs the refresh call twice. See
# tests/AGENTS.md#provision-launchers-runs-two-calls-not-provisioning.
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
      pkgs.nodejs
    ];
    visibilityTest = ./2096-launcher-visibility.cjs;
    tree = "${shipped}/share/omarchy";
    packagedShare = "${shipped}/share";
    refresh = "${shipped}/share/omarchy/bin/omarchy-refresh-applications";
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
    for n in update-desktop-database omarchy-install-hermes-cli alacritty; do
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

    node "$visibilityTest" "$tree/shell/services"

    [ ! -e "$real_home" ] || fail "wrote outside the fixture: $real_home"
    for l in first-refresh.log second-refresh.log clean-{absent,relative}-refresh.log installed{,-again}-refresh.log; do
      if [ "''${#fails[@]}" -gt 0 ]; then echo "--- $l" >&2; cat "$l" >&2; fi
    done
    report
    echo "provision: dirty home untouched, $(printf '%s\n' "$want" | wc -l) seeded, second run changed nothing"

    touch $out
  ''
