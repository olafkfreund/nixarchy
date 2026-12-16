# Every always-loaded AGENTS.md fits whole in Codex and agy (#2302).
# Why: tests/register-size.py
{ inputs, pkgs, ... }:
pkgs.runCommand "nixarchy-register-size" { nativeBuildInputs = [ pkgs.python3 ]; } ''
  python3 ${./register-size.py} ${inputs.self}
  touch "$out"
''
