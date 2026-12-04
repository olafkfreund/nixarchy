{
  pkgs,
  self,
  sandboxSkillDir,
}:
let
  cli = pkgs.callPackage ../pkgs/microvm.nix { inherit self sandboxSkillDir; };
  python = pkgs.python3.withPackages (ps: [ ps.pyyaml ]);
in
pkgs.runCommand "nixarchy-microvm-mcp"
  {
    nativeBuildInputs = [
      pkgs.bash
      pkgs.coreutils
      pkgs.util-linux
      python
    ];
    MICROVM_MCP_SERVER = ../pkgs/microvm_mcp.py;
    MICROVM_MCP_REAL_CLI = "${cli}/bin/nixarchy-vm";
    MICROVM_MCP_GUIDE = sandboxSkillDir;
  }
  ''
    python3 -IB ${./microvm_mcp.py}
    touch "$out"
  ''
