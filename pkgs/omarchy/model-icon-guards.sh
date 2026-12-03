# shellcheck shell=bash
# shellcheck disable=SC2154 # Sourced by the two packaged launcher shapes.
# shellcheck source=/dev/null
source @lib@/nixarchy-store-owned.sh || return 1

# realpath -e also detects a linked ancestor above the final component.
physical_dir() {
  [[ $1 == /* && $1 != /nix/store && -d $1 && $(realpath -e -- "$1") == "$1" ]] && ! store_owned "$1"
}

safe_dir() {
  physical_dir "$1" && [[ -O $1 && -w $1 ]]
}

ensure_dir() (
  local dir=$1 parent
  [[ $dir == /* && $(realpath -ms -- "$dir") == "$dir" ]] || return 1
  if [[ -d $dir ]]; then physical_dir "$dir"; return; fi
  parent=$(dirname -- "$dir")
  [[ ! -L $dir ]] && ! store_owned "$dir" && ensure_dir "$parent" &&
    cd -P -- "$parent" && [[ . -ef $parent ]] && physical_dir "$parent" &&
    { mkdir -- "./${dir##*/}" || [[ -d ./${dir##*/} ]]; } && physical_dir "$dir"
)

regular() {
  [[ ! -L $1 && -f $1 && -O $1 && -w $1 && $(stat -c %h -- "$1") == 1 ]]
}

identity() { stat -c '%d:%i:%s:%y:%z' -- "$1"; }
absent() { [[ ! -e $1 && ! -L $1 ]]; }

# Keep trailing newlines significant when comparing literal symlink payloads.
links_to() {
  [[ -L $1 && $(readlink -n -- "$1" && echo .) == "$2." ]]
}

# Bash redirections cannot request O_NOFOLLOW or O_NONBLOCK. Pin the leaf
# without opening a device or FIFO, then duplicate only a verified regular fd.
# mkstemp returns the staging inode and its unique sibling name together.
pin_regular() {
  local path=$1 dest=$2 pinned pid reply ack rc=1
  coproc ICON_FD { exec @python@ -I -c '
import os, stat, sys, tempfile
path = sys.argv[1]
if path:
    fd = os.open(path, os.O_PATH | os.O_NOFOLLOW)
else:
    directory = os.open(".", os.O_PATH | os.O_DIRECTORY)
    fd, path = tempfile.mkstemp(dir=f"/proc/self/fd/{directory}", prefix=".omarchy-model-")
info = os.fstat(fd)
if stat.S_ISREG(info.st_mode) and info.st_nlink == 1 and info.st_uid == os.geteuid():
    print(f"/proc/{os.getpid()}/fd/{fd}", flush=True)
    if not sys.argv[1]:
        print("./" + os.path.basename(path), flush=True)
    sys.stdin.buffer.read(1)
' "$path"; }
  pid=$ICON_FD_PID reply=${ICON_FD[0]} ack=${ICON_FD[1]}
  if IFS= read -r pinned <&"$reply"; then
    case $dest in
      4) exec 4<"$pinned" && rc=0 ;;
      6) IFS= read -r tmp <&"$reply" && exec 6<"$pinned" && rc=0 ;;
      7) exec 7<"$pinned" && rc=0 ;;
      9) exec 9<"$pinned" && rc=0 ;;
    esac
  fi
  exec {ack}>&-
  wait "$pid" || return 1
  return "$rc"
}

new_sibling() {
  pin_regular '' 6 || return 1
  trap 'if [[ ! -L $tmp && $tmp -ef /proc/self/fd/6 ]]; then rm -f -- "$tmp"; fi' EXIT
  regular "$tmp" && [[ $tmp -ef /proc/self/fd/6 ]]
}

# Open read-only. Publish a new empty lock without clobbering, so a late regular file
# or dangling symlink can never be truncated by the lock creator.
open_lock() {
  local dir=$1 name=$2 fd=$3 parent path before
  safe_dir "$dir" && exec {parent}<"$dir" || return 1
  path="/proc/self/fd/$parent/$name"
  if absent "$path"; then
    ! store_owned "$dir/$name" || return 1
    (
      cd -P -- "/proc/self/fd/$parent" && safe_dir "$dir" && [[ . -ef $dir ]] &&
        new_sibling && safe_dir "$dir" && [[ . -ef $dir ]] &&
        [[ ! -L $tmp && $tmp -ef /proc/self/fd/6 ]] && mv -nT -- "$tmp" "./$name"
    ) || [[ -e $path ]] || return 1
  fi
  safe_dir "$dir" && [[ $dir -ef /proc/self/fd/$parent ]] && ! store_owned "$dir/$name" &&
    regular "$path" && before=$(identity "$path") || return 1
  pin_regular "$path" "$fd" || return 1
  exec {parent}<&-
  regular "$dir/$name" && [[ $dir/$name -ef /proc/self/fd/$fd ]] &&
    [[ $(identity "$dir/$name") == "$before" ]] && flock "$fd" &&
    safe_dir "$dir" && regular "$dir/$name" && [[ $dir/$name -ef /proc/self/fd/$fd ]]
}

# Caller keeps cwd anchored in the checked parent, and fd 6 on the pinned
# draw whose digest we saved for a vendor without a packaged asset.
generated() {
  local file=$1 vendor=$2 sum
  regular "$file" || return 1
  pin_regular "$file" 4 && [[ $file -ef /proc/self/fd/4 ]] && sum=$(sha256sum <&4) || return 1
  if [[ ! -f $LOGOS/$vendor.svg ]]; then
    [[ $sum == "$default_sum" ]]
  else
    grep -Fxq -- "${sum%% *}  $vendor.svg" @lib@/legacy-model-icons.sha256
  fi
}

# For RC3 a public link is ours only with this literal target and the same
# eligible fallback we inspected. Keep both directory handles through unlink.
public_icon() (
  local action=$1 dir=$2 file=$3 vendor=$4 original=$5
  exec 8<. || return 1
  cd -P -- /proc/self/fd/5 && safe_dir "$ICONS" && [[ . -ef $ICONS ]] || return 1
  [[ $(leaf_identity "$file") == "$public_before" ]] || return 1
  if [[ $action == refresh ]]; then
    absent "$file" || return 0
  else
    links_to "$file" "$dir/${file#./}" || return 0
    ! store_owned "$ICONS/${file#./}" || return 1
  fi
  safe_dir "$dir" && [[ $dir -ef /proc/self/fd/8 ]] &&
    ! store_owned "$dir/${file#./}" && generated "/proc/self/fd/8/$file" "$vendor" &&
    [[ $(identity "/proc/self/fd/8/$file") == "$original" ]] &&
    safe_dir "$dir" && [[ $dir -ef /proc/self/fd/8 ]] &&
    safe_dir "$ICONS" && [[ . -ef $ICONS ]] || return 1
  if [[ $action == refresh ]]; then
    absent "$file" && ln -sT -- "$dir/${file#./}" "$file"
  else
    [[ $(identity "$file") == "$public_before" ]] && links_to "$file" "$dir/${file#./}" && rm -- "$file"
  fi
)

leaf_identity() { if absent "$1"; then echo absent; else identity "$1"; fi; }

model_icon() (
  local action=$1 dir=$2 vendor=$3 file="./$PREFIX$3.svg" before='' tmp default_sum public_before=''
  [[ $vendor =~ ^[a-z0-9-]+$ ]] && safe_dir "$dir" && cd -P -- "$dir" &&
    [[ . -ef $dir ]] && ! store_owned "$dir/${file#./}" || return 1
  if [[ $dir != "$ICONS" ]] && safe_dir "$ICONS" && exec 5<"$ICONS" && [[ $ICONS -ef /proc/self/fd/5 ]]; then
    public_before=$(leaf_identity "/proc/self/fd/5/$file") || return 1
  fi
  if ! absent "$file"; then
    regular "$file" && before=$(identity "$file") || return 1
  fi
  if [[ $action == refresh || ! -f $LOGOS/$vendor.svg ]]; then
    safe_dir "$dir" && [[ . -ef $dir ]] && new_sibling &&
      LC_ALL=C draw_icon "$vendor" >/proc/self/fd/6 && chmod +r /proc/self/fd/6 || return 1
  fi

  if [[ ! -f $LOGOS/$vendor.svg ]]; then
    default_sum=$(sha256sum < /proc/self/fd/6) || return 1
  fi
  if [[ -n $before ]]; then
    generated "$file" "$vendor" && [[ $(identity "$file") == "$before" ]] || return 1
  fi
  if [[ $action == prune && $dir != "$ICONS" ]]; then
    public_icon prune "$dir" "$file" "$vendor" "$before" || return 1
  fi
  safe_dir "$dir" && [[ . -ef $dir ]] && ! store_owned "$dir/${file#./}" || return 1
  if [[ -n $before ]]; then
    regular "$file" && [[ $(identity "$file") == "$before" ]] || return 1
  else
    absent "$file" || return 1
  fi
  if [[ $action == prune ]]; then
    if [[ $dir != "$ICONS" ]]; then
      safe_dir "$ICONS" && [[ $ICONS -ef /proc/self/fd/5 ]] || return 1
      if links_to "/proc/self/fd/5/$file" "$dir/${file#./}"; then return 1; fi
    fi
    safe_dir "$dir" && [[ . -ef $dir && -n $before && $(identity "$file") == "$before" ]] && rm -- "$file"
    return
  fi

  regular "$tmp" && [[ $tmp -ef /proc/self/fd/6 ]] || return 1
  if [[ -n $before ]]; then
    chmod --reference="$file" /proc/self/fd/6 || return 1
    safe_dir "$dir" && regular "$tmp" && [[ $tmp -ef /proc/self/fd/6 && . -ef $dir &&
      $(identity "$file") == "$before" ]] && mv -fT -- "$tmp" "$file" || return 1
  else
    mv -nT -- "$tmp" "$file" && [[ $file -ef /proc/self/fd/6 && ! -L $file ]] || return 1
  fi
  if [[ $dir != "$ICONS" ]]; then
    [[ $file -ef /proc/self/fd/6 ]] && before=$(identity "$file") &&
      public_icon refresh "$dir" "$file" "$vendor" "$before"
  fi
)
