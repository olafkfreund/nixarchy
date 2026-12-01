{
  pkgs,
  reference,
}:
# #2024 step 4: a permanent machine's shares, read at evaluation. Boots
# nothing -- checks.microvm-boot mounts one in a VM.
let
  inherit (pkgs) lib;
  home = reference.config.users.users.${reference.config.programs.nixarchy.user}.home;
  host =
    shares:
    reference.extendModules {
      modules = [
        {
          programs.nixarchy.services.microvm = {
            enable = true;
            machines.sandbox = {
              template = "shell";
              inherit shares;
            };
          };
        }
      ];
    };
  failed =
    shares:
    map (a: a.message) (
      lib.filter (a: !a.assertion && lib.hasInfix "machines.sandbox" a.message) (host shares).config.assertions
    );
  refused = source: reason: {
    inherit source;
    shares = [
      {
        inherit source;
        mountPoint = "/home/dev/x";
      }
    ];
    inherit reason;
  };
  cases = [
    (refused "${home}/.ssh" "overlaps protected path ${home}/.ssh")
    (refused "/home" "overlaps protected path")
    (refused "/var/lib/microvms/x" "overlaps protected path /var/lib/microvms")
    (refused home "is a home directory")
    {
      source = "tag work0";
      shares = [
        {
          source = "${home}/src";
          mountPoint = "/home/dev/src";
          tag = "work0";
        }
      ];
      reason = "is reserved";
    }
  ];
  wrong = lib.concatMap (
    c:
    let
      msgs = failed c.shares;
    in
    lib.optional (!lib.any (lib.hasInfix c.reason) msgs) "${c.source}: expected '${c.reason}', got ${builtins.toJSON msgs}"
  ) cases;

  good = host [
    {
      source = "${home}/src";
      mountPoint = "/home/dev/src";
    }
  ];
  guest = good.config.microvm.vms.sandbox.config.config;
  share = lib.findFirst (s: s.tag == "src") null guest.microvm.shares;
  daemon = good.config.systemd.services."microvm-virtiofsd@sandbox".serviceConfig.ExecStartPre or [ ];
in
assert lib.assertMsg (wrong == [ ]) "refused shares were not refused:\n${lib.concatStringsSep "\n" wrong}";
assert lib.assertMsg (
  failed [
    {
      source = "${home}/src";
      mountPoint = "/home/dev/src";
    }
  ] == [ ]
) "a share of ${home}/src failed its assertions";
assert lib.assertMsg (share != null) "the src share is missing from the guest's microvm.shares";
assert lib.assertMsg (
  share.readOnly && share.proto == "virtiofs" && share.mountPoint == "/mnt/.share/src"
) "the src share is not read-only virtiofs at /mnt/.share/src: ${builtins.toJSON share}";
assert lib.assertMsg (lib.any (s: s.tag == "ro-store") guest.microvm.shares) "guest.nix's shares were replaced";
assert lib.assertMsg (
  guest.environment.etc."nixarchy/work".text == "/mnt/.share/src /home/dev/src ro\n"
) "wrong guest manifest: ${builtins.toJSON guest.environment.etc."nixarchy/work".text}";
assert lib.assertMsg (daemon != [ ]) "microvm-virtiofsd@sandbox has no ExecStartPre share check";
pkgs.runCommand "nixarchy-microvm-shares-eval" { } "touch $out"
