{ pkgs, ... }:
# The readiness helper against a fake machine and a fake clock (#2300).
pkgs.runCommand "nixarchy-readiness" { nativeBuildInputs = [ pkgs.python3 ]; } ''
  python3 -I ${./readiness.py} selftest
  touch $out
''
