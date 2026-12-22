# The `nixarchy-clone` template: the nixarchy desktop running as a shadow copy
# of the owner's own home (#2369). The host mirrors $HOME, minus a denylist,
# into this VM's state on every launch; the guest mounts that mirror read-only
# under a tmpfs overlay at /home/dev (../clone-home.nix).
#
# The guest's own home-manager for dev is removed: its activation would write
# a seeded ~/.config over the owner's. The owner's own home-manager profile
# goes on dev's PATH instead.
{ lib, ... }:
{
  imports = [
    ./nixarchy-desktop.nix
    ../clone-home.nix
  ];

  home-manager.users = lib.mkForce { };
}
