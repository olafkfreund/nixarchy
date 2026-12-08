{ pkgs, ... }:
# #2184: no first login runs quattro's TPM SSH agent setup, which would point
# SSH_AUTH_SOCK at an ssh-tpm-agent nixarchy does not ship.
let
  shipped = pkgs.nixarchy-omarchy or pkgs.omarchy;
in
pkgs.runCommand "nixarchy-tpm-first-run" { } ''
  dir=${shipped}/share/omarchy/install/user/first-run
  [ -d "$dir" ] || { echo "no first-run directory at $dir"; exit 1; }
  if grep -rn 'omarchy-security-ssh-agent' "$dir"; then
    echo "a first-run step still sets up the TPM SSH agent (#2184)"
    exit 1
  fi
  touch $out
''
