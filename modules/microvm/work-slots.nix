# Four virtiofs slots for `nixarchy vm create --share` (#2024). Disposable
# runners only: never import this from guest.nix, which permanent machines use.
let
  slots = map toString [
    0
    1
    2
    3
  ];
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

  systemd.services.nixarchy-work-mounts.unitConfig.RequiresMountsFor = [
    "/mnt/host"
  ]
  ++ map (n: "/mnt/.work/${n}") slots;
}
