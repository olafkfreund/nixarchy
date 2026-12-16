{ pkgs, ... }:
pkgs.runCommand "status-command"
  {
    nativeBuildInputs = with pkgs; [
      bash
      coreutils
      diffutils
      gawk
      git
      gnugrep
      jq
    ];
  }
  ''
    cp ${./status-command/gh.sh} gh
    chmod +x gh
    patchShebangs gh
    bash ${./status-command/check.sh} ${../.github/scripts/status.sh} ${./status-command} "$PWD/gh"
    touch "$out"
  ''
