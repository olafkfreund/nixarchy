# A gvfsd-fuse mount can block the kernel's process freeze, and suspend then fails silently.
# Upstream's default/systemd/system-sleep/unmount-fuse, as a unit tied to sleep.target (#2459).
{ config, pkgs }:
{
  description = "Unmount gvfs while the machine sleeps";
  wantedBy = [ "sleep.target" ];
  before = [ "sleep.target" ];
  unitConfig.StopWhenUnneeded = true;
  serviceConfig = {
    Type = "oneshot";
    RemainAfterExit = true;
  };
  # Never fail here: that must not keep the machine awake.
  script = ''
    ${pkgs.util-linux}/bin/umount -a -l -t fuse.gvfsd-fuse || true
  '';
  preStop = ''
    for bus in /run/user/*/bus; do
      [ -S "$bus" ] || continue
      dir=''${bus%/bus}
      # Not --machine: it opens a login session, and starts the manager of a logged-out user (#2274).
      ${pkgs.util-linux}/bin/setpriv --reuid="''${dir##*/}" --regid="$(stat -c %g "$dir")" --clear-groups \
        env XDG_RUNTIME_DIR="$dir" ${config.systemd.package}/bin/systemctl --user --no-block \
        try-restart gvfs-daemon.service || true
    done
  '';
}
