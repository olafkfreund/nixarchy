# The one guest-side mount implementation for shared host folders (#2024):
# disposable slots (work-slots.nix) and permanent machines both use it.
{
  config,
  lib,
  pkgs,
  utils,
  ...
}:
{
  options.nixarchy.workMounts.manifest = lib.mkOption {
    type = lib.types.str;
    description = ''
      File of `<lower> <guest-path> <ro|rw>` lines the guest mounts at boot.
      A relative `<lower>` is a disposable slot under /mnt/.work.
    '';
  };

  options.nixarchy.workMounts.cloneHome = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = ''
      Whether /home/dev is a nixarchy-clone home (#2369). Then a share may not
      hide it: /home, /home/dev, an ancestor of either, and /mnt/.clone-lower
      or anything at or above it are refused. Below /home/dev is allowed. The
      host CLI refuses the owner's alias (/home/<owner>); launch data is not
      mounted yet when this runs.
    '';
  };

  config.systemd.services.nixarchy-work-mounts = {
    description = "Mount the host folders shared with this guest";
    wantedBy = [ "local-fs.target" ];
    # A volume mounted after us could hide a share under it (e.g. /home).
    # local-fs-pre: with no default dependencies, wait for root to be writable.
    after = [
      "local-fs-pre.target"
    ]
    ++ lib.concatMap (
      volume:
      lib.optional (volume.mountPoint != null) "${utils.escapeSystemdPath volume.mountPoint}.mount"
    ) config.microvm.volumes;
    before = [
      "local-fs.target"
      "umount.target"
    ];
    conflicts = [ "umount.target" ];
    unitConfig.DefaultDependencies = false;
    path = [ pkgs.util-linux ];
    serviceConfig = {
      Type = "oneshot";
      # A second start would stack a fresh overlay over the first.
      RemainAfterExit = true;
    };
    script = ''
      manifest=${lib.escapeShellArg config.nixarchy.workMounts.manifest}
      [ -r "$manifest" ] || exit 0

      # `set -e` is off inside a function called under `||`, hence the chains.
      mount_one() {
        local id=$1 lower=$2 target=$3 mode=$4 real state
        case $lower in
          /*) ;;
          work[0-3]) lower=/mnt/.work/''${lower#work} ;;
          *) echo "bad work slot: $lower" >&2; return 1 ;;
        esac
        mountpoint -q "$lower" || { echo "$lower is not mounted" >&2; return 1; }

        local LC_ALL=C
        [[ $target =~ ^/[A-Za-z0-9._/-]*$ && ! $target =~ (^|/)\.\.(/|$) ]] ||
          { echo "bad guest path: $target" >&2; return 1; }
        # Judged after resolving `//`, `/./` and guest symlinks (/var/run).
        real=$(realpath -m -- "$target") || return 1
        case $real/ in
          // | /nix/* | /mnt/host/* | /mnt/.work/* | /mnt/.share/* | /proc/* | /sys/* | /dev/* | /run/* | /etc/*)
            echo "refused guest path: $target" >&2
            return 1
            ;;
        esac
        ${lib.optionalString config.nixarchy.workMounts.cloneHome ''
          case $real/ in
            /home/ | /home/dev/ | /mnt/.clone-lower/*)
              echo "refused guest path: $target" >&2
              return 1
              ;;
          esac
        ''}
        # Nor a parent of one: /mnt would hide /mnt/host.
        for protected in /nix /mnt/host /mnt/.work /mnt/.share /proc /sys /dev /run /etc${lib.optionalString config.nixarchy.workMounts.cloneHome " /home/dev /mnt/.clone-lower"}; do
          case $protected/ in
            "$real"/*)
              echo "refused guest path: $target" >&2
              return 1
              ;;
          esac
        done

        mkdir -p -- "$real" || return 1
        case $mode in
          ro)
            state=/run/nixarchy-work/$id
            mkdir -p "$state/upper" "$state/work" &&
              # The merged root takes the upper's owner and mode.
              chown --reference="$lower" "$state/upper" &&
              chmod --reference="$lower" "$state/upper" &&
              mount -t overlay overlay \
                -o "lowerdir=$lower,upperdir=$state/upper,workdir=$state/work" "$real"
            ;;
          rw) mount --bind "$lower" "$real" ;;
          *)
            echo "bad mode: $mode" >&2
            return 1
            ;;
        esac
      }

      id=0
      while read -r lower target mode || [ -n "$lower" ]; do
        id=$((id + 1))
        mount_one "$id" "$lower" "$target" "$mode" ||
          echo "share $id ($target) was not mounted" >&2
      done < "$manifest" || exit 0
    '';
  };
}
