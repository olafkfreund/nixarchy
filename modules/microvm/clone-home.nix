# The guest half of the nixarchy-clone template (#2369, #2377). The host copies
# the owner's logins for this launch and exports them read-only on the
# `clone-home` virtiofs tag: `files/` becomes the lower layer of an overlay at
# /home/dev whose upper is a dedicated tmpfs, and `keyring.json` is stored in
# the guest's own keyring. Nothing the guest writes reaches the host.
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

  # The copied keyring entries, into Omarchy's own default keyring. Values go in
  # on stdin only: never argv, never the journal.
  keyringStore = pkgs.writeText "nixarchy-clone-keyring.py" ''
    import json
    import subprocess
    import sys

    with open("${lower}/keyring.json", "rb") as handle:
        entries = json.load(handle)
    failed = 0
    for entry in entries:
        attributes = [part for pair in entry["attributes"].items() for part in pair]
        done = subprocess.run(["${pkgs.libsecret}/bin/secret-tool", "store", "--label=" + entry["label"], *attributes],
                              input=entry["secret"].encode(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        failed += done.returncode != 0
    print(f"{len(entries) - failed} of {len(entries)} keyring entries stored")
    sys.exit(failed != 0)
  '';

  # The host's own Chrome, Claude, Codex and agy, from the shared store: Chrome's
  # files fit that version, and these are unfree, so the template carries none.
  hostPrograms = "/run/nixarchy-clone/bin";
  hostWrappers = pkgs.runCommandLocal "nixarchy-clone-programs" { } ''
    mkdir -p $out/bin $out/share/applications
    for name in google-chrome-stable claude codex agy; do
      cat > $out/bin/$name <<EOF
    #!${pkgs.runtimeShell}
    [ -x ${hostPrograms}/$name ] || { echo "the host has no $name to share" >&2; exit 127; }
    EOF
    done
    # Chrome waits for its key.
    cat >> $out/bin/google-chrome-stable <<'EOF'
    ${pkgs.systemd}/bin/systemctl --user start nixarchy-clone-keyring.service || true
    exec ${hostPrograms}/google-chrome-stable --password-store=gnome-libsecret --no-first-run "$@"
    EOF
    for name in claude codex agy; do
      echo "exec ${hostPrograms}/$name \"\$@\"" >> $out/bin/$name
    done
    chmod +x $out/bin/*
    cat > $out/share/applications/google-chrome.desktop <<'EOF'
    [Desktop Entry]
    Type=Application
    Name=Google Chrome
    Exec=google-chrome-stable %U
    Icon=google-chrome
    StartupWMClass=google-chrome
    Categories=Network;WebBrowser;
    MimeType=text/html;x-scheme-handler/http;x-scheme-handler/https;
    EOF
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
    # Home Manager fills in around the copied files, so they must be there first.
    "home-manager-dev.service"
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
        # virtiofsd --readonly on this launch's copy (pkgs/microvm.nix).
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
          description = "Lay the owner's copied logins under /home/dev";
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
            if [ ! -f ${lower}/manifest ]; then
              echo "the copy of the owner's logins is incomplete" >&2
              exit 1
            fi
            # Its own tmpfs, so the upper does not share /run's allowance.
            mkdir -p /run/clone-home
            mountpoint -q /run/clone-home || mount -t tmpfs -o size=50%,mode=0755 clone-home /run/clone-home
            install -d -o dev -g users -m 0700 /run/clone-home/upper
            install -d -m 0700 /run/clone-home/work
            mkdir -p /home/dev
            mount -t overlay clone-home \
              -o lowerdir=${lower}/files,upperdir=/run/clone-home/upper,workdir=/run/clone-home/work /home/dev
            # Omarchy's keyring, before any keyring service starts: one that is
            # already running does not notice a new default keyring.
            HOME=/home/dev setpriv --reuid=dev --regid=users --clear-groups \
              ${pkgs.runtimeShell} -e ${config.programs.nixarchy.package}/share/omarchy/install/user/default-keyring.sh
          '';
        };

        nixarchy-clone-owner = gate // {
          description = "Link the owner's home path and programs into the clone";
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
            install -d -m 0755 /run/nixarchy-clone ${hostPrograms}
            jq -r '.programs // {} | to_entries[] | "\(.key) \(.value)"' "$record" | while read -r name path; do
              [[ $name =~ ^[a-z-]+$ && $path =~ ^/nix/store/[a-z0-9]{32}-[^/]+/ && -x $path ]] || { echo "invalid program $name" >&2; exit 1; }
              ln -sfnT "$path" "${hostPrograms}/$name"
            done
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

        # A host command right after boot would find gh and agy signed out.
        nixarchy-commands.serviceConfig.ExecStartPre = pkgs.writeShellScript "nixarchy-clone-await-logins" ''
          for _ in $(${pkgs.coreutils}/bin/seq 120); do
            [ -e /run/user/${devUid}/nixarchy-clone-logins ] && exit 0
            ${pkgs.coreutils}/bin/sleep 0.5
          done
          echo "the copied keyring entries are not stored yet; taking commands anyway" >&2
        '';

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
        nixarchy-clone-keyring = {
          description = "Store the owner's copied keyring entries";
          # Not the graphical session: that waits for boot, and boot for this (below).
          wantedBy = [ "default.target" ];
          before = [ "graphical-session-pre.target" ];
          onFailure = [ "nixarchy-clone-keyring-failed.service" ];
          unitConfig.ConditionUser = "dev";
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            TimeoutStartSec = 30;
            ExecStart = "${pkgs.python3}/bin/python3 -I ${keyringStore}";
            # Host commands wait for this, stored or not.
            ExecStartPost = "${pkgs.coreutils}/bin/touch %t/nixarchy-clone-logins";
            ExecStopPost = "${pkgs.coreutils}/bin/touch %t/nixarchy-clone-logins";
          };
        };
        nixarchy-clone-keyring-failed = {
          description = "Say that the copied keyring entries were not stored";
          serviceConfig.Type = "oneshot";
          # The shell that shows it may still be starting.
          script = ''
            for _ in $(seq 60); do
              ${pkgs.libnotify}/bin/notify-send -u critical "Some logins are missing" \
                "The copied keyring entries were not stored, so Chrome and gh may ask you to sign in." && exit 0
              sleep 1
            done
          '';
        };
      };
    };

    nixarchy.workMounts.cloneHome = true;

    environment = {
      # secret-tool, for the live check.
      systemPackages = [
        pkgs.libsecret
        hostWrappers
      ];
      # Sync would download the owner's history and open tabs.
      etc."opt/chrome/policies/managed/nixarchy-clone.json".text = builtins.toJSON {
        SyncDisabled = true;
      };
    };

    nixarchy.aiMirrorGuest.listener = "${tokenGate {
      token = tokenFile;
      aiMirror = "${am.ai-mirror}/bin/ai-mirror";
    }}";
  };
}
