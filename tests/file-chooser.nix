{ pkgs, ... }:
pkgs.runCommand "nixarchy-file-chooser"
  {
    nativeBuildInputs = [
      pkgs.bash
      pkgs.coreutils
      pkgs.diffutils
      pkgs.gnused
    ];
  }
  ''
    cp -r ${./file-chooser} stubs
    chmod -R u+w stubs
    bash stubs/run.sh ${../modules/file-chooser.sh}
    touch $out
  ''
