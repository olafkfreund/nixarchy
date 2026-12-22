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

  # data/microvm-templates.nix's own bar is "exactly a NixOS module" -- so
  # resolving `template` to `.module` is the whole translation this needs.
  templates = import ../../data/microvm-templates.nix;

  refusedShares = import ../../data/microvm-refused-shares.nix;
  normalisePath =
    path:
    let
      original = toString path;
      normalised = toString (/. + builtins.unsafeDiscardStringContext original);
    in
    builtins.appendContext normalised (builtins.getContext original);
  stateDir = normalisePath config.microvm.stateDir;
  homes = map (user: normalisePath user.home) (
    if svc.user == null then
      builtins.filter (user: user.isNormalUser) (builtins.attrValues config.users.users)
    else
      [ config.users.users.${svc.user} ]
  );
  refusedShare = import ../../lib/microvm-refused-shares.nix {
    inherit homes;
    stateRoots = [ stateDir ];
  };
  reservedTags = [
    "ro-store"
    "hostdir"
    "work0"
    "work1"
    "work2"
    "work3"
  ];
  lowerMount = share: "/mnt/.share/${share.tag}";

  checkShareSources =
    shares:
    let
      realpath = lib.getExe' pkgs.coreutils "realpath";
      protectedPaths =
        refusedShares.absolute
        ++ [ stateDir ]
        ++ lib.concatMap (
          home:
          map (suffix: "${lib.removeSuffix "/" home}/${suffix}") (
            builtins.filter (suffix: suffix != "") refusedShares.home
          )
        ) homes;
    in
    pkgs.writeShellScript "nixarchy-microvm-check-shares" ''
      set -eu

      fail() {
        printf '%s\n' "$*" >&2
        exit 1
      }

      resolve() {
        IFS= read -r -d "" "$1" < <(${realpath} -z "$2" -- "$3")
      }

      homes=(${lib.escapeShellArgs homes})
      protected=(${lib.escapeShellArgs protectedPaths})
      for path in "''${homes[@]}"; do
        resolve entry -m "$path" || fail "cannot resolve home: $path"
        homes+=("$entry")
      done
      for path in "''${protected[@]}"; do
        resolve entry -m "$path" || fail "cannot resolve protected path: $path"
        protected+=("$entry")
      done

      for path in ${lib.escapeShellArgs (map (share: share.source) shares)}; do
        resolve source -e "$path" && [ -d "$source" ] ||
          fail "share source must be an existing directory: $path"
        ${lib.optionalString (builtins.elem "" refusedShares.home) ''
          for home in "''${homes[@]}"; do
            [ "$source" != "$home" ] || fail "share source is a home directory: $source"
          done
        ''}
        for entry in "''${protected[@]}"; do
          if [[ $source == "$entry" || $source == "''${entry%/}/"* || $entry == "''${source%/}/"* ]]; then
            fail "share source $source overlaps protected path $entry"
          fi
        done
      done
    '';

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

    secretProviders = lib.mkOption {
      default = null;
      description = "Host policy for disposable VM imports. List exact references and runtime directories only.";
      type = lib.types.nullOr (
        lib.types.submodule {
          options = {
            opExecutable = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "Absolute trusted executable path, for example \${pkgs._1password-cli}/bin/op.";
            };
            opFields = lib.mkOption {
              type = lib.types.attrsOf (lib.types.listOf lib.types.str);
              default = { };
              description = "Exact op:// field references grouped by 1Password account.";
            };
            agenixRoots = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
              description = "Absolute root-managed agenix runtime directories. Files must be readable by the caller.";
            };
          };
        }
      );
    };

    cloneKeyringPasswordFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "/run/agenix/login-keyring-password";
      description = ''
        Runtime path of a file holding your login keyring's password. Every
        launch of a `nixarchy-clone` VM reads it, so the clone starts with its
        copied keyring unlocked. The file must be readable by the account that
        launches the VM, and its directory managed by root, as agenix does.
        Never a store path: the store is world-readable.

        Anything running in the clone can read the password.
      '';
    };

    profiles = lib.mkOption {
      default = { };
      description = ''
        Prebuilt disposable VM runners keyed by profile name. Names must begin
        with an ASCII letter and contain only ASCII letters, digits, "-" or "_".
        Supply at least one acceleration variant. Built-in template names are reserved.
      '';
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = lib.genAttrs [ "kvm" "tcg" ] (
            variant:
            lib.mkOption {
              type = lib.types.nullOr lib.types.package;
              default = null;
              description = "Prebuilt ${variant} runner for this profile.";
            }
          );
        }
      );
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
                        description = "Use an absolute host path. Paths inside the MicroVM state directory are refused.";
                      };
                      mountPoint = lib.mkOption {
                        type = lib.types.strMatching "/[A-Za-z0-9._/-]*";
                        description = "Where it appears inside the guest.";
                      };
                      readOnly = lib.mkOption {
                        type = lib.types.bool;
                        default = true;
                        description = "Protect the host directory and keep guest writes in a temporary overlay.";
                      };
                      tag = lib.mkOption {
                        type = lib.types.str;
                        default = baseNameOf config.mountPoint;
                        defaultText = lib.literalExpression "baseNameOf mountPoint";
                        description = "virtiofs tag. Defaults to the mount point's basename, which is unique unless two shares share one.";
                      };
                    };
                  }
                )
              );
              default = [ ];
              description = ''
                Extra host directories to share, beyond the read-only store
                and the per-VM state directory modules/microvm/guest.nix
                already mounts. Appended to `microvm.shares` -- a list, so
                plain assignment, per modules/services/default.nix's rule.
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

    (lib.mkIf (cfg.enable && svc.secretProviders != null) {
      environment.etc."nixarchy/microvm-secret-providers.json" = {
        text = builtins.toJSON svc.secretProviders;
        mode = "0444";
      };
    })

    (lib.mkIf (cfg.enable && svc.cloneKeyringPasswordFile != null) {
      environment.etc."nixarchy/microvm-clone-keyring.json" = {
        text = builtins.toJSON { passwordFile = svc.cloneKeyringPasswordFile; };
        mode = "0444";
      };
    })

    (lib.mkIf (cfg.enable && svc.profiles != { }) {
      environment.etc."nixarchy/microvm-profiles.json" = {
        mode = "0444";
        text = builtins.toJSON (
          lib.mapAttrs (
            name: profile:
            let
              variants = lib.filterAttrs (_: runner: runner != null) profile;
            in
            if builtins.match "[A-Za-z][A-Za-z0-9_-]*" name == null then
              throw "MicroVM profile '${name}': invalid profile name."
            else if templates ? ${name} then
              throw "MicroVM profile '${name}': name collides with a built-in template."
            else if variants == { } then
              throw "MicroVM profile '${name}': supply at least one kvm or tcg runner."
            else
              variants
          ) svc.profiles
        );
      };
    })

    (lib.mkIf wanted {
      assertions = lib.flatten (
        lib.mapAttrsToList (
          name: machine:
          [
            {
              assertion = lib.allUnique (map (share: share.tag) machine.shares);
              message = "MicroVM ${name}: share tags must be unique.";
            }
          ]
          ++ lib.concatMap (
            share:
            let
              source =
                if lib.hasPrefix "/" share.source then share.source else "${stateDir}/${name}/${share.source}";
              verdict = refusedShare (normalisePath source);
            in
            [
              {
                assertion = !verdict.refused;
                message = "MicroVM ${name}: ${verdict.reason}";
              }
              {
                assertion =
                  builtins.match "[A-Za-z0-9_-]+" share.tag != null && !(builtins.elem share.tag reservedTags);
                message = "MicroVM ${name}: invalid or reserved share tag ${share.tag}";
              }
            ]
          ) machine.shares
        ) svc.machines
      );

      systemd.services = lib.mapAttrs' (name: machine: {
        name = "microvm-virtiofsd@${name}";
        value.serviceConfig.ExecStartPre = checkShareSources machine.shares;
      }) (lib.filterAttrs (_: machine: machine.shares != [ ]) svc.machines);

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
          ]
          ++ m.modules
          ++ lib.optional (m.shares != [ ]) (
            { utils, ... }:
            let
              mounts = map lowerMount m.shares;
              mountUnits = map (path: "${utils.escapeSystemdPath path}.mount") mounts;
            in
            {
              imports = [ ../microvm/work-mounts.nix ];
              nixarchy.workMounts.manifest = "/etc/nixarchy/work";
              environment.etc."nixarchy/work".text = lib.concatMapStrings (
                share: "${lowerMount share} ${share.mountPoint} ${if share.readOnly then "ro" else "rw"}\n"
              ) m.shares;
              fileSystems = lib.genAttrs mounts (_: {
                options = [ "nofail" ];
              });
              systemd.services.nixarchy-work-mounts = {
                wants = mountUnits;
                after = mountUnits;
              };
            }
          );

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
            shares = map (share: {
              inherit (share) source tag readOnly;
              proto = "virtiofs";
              mountPoint = lowerMount share;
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
