# One machine, from the published VM image.
#
# The same shape as any machine the installer writes, with one difference: the
# image was installed with no account. First boot asks who you are, writes
# ./account.nix and rebuilds this machine for you. From then on it is an
# ordinary machine, and this directory is yours to edit.
#
# The directory name is the hostname: ../../flake.nix reads ./hosts to find
# machines, so renaming the directory renames the configuration.
{ inputs, ... }:
let
  account = import ./account.nix;
in
{
  imports = [
    (import "${inputs.self}/installer/host.nix" {
      hostname = "@hostname@";
      # null until first boot has written ./account.nix.
      username = account.username or null;
    })

    (import ../../disk-config.nix {
      mode = "@diskmode@";
      device = "@device@";
      encrypt = "@encrypt@";
    })

    ./nixarchy-hardware.nix
    ./hardware-configuration.nix
    # nixarchy-apply copies your app selection here. Without this line the
    # menu marks apps enabled and nothing is ever installed.
    ./nixarchy-apps.nix
    ./configuration.nix
  ];
}
