#!/usr/bin/env bash
# Why: docs/internals/modules/lessons.md#file-chooser-2205
set -euo pipefail

file=$1
state=$2
wanted=$3
shipped='folio;gtk'
[[ ! -L $file && -f $file && -s $file ]] || exit 0
# A linked or read-only directory is managed elsewhere (Home Manager, a dotfiles repo).
dir=$(dirname -- "$file")
[[ ! -L $dir && -w $dir ]] || exit 0
[[ -n $wanted || -f $state ]] || exit 0

key='org.freedesktop.impl.portal.FileChooser'
pattern='^org[.]freedesktop[.]impl[.]portal[.]FileChooser='
line=$(sed -n "/$pattern/p" "$file")
# Multiple definitions do not establish ownership of either one.
[[ $line == "$key="* && $line != *$'\n'* ]] || exit 0
current=${line#*=}
if [[ $current != "$shipped" ]]; then
  [[ -f $state ]] || exit 0
  recorded=$(cat -- "$state")
  [[ $current == "$recorded" ]] || exit 0
fi

target=${wanted:-$shipped}
if [[ $current == "$target" ]]; then
  if [[ -z $wanted ]]; then rm -f -- "$state"; fi
  exit 0
fi
if [[ $target == *$'\n'* || $target == *$'\r'* ]]; then
  echo "nixarchy: chooserPortal must fit on one line" >&2
  exit 1
fi

tmp=$(mktemp -- "$file.XXXXXX")
state_tmp=
trap 'rm -f -- "$tmp" "${state_tmp:-}"' EXIT
# Escape the literal backend list for sed's replacement field.
replacement=$(printf '%s' "$target" | sed 's/[\\&|]/\\&/g')
sed "s|\($pattern\).*|\\1$replacement|" "$file" > "$tmp"
chmod --reference="$file" "$tmp"
if [[ -n $wanted ]]; then
  mkdir -p -- "$(dirname -- "$state")"
  state_tmp=$(mktemp -- "$state.XXXXXX")
  printf '%s\n' "$wanted" > "$state_tmp"
fi
mv -fT -- "$tmp" "$file"
if [[ -n $wanted ]]; then
  mv -fT -- "$state_tmp" "$state"
else
  rm -f -- "$state"
fi
