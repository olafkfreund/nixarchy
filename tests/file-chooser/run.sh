#!/usr/bin/env bash
set -euo pipefail

script=$(realpath "$1")
shipped=$(realpath "$(dirname "$0")/shipped.conf")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
file=hyprland-portals.conf
state=state/file-chooser
a='standin;gtk'
b=gtk
key=org.freedesktop.impl.portal.FileChooser
sed "s/=folio;gtk$/=$a/" "$shipped" > expected-a
sed "s/=folio;gtk$/=$b/" "$shipped" > expected-b
apply() { bash "$script" "$file" "$state" "$1"; }
stamp() { stat -c '%i %Y' -- "$1"; }

# Prove both the config and the ownership record stay untouched.
no_write() {
  local path
  local -A before
  for path in "$file" "$state" target; do
    if [[ -e $path || -L $path ]]; then
      touch -h -d '2000-01-01 UTC' "$path"
      before[$path]=$(stamp "$path") || return
    fi
  done
  apply "$1"
  for path in "$file" "$state" target; do
    if [[ -v before[$path] ]]; then
      local after
      after=$(stamp "$path") || return
      [[ $after == "${before[$path]}" ]] || { echo "$2 changed $path" >&2; return 1; }
    else
      [[ ! -e $path && ! -L $path ]]
    fi
  done
}

cp "$shipped" "$file"
no_write "" unconfigured
apply "$a"
cmp "$file" expected-a
printf '%s\n' "$a" | cmp - "$state"
no_write "$a" already-A
apply "$b"
cmp "$file" expected-b
printf '%s\n' "$b" | cmp - "$state"
apply "$a"
cmp "$file" expected-a
apply ""
cmp "$file" "$shipped"
[[ ! -e $state ]]

apply "$a"
sed 's/=folio;gtk$/=mine/' "$shipped" > "$file"
no_write "$a" user-value
rm "$file"
cp "$shipped" target
ln -s target "$file"
no_write "$a" symlink
[[ -L $file && $(readlink "$file") == target ]]
cmp target "$shipped"
rm "$file"
no_write "$a" missing
touch "$file"
no_write "$a" empty
printf '%s\n' 'FileChooser=folio;gtk' "${key}Extra=folio;gtk" > "$file"
no_write "$a" absent-key

# A directory Home Manager links (or a dotfiles repo) is not ours, even when
# the file inside it is a plain file with the shipped value.
mkdir linked-target
cp "$shipped" linked-target/hyprland-portals.conf
ln -s linked-target linked
before=$(stamp linked-target/hyprland-portals.conf)
bash "$script" linked/hyprland-portals.conf state/linked "$a" ||
  { echo "linked-dir: the script failed" >&2; exit 1; }
[[ $(stamp linked-target/hyprland-portals.conf) == "$before" && ! -e state/linked ]] ||
  { echo "linked-dir changed linked-target/hyprland-portals.conf" >&2; exit 1; }
# And a read-only one, as a store path is: no write, and no failed activation.
mkdir ro
cp "$shipped" ro/hyprland-portals.conf
chmod 555 ro
bash "$script" ro/hyprland-portals.conf state/ro "$a" ||
  { chmod 755 ro; echo "read-only-dir: the script failed" >&2; exit 1; }
chmod 755 ro
cmp ro/hyprland-portals.conf "$shipped"
[[ ! -e state/ro ]]
