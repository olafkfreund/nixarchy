# The guest half of the nixarchy-clone template (#2369). The host mirrors the
# owner's $HOME into this VM's state and exports it read-only on the
# `clone-home` virtiofs tag; here it becomes the lower of an overlay at
# /home/dev whose upper is a dedicated tmpfs, so nothing the guest writes
# reaches the mirror, let alone the owner's files.
#
# Fail closed: every way in as dev (the session, the display manager, every
# console login, host commands and agent forwarding) requires the mount and
# starts after it. Without it there is no dev session at all, rather than one
# on an empty home.
{
  config,
  lib,
  pkgs,
  utils,
  inputs,
  ...
}:
let
  am = inputs.ai-mirror.packages.${pkgs.stdenv.hostPlatform.system};
  lower = "/mnt/.clone-lower";
  tokenFile = "/run/nixarchy-clone/mcp-token";

  keyringLocked = "nixarchy-clone-keyring-locked";

  # --daemonize so the daemon outlives this oneshot; when one is already
  # running, --unlock unlocks that one.
  keyringUnlock = pkgs.writeText "nixarchy-clone-keyring.py" ''
    import os
    import runpy
    import subprocess
    import sys
    import time

    try:
        values = runpy.run_path(${builtins.toJSON "${./secrets-shell.py}"})["read_secrets"]()
    except (OSError, ValueError, StopIteration, SystemExit):
        values = {}
    password = values.get(b"KEYRING_PASSWORD")
    if not password:
        print("no KEYRING_PASSWORD in this VM's secrets; the copied login keyring stays locked")
        sys.exit(0)
    result = subprocess.run(
        ["${pkgs.gnome-keyring}/bin/gnome-keyring-daemon", "--daemonize", "--unlock"],
        input=password.rstrip(b"\n"), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    # The exit status does not say whether the password was right; Locked does.
    query = ["${pkgs.systemd}/bin/busctl", "--user", "get-property", "org.freedesktop.secrets",
             "/org/freedesktop/secrets/collection/login", "org.freedesktop.Secret.Collection", "Locked"]
    for _ in range(20):
        locked = subprocess.run(query, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL).stdout
        if locked == b"b false\n":
            print("login keyring unlocked")
            sys.exit(0)
        time.sleep(0.25)
    if locked != b"b true\n":
        print(f"could not check the login keyring (gnome-keyring-daemon exit {result.returncode})")
        sys.exit(0)
    print("login keyring still locked: the KEYRING_PASSWORD given to this VM did not open it"
          f" (gnome-keyring-daemon exit {result.returncode})")
    # Read by nixarchy-clone-keyring-notice, once there is a session to show it in.
    open(os.environ["XDG_RUNTIME_DIR"] + "/${keyringLocked}", "w").close()
  '';

  # The vsock listener's per-connection command: read one line, unbuffered so
  # nothing after it is consumed, compare it with this launch's token in
  # constant time, then exec ai-mirror on the same descriptors. A function of
  # its two paths, so tests/microvm-clone-home.nix runs this source on fixtures.
  tokenGate =
    { token, aiMirror }:
    pkgs.writeScript "ai-mirror-token-gate" ''
      #!${pkgs.python3}/bin/python3 -I
      import hmac
      import os
      import signal
      import sys

      TOKEN = ${builtins.toJSON token}
      AI_MIRROR = ${builtins.toJSON aiMirror}

      signal.alarm(5)
      line = b""
      while True:
          byte = os.read(0, 1)
          if not byte:
              sys.exit(1)
          if byte == b"\n":
              break
          line += byte
          if len(line) > 128:
              sys.exit(1)
      try:
          with open(TOKEN, "rb") as handle:
              expected = handle.read().strip()
      except OSError:
          sys.exit(1)
      if not expected or not hmac.compare_digest(line.strip(), expected):
          sys.exit(1)
      signal.alarm(0)
      os.execv(AI_MIRROR, [AI_MIRROR, "mcp"])
    '';
  launch = "/run/nixarchy-private/launch";
  devUid = toString config.users.users.dev.uid;
  cloneServices = [
    "nixarchy-clone-home.service"
    "nixarchy-clone-owner.service"
    "nixarchy-clone-token.service"
  ];
  gated = [
    "user@${devUid}.service"
    "display-manager.service"
    "greetd.service"
    "nixarchy-commands.service"
    "nixarchy-agent-forwarding.service"
  ];
  gate = {
    requiredBy = gated;
    before = gated;
  };
  consoleGate = {
    requires = cloneServices;
    after = cloneServices;
  };
  volumeUnits = lib.concatMap (
    volume:
    lib.optional (volume.mountPoint != null) "${utils.escapeSystemdPath volume.mountPoint}.mount"
  ) config.microvm.volumes;
in
{
  options.nixarchy.clone.tokenGate = lib.mkOption {
    type = lib.types.raw;
    default = tokenGate;
    readOnly = true;
    internal = true;
    description = "The function that builds the listener's token check (for tests).";
  };

  config = {
    # No `nofail`: a clone without its home must not boot into a dev session.
    microvm.shares = [
      {
        tag = "clone-home";
        proto = "virtiofs";
        # Relative, so each VM resolves it in its own directory; the CLI runs
        # virtiofsd --readonly on the mirror (pkgs/microvm.nix).
        socket = "clone-home.sock";
        source = "clone-home";
        mountPoint = lower;
        readOnly = true;
      }
    ];
    fileSystems.${lower}.options = [ "ro" ];

    systemd = {
      services = {
        nixarchy-clone-home = gate // {
          description = "Mount the owner's copied home at /home/dev";
          # Before anything that could mount over /home (the order of work-mounts.nix).
          after = [ "local-fs-pre.target" ] ++ volumeUnits;
          before = gate.before ++ [ "umount.target" ];
          conflicts = [ "umount.target" ];
          unitConfig = {
            DefaultDependencies = false;
            RequiresMountsFor = [ lower ];
          };
          path = [ pkgs.util-linux ];
          serviceConfig = {
            Type = "oneshot";
            # A second start would stack a fresh overlay over the first.
            RemainAfterExit = true;
          };
          script = ''
            source=$(findmnt -n -o FSTYPE,SOURCE --mountpoint ${lower}) || source=""
            if [ "$source" != "virtiofs clone-home" ]; then
              echo "${lower} is not the clone-home share (found: ''${source:-nothing})" >&2
              exit 1
            fi
            if [ -z "$(ls -A ${lower})" ]; then
              echo "the copied home is empty" >&2
              exit 1
            fi
            # Its own tmpfs, so the upper does not share /run's allowance.
            mkdir -p /run/clone-home
            mountpoint -q /run/clone-home || mount -t tmpfs -o size=50%,mode=0755 clone-home /run/clone-home
            install -d -o dev -g users -m 0700 /run/clone-home/upper
            install -d -m 0700 /run/clone-home/work
            mkdir -p /home/dev
            mount -t overlay clone-home \
              -o lowerdir=${lower},upperdir=/run/clone-home/upper,workdir=/run/clone-home/work /home/dev
          '';
        };

        nixarchy-clone-owner = gate // {
          description = "Link the owner's home path and profile into the clone";
          requires = [
            "nixarchy-launch-data.service"
            "nixarchy-clone-home.service"
          ];
          after = [
            "nixarchy-launch-data.service"
            "nixarchy-clone-home.service"
          ];
          path = [ pkgs.jq ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = ''
            record=${launch}/clone.json
            [ -f "$record" ] || { echo "no clone launch record" >&2; exit 1; }
            owner=$(jq -r '.owner_home // empty' "$record")
            if [ -n "$owner" ]; then
              [[ $owner =~ ^/home/[a-z_][a-z0-9_-]{0,31}$ ]] || { echo "invalid owner_home" >&2; exit 1; }
              if [ "$owner" != /home/dev ]; then ln -sfnT /home/dev "$owner"; fi
            fi
            profile=$(jq -r '.user_profile // empty' "$record")
            if [ -n "$profile" ]; then
              [[ $profile =~ ^/nix/store/[a-z0-9]{32}-[^/]+$ && -e $profile ]] || { echo "invalid user_profile" >&2; exit 1; }
              install -d -m 0755 /run/nixarchy-clone
              ln -sfnT "$profile" /run/nixarchy-clone/profile
            fi
          '';
        };

        nixarchy-clone-token = gate // {
          description = "Install this launch's ai-mirror token for dev";
          requires = [ "nixarchy-launch-data.service" ];
          after = [ "nixarchy-launch-data.service" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            # A launch without a token fails here, and with it every dev entry point.
            LoadCredential = "mcp-token:${launch}/mcp-token";
          };
          script = ''
            install -d -m 0755 /run/nixarchy-clone
            install -o dev -g users -m 0400 "$CREDENTIALS_DIRECTORY/mcp-token" ${tokenFile}
          '';
        };

        # Nested shares mount on top of the home overlay, not under it.
        nixarchy-work-mounts = {
          after = [ "nixarchy-clone-home.service" ];
          requires = [ "nixarchy-clone-home.service" ];
        };

        # Every console login, not only tty1.
        "getty@" = consoleGate;
        "autovt@" = consoleGate;
        "serial-getty@" = consoleGate;
      };
      user.services = {
        # ai-mirror `launch` and Do-not-disturb's omarchy-shell come from the owner's profile.
        ai-mirror-vsock.path = [ "/run/nixarchy-clone/profile" ];
        ai-mirror-autoconfirm.path = [ "/run/nixarchy-clone/profile" ];
        # The copied login keyring, unlocked with the password `vm secret import`
        # put in this VM's secrets as KEYRING_PASSWORD. On stdin only: never argv,
        # never the journal.
        nixarchy-clone-keyring = {
          description = "Unlock the copied login keyring";
          wantedBy = [ "graphical-session-pre.target" ];
          before = [ "graphical-session-pre.target" ];
          unitConfig.ConditionUser = "dev";
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${pkgs.python3}/bin/python3 -I ${keyringUnlock}";
          };
        };
        # Retries until the shell's notification service is up.
        nixarchy-clone-keyring-notice = {
          description = "Say that the copied login keyring stayed locked";
          wantedBy = [ "graphical-session.target" ];
          after = [ "graphical-session.target" ];
          unitConfig = {
            ConditionUser = "dev";
            ConditionPathExists = "%t/${keyringLocked}";
            StartLimitIntervalSec = 0;
          };
          serviceConfig = {
            Type = "oneshot";
            Restart = "on-failure";
            RestartSec = 5;
            ExecStart = "${pkgs.libnotify}/bin/notify-send --urgency=critical 'Login keyring is locked' 'The keyring password this clone was given is wrong. Saved logins will not work until it is unlocked.'";
          };
        };
      };
    };

    nixarchy.workMounts.cloneHome = true;

    environment = {
      # The owner's own programs first, when the host found a profile.
      extraInit = ''
        if [ "$(${pkgs.coreutils}/bin/id -u)" = "${devUid}" ] && [ -e /run/nixarchy-clone/profile ]; then
          export PATH="/run/nixarchy-clone/profile/bin:$PATH"
          export XDG_DATA_DIRS="/run/nixarchy-clone/profile/share''${XDG_DATA_DIRS:+:$XDG_DATA_DIRS}"
        fi
      '';
      # secret-tool, for the live check and for the owner.
      systemPackages = [ pkgs.libsecret ];
      etc."nixarchy-clone/hyprland.lua".text = ''
        dofile("${config.programs.nixarchy.package}/share/omarchy/config/hypr/hyprland.lua")
        hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })
      '';
    };

    # Omarchy's config, then a catch-all monitor: the owner's monitors.lua names
    # their real outputs, and the guest has only Virtual-1.
    programs.nixarchy.sessionHyprlandConfig = "/etc/nixarchy-clone/hyprland.lua";

    nixarchy.aiMirrorGuest.listener = "${tokenGate {
      token = tokenFile;
      aiMirror = "${am.ai-mirror}/bin/ai-mirror";
    }}";
  };
}
