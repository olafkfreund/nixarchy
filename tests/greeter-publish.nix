{ pkgs, ... }:
# The packaged nixarchy-greeter-publish against a temporary tree (#1927). The
# owner-mismatch case fakes a foreign uid; greeter-theme covers a real one.
pkgs.runCommand "greeter-publish-check"
  {
    nativeBuildInputs = [
      pkgs.coreutils
      pkgs.imagemagick
      pkgs.python3
    ];
  }
  ''
    pubbin=${pkgs.nixarchy-greeter-publish}/bin/nixarchy-greeter-publish
    # A sync renames `ready` into place last; the publisher waits while any
    # input is newer. Touch it (content kept) so the fixtures read as finished.
    pub() { if [ -e $g/inbox/ready ]; then touch $g/inbox/ready; fi; $pubbin; }
    export NIXARCHY_GREETER_DIR=$PWD/g NIXARCHY_GREETER_UID=$(id -u)
    g=$NIXARCHY_GREETER_DIR
    fail() { echo "FAIL: $*" >&2; exit 1; }
    reset() {
      rm -rf $g; mkdir -p $g/inbox $g/out
      echo 1 > $g/inbox/ready
    }
    cur() { readlink $g/out/current || true; }
    conf() { cat $g/out/current/theme.conf; }
    palette() { cat $g/out/current/greetd-colors.conf; }
    gens() { ls $g/out | grep -c '^gen-' || true; }
    magick -size 64x64 xc:blue blue.png
    magick -size 5000x3000 xc:red -quality 90 big.jpg
    magick -size 8x8 xc:red a.png; magick -size 8x8 xc:green b.png; magick -size 8x8 xc:blue c.png
    magick a.png b.png c.png anim.gif
    good='background = "#ff0000"
    foreground = "#00ff00"
    accent = "#ffff00"
    red = "#ff00ff"'

    # valid input
    reset; echo "$good" > $g/inbox/colors.toml; cp blue.png $g/inbox/background
    pub
    grep -qx 'background="#ff0000"' $g/out/current/theme.conf || fail bg
    grep -qx 'failed="#ff00ff"' $g/out/current/theme.conf || fail red
    [ "$(palette)" = "$(printf '%s\n' background=#ff0000 foreground=#00ff00 accent=#ffff00 error=#ff00ff)" ] || fail palette
    [ "$(stat -c '%a:%u' $g/out/current/greetd-colors.conf)" = "644:$(id -u)" ] || fail palette-permissions
    [ -f $g/out/current/greetd-colors.conf ] && [ ! -L $g/out/current/greetd-colors.conf ] || fail palette-type
    grep -q '^wallpaper="gen-[0-9]*/background.png"' $g/out/current/theme.conf || fail wallpaper
    [ -f $g/out/current/background.png ] || fail png
    [ "$(cat $g/out/current/request)" = 1 ] || fail request

    # bad hex and non-string: key left out, others kept
    reset; printf 'background = "red;"\nforeground = 5\naccent = "#ffff00"\n' > $g/inbox/colors.toml
    pub
    grep -q background $g/out/current/theme.conf && fail bad-hex
    grep -q foreground $g/out/current/theme.conf && fail non-string
    grep -qx 'accent="#ffff00"' $g/out/current/theme.conf || fail accent-kept
    [ "$(palette)" = "accent=#ffff00" ] || fail palette-invalid-colors

    # missing files: published, empty
    reset; pub
    [ -n "$(cur)" ] || fail missing-published
    [ -r $g/out/current/theme.conf ] || fail missing-readable
    grep -qx '\[General\]' $g/out/current/theme.conf || fail missing-general
    grep -q wallpaper $g/out/current/theme.conf && fail missing-wallpaper
    [ -f $g/out/current/greetd-colors.conf ] && [ ! -s $g/out/current/greetd-colors.conf ] || fail missing-palette

    # corrupt image: published without it
    reset; echo "$good" > $g/inbox/colors.toml; echo notanimage > $g/inbox/background
    pub
    [ -n "$(cur)" ] || fail corrupt-published
    grep -q wallpaper $g/out/current/theme.conf && fail corrupt-wallpaper
    grep -q '^background=' $g/out/current/theme.conf || fail corrupt-colors

    # SVG renamed to background: no PNG magic, published without an image
    reset; echo "$good" > $g/inbox/colors.toml
    echo '<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8"/>' > $g/inbox/background
    pub
    [ -n "$(cur)" ] || fail svg-published
    grep -q wallpaper $g/out/current/theme.conf && fail svg-wallpaper
    [ ! -e $g/out/current/background.png ] || fail svg-png
    grep -q '^background=' $g/out/current/theme.conf || fail svg-colors

    # files owned by another uid: defaults, an empty generation
    reset; echo "$good" > $g/inbox/colors.toml; cp blue.png $g/inbox/background
    touch $g/inbox/ready; NIXARCHY_GREETER_UID=$(( $(id -u) + 1 )) $pubbin
    [ -n "$(cur)" ] || fail owner-published
    [ "$(conf)" = "[General]" ] || fail "owner-defaults: $(conf)"
    [ ! -s $g/out/current/request ] || fail owner-request
    [ ! -e $g/out/current/background.png ] || fail owner-png
    [ -f $g/out/current/greetd-colors.conf ] && [ ! -s $g/out/current/greetd-colors.conf ] || fail owner-palette

    # unsafe: current stays put, and stderr says why
    reset; echo "$good" > $g/inbox/colors.toml; pub; echo 'background = "#000000"' > $g/inbox/colors.toml
    ln -s /nonexistent $g/inbox/background  # symlink
    first=$(cur); pub 2>err; [ "$(cur)" = "$first" ] || fail symlink; grep -q "^nixarchy-greeter-publish:" err || fail symlink-stderr
    rm $g/inbox/background; mkfifo $g/inbox/background
    touch $g/inbox/ready; timeout 100 $pubbin 2>err; [ "$(cur)" = "$first" ] || fail fifo; grep -q "^nixarchy-greeter-publish:" err || fail fifo-stderr
    rm $g/inbox/background; truncate -s 51M $g/inbox/background
    pub 2>err; [ "$(cur)" = "$first" ] || fail oversized; grep -q "^nixarchy-greeter-publish:" err || fail oversized-stderr
    rm $g/inbox/background; echo 'not = = toml' > $g/inbox/colors.toml
    pub 2>err; [ "$(cur)" = "$first" ] || fail toml-error; grep -q "^nixarchy-greeter-publish:" err || fail toml-error-stderr
    grep -qx 'background=#ff0000' $g/out/current/greetd-colors.conf || fail preserved-palette

    # JPEG becomes a PNG within 3840x2160; GIF gives one PNG
    reset; cp big.jpg $g/inbox/background; pub
    [ "$(magick identify -format '%m %w %h' $g/out/current/background.png)" = "PNG 3600 2160" ] || fail jpeg
    reset; cp anim.gif $g/inbox/background; pub
    [ "$(magick identify $g/out/current/background.png | wc -l)" = 1 ] || fail gif
    magick -size 8x8 xc:red x.bmp; magick -size 8x8 xc:red x.webp
    reset; cp x.bmp $g/inbox/background; pub
    [ -f $g/out/current/background.png ] || fail bmp
    reset; cp x.webp $g/inbox/background; pub
    [ -f $g/out/current/background.png ] || fail webp

    # an allowed signature that does not decode: published without the wallpaper
    reset; echo "$good" > $g/inbox/colors.toml
    printf '\x89PNG\r\n\x1a\nnot really a png' > $g/inbox/background; pub
    [ -n "$(cur)" ] || fail corrupt-png-published
    grep -q wallpaper $g/out/current/theme.conf && fail corrupt-png-wallpaper
    grep -qx 'background="#ff0000"' $g/out/current/theme.conf || fail corrupt-png-colours

    # a sync still running (an input newer than ready) is not published
    reset; touch -d '1 minute ago' $g/inbox/ready; echo "$good" > $g/inbox/colors.toml
    $pubbin
    [ -z "$(cur)" ] || fail in-progress-published

    # only two generations kept; a leftover .current-new does not block
    reset; ln -s gen-0 $g/out/.current-new
    for _ in 1 2 3 4; do pub; done
    [ "$(gens)" = 2 ] || fail "generations: $(gens)"

    # a nonce change during the run triggers a catch-up
    reset; cp blue.png $g/inbox/background; touch $g/inbox/ready
    python3 - ${../pkgs/nixarchy-greeter-publish.py} <<'PY' || fail catchup
    import os, runpy, subprocess, sys
    real = subprocess.run
    calls = []
    def run(*a, **k):
        if not calls:
            with open(os.environ["NIXARCHY_GREETER_DIR"] + "/inbox/ready", "w") as f:
                f.write("2\n")
        calls.append(1)
        return real(*a, **k)
    subprocess.run = run
    runpy.run_path(sys.argv[1], run_name="not_main")["publish"](os.getuid())
    assert len(calls) == 2, calls
    PY

    touch $out
  ''
