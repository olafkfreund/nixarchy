# The nixarchy-clone template (#2369), checked without booting: the build
# sandbox has no /dev/vhost-vsock, and a desktop-derived runner always adds a
# vhost-vsock device (templates/vsock-cid.sh), so no flake check can boot one
# (tests/microvm-ai-mirror.nix records the same limit). The guest outcomes are
# proven by tests/microvm-clone-home-live.sh on the owner's host, which takes
# the runners and CLI in passthru as its arguments:
#
#   nix build .#checks.x86_64-linux.microvm-clone-home.liveRunner   (and .desktopRunner, .fixtureCli)
{
  inputs,
  pkgs,
  lib,
  mkMicrovm,
  mkMicrovmSystem,
}:
let
  inherit (pkgs.stdenv.hostPlatform) system;
  templates = import ../data/microvm-templates.nix;
  cloneServices = [
    "nixarchy-clone-home"
    "nixarchy-clone-owner"
    "nixarchy-clone-token"
  ];
  gated = [
    "user@1000"
    "display-manager"
    "greetd"
    "nixarchy-commands"
    "nixarchy-agent-forwarding"
    "home-manager-dev"
  ];
  # What the live script starts itself and expects to be refused on an empty mirror.
  started = [
    "user@1000"
    "serial-getty@ttyS0"
    "getty@tty1"
    "getty@tty2"
    "nixarchy-commands"
    # Last: it conflicts with getty@tty1, so starting that later would end the session.
    "display-manager"
  ];
  modules = [ ../modules/microvm/work-slots.nix ];
  clone =
    (mkMicrovmSystem inputs {
      inherit system modules;
      template = templates.nixarchy-clone.module;
    }).config;
  runner = inputs.self.packages.${system}."microvm-nixarchy-clone";

  # The live variant: reports unit states on the console, and audits execve so
  # the live script can show no token or password ever reached an argv.
  report = {
    security.auditd.enable = true;
    environment.systemPackages = [ pkgs.audit ];
    security.audit = {
      enable = true;
      rules = [ "-a exit,always -F arch=b64 -S execve" ];
    };
    environment.etc."clone-plugin-ids".text = lib.concatMapStrings (p: p.id + "\n") (
      lib.attrValues plugins
    );
    systemd.services.nixarchy-clone-report = {
      wantedBy = [ "multi-user.target" ];
      after = map (u: "${u}.service") (cloneServices ++ gated);
      unitConfig.DefaultDependencies = false;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        StandardOutput = "journal+console";
      };
      path = [ pkgs.systemd ];
      script = ''
        for unit in ${lib.concatStringsSep " " cloneServices}; do
          echo "CLONE-REPORT state $unit $(systemctl show -p ActiveState --value "$unit.service")"
        done
        for unit in ${lib.concatStringsSep " " started}; do
          if message=$(systemctl start "$unit.service" 2>&1); then rc=0; else rc=$?; fi
          job=$(journalctl -b -o cat --output-fields=JOB_RESULT UNIT="$unit.service" JOB_RESULT=dependency | head -n 1)
          echo "CLONE-REPORT start $unit rc=$rc state=$(systemctl show -p ActiveState --value "$unit.service") job=''${job:-none} msg=''${message//$'\n'/ }"
        done
        record=$([ -e /run/nixarchy-private/launch/forwarding.json ] && echo present || echo absent)
        echo "CLONE-REPORT forwarding $(systemctl show -p ActiveState --value nixarchy-agent-forwarding.service) record=$record"
        echo "CLONE-REPORT done"
      '';
    };
  };
  liveRunner = mkMicrovm {
    inherit system;
    template = templates.nixarchy-clone.module;
    modules = modules ++ [ report ];
  };
  desktopRunner = inputs.self.packages.${system}."microvm-nixarchy-desktop";
  # The CLI with a copy program that writes dummies, for the live script: it must
  # never read a real login. CLONE_FIXTURE=empty copies nothing, manifest included.
  fixtureCli = pkgs.callPackage ../pkgs/microvm.nix {
    inherit (inputs) self;
    sandboxSkillDir = "${pkgs.omarchy}/share/omarchy/default/agents/skills/microvm-sandbox";
    cloneSeed = pkgs.writeShellScript "clone-fixture-seed" ''
      set -eu
      umask 077
      out=$2
      mkdir -p "$out/files/.config/gh" "$out/files/.codex" "$out/files/.claude"
      [ "''${CLONE_FIXTURE:-logins}" != empty ] || exit 0
      echo clone-fixture-login > "$out/files/.config/gh/hosts.yml"
      echo '{"dummy":"clone-fixture-login"}' > "$out/files/.codex/auth.json"
      echo '{"dummy":"clone-fixture-login"}' > "$out/files/.claude/.credentials.json"
      echo '[{"label":"dummy","attributes":{"service":"gh:example","username":"dummy"},"secret":"dummy-value"}]' > "$out/keyring.json"
      echo dummy > "$out/manifest"
      echo "total: dummies"
    '';
  };

  stub = pkgs.writeShellScript "ai-mirror-stub" ''
    echo "STUB $1"
    exec ${pkgs.coreutils}/bin/cat
  '';
  dev = clone.home-manager.users.dev;
  plugins = dev.programs.nixarchy.defaultPluginSet;
  gatedOff = lib.filterAttrs (
    name: p: !(p.gate && (dev.programs.nixarchy.defaultPlugins.${name} or true))
  ) plugins;
  enableHook =
    pkgs.writeText "default-plugins"
      dev.xdg.configFile."omarchy/hooks/post-boot.d/default-plugins".text;
  gate = clone.nixarchy.clone.tokenGate {
    token = "/build/clone-token";
    aiMirror = "${stub}";
  };
in
assert lib.assertMsg (
  gatedOff == { }
) "plugins off in nixarchy-clone: ${toString (lib.attrNames gatedOff)}";
assert lib.assertMsg (
  plugins ? devenv
) "the gated devenv plugin is gone; compare another gated one";
assert lib.assertMsg (
  dev.services.nixi.companion.enable
  && !dev.services.nixi.companion.whatsapp.enable
  && dev.services.nixi.companion.peers == [ ]
) "Nixi's companion is off, or has the owner's WhatsApp link or machines";
pkgs.runCommand "nixarchy-microvm-clone-home"
  {
    passthru = { inherit liveRunner desktopRunner fixtureCli; };
  }
  ''
    fail=0
    no() { echo "FAIL: $*" >&2; fail=1; }
    sys=$(readlink -e ${runner}/share/microvm/system)
    units=$sys/etc/systemd/system

    [ "$(cat ${runner}/share/microvm/virtiofs/clone-home/socket)" = clone-home.sock ] || no "runner lacks the clone-home share"
    for clone in ${lib.concatStringsSep " " cloneServices}; do
      [ -f "$units/$clone.service" ] || no "no $clone.service"
      for unit in ${lib.concatStringsSep " " gated}; do
        [ -L "$units/$unit.service.requires/$clone.service" ] || no "$unit does not require $clone"
        grep -q "^Before=.*\b$unit\.service" "$units/$clone.service" || no "$clone is not before $unit"
      done
    done
    for template in getty@ serial-getty@; do
      for clone in ${lib.concatStringsSep " " cloneServices}; do
        grep -qs "^Requires=.*\b$clone\.service" "$units/$template.service.d/"*.conf || no "$template does not require $clone"
        grep -qs "^After=.*\b$clone\.service" "$units/$template.service.d/"*.conf || no "$template is not after $clone"
      done
    done
    # autovt@ is getty@ under another name, so the getty@ drop-in gates it.
    [ "$(readlink "$units/autovt@.service")" = getty@.service ] || no "autovt@ is not an alias of getty@"
    [ -f "$units/home-manager-dev.service" ] || no "dev has no Home Manager, so no nixarchy desktop"
    todo=$(grep '^ *for id in .*; do$' ${enableHook} | head -n 1)
    for id in ${lib.escapeShellArgs (lib.mapAttrsToList (_: p: p.id) plugins)}; do
      case " ''${todo//[;\']/ } " in *" $id "*) ;; *) no "$id is not turned on at the first login" ;; esac
    done
    [ "$(cat "$sys/etc/opt/chrome/policies/managed/nixarchy-clone.json")" = '{"SyncDisabled":true}' ] || no "Chrome may sync history and tabs"
    for name in claude codex agy; do
      if "$sys/sw/bin/$name" 2> said; then no "$name ran without a host program"; fi
      grep -q "the host has no $name to share" said || no "$name: $(cat said)"
    done
    [ -x "$sys/sw/bin/google-chrome-stable" ] && [ -f "$sys/sw/share/applications/google-chrome.desktop" ] || no "no launcher for the host's Chrome"
    grep -q '^ExecStartPre=.*await-logins' "$units/nixarchy-commands.service" || no "host commands do not wait for the logins"
    grep -q 'EXEC:.*ai-mirror-token-gate' "$sys/etc/systemd/user/ai-mirror-vsock.service" || no "the listener has no token gate"

    # The production token gate, on a fixture token and a stub ai-mirror.
    printf 'right-token\n' > /build/clone-token
    got=$(printf 'right-token\nafter\n' | ${gate}) || no "the right token was refused"
    [ "$got" = "$(printf 'STUB mcp\nafter')" ] || no "the gate did not exec ai-mirror mcp with the rest of stdin: $got"
    if printf 'wrong-token\nafter\n' | ${gate} >/dev/null; then no "a wrong token was accepted"; fi
    if { head -c 200 /dev/zero | tr '\0' a; printf '\n'; } | ${gate} >/dev/null; then no "an overlong line was accepted"; fi
    if printf '\n' | ${gate} >/dev/null; then no "an empty line was accepted"; fi
    rm /build/clone-token
    if printf 'right-token\n' | ${gate} >/dev/null; then no "a missing token file was accepted"; fi

    [ "$fail" = 0 ] || exit 1
    echo "nixarchy-clone gates every dev entry point on its home, turns every plugin on, and checks the listener's token" > "$out"
  ''
