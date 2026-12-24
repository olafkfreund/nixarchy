{ pkgs }:
let
  src = pkgs.lib.fileset.toSource {
    root = ./.;
    fileset = pkgs.lib.fileset.unions [
      ./boot-diagnostics.py
      ./vm-cleanup.py
    ];
  };
in
pkgs.runCommand "nixarchy-boot-diagnostics" { nativeBuildInputs = [ pkgs.python3Minimal ]; } ''
  python3 ${src}/boot-diagnostics.py
  touch "$out"
''
