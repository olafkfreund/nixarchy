# The program behind `nixarchy-apply --confirm-within` (#2513).
{
  writeShellApplication,
  coreutils,
  gawk,
  jq,
  nix,
  systemd,
}:
writeShellApplication {
  name = "nixarchy-confirm";
  runtimeInputs = [
    coreutils
    gawk
    jq
    nix
    systemd
  ];
  text = builtins.readFile ./nixarchy-confirm.sh;
}
