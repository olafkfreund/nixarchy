# Every always-loaded AGENTS.md fits whole in Codex and agy (#2302).
# Why: tests/register-size.py
{ pkgs, ... }:
let
  inherit (pkgs) lib;
  # Only the instruction files, so a commit that touches nothing else keeps this check's proof (#2324).
  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.fileFilter (f: f.name == "AGENTS.md" || f.name == "CLAUDE.md") ../.;
  };
in
pkgs.runCommand "nixarchy-register-size" { nativeBuildInputs = [ pkgs.python3 ]; } ''
  python3 ${./register-size.py} ${src}
  touch "$out"
''
