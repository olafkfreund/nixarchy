{
  writeShellScriptBin,
  client,
  cli ? "/run/current-system/sw/bin/nixarchy-vm",
}:
writeShellScriptBin "nixarchy-vm-mcp-${client}" ''
  set -eu
  state="''${XDG_STATE_HOME:-$HOME/.local/state}"
  ${cli} --init-mcp-owner "$state" ${client}
  exec ${cli} mcp --owner-file "$state/nixarchy/vm-mcp/owners/${client}"
''
