# The contributor skill points only at things that exist (#2194).
# Why: tests/contribute-skill.py
{ inputs, pkgs, ... }:
pkgs.runCommand "nixarchy-contribute-skill" { nativeBuildInputs = [ pkgs.python3 ]; } ''
  python3 ${./contribute-skill.py} ${inputs.self}
  touch "$out"
''
