{ pkgs, ... }:
# Every `Why: <file>.md#<fragment>` in the tree opens the section it names
# (#2065). Why: docs/internals/tests/evaluation.md#why-pointers-2065
let
  inherit (pkgs) lib;
  # The whole tree: pointers may target a dated spec, which the script reads but
  # does not scan.
  src = lib.fileset.toSource {
    root = ../.;
    fileset = ../.;
  };
in
pkgs.runCommand "nixarchy-why-pointers" { nativeBuildInputs = [ pkgs.python3 ]; } ''
  set -euo pipefail
  cd ${src}
  python3 -I ${./why-pointers.py} --self-test
  python3 -I ${./why-pointers.py}
  touch $out
''
