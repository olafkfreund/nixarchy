# Declarative sandboxes: permanent MicroVMs that come up at boot.
#
# The other half of #221's "two halves, both wanted". The user-scoped half
# (create/destroy freely, no root, `~/.local/state/nixarchy/microvm/<name>/`)
# is `nixarchy-vm`, #224's CLI over the templates data/microvm-templates.nix
# already builds. This is the half for a machine you keep: declare it here,
# rebuild, and it autostarts under systemd with a state directory root owns.
#
# ## Why this earns a module (data/services.nix's own bar)
#
# Turning a machine on is not one upstream line. It needs the template
# resolved to a module (a typo has to fail at evaluation, not at boot), the
# `kvm` group granted to whoever should be allowed to touch it, and the port
# a declarative machine forwards compiled into that machine's own closure
# rather than passed at launch -- #221's argument for why SSH exists only
# here.
#
# ## The inertness gate, measured rather than assumed
#
# `inputs.microvm.nixosModules.host` sets `microvm.host.enable = true` the
# moment it is imported. This module imports it unconditionally below --
# the same way `modules/services/default.nix` carries `inputs.sops-nix
# .nixosModules.sops` into every nixarchy machine, always present and inert
# until used -- so every effect of that default (the `microvm` system user,
# `/var/lib/microvms` tmpfiles rule, memlock login limits, the `tap`/
# `vhost_net` kernel modules, the setuid `qemu-bridge-helper`,
# `hardware.ksm.enable`, and the `microvm` CLI that drags Nix into the host
# closure) lives inside upstream's own
# `config = lib.mkIf config.microvm.host.enable { ... }`
# (nixos-modules/host/default.nix in the pinned commit) -- so one line, set
# OUTSIDE this module's own `mkIf`, is the entire gate. `microvm.vms != { }`,
# whoever declared them (#1083): no machine, nothing running.
inputs:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.nixarchy;
  svc = cfg.services.microvm;

  # #2024 decision 9: the owner's home, or every normal user's when there is no owner.
  homes =
    if svc.user != null then
      [ config.users.users.${svc.user}.home ]
    else
      map (u: u.home) (lib.filter (u: u.isNormalUser) (lib.attrValues config.users.users));
  refusedShare = import ../../lib/microvm-refused-shares.nix {
    inherit homes;
    stateRoots = [ config.microvm.stateDir ];
  };
  refusedData = import ../../data/microvm-refused-shares.nix;
  # Tags the guest already uses: guest.nix's two shares and the disposable slots.
  reservedTags = [
    "ro-store"
    "hostdir"
    "work0"
    "work1"
    "work2"
    "work3"
  ];

  # The same rule as refusedShare, on the real path at daemon start: the
  # evaluation-time assertion only sees the path as written.
  checkShares =
    name: m:
    pkgs.writeShellScript "nixarchy-microvm-check-shares-${name}" ''
      set -eu
      PATH=${lib.makeBinPath [ pkgs.coreutils ]}
      protected=(${
        lib.escapeShellArgs (
          refusedData.absolute
          ++ [ config.microvm.stateDir ]
          ++ lib.concatMap (
            home: map (e: "${lib.removeSuffix "/" home}/${e}") (lib.filter (e: e != "") refusedData.home)
          ) homes
        )
      })
      homes=(${lib.escapeShellArgs homes})
      for source in ${lib.escapeShellArgs (map (s: s.source) m.shares)}; do
        real=$(realpath -e -- "$source") || { echo "share source $source does not exist" >&2; exit 1; }
        [ "$real" != / ] || { echo "share source $source is /" >&2; exit 1; }
        ${lib.optionalString (builtins.elem "" refusedData.home) ''
          for home in "''${homes[@]}"; do
            [ "$real" != "$home" ] || { echo "share source is a home directory: $real" >&2; exit 1; }
          done
        ''}
        for entry in "''${protected[@]}"; do
          for p in "$entry" "$(realpath -m -- "$entry")"; do
            if [[ $real == "$p" || $real == "$p/"* || $p == "$real/"* ]]; then
              echo "share source $real overlaps protected path $p" >&2
              exit 1
            fi
          done
        done
      done
    '';

  # data/microvm-templates.nix's own bar is "exactly a NixOS module" -- so
  # resolving `template` to `.module` is the whole translation this needs.
  templates = import ../../data/microvm-templates.nix;

  wanted = cfg.enable && svc.enable;
in
{
  imports = [ inputs.microvm.nixosModules.host ];

  options.programs.nixarchy.services.microvm = {
    enable = lib.mkEnableOption ''
      declarative MicroVM sandboxes: permanent, template-built NixOS guests
      that come up at boot under systemd, with a forwarded SSH port and state
      under /var/lib/microvms.

      Off by default, and off leaves nothing behind -- no `microvm` system
      user, no tap/vhost_net kernel modules, no qemu-bridge-helper wrapper,
      no `microvm` CLI in the closure. Every one of those is upstream's own
      `microvm.host.enable`, which this module turns on for you only once you
      declare a machine below (or any `microvm.vms` of your own). Running only
      imperative `microvm -c` machines, with none declared? Set
      `microvm.host.enable = true` yourself.

      For a throwaway machine you create and destroy on a whim, `nixarchy-vm`
      needs none of this -- it never touches the host at all. This option is
      for the machine you want to keep.
    '';

    user = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = cfg.user;
      defaultText = lib.literalExpression "config.programs.nixarchy.user";
      description = ''
        Who joins the `kvm` group. Defaults to `programs.nixarchy.user`
        rather than `lib.mkDefault`, so a definition of your own outranks it.

        Null skips the group grant entirely -- there is no session to infer a
        user from.
      '';
    };

    machines = lib.mkOption {
      default = { };
      description = ''
        Permanent MicroVMs, keyed by name. Each becomes a
        `microvm@<name>.service`, wanted by `microvms.target` when
        `autostart` is true, with state under `/var/lib/microvms/<name>`.
      '';
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            template = lib.mkOption {
              type = lib.types.enum (builtins.attrNames templates);
              example = "shell";
              description = ''
                Which entry of data/microvm-templates.nix this machine boots.
                An enum drawn from that catalogue, so naming a template that
                does not exist fails the rebuild at evaluation rather than
                leaving a machine that will not start.
              '';
            };

            autostart = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = "Whether this machine is wanted by microvms.target and comes up at boot.";
            };

            sshPort = lib.mkOption {
              type = lib.types.nullOr lib.types.port;
              default = null;
              example = 2222;
              description = ''
                Host port forwarded to the guest's port 22, and the only
                door in besides the console. Null means console only --
                `microvm -s <name>` shells into it (#224's CLI), and nothing
                listens.

                Compiled into this machine's own closure, not passed at
                launch: #221's argument for why SSH belongs to the
                declarative half and not the disposable templates, which
                share one closure across every VM of a template and so
                cannot each carry a different port.

                A forwarded port is not yet a login: the guest's only user
                (`dev`, modules/microvm/guest.nix) has no password, and
                sshd's default `PermitEmptyPasswords no` refuses exactly
                that. Until this machine's `modules` add an authorized key
                (`users.users.dev.openssh.authorizedKeys.keys`), the port
                reaches a daemon that will let nobody in -- the console
                still works either way.
              '';
            };

            memory = lib.mkOption {
              type = lib.types.nullOr lib.types.ints.positive;
              default = null;
              description = "Guest RAM in MiB. Null uses the template's size, or the 1024 MiB declarative default.";
            };

            cores = lib.mkOption {
              type = lib.types.ints.positive;
              default = 1;
              description = "Guest vCPUs, `microvm.vcpu` on the guest.";
            };

            shares = lib.mkOption {
              type = lib.types.listOf (
                lib.types.submodule (
                  { config, ... }:
                  {
                    options = {
                      source = lib.mkOption {
                        type = lib.types.str;
                        description = "Host path to share.";
                      };
                      mountPoint = lib.mkOption {
                        type = lib.types.str;
                        description = "Where it appears inside the guest.";
                      };
                      tag = lib.mkOption {
                        type = lib.types.strMatching "[A-Za-z0-9_-]+";
                        default = baseNameOf config.mountPoint;
                        defaultText = lib.literalExpression "baseNameOf mountPoint";
                        description = "virtiofs tag. Defaults to the mount point's basename, which is unique unless two shares share one. Letters, digits, `-` and `_` only; `ro-store`, `hostdir` and `work0` to `work3` are taken.";
                      };
                      readOnly = lib.mkOption {
                        type = lib.types.bool;
                        default = true;
                        description = ''
                          Serve the folder read-only. The guest still sees a
                          writable folder: writes go to a tmpfs layer and are
                          lost when the machine stops. False shares it
                          read-write.
                        '';
                      };
                    };
                  }
                )
              );
              default = [ ];
              description = ''
                Extra host directories to share over virtiofs, beyond the
                read-only store and the per-VM state directory
                modules/microvm/guest.nix already mounts (#2024). Each is
                served at `/mnt/.share/<tag>` and mounted at `mountPoint` by
                the guest's `nixarchy-work-mounts` unit.

                A home directory, `~/.ssh`, `~/.gnupg`, `~/.config/op`,
                `~/.password-store`, `/run/agenix`, `/etc/ssh`, `/root` and
                the machines' state directory are refused, as is anything
                inside or containing one: at evaluation, and again on the
                real path when the daemon starts.
              '';
            };

            modules = lib.mkOption {
              type = lib.types.listOf lib.types.deferredModule;
              default = [ ];
              description = ''
                Extra NixOS modules for this machine, evaluated alongside its
                template. A machine grows in NixOS vocabulary this way,
                rather than nixarchy inventing a second one.
              '';
            };
          };
        }
      );
    };
  };

  config = lib.mkMerge [
    {
      # See the module header: everything upstream's host module adds lives
      # inside ITS OWN `mkIf config.microvm.host.enable`, so this is the
      # entire gate and it has to sit outside ours. Your own `microvm.vms`
      # count too (#1083): a Mode A user's machines keep their host whether or
      # not nixarchy's service is on.
      microvm.host.enable = lib.mkDefault (config.microvm.vms != { });
    }

    (lib.mkIf wanted {
      assertions = lib.concatLists (
        lib.mapAttrsToList (
          name: m:
          let
            tags = map (s: s.tag) m.shares;
          in
          map (s: {
            assertion = !(refusedShare s.source).refused;
            message = "programs.nixarchy.services.microvm.machines.${name}: ${(refusedShare s.source).reason}";
          }) m.shares
          ++ [
            {
              assertion = lib.allUnique tags;
              message = "programs.nixarchy.services.microvm.machines.${name}: share tags must be unique: ${toString tags}";
            }
            {
              assertion = lib.intersectLists tags reservedTags == [ ];
              message = "programs.nixarchy.services.microvm.machines.${name}: share tag ${toString (lib.intersectLists tags reservedTags)} is reserved";
            }
          ]
        ) svc.machines
      );

      systemd.services = lib.mapAttrs' (
        name: m:
        lib.nameValuePair "microvm-virtiofsd@${name}" {
          serviceConfig.ExecStartPre = [ "${checkShares name m}" ];
        }
      ) (lib.filterAttrs (_: m: m.shares != [ ]) svc.machines);

      users.users = lib.optionalAttrs (svc.user != null) {
        ${svc.user}.extraGroups = [ "kvm" ];
      };

      # Why: modules/microvm/guest.nix -- the guest's /mnt/host is <state>/share,
      # never <state> itself (#1076). kvm can write share/, but not policy/:
      # agent egress policy is supplied by the host, outside the guest share.
      #
      # Both levels, not just share/: tmpfiles runs at sysinit, before
      # upstream's install-microvm-<name>.service (which only starts at
      # microvms.target) has created <state>/<name>. Without our own entry for
      # that directory, tmpfiles has to invent the missing intermediate itself
      # while walking down to share/, creates it root:root, and then refuses
      # to go further -- "Detected unsafe path transition <state> (owned by
      # microvm) -> <state>/<name> (owned by root)" -- so share/ never exists
      # and every microvm@<name>.service start fails on its 9p fsdev. Owning
      # <state>/<name> ourselves keeps every step of the walk microvm:kvm.
      # 09: tmpfiles applies the lexically first file; upstream's 10-microvm declares these paths 0775 (#1549).
      systemd.tmpfiles.settings."09-nixarchy-microvm" = lib.concatMapAttrs (
        name: _:
        let
          vmDir = "${config.microvm.stateDir}/${name}";
        in
        {
          ${vmDir} = {
            d = {
              user = "microvm";
              group = "kvm";
              mode = "0750";
            };
          };
          "${vmDir}/share" = {
            d = {
              user = "microvm";
              group = "kvm";
              mode = "0770";
            };
          };
          "${vmDir}/policy" = {
            d = {
              user = "microvm";
              group = "kvm";
              mode = "0750";
            };
          };
        }
      ) svc.machines;

      microvm.vms = lib.mapAttrs (_: m: {
        inherit (m) autostart;
        config = {
          imports = [
            templates.${m.template}.module
            ../microvm/guest.nix
            ../microvm/work-mounts.nix
          ]
          ++ m.modules;

          # One mount unit for both kinds of VM (#2024 decision 10).
          nixarchy.workMounts.manifest = "/etc/nixarchy/work";
          environment.etc."nixarchy/work".text = lib.concatMapStrings (
            s: "/mnt/.share/${s.tag} ${s.mountPoint} ${if s.readOnly then "ro" else "rw"}\n"
          ) m.shares;
          systemd.services.nixarchy-work-mounts.unitConfig.RequiresMountsFor = map (
            s: "/mnt/.share/${s.tag}"
          ) m.shares;

          microvm = {
            # An explicit machine size wins over the template and a machine's
            # modules; otherwise the template or declarative default wins.
            mem = lib.mkMerge [
              (lib.mkDefault 1024)
              (lib.mkIf (m.memory != null) (lib.mkForce m.memory))
            ];
            vcpu = m.cores;
            # A list on both sides, so plain assignment merges rather than
            # replaces: modules/microvm/guest.nix's ro-store and hostdir
            # shares survive alongside whatever a machine adds here.
            shares = map (s: {
              inherit (s) source tag readOnly;
              proto = "virtiofs";
              mountPoint = "/mnt/.share/${s.tag}";
            }) m.shares;
            # SLiRP (modules/microvm/guest.nix's `type = "user"` interface)
            # forwards ports without any host network surgery -- upstream's
            # own option docs say so ("When using the SLiRP user networking
            # (default), this option allows to forward ports"). No tap
            # interface is needed for this alone; `boot.kernelModules`
            # gaining `tap`/`vhost_net` is upstream's host module reacting to
            # `host.enable`, not to this machine's own interface type.
            forwardPorts = lib.optional (m.sshPort != null) {
              from = "host";
              host.port = m.sshPort;
              guest.port = 22;
            };
          };

          # Only worth anything with a port to reach it on -- modules/
          # microvm/guest.nix's `dev` user has a blank password and no other
          # way in, so this is scoped to sshPort rather than always on.
          # mkDefault, so a machine's own `modules` can turn sshd on without a
          # port (#1083).
          services.openssh.enable = lib.mkDefault (m.sshPort != null);
        };
      }) svc.machines;
    })
  ];
}
