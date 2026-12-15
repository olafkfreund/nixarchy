#!/usr/bin/env bash
# Run by tests/menu-conditions.nix (#1303). Env: menu menuNoSnapper bin hxBinary zenBinary nixpkgsSrc browserName.
set -euo pipefail
fail=0
sect=0
bad() { echo "  FAILED  $*" >&2; fail=1; sect=1; }
# ok prints only when its section had no failure; each section starts with sect=0
ok() { [ "$sect" = 1 ] || echo "  ok      $*"; sect=0; }

# field <menu> <row-id> <key>: the value, "" if the key is absent, __absent__ if the row is.
field() {
  python3 - "$@" <<'PY'
import json, re, sys
raw = open(sys.argv[1]).read()
raw = re.sub(r"^\s*//[^\n]*(\n|$)", "", raw, flags=re.M)
raw = re.sub(r",(\s*[}\]])", r"\1", raw)
rows = json.loads(raw)
print(rows[sys.argv[2]].get(sys.argv[3], "") if sys.argv[2] in rows else "__absent__")
PY
}

work=$(mktemp -d)
export HOME=$work/home
export XDG_CONFIG_HOME=$HOME/.config XDG_STATE_HOME=$HOME/.local/state \
  XDG_DATA_HOME=$HOME/.local/share XDG_CACHE_HOME=$HOME/.cache
mkdir -p "$HOME" "$XDG_CACHE_HOME"
unset EDITOR VISUAL BROWSER
stubs=$work/stubs
mkdir -p "$stubs"
stub() { printf '#!%s\n%s\n' "$BASH" "$2" >"$stubs/$1"; chmod +x "$stubs/$1"; }
plain=$bin:$PATH
stubbed=$stubs:$bin:$PATH
# status <PATH> <expr>: the exit status of a menu expression under that PATH
status() { if env PATH="$1" bash -c "$2"; then echo 0; else echo 1; fi; }

# --- Helix: the row shows while missing, and the setter probes hx ---------
[ "$hxBinary" = hx ] || bad "the helix package installs $hxBinary, and the setter and launcher patches name hx"
when=$(field "$menu" setup.default.editor.helix when)
[ -z "$when" ] || bad "setup.default.editor.helix: when is '$when', expected empty"
[ "$(status "$plain" "$when")" = 0 ] || bad "setup.default.editor.helix: hidden with no $hxBinary on PATH"
stub "$hxBinary" 'echo hx >>"$HOME/launched"'
stub nvim 'echo nvim >>"$HOME/launched"'
stub omarchy-notification-send ':'

# --- Helix: choosing it ticks the row and opens hx, not nvim --------------
PATH=$stubbed omarchy-default-editor helix || bad "omarchy-default-editor helix exited non-zero"
checked=$(field "$menu" setup.default.editor.helix checked)
[ "$(status "$stubbed" "$checked")" = 0 ] || bad "setup.default.editor.helix: not ticked after choosing it"
PATH=$stubbed omarchy-launch-editor --inline "$work/f" || bad "omarchy-launch-editor exited non-zero"
launched=$(cat "$HOME/launched" 2>/dev/null || echo nothing)
[ "$launched" = hx ] || bad "launched $launched, expected hx"
ok "Helix shows while missing, ticks with hx, and opens hx"

# --- Zen: row, setter and reader agree with the package -------------------
[ "$zenBinary" = zen-beta ] || bad "the zen-browser package installs $zenBinary, and the patch and row name zen-beta"
when=$(field "$menu" setup.default.browser.zen when)
[ -z "$when" ] || bad "setup.default.browser.zen: when is '$when', expected empty"
[ "$(status "$plain" "$when")" = 0 ] || bad "setup.default.browser.zen: hidden with no $zenBinary on PATH"
stub "$zenBinary" ':'
stub xdg-settings 'if [ "$1" = set ]; then echo "$3" >"$HOME/xdg-set"; else cat "$HOME/xdg-get"; fi'
PATH=$stubbed omarchy-default-browser zen || bad "omarchy-default-browser zen exited non-zero"
wrote=$(cat "$HOME/xdg-set" 2>/dev/null || echo nothing)
[ "$wrote" = "$zenBinary.desktop" ] || bad "setter wrote $wrote, expected $zenBinary.desktop"
echo "$zenBinary.desktop" >"$HOME/xdg-get"
# The reader only reports an entry that is installed and whose Exec= resolves
# (quattro 1381fa0, #1447), as the package's own .desktop does on a real system.
mkdir -p "$XDG_DATA_HOME/applications"
printf '%s\n' '[Desktop Entry]' "Exec=$zenBinary %u" >"$XDG_DATA_HOME/applications/$zenBinary.desktop"
read_back=$(PATH=$stubbed omarchy-default-browser) || bad "omarchy-default-browser (read) exited non-zero"
[ "$read_back" = zen ] || bad "reader printed $read_back, expected zen"
checked=$(field "$menu" setup.default.browser.zen checked)
[ "$(status "$stubbed" "$checked")" = 0 ] || bad "setup.default.browser.zen: not ticked when $zenBinary.desktop is the default"
remove=$(cat "$bin/omarchy-remove-browser")
if grep -q 'zen\.desktop' <<<"$remove"; then bad "omarchy-remove-browser still names zen.desktop"; fi
ok "Zen shows while missing, and sets and reads $zenBinary.desktop"

# --- Default browser: ids the table does not name still get the tick (#2263) -
# Each case sets the http default in mimeapps.list and installs an entry whose
# Exec= resolves, as omarchy-cmd-default-browser requires on both pins.
apps=$XDG_DATA_HOME/applications
# default_is <id> <exec-path>: make <id> the installed default browser
default_is() {
  mkdir -p "$apps" "$XDG_CONFIG_HOME" "$(dirname "$2")"
  printf '#!%s\n:\n' "$BASH" >"$2"
  chmod +x "$2"
  printf '%s\n' '[Desktop Entry]' "Exec=$2 %u" >"$apps/$1"
  printf '%s\n' '[Default Applications]' "x-scheme-handler/http=$1" >"$XDG_CONFIG_HOME/mimeapps.list"
  local got
  got=$(PATH=$stubbed omarchy-cmd-default-browser) || got=nothing
  [ "$got" = "$1" ] || bad "fixture: the resolver printed $got, expected $1, so this case proves nothing"
}
# reads_as <id> <name>: the reader names <id> as <name>
reads_as() {
  local got
  got=$(PATH=$stubbed omarchy-default-browser) || got=nothing
  [ "$got" = "$2" ] || bad "reader printed $got, expected $2 (default $1)"
}
browser_rows=$(python3 - "$menu" <<'PY'
import json, re, sys
raw = open(sys.argv[1]).read()
raw = re.sub(r"^\s*//[^\n]*(\n|$)", "", raw, flags=re.M)
raw = re.sub(r",(\s*[}\]])", r"\1", raw)
print("\n".join(k for k in json.loads(raw) if k.startswith("setup.default.browser.")))
PY
)

# The reporter's (#2263): a GLib userapp entry for an AM-installed Firefox, Exec= as they posted it.
default_is userapp-Firefox-Y7Q5V3.desktop "$HOME/Applications/firefox/firefox"
reads_as userapp-Firefox-Y7Q5V3.desktop firefox
checked=$(field "$menu" setup.default.browser.firefox checked)
[ "$(status "$stubbed" "$checked")" = 0 ] || bad "setup.default.browser.firefox: not ticked for userapp-Firefox-Y7Q5V3.desktop"

# nixpkgs' reverse-DNS ids, with a launcher only the id table can name.
for pair in com.google.Chrome.desktop:chrome com.microsoft.Edge.desktop:edge \
  com.brave.Browser.desktop:brave com.brave.Origin.desktop:brave-origin; do
  default_is "${pair%%:*}" "$HOME/bin/vendor-launcher"
  reads_as "${pair%%:*}" "${pair#*:}"
done

# Every program the fallback knows.
for pair in firefox:firefox chromium:chromium chromium-browser:chromium \
  google-chrome:chrome google-chrome-stable:chrome brave:brave brave-browser:brave \
  brave-origin:brave-origin microsoft-edge:edge microsoft-edge-stable:edge \
  zen:zen zen-beta:zen zen-browser:zen ladybird:ladybird Ladybird:ladybird; do
  default_is x.desktop "$HOME/bin/${pair%%:*}"
  reads_as "x.desktop (${pair%%:*})" "${pair#*:}"
done

# An unknown program ticks nothing.
default_is foo.desktop "$HOME/bin/foo"
reads_as foo.desktop foo.desktop
for row in $browser_rows; do
  checked=$(field "$menu" "$row" checked)
  [ -z "$checked" ] || [ "$(status "$stubbed" "$checked")" = 1 ] || bad "$row: ticked for foo.desktop"
done
[ -n "$browser_rows" ] || bad "fixture: the menu has no setup.default.browser rows"
rm -f "$XDG_CONFIG_HOME/mimeapps.list"

# No default resolves: the reader passes an empty id, which prints nothing.
got=$(bash "$browserName" '' 2>&1) || bad "the fallback exited non-zero for an empty id: $got"
[ -z "$got" ] || bad "the fallback printed '$got' for an empty id"

# The ids above are nixpkgs' own; a rename there fails here, naming the file.
has() { grep -qF -- "$2" "$nixpkgsSrc/$1" || bad "$1 no longer says $2"; }
has pkgs/by-name/go/google-chrome/package.nix com.google.Chrome.desktop
has pkgs/by-name/go/google-chrome/package.nix 'google-$appname.desktop'
has pkgs/by-name/go/google-chrome/package.nix 'appname=chrome'
has pkgs/by-name/mi/microsoft-edge/package.nix com.microsoft.Edge.desktop
has pkgs/by-name/mi/microsoft-edge/package.nix microsoft-edge.desktop
has pkgs/applications/networking/browsers/brave/default.nix 'appIdStem = "com.brave.Browser"'
has pkgs/applications/networking/browsers/brave/default.nix 'fileStem = "brave-browser"'
has pkgs/applications/networking/browsers/brave/default.nix 'appIdStem = "com.brave.Origin"'
has pkgs/applications/networking/browsers/brave/default.nix 'fileStem = "brave-origin"'
ok "the default browser is named by nixpkgs' ids and by its program"

# --- Default setters: missing picks route to nixarchy-default-install (#1623) -
stub nixarchy-default-install 'echo "$*" >>"$HOME/default-install"'
rm -f "$HOME/xdg-set" "$HOME/default-install"
PATH=$stubbed omarchy-default-browser --install firefox || bad "omarchy-default-browser --install firefox exited non-zero"
PATH=$stubbed omarchy-default-editor --install vim || bad "omarchy-default-editor --install vim exited non-zero"
[ ! -e "$HOME/xdg-set" ] || bad "xdg-settings called when browser missing"
[ "$(cat "$HOME/default-install" 2>/dev/null)" = "$(printf '%s\n%s' 'browser firefox firefox' 'editor vim vim')" ] ||
  bad "default-install calls: $(cat "$HOME/default-install" 2>/dev/null || echo none)"

mkdir -p "$XDG_STATE_HOME/nixarchy"
printf 'firefox\nfirefox\n' >"$XDG_STATE_HOME/nixarchy/pending-default-browser"
printf 'vim\nvim\n' >"$XDG_STATE_HOME/nixarchy/pending-default-editor"
PATH=$stubbed omarchy-default-browser zen || bad "omarchy-default-browser zen exited non-zero"
PATH=$stubbed omarchy-default-editor helix || bad "omarchy-default-editor helix exited non-zero"
[ ! -e "$XDG_STATE_HOME/nixarchy/pending-default-browser" ] || bad "installed browser pick left pending-default-browser"
[ ! -e "$XDG_STATE_HOME/nixarchy/pending-default-editor" ] || bad "installed editor pick left pending-default-editor"

printf 'firefox\nfirefox\n' >"$XDG_STATE_HOME/nixarchy/pending-default-browser"
stub xdg-settings 'exit 1'
if PATH=$stubbed omarchy-default-browser zen 2>/dev/null; then
  bad "omarchy-default-browser zen succeeded when xdg-settings failed"
fi
[ -f "$XDG_STATE_HOME/nixarchy/pending-default-browser" ] || bad "failed xdg-settings removed pending-default-browser"
ok "missing defaults route to nixarchy-default-install, and only a successful set clears pending"

# --- Hibernate: only yes or challenge from logind shows the row -----------
# upstream may add conditions after the availability probe (#1398)
case "$(field "$menu" system.hibernate when)" in
omarchy-hibernation-available | "omarchy-hibernation-available && "*) ;;
*) bad "system.hibernate no longer asks omarchy-hibernation-available" ;;
esac
avail=$(cat "$bin/omarchy-hibernation-available")
if grep -q mkinitcpio <<<"$avail"; then bad "omarchy-hibernation-available still names mkinitcpio"; fi
term=$(grep -o '\[\[ \$(busctl [^]]*\]\]' <<<"$avail" || true)
[ -n "$term" ] || bad "omarchy-hibernation-available has no busctl CanHibernate term"
for answer in yes challenge no na; do
  printf 's "%s"\n' "$answer" >"$HOME/busctl-answer"
  stub busctl 'cat "$HOME/busctl-answer"'
  want=1
  case $answer in yes | challenge) want=0 ;; esac
  [ "$(status "$stubbed" "$term")" = "$want" ] || bad "busctl said $answer, row shown=$([ $want = 0 ] && echo no || echo yes)"
done
stub busctl 'exit 1'
[ "$(status "$stubbed" "$term")" = 1 ] || bad "busctl failed, row shown"
ok "Hibernate shows only for yes and challenge"

# --- Snapshot rows: present with a home snapper config, absent without ----
for id in system.recovery.snapshot system.recovery.snapshot.restore; do
  [ "$(field "$menu" "$id" label)" != __absent__ ] || bad "$id absent with a home snapper config"
  [ "$(field "$menuNoSnapper" "$id" label)" = __absent__ ] || bad "$id present with no home snapper config"
done
ok "snapshot rows follow services.snapper.configs.home"

# --- Font list: the cursor glyph font is not a font ------------------------
all=$(fc-list :spacing=100 -f '%{family[0]}\n')
grep -qx 'cursor.pcf' <<<"$all" || bad "fixture: fc-list does not see cursor.pcf, so this case proves nothing"
list=$(PATH=$plain omarchy-font-list) || bad "omarchy-font-list exited non-zero"
grep -qx 'DejaVu Sans Mono' <<<"$list" || bad "DejaVu Sans Mono missing from the font list"
if grep -qx 'cursor.pcf' <<<"$list"; then bad "cursor.pcf listed as a font"; fi
ok "the font list drops cursor.pcf and keeps DejaVu Sans Mono"

[ "$fail" = 0 ] || exit 1
echo "menu conditions answer for the NixOS machine"
