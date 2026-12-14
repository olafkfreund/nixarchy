#!/usr/bin/env bash
# omarchy-default-browser's fallback for a desktop id its table does not know
# (#2263): name the browser by the program the entry runs, else print the id.
set -u
id=$1
# nixpkgs' reverse-DNS ids; kept here, not in the reader, for the install phase budget.
case $id in
com.google.Chrome.desktop) echo chrome && exit ;;
com.brave.Browser.desktop) echo brave && exit ;;
com.brave.Origin.desktop) echo brave-origin && exit ;;
com.microsoft.Edge.desktop) echo edge && exit ;;
esac
IFS=: read -ra data_dirs <<<"${XDG_DATA_HOME:-$HOME/.local/share}:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
cmd=""
for dir in "${data_dirs[@]}"; do
  file=$dir/applications/$id
  # -f: an empty id names the applications directory itself.
  [[ -f $file && -r $file ]] || continue
  while IFS= read -r line || [[ -n $line ]]; do
    line=${line%$'\r'}
    if [[ $line == Exec=* ]]; then
      cmd=${line#Exec=}
      cmd=${cmd%% *}
      cmd=${cmd##*/}
      break
    fi
  done <"$file"
  break
done
case $cmd in
firefox) echo firefox ;;
chromium | chromium-browser) echo chromium ;;
google-chrome | google-chrome-stable) echo chrome ;;
brave | brave-browser) echo brave ;;
brave-origin) echo brave-origin ;;
microsoft-edge | microsoft-edge-stable) echo edge ;;
zen | zen-beta | zen-browser) echo zen ;;
ladybird | Ladybird) echo ladybird ;;
*) printf '%s\n' "$id" ;;
esac
