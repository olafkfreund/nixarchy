# A theme change on a shell that answers slowly still hands the wallpaper over
# (#2303), and reaches the Zed setter once per change (#2432). Runs the shipped
# omarchy-theme-set, whichever version is pinned.
#
# When the hand-over is given up on, theme-set falls back to `shell applyTheme`,
# colours only. That call is the failure this looks for. The stub answers after
# 4 s: over upstream's 2 s limit, under our 10 s.
set -euo pipefail

: "${OMARCHY:?the omarchy package}"
export HOME=$PWD/home XDG_RUNTIME_DIR=$PWD/run OMARCHY_PATH=$OMARCHY/share/omarchy
export LOG=$PWD/log
unset OMARCHY_THEME_HEADLESS OMARCHY_PACKAGED_THEMES_PATH OMARCHY_SHELL_IPC_TIMEOUT
mkdir -p "$HOME/.config/omarchy/themes" "$XDG_RUNTIME_DIR" stubs

cat > stubs/omarchy-shell <<EOF
#!$(command -v bash)
echo "call \$1 \${2:-}" >> "$LOG"
[[ "\$1 \${2:-}" == "background themeTransition" ]] || exit 0
sleep 4
echo "answered" >> "$LOG"
EOF
cat > stubs/omarchy-theme-set-zed <<EOF
#!$(command -v bash)
echo zed >> "$LOG"
EOF
chmod +x stubs/*
export PATH=$PWD/stubs:$OMARCHY/bin:$PATH

fail() {
  echo "FAIL: $*" >&2
  cat "$LOG" out >&2
  exit 1
}

# A theme of the person's own, for the last change.
cp -r --no-preserve=mode "$OMARCHY_PATH/themes/nord" "$HOME/.config/omarchy/themes/my-own"
# Omarchy's own nord carries no still, and a change without one has nothing to hand over.
mkdir -p "$HOME/.config/omarchy/themes/my-own/backgrounds"
cp "$HOME/.config/omarchy/themes/my-own/preview.png" "$HOME/.config/omarchy/themes/my-own/backgrounds/1-own.png"

change() {
  local name=$1 slug=$2 handover=$3 i
  : > "$LOG"
  omarchy-theme-set "$name" > out 2>&1 || fail "changing to '$name' failed"
  [[ $(cat "$HOME/.local/state/omarchy/current/theme.name") == "$slug" ]] || fail "'$name' was not staged"
  # The setters finish after the command returns.
  for ((i = 0; i < 100; i++)); do
    grep -qx zed "$LOG" && break
    sleep 0.1
  done
  [[ $(grep -cx zed "$LOG") == 1 ]] || fail "'$name' did not reach the Zed setter exactly once"
  if [[ $handover == yes ]]; then
    grep -qx 'call background themeTransition' "$LOG" || fail "'$name' never offered the wallpaper"
    grep -qx answered "$LOG" || fail "'$name' gave up on the wallpaper before the shell answered"
    ! grep -qx 'call shell applyTheme' "$LOG" || fail "'$name' fell back to colours only"
  fi
  echo "ok  $name"
}

# The first change has no wallpaper to come from, so nothing is asked of its hand-over.
change "Tokyo Night" tokyo-night no
change "Catppuccin" catppuccin yes
change "my-own" my-own yes
