{ inputs, pkgs }:
# The pinned nixarchy-omatheme's own runtime-target check, so a pin bump runs it here:
# it is what sees a renderer write a terminal's colors wrong (foot's cursor, #2071).
inputs.nixarchy-omatheme.checks.${pkgs.stdenv.hostPlatform.system}.runtime
