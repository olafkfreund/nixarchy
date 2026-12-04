# Four virtiofs slots for `nixarchy vm create --share` (#2024). Disposable
# runners only: never import this from guest.nix, which permanent machines use.
{
  config,
  lib,
  pkgs,
  utils,
  ...
}:
let
  commandRecord = "/run/nixarchy-private/launch/commands.json";
  devRuntime = "user-runtime-dir@${toString config.users.users.dev.uid}.service";
  templateEnv = pkgs.writeShellScript "microvm-command-environment" ''
    source /etc/set-environment >/dev/null || exit 1
    exec ${pkgs.coreutils}/bin/env -0
  '';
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

  # Serial-only guests need evdev before logind can open QEMU's ACPI button.
  boot.kernelModules = lib.mkIf pkgs.stdenv.hostPlatform.isx86 [ "evdev" ];

  # The CLI's virtiofsd translation presents the host caller as this guest user.
  users.users.dev = {
    uid = 1000;
    group = "users";
  };
  users.groups.users.gid = 100;

  microvm.shares =
    map (n: {
      tag = "work${n}";
      proto = "virtiofs";
      # Relative, so each VM resolves it in its own directory.
      socket = "work${n}.sock";
      # The CLI runs virtiofsd itself and picks the directory at launch; an
      # unused slot serves this one.
      source = "work-empty";
      mountPoint = "/mnt/.work/${n}";
    }) slots
    ++ [
      {
        tag = "secrets";
        proto = "virtiofs";
        socket = "secrets.sock";
        source = "secrets-snapshot";
        mountPoint = "/run/nixarchy-secrets";
        readOnly = true;
      }
    ];

  systemd.services.nixarchy-commands = {
    description = "Run authenticated host commands as dev";
    wantedBy = [ "multi-user.target" ];
    wants = [ devRuntime ];
    requires = [
      "nixarchy-launch-data.service"
      "nixarchy-agent-forwarding.service"
    ]
    ++ lib.optional config.networking.nftables.enable "nftables.service";
    after = [
      "nixarchy-launch-data.service"
      "nixarchy-agent-forwarding.service"
      "nixarchy-work-mounts.service"
      "nixarchy-hostname-from-host.service"
      "nftables.service"
      "tinyproxy.service"
      devRuntime
    ];
    unitConfig = {
      ConditionPathExists = commandRecord;
      RequiresMountsFor = [ "/run/nixarchy-secrets" ];
    };
    serviceConfig = {
      LoadCredential = "commands.json:${commandRecord}";
      # Bootstrap with a root-only credential, then drop to dev before listening.
      CapabilityBoundingSet = [
        "CAP_DAC_READ_SEARCH"
        "CAP_SETGID"
        "CAP_SETUID"
      ];
      NoNewPrivileges = true;
      Restart = "on-failure";
      LimitCORE = 0;
      ExecStart = "${pkgs.python3}/bin/python3 -IB ${../../pkgs/microvm-commands.py} ${templateEnv} ${./secrets-shell.py} ${../../pkgs/microvm-agent-forwarding.py}";
    };
  };

  environment.systemPackages = [
    (pkgs.writeShellScriptBin "nixarchy-secrets-shell" ''
      exec ${pkgs.python3}/bin/python3 -I ${./secrets-shell.py} "$@"
    '')
  ];

  # One failed slot must not take down boot or the other shares; upstream's
  # entries have no `nofail`, and this list merges with its options.
  fileSystems =
    lib.genAttrs lowers (_: {
      options = [ "nofail" ];
    })
    // {
      # microvm.shares.readOnly configures the exporter; set the guest mount too.
      "/run/nixarchy-secrets".options = [ "ro" ];
    };

  systemd.services.nixarchy-work-mounts = {
    # Hard: the manifest lives here.
    unitConfig.RequiresMountsFor = [ "/mnt/host" ];
    wants = lowerUnits;
    after = lowerUnits;
  };
}
