# The program behind `nixarchy-apply --confirm-within` (#2513).
{
  writeShellApplication,
  coreutils,
  gawk,
  gnugrep,
  jq,
  nix,
  systemd,
}:
writeShellApplication {
  name = "nixarchy-confirm";
  runtimeInputs = [
    coreutils
    gawk
    gnugrep
    jq
    nix
    systemd
  ];
  text = builtins.readFile ./nixarchy-confirm.sh;
}
