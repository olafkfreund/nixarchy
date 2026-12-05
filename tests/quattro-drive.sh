#!/usr/bin/env bash
# Arguments are the packaged and upstream Omarchy bin directories.
set -euo pipefail
bin=${1:?}
raw=${2:?}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export HOME=$work/home OMARCHY_PATH=${bin%/bin} record=$work/calls
export XDG_CONFIG_HOME=$HOME/.config
mkdir -p "$work/bin" "$work/mnt/data" "$XDG_CONFIG_HOME/udiskie"
printf 'saved data\n' > "$work/mnt/data/saved"
printf 'device_config: []\n' > "$XDG_CONFIG_HOME/udiskie/config.yml"
: > "$record"

# Only these tools can resolve on the child PATH. Every device query and writer records the call and fails.
for tool in dirname readlink grep; do
  ln -s "$(command -v "$tool")" "$work/bin/$tool"
done
ln -s "$bin/omarchy" "$work/bin/omarchy"
for tool in lsblk findmnt gum udisksctl mount umount cryptsetup sudo pkexec omarchy-drive-unlock; do
  # shellcheck disable=SC2016 # Expand arguments when the stub runs.
  printf '#!%s\necho "%s $*" >> "$record"\nexit 1\n' "$BASH" "$tool" > "$work/bin/$tool"
  chmod +x "$work/bin/$tool"
done

check_calls() {
  if [[ -s $record ]]; then
    echo "$1 called $(cat "$record")" >&2
    exit 1
  fi
}

for action in mount unmount; do
  name=omarchy-drive-$action
  [[ -f $raw/$name ]] || continue
  [[ -x $bin/$name ]]
  for target in /dev/nixarchy-test nixarchy-test '' "$work/mnt/data" /mnt/data; do
    rc=0
    PATH=$work/bin "$BASH" "$bin/$name" ${target:+"$target"} </dev/null > "$work/out" 2>&1 || rc=$?
    check_calls "$name"
    [[ $rc == 1 ]]
    grep -q 'udiskie-' "$work/out"
    grep -q 'fileSystems' "$work/out"
  done
done

if [[ -f $raw/omarchy-drive-unlock ]] && grep -qF -- '--keyfile-only' "$raw/omarchy-drive-unlock"; then
  grep -qF -- "--password-prompt 'omarchy-drive-unlock {device_file}'" "$OMARCHY_PATH/default/hypr/autostart.lua"
  grep -qF -- '--keyfile-only' "$bin/omarchy-drive-unlock"
  [[ $(tail -1 "$bin/omarchy-drive-unlock") == 'exit 1' ]]
fi

if [[ -f $raw/omarchy-cmd-complete ]]; then
  [[ -x $bin/omarchy-cmd-complete ]]
  PATH=$work/bin "$BASH" "$bin/omarchy-cmd-complete" drive '' > "$work/completion"
  check_calls omarchy-cmd-complete
  for action in mount unmount; do
    grep -Fxq "$action" "$work/completion"
  done
fi
cmp "$work/mnt/data/saved" <(printf 'saved data\n')
cmp "$XDG_CONFIG_HOME/udiskie/config.yml" <(printf 'device_config: []\n')
