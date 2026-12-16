{ pkgs, ... }:
# The post-boot dock repair holds against a shell that rewrites shell.json
# from memory, refuses a restart, or never settles (#2068).
# Why: docs/internals/modules/lessons.md#dock-pins-2068
pkgs.runCommand "nixarchy-dock-pins"
  {
    nativeBuildInputs = [
      pkgs.bash
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.gnused
      pkgs.jq
    ];
  }
  ''
    cp -r ${./dock-pins} stubs
    chmod -R u+w stubs
    patchShebangs stubs
    bash stubs/run.sh ${../modules/dock-pins.sh}
    touch $out
  ''
