lib: version: source:
if lib.hasPrefix "edge-" version && !builtins.pathExists "${source}/default/sddm" then
  "greetd"
else
  "sddm"
