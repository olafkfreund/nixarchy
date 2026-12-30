{ pkgs, omarchy }:
# "More themes" (#2281) downloads a theme somebody else wrote. Against a local catalogue:
# only theme files arrive, at the listed commit, and a copy the person changed stays theirs.
pkgs.runCommand "nixarchy-theme-fetch"
  {
    nativeBuildInputs = [
      pkgs.curl
      pkgs.git
      pkgs.jq
    ];
  }
  ''
    bin=${omarchy}/share/omarchy/bin
    if [ ! -e "$bin/omarchy-theme-fetch" ]; then
      echo "theme-fetch: this Omarchy pin has no omarchy-theme-fetch; nothing to check"
      touch $out
      exit 0
    fi
    export HOME=$PWD/home PATH=$bin:$PATH
    export OMARCHY_THEME_CATALOG_URL=file://$PWD/catalogue OMARCHY_THEME_METRICS_URL=file://$PWD/metrics.json
    export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
    fails=0
    bad() { echo "theme-fetch: $1" >&2; fails=$((fails + 1)); }
    mkdir -p home catalogue/themes source/evil.png
    git -C source init -q
    git -C source config uploadpack.allowFilter true
    git -C source config uploadpack.allowAnySHA1InWant true
    # What a theme may not bring, a script inside a folder named like a picture included.
    echo 'accent = "#111111"' > source/colors.toml
    for f in run.sh app.desktop hyprland.conf evil.png/run.sh; do echo no > source/$f; done
    list() {
      git -C source add -A
      git -C source commit -qm "$1"
      commit=$(git -C source rev-parse HEAD)
      jq -n --arg repo "file://$PWD/source" --arg commit "$commit" '{$repo, $commit}' > catalogue/themes/demo.json
    }
    theme=$HOME/.config/omarchy/themes/demo
    fetch() { rc=0; omarchy-theme-fetch "$@" > log 2>&1 || rc=$?; }

    list one
    fetch demo
    [ "$rc" = 0 ] || bad "the first download failed: $(cat log)"
    [ "$(git -C "$theme" rev-parse HEAD)" = "$commit" ] || bad 'the theme is not at the listed commit'
    [ "$(cd "$theme" && find . -path ./.git -prune -o -type f -print)" = ./colors.toml ] \
      || bad "more than theme files arrived: $(cd "$theme" && find . -path ./.git -prune -o -type f -print)"

    before=$(stat -c %i "$theme")
    fetch demo
    [ "$rc" = 0 ] && [ "$(stat -c %i "$theme")" = "$before" ] || bad 'an up to date theme was downloaded again'

    echo 'accent = "#222222"' > source/colors.toml
    list two
    fetch demo
    [ "$rc" = 0 ] && [ "$(git -C "$theme" rev-parse HEAD)" = "$commit" ] && grep -q 222222 "$theme/colors.toml" \
      || bad "a newer version did not replace a clean copy: $(cat log)"

    echo 'accent = "#mine"' > "$theme/colors.toml"
    echo 'accent = "#333333"' > source/colors.toml
    list three
    fetch demo
    [ "$rc" != 0 ] && grep -q 'your own copy' log || bad "an edited copy was not refused: exit $rc, $(cat log)"
    grep -q mine "$theme/colors.toml" || bad 'an edited copy was replaced'

    for name in ../demo /etc/demo .git ""; do
      fetch "$name"
      [ "$rc" != 0 ] && grep -q 'not a theme name' log || bad "the name '$name' was accepted: $(cat log)"
    done
    [ "$(ls -A "$HOME/.config/omarchy/themes")" = demo ] || bad "something else was left: $(ls -A "$HOME/.config/omarchy/themes")"
    [ "$fails" = 0 ] || exit 1
    touch $out
  ''
