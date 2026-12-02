# Four virtiofs slots for `nixarchy vm create --share` (#2024). Disposable
# runners only: never import this from guest.nix, which permanent machines use.
{ lib, utils, ... }:
let
  slots = map toString [
    0
    1
    2
    3
  ];
  lowers = map (n: "/mnt/.work/${n}") slots;
  lowerUnits = map (path: "${utils.escapeSystemdPath path}.mount") lowers;
in
{
  imports = [ ./work-mounts.nix ];

  nixarchy.workMounts.manifest = "/mnt/host/work";

  # The CLI's virtiofsd translation presents the host caller as this guest user.
  users.users.dev = {
    uid = 1000;
    group = "users";
  };
  users.groups.users.gid = 100;

  microvm.shares = map (n: {
    tag = "work${n}";
    proto = "virtiofs";
    # Relative, so each VM resolves it in its own directory.
    socket = "work${n}.sock";
    # The CLI runs virtiofsd itself and picks the directory at launch; an
    # unused slot serves this one.
    source = "work-empty";
    mountPoint = "/mnt/.work/${n}";
  }) slots;

  # One failed slot must not take down boot or the other shares; upstream's
  # entries have no `nofail`, and this list merges with its options.
  fileSystems = lib.genAttrs lowers (_: {
    options = [ "nofail" ];
  });

  systemd.services.nixarchy-work-mounts = {
    # Hard: the manifest lives here.
    unitConfig.RequiresMountsFor = [ "/mnt/host" ];
    wants = lowerUnits;
    after = lowerUnits;
  };
}
