{
  pkgs,
  omarchy,
  omarchySrc,
}:
let
  # Match the package's selection of the #1923 scanner patch variant.
  hasPluginScanner = builtins.pathExists "${omarchySrc}/shell/services/scan-plugins";
in
pkgs.runCommand "nixarchy-plugin-registry-rescan" { nativeBuildInputs = [ pkgs.nodejs ]; } (
  if hasPluginScanner then
    ''
      set -euo pipefail
      registry=${omarchy}/share/omarchy/shell/services/PluginRegistry.qml
      if [ ! -f "$registry" ]; then
        echo 'FAIL: #2155 plugin registry rescan port is missing packaged PluginRegistry.qml' >&2
        exit 1
      fi
      node ${./plugin-registry-rescan.js} "$registry" unchanged
      node ${./plugin-registry-rescan.js} "$registry" queued
      touch "$out"
    ''
  else
    ''
      echo 'SKIPPED: #2155 plugin registry rescan probe: Omarchy ${omarchy.version} has no upstream shell/services/scan-plugins, so the #1923 scanner variant does not apply' > "$out"
      cat "$out"
    ''
)
