# What CI costs: the collector and renderer behind the README charts (#2198).
{ pkgs, ... }:
pkgs.runCommand "nixarchy-ci-stats" { nativeBuildInputs = [ pkgs.python3 ]; } ''
  python3 ${../.github/scripts/ci-stats.py} selftest
  touch "$out"
''
