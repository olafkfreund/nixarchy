#!/usr/bin/env bash
# Real shells, real startup text, invented parents. See stale-shell-tree.nix.
set -euo pipefail
: "${TEST_BASH:?}" "${TREE:?}" "${PACKAGE:?}"
old=/nix/store/00000000000000000000000000000000-nixarchy-omarchy-tree
oldpkg=/nix/store/00000000000000000000000000000000-omarchy-4.6.0/share/omarchy
tool=/nix/store/00000000000000000000000000000000-tools/share
near=$tool/x-nixarchy-omarchy-tree/bin:$tool/x-omarchy-1/share/omarchy/bin
ln -s "$PACKAGE" checkout
mine=$PWD/checkout
tools=$PATH
mkdir -p home

# run <shell> <file> <OMARCHY_PATH, or -> <PATH>: the shell's final pair.
run() {
  local shell=$1 file=$2 var=() out
  [[ $3 == - ]] || var=("OMARCHY_PATH=$3")
  # The guard a real child inherits: without it NixOS's own setup would run
  # and hide the bug.
  local -a cmd=(env -i "HOME=$PWD/home" TERM=dumb __NIXOS_SET_ENVIRONMENT_DONE=1
    "${var[@]}" "PATH=$4")
  # The $ expansions below belong to the child.
  # shellcheck disable=SC2016
  local show='printf "RESULT [%s] %s\n" "${OMARCHY_PATH-unset}" "$PATH"'
  case $shell in
    bash) cmd+=("$TEST_BASH" --norc --noprofile -i -c ". ./$file; $show") ;;
    bash-u) cmd+=("$TEST_BASH" --norc --noprofile -c "set -u; . ./$file; $show") ;;
    zsh) cmd+=("$(type -P zsh)" -f -i -c ". ./$file; $show") ;;
    fish) cmd+=("$(type -P fish)" --no-config -i -c "source ./$file
      set -q OMARCHY_PATH; or set OMARCHY_PATH unset
      printf 'RESULT [%s] %s\n' \"\$OMARCHY_PATH\" (string join : \$PATH)") ;;
  esac
  out=$("${cmd[@]}" 2>log </dev/null) || true
  sed -n 's/^RESULT //p' <<<"$out"
}

fail=0
is() { # <what> <got> <want>
  if [[ -n $2 && $2 == "$3" ]]; then
    echo "PASS: $1"
  else
    printf 'FAIL: %s\n  got:  %s\n  want: %s\n' "$1" "$2" "$3"
    cat log
    fail=1
  fi
}

for shell in bash bash-u zsh fish; do
  f=${shell%-u}.hook
  is "$shell: all stale" \
    "$(run "$shell" "$f" "$old" "/u b/bin:$old/agent-dispatch:$old/bin:$tools")" \
    "[$TREE] /u b/bin:$TREE/agent-dispatch:$TREE/bin:$tools"
  is "$shell: only PATH stale" \
    "$(run "$shell" "$f" "$TREE" "/u/bin:$old/agent-dispatch:$old/bin:$tools")" \
    "[$TREE] /u/bin:$TREE/agent-dispatch:$TREE/bin:$tools"
  is "$shell: a stale package tree" \
    "$(run "$shell" "$f" "$oldpkg" "$oldpkg/bin:$tools")" "[$TREE] $TREE/bin:$tools"
  # Only the store object's own name counts, not a lookalike inside another.
  is "$shell: a nested lookalike" \
    "$(run "$shell" "$f" "$old" "$near:$tools")" "[$TREE] $near:$tools"
  is "$shell: already current" \
    "$(run "$shell" "$f" "$TREE" "$TREE/bin:$tools")" "[$TREE] $TREE/bin:$tools"
  is "$shell: a checkout" \
    "$(run "$shell" "$f" "$mine" "$mine/bin:$old/bin:$tools")" "[$mine] $mine/bin:$old/bin:$tools"
  is "$shell: unset" "$(run "$shell" "$f" - "$old/bin:$tools")" "[unset] $old/bin:$tools"
done

# The whole startup text, Omarchy's rc included.
for shell in bash zsh fish; do
  got=$(run "$shell" "$shell.full" "$old" "/u/bin:$old/agent-dispatch:$old/bin:$tools")
  if [[ $got == "[$TREE] "* && $got == *"$TREE/bin:"* && $got != *"$old"* ]]; then
    echo "PASS: $shell: full startup, all stale"
  else
    printf 'FAIL: %s: full startup, all stale\n  got: %s\n' "$shell" "$got"
    fail=1
  fi
  for var in "$mine" -; do
    is "$shell: full startup, OMARCHY_PATH ${var/#-/unset}, same as without the lines" \
      "$(run "$shell" "$shell.full" "$var" "$old/bin:$tools")" \
      "$(run "$shell" "$shell.without" "$var" "$old/bin:$tools")"
  done
done
exit "$fail"
