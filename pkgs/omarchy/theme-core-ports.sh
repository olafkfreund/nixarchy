# Sourced by the install phase for a source whose theme commands are wrappers
# around one Go program (#2432). theme-shell-ports.sh is its counterpart.
# The edits inside the program are in theme-core.nix.
ln -s $themeCore/bin/omarchy-theme-core $out/share/omarchy/bin/omarchy-theme-core
# Newer sources have two more such programs; the attributes are unset before that (#2281).
if [ -n "${agentsCore:-}" ]; then
  ln -s "$agentsCore/bin/omarchy-agents-core" "$out/share/omarchy/bin/omarchy-agents-core"
fi
if [ -n "${computerCore:-}" ]; then
  ln -s "$computerCore/bin/omarchy-computer-core" "$out/share/omarchy/bin/omarchy-computer-core"
fi

# The program reads these. 10 s: a slow machine's shell needs longer than 2 s to
# take the new wallpaper (#2303). The stock themes' stills are their own package.
substituteInPlace $out/share/omarchy/bin/omarchy-theme-set \
  --replace-fail 'exec omarchy-theme-core set "$@"' \
    'export OMARCHY_SHELL_IPC_TIMEOUT="${OMARCHY_SHELL_IPC_TIMEOUT:-10s}"
export OMARCHY_PACKAGED_THEMES_PATH="${OMARCHY_PACKAGED_THEMES_PATH:-'"$packagedThemes"'}"
exec omarchy-theme-core set "$@"'

# The program counts every policy folder that exists, and calls the writer for
# one it may not write. An empty list means its defaults, so none left must exit.
# Why: docs/internals/pkgs/patching.md#the-browser-theme-policy-and-why-402-broke-it
policy_dirs=$(sed -n '/^var browserDefaultPolicyDirs/,/^}/s/^\t"\(.*\)",$/\1/p' "$src/cmd/omarchy-theme/apps.go")
[ "$(grep -c '^/etc/.*/policies/managed$' <<< "$policy_dirs")" = 4 ] || {
  echo "omarchy-theme-core's browser policy folders changed: $policy_dirs" >&2
  exit 1
}
substituteInPlace $out/share/omarchy/bin/omarchy-theme-set-browser \
  --replace-fail 'exec omarchy-theme-core set-browser "$@"' \
    'mapfile -t POLICY_DIRS <<< "${OMARCHY_BROWSER_POLICY_DIRS:-'"$policy_dirs"'}"
'"$(cat $browserWritable)"'
OMARCHY_BROWSER_POLICY_DIRS=$(printf "%s\n" "${POLICY_DIRS[@]}")
export OMARCHY_BROWSER_POLICY_DIRS
exec omarchy-theme-core set-browser "$@"'
