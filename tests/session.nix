{
  inputs,
  pkgs,
  # The doctor is a package, not part of the module, so the test has to be
  # handed it rather than finding it in the system profile.
  doctor,
}:
let
  inherit (import ./lib.nix { }) readinessScale;
  omarchyPkg = (inputs.self.lib.overlayPkgs pkgs).omarchy;
  # Quattro's native systemd user session in place of uwsm (#2258).
  sudoPromptLooksUp =
    builtins.pathExists "${inputs.omarchy}/bin/omarchy-sudo-prompt"
    && pkgs.lib.hasInfix "type -P" (builtins.readFile "${inputs.omarchy}/bin/omarchy-sudo-prompt");
  nativeSession = builtins.pathExists "${inputs.omarchy}/bin/omarchy-system-session";
  greetdDefault =
    inputs.self.nixosConfigurations.vm.config.programs.nixarchy.displayManagerBackend == "greetd";
  # Upstream's login-session restores the class greetd clears (#2281).
  sessionClassUser =
    builtins.pathExists "${inputs.omarchy}/default/splash/login-session"
    && pkgs.lib.hasInfix "export XDG_SESSION_CLASS=user" (
      builtins.readFile "${inputs.omarchy}/default/splash/login-session"
    );
  # The agents panel tries icon candidates in turn and logs each it cannot open.
  # One upstream never shipped is its fallback, not a file this port lost (#1896).
  # Quattro d10a208 stopped shipping a gum template; the tag still renders one (#2184).
  themedFiles = [
    "btop.theme"
    "foot.ini"
  ]
  ++ pkgs.lib.optional (builtins.pathExists "${inputs.omarchy}/default/themed/gum_env.lua.tpl") "gum_env.lua";
  agentAssetsDir = "${inputs.omarchy}/shell/plugins/agents/assets";
  agentAssets = pkgs.lib.optionals (builtins.pathExists agentAssetsDir) (
    builtins.attrNames (builtins.readDir agentAssetsDir)
  );
  # Shared with tests/coexist.nix (#2205).
  portalProbe = ./portal-probe.py;
  # One theme, in the shape of themes.omarchy.org's catalog.json.
  themeCatalog = pkgs.writeText "theme-catalog.json" (
    builtins.toJSON {
      themes = [
        {
          slug = "demo";
          commit = "0123456789abcdef0123456789abcdef01234567";
          name = "Demo";
          author.login = "demo";
          mode = "dark";
          stars = 1;
          added_at = "2026-12-01T00:00:00Z";
          pushed_at = "2026-12-01T00:00:00Z";
          tags = [ ];
          description = "Demo";
          license = "MIT";
          hue = "blue";
          backgrounds = {
            count = 1;
            total_bytes = 1048576;
          };
          colors = {
            background = "#111111";
            foreground = "#eeeeee";
            accent = "#8888ff";
          };
        }
      ];
    }
  );
  # ai-mirror's MCP requests for the #773 block at the end of the script, one
  # JSON-RPC message per line, as the server reads them.
  aimMsg =
    id: method: params:
    builtins.toJSON {
      jsonrpc = "2.0";
      inherit id method params;
    };
  aimInit = aimMsg 1 "initialize" { protocolVersion = "2025-06-18"; };
  aimControl =
    id: mode:
    aimMsg id "tools/call" {
      name = "control";
      arguments = { inherit mode; };
    };
  askAndConfirm = pkgs.writeText "aim-ask-confirm.jsonl" (
    pkgs.lib.concatLines [
      aimInit
      (aimControl 2 "agent")
      (aimControl 3 "confirm")
    ]
  );
  askOnly = pkgs.writeText "aim-ask.jsonl" (
    pkgs.lib.concatLines [
      aimInit
      (aimControl 2 "agent")
    ]
  );
  statusOnly = pkgs.writeText "aim-status.jsonl" (
    pkgs.lib.concatLines [
      (aimMsg 3 "tools/call" {
        name = "status";
        arguments = { };
      })
    ]
  );
  # A solid yellow WebP for the #1284 probe: a background the shell can
  # only draw with Qt's WebP decoder, in a colour avg() cannot mistake.
  webpBackground =
    pkgs.runCommand "webp-background"
      {
        nativeBuildInputs = [
          pkgs.libwebp
          pkgs.imagemagick
        ];
      }
      ''
        mkdir -p $out
        magick -size 1920x1080 xc:'#FFFF00' bg.png
        cwebp -quiet bg.png -o $out/yellow.webp
      '';
  # Two themes with a wallpaper of one plain colour each (#2432). `packaged` holds only
  # Nord's still, as omarchy-themes-backgrounds does: Omarchy's own nord has none.
  plainThemes = pkgs.runCommand "plain-themes" { nativeBuildInputs = [ pkgs.imagemagick ]; } ''
    mkdir -p $out/packaged/nord/backgrounds $out/plain-own/backgrounds
    magick -size 1920x1080 xc:'#00FFFF' $out/packaged/nord/backgrounds/1-cyan.png
    cp ${inputs.omarchy}/themes/nord/colors.toml $out/plain-own/
    sed -i 's/^background = .*/background = "#123456"/' $out/plain-own/colors.toml
    grep -q '^background = "#123456"' $out/plain-own/colors.toml
    magick -size 1920x1080 xc:'#FF00FF' $out/plain-own/backgrounds/1-magenta.png
  '';
  # #1153: a tiny synthetic video background. A flat colour alternating red
  # then blue, not testsrc -- testsrc's bars barely move the whole-screen
  # average frame to frame, so the probe below could not tell a decoded
  # video apart from a frozen poster by that alone. A screen-filling colour
  # change the probe's avg() cannot miss, and it needs no network, unlike a
  # real clip would.
  oweTestVideo = pkgs.runCommand "owe-test-video" { nativeBuildInputs = [ pkgs.ffmpeg ]; } ''
    mkdir -p $out
    ffmpeg -f lavfi -i color=c=red:s=640x360:r=25:d=1 \
      -f lavfi -i color=c=blue:s=640x360:r=25:d=1 \
      -filter_complex "[0:v][1:v]concat=n=2:v=1[v]" -map "[v]" \
      -pix_fmt yuv420p $out/loop.mp4
  '';

  # Each dock pin with no <pin>.desktop on the session's data path: the dock
  # drops those, silently (#1777). Reads what the dock reads, defaults included.
  dockUnpinned = pkgs.writeShellScript "dock-unpinned" ''
    set -uo pipefail
    pins=$(omarchy-dock pinned) || { echo "(omarchy-dock pinned failed)"; exit 0; }
    [[ -n $pins ]] || { echo "(no pins read)"; exit 0; }
    IFS=: read -ra dirs <<<"''${XDG_DATA_HOME:-$HOME/.local/share}:''${XDG_DATA_DIRS:-}"
    while IFS= read -r pin; do
      found=
      for d in "''${dirs[@]}"; do
        [[ -n $d && -e $d/applications/$pin.desktop ]] && found=1 && break
      done
      [[ -n $found ]] || echo "$pin"
    done <<<"$pins"
  '';

  # A real published Omarchy theme, pinned. `omarchy theme install` is the
  # sibling of `omarchy plugin add`: it clones a git URL at runtime, past the
  # same omarchy-git-url-check, into ~/.config/omarchy -- so it depends on the
  # same thing being writable, and nothing covered it.
  lumonTheme = pkgs.fetchgit {
    url = "https://github.com/OldJobobo/omarchy-lumon-theme.git";
    rev = "553638f04efc12f4439debd413eaf3ac838a1f9a";
    hash = "sha256-DkuuYlxYYh4hZrL+2dUVnrlxfP3uXsbuIJWRVaZcmGk=";
  };

  # A downloaded binary, faithfully: FHS interpreter, no rpath, and a
  # DT_NEEDED on libGL.so.1 -- the exact library of the #566 ImportError,
  # in modules/nixos.nix's nix-ld set and NOT in nixpkgs' base set, so it
  # only resolves if OUR contribution reaches the loader. Everything #572
  # shipped was asserted at evaluation only; this is the first time a
  # binary actually starts under the stub loader.
  loaderProbe =
    pkgs.runCommandCC "loader-probe"
      {
        buildInputs = [ pkgs.libGL ];
        nativeBuildInputs = [ pkgs.patchelf ];
      }
      ''
        cat > probe.c <<'EOF'
        #include <stdio.h>
        int main(void) { puts("loader-probe: libGL loaded"); return 0; }
        EOF
        mkdir -p $out/bin
        # --no-as-needed, or the linker drops the unused libGL and the
        # probe passes forever with nix-ld gone -- the exact green light
        # CLAUDE.md section 1 is about. The print-needed grep below is the
        # guard on that guard.
        cc -o $out/bin/loader-probe probe.c -Wl,--no-as-needed -lGL
        patchelf --set-interpreter /lib64/ld-linux-x86-64.so.2 \
          --remove-rpath $out/bin/loader-probe
        patchelf --print-needed $out/bin/loader-probe | grep -qx libGL.so.1
      '';

  inputMethodDriver = pkgs.writeText "session-input-methods.py" ''
    import json
    from pathlib import Path
    import subprocess
    import sys
    import typing_setup as t

    action = sys.argv[1]
    if action == "input":
        group, layout, items = t.setup.live_group()
        catalog, _ = t.input_catalog(items)
        rows = t.picker_rows(catalog, [])
        t.apply_selection("input", {"catalog": catalog, "overrides": dict(items)}, [rows[sys.argv[2]][1:]])
    elif action == "keyboard":
        catalog = t.keyboard_catalog()
        t.apply_selection("keyboard", {"catalog": catalog}, [t.picker_rows(catalog, [])[sys.argv[2]][1:]])
    elif action == "group":
        print(json.dumps(t.setup.live_group()))
    elif action == "stock-profile":
        path = Path.home() / ".config/fcitx5/profile"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(t.setup.profile_text("us", "none"))
    elif action == "terminal":
        reply = subprocess.check_output([
            "hyprctl", "dispatch",
            "hl.dsp.exec_cmd(\"xdg-terminal-exec -e sh -c 'stty -icanon min 1 time 0; exec cat > /tmp/typed'\")"
        ], text=True).strip()
        assert reply == "ok", "terminal dispatch: " + reply
    else:
        raise SystemExit("unknown input-method probe: " + action)
  '';

  # #1616: the real sender, ssh -T, sshd, a login shell, envfs and the receiver,
  # with nothing rewritten. HOME moves only on the sending side; ssh finds its key
  # through the passwd entry, so the far side is omarchy's real home.
  # Claims to be the main process of the unit it runs in, as podman does for conmon (#2474).
  claimMainPid = pkgs.writeShellScript "claim-main-pid" ''
    sleep 600 &
    ${pkgs.systemd}/bin/systemd-notify --pid=$!
    echo "rc=$? socket=''${NOTIFY_SOCKET:+set} $(cat /proc/self/cgroup)" >/tmp/claim.tmp
    mv /tmp/claim.tmp /tmp/claim
  '';
  accountCopyProbe = pkgs.writeShellScript "account-copy-probe" ''
    set -euo pipefail
    exec 2>&1
    real=/home/omarchy
    far=$real/.local/state/omarchy/agents/accounts
    test ! -e "$far" || { echo "account state exists before the copy: $far"; exit 1; }
    test ! -e "$real/.ssh/id_ed25519" || { echo "a key exists before the copy"; exit 1; }

    # The sender passes no -i or host-key option, and with no terminal an
    # unknown host key is a refusal.
    install -d -m 700 "$real/.ssh"
    ssh-keygen -q -t ed25519 -N "" -f "$real/.ssh/id_ed25519"
    install -m 600 "$real/.ssh/id_ed25519.pub" "$real/.ssh/authorized_keys"
    ssh-keyscan -t ed25519 localhost > "$real/.ssh/known_hosts"

    tmp=$(mktemp -d)
    export HOME=$tmp XDG_CONFIG_HOME=$tmp/.config XDG_DATA_HOME=$tmp/.local/share
    export XDG_STATE_HOME=$tmp/.local/state XDG_CACHE_HOME=$tmp/.cache
    pending=$(omarchy-agent-account-state begin claude work)
    printf '%s\n' '{"oauthAccount":{"accountUuid":"u-1616","emailAddress":"copy@example.org"}}' > "$pending/.claude.json"
    printf '%s\n' '{"claudeAiOauth":{"rateLimitTier":"","subscriptionType":"fake-1616"}}' > "$pending/.credentials.json"
    omarchy-agent-account-state register claude work "$pending" > /dev/null

    rc=0
    out=$(omarchy-agent-account-copy localhost claude) || rc=$?
    echo "$out"
    test "$rc" -eq 0 || { echo "the copy exited $rc"; exit 1; }
    [[ $out == *"Claude: copied"* ]] || { echo "the copy reported no account"; exit 1; }
    grep -qF fake-1616 "$far/claude/work/.credentials.json"
    for f in claude/work/.credentials.json claude/work/.claude.json; do
      mode=$(stat -c %a "$far/$f")
      test "$mode" = 600 || { echo "$f has mode $mode, wanted 600"; exit 1; }
    done
  '';

in
# Drives a real Omarchy session and reports what it logged.
#
# This exists because the failure that matters -- "the panel shows for a few
# seconds then dies" -- leaves its reason in a *user* journal that nobody can
# reach without logging in, and the session that would let you log in is the
# broken thing. Reading it over a serial console does not work either: once a
# GPU device is present the kernel moves its console to tty0 and the serial
# log ends at the login prompt.
#
# No GPU is needed. Hyprland always registers the headless aquamarine backend
# as MANDATORY and only adds DRM if available (src/Compositor.cpp), so the
# compositor comes up on a machine with no display hardware whatsoever.
pkgs.testers.runNixOSTest {
  name = "nixarchy-session";

  nodes.machine = {
    imports = [
      inputs.self.nixosModules.nixarchy
      inputs.home-manager.nixosModules.home-manager
    ];

    programs = {
      # zsh and fish alongside bash. Upstream ships a bash rc chain only, so
      # without these two the other halves are untested by construction -- and
      # they are the shells people who already have a NixOS config tend to be
      # running.
      zsh.enable = true;
      fish.enable = true;

      nixarchy = {
        enable = true;
        # greetd signs this account in; naming it also turns the theme engine on.
        user = pkgs.lib.mkIf greetdDefault "omarchy";
        # Off by default; on here so the accent path is actually exercised.
        # Without it omarchy-theme-set-browser skips every policy directory
        # and the accent silently never applies -- which is what shipped.
        browserThemeUser = "omarchy";
        # Somewhere real for nixarchy-apply to copy the selection into. The VM
        # in vm/configuration.nix builds a full flake there; this test only
        # needs the copy to have a destination.
        flake = "/etc/nixos";
      };
    };

    # Log in the way a user actually does: through the greeter. An earlier
    # version autologged in on tty1 and launched Hyprland from the login
    # shell, which exercised the compositor but skipped the greeter entirely
    # -- so the greeter enabled by this module was never tested at all, and
    # neither was the session file it launches.
    #
    # (Running Hyprland under `su` was tried before that and is worse: no
    # logind session means no seat, and aquamarine dies with
    # `CBackend::create() failed!`. The display manager gives a genuine seat.)

    # plymouth-quit-wait never finishes without a display and blocks the boot.
    boot.plymouth.enable = pkgs.lib.mkForce false;

    # No GPU in the VM, and Hyprland refuses a software renderer unless told.
    # The display manager inherits this from the system environment.
    environment.sessionVariables.WLR_RENDERER_ALLOW_SOFTWARE = "1";

    # No extra GPU device. qemu-vm already gives the machine a display, and
    # machine.screenshot() dumps *that* one -- adding a second sent Hyprland
    # to the new device while the screenshot kept reading the original, which
    # came back pure black and made the wallpaper check fail on a machine
    # whose desktop was fine.

    home-manager = {
      useGlobalPkgs = true;
      useUserPackages = true;
      sharedModules = [ inputs.self.homeManagerModules.nixarchy ];
      users.omarchy = {
        programs.nixarchy.enable = true;
        home.stateVersion = "25.05";
        # A user override the native session must read before the compositor starts (#2258).
        xdg.configFile."uwsm/env".text = "export NIXARCHY_SESSION_PROBE=user-env\n";
      };
    };

    services.openssh.enable = true;

    users.users.omarchy = {
      isNormalUser = true;
      uid = 1000;
      password = "omarchy";
      extraGroups = [
        "wheel"
        "video"
        "input"
      ];
    };

    virtualisation = {
      memorySize = 6144;
      cores = 4;
    };

    # An app the user already has, installed the way a user would -- their own
    # systemPackages, nothing to do with the app selection. This is the exact
    # case the Install menu could not see: vim is in data/apps.nix, is not
    # selected here, and is on PATH. Its row must draw dim rather than offering
    # to install what is already there.
    environment.systemPackages = [ pkgs.vim ];

    system.activationScripts = {
      testFlakeDir = ''
        mkdir -p /etc/nixos
        chmod 0777 /etc/nixos
      '';

      # The theme's own files turned back into a repository to clone from, the
      # same way tests/plugin.nix serves its plugins: fetchgit hands over a plain
      # directory with no .git, and a test machine has no network.
      themeRepo = ''
        if [ ! -d /srv/lumon/.git ]; then
          mkdir -p /srv/lumon
          cp -r --no-preserve=mode,ownership ${lumonTheme}/. /srv/lumon/
          cd /srv/lumon
          export HOME=/root
          ${pkgs.git}/bin/git init -q -b main
          ${pkgs.git}/bin/git -c user.email=t@t -c user.name=t add -A
          ${pkgs.git}/bin/git -c user.email=t@t -c user.name=t commit -q -m lumon
        fi
        chmod -R a+rX /srv/lumon
      '';

    };
  };

  # Reading the greeter means reading pixels: SDDM's Qt greeter puts nothing
  # on a console or in a file that says it is ready for a password.
  enableOCR = true;

  testScript =
    { nodes, ... }:
    builtins.replaceStrings [ "READINESS_SCALE = 1" ] [ "READINESS_SCALE = ${toString readinessScale}" ]
      (builtins.readFile ./readiness.py)
    + builtins.readFile ./session-journal.py
    + builtins.readFile ./greeter-drawn.py
    + ''
      import os
      import re
      import time

      # A note on order, because the config-repo block below cost a CI run to
      # learn it: a gate asked EARLIER than an existing one can make that one
      # unreachable without making it fail. Two assertions here went on passing
      # after the ownership gate landed in front of them -- testing nothing, and
      # reporting success -- and only a third one failing loudly said so. When you
      # add a gate, work out what it now short-circuits; if the later gates still
      # matter, give them a fixture that gets past yours rather than deleting them.

      machine.wait_for_unit("multi-user.target")

      # ---- notification files from before this shell (#1663) ------------------
      # Seeded as root while no shell runs, with the VM's own clock, so the first
      # start has to cut them: only the 6 newest history rows keep their text, and
      # nothing older than 24 hours survives. The fresh live card is critical so
      # it stays on screen through the 75 s wait below (a normal one would lapse).
      # The stale one is critical too: unpatched, it would stay in live.json
      # rather than expire into history, so the check below proves the cut.
      seed220_dir = "/home/omarchy/.local/state/omarchy/notifications"
      seed220_jq = "${pkgs.jq}/bin/jq"
      seed220_row = (
          '{app: "nixarchy-probe", summary: ("seed " + $k), body: ("body " + $k),'
          ' rawBody: ("<b>body " + $k + "</b>"),'
          ' execArgv: (["xdg-open", "https://x"] | tojson),'
          ' execActions: ([{label: "Open", argv: ["xdg-open", "https://x"]}] | tojson),'
          ' closed_reason: "closed"}')
      seed220_hist = (
          'def row($k; $age): ' + seed220_row + ' + {key: $k, ts: ($now - $age - 5), closed_ts: ($now - $age)};'
          ' [range(0; 10) | row("s220-" + tostring; 60 * .)] + [row("s220-stale"; 90000)]')
      seed220_live = (
          'def row($k; $age; $u): ' + seed220_row + ' + {key: $k, ts: ($now - $age), urgency: $u};'
          ' [row("live-220-stale"; 90000; 2), row("live-220-fresh"; 60; 2)]')
      machine.succeed("su omarchy -c 'mkdir -p " + seed220_dir + " && chmod 700 " + seed220_dir + "'")
      machine.succeed(
          "now=$(date +%s); "
          + seed220_jq + " -n --argjson now \"$now\" " + shlex.quote(seed220_hist) + " > " + seed220_dir + "/history.json; "
          + seed220_jq + " -n --argjson now \"$now\" " + shlex.quote(seed220_live) + " > " + seed220_dir + "/live.json; "
          + "chown omarchy: " + seed220_dir + "/history.json " + seed220_dir + "/live.json; "
          + "chmod 600 " + seed220_dir + "/history.json " + seed220_dir + "/live.json")
      machine.succeed(seed220_jq + " -e 'length == 11' " + seed220_dir + "/history.json")

      # ---- app selection -------------------------------------------------
      # Deliberately before anything graphical: Home Manager seeds apps.nix at
      # system activation, so none of this needs a session, and a slow login
      # must not be able to mask a broken selection loop.
      machine.wait_for_file("/home/omarchy/.config/nixarchy/apps.nix")
      # #1342: held back until login
      machine.succeed("test ! -e /home/omarchy/.config/hyprland-mimeapps.list")
      machine.succeed("su omarchy -c 'nixarchy-app-enable firefox'")
      machine.succeed("su omarchy -c 'nixarchy-app-enable helix'")
      enabled = machine.succeed(
          "grep -E '^[[:space:]]*[a-z0-9_-]+\\.enable' /home/omarchy/.config/nixarchy/apps.nix"
      )
      print(enabled)
      assert "firefox.enable" in enabled, "firefox was not enabled"
      assert "helix.enable" in enabled, "helix was not enabled"
      # A pick that leaves the file unparseable would break the next rebuild.
      machine.succeed("nix-instantiate --parse /home/omarchy/.config/nixarchy/apps.nix >/dev/null")

      # Picking the same app twice must be a no-op, not a second uncomment.
      machine.succeed("su omarchy -c 'nixarchy-app-enable firefox'")
      machine.succeed("nix-instantiate --parse /home/omarchy/.config/nixarchy/apps.nix >/dev/null")

      # Answering "no" to the prompt asserts the copy, not a full rebuild.
      print(machine.succeed("su omarchy -c 'echo n | nixarchy-apply' 2>&1"))
      # Both halves of the layout, because either alone would pass while the
      # machine was broken: the selection has to arrive in nixarchy/apps.nix,
      # AND nixarchy-apps.nix has to import it. A copy nothing imports is the
      # exact failure the warning in nixarchy-apply exists for -- apps marked
      # enabled, a rebuild running to completion, and nothing installed.
      machine.succeed("grep -q 'firefox.enable' /etc/nixos/nixarchy/apps.nix")
      machine.succeed("grep -q './nixarchy/apps.nix' /etc/nixos/nixarchy-apps.nix")
      print("selection reached /etc/nixos/nixarchy/apps.nix, and the stub imports it")

      # ---- the loader hatches actually open (#572) -------------------------
      # Deliberately before anything graphical, like the block above: nix-ld
      # and envfs are multi-user.target properties, and a local run of this
      # check dies later at the wallpaper comparison, so pre-greeter is the
      # only place a developer can still watch these fail.
      #
      # `su - omarchy`, a login shell, because that is where a user runs a
      # downloaded binary: NIX_LD_LIBRARY_PATH arrives via /etc/set-environment,
      # which the test driver's backdoor shell never sources.
      probe = machine.succeed(
          "su - omarchy -c '${loaderProbe}/bin/loader-probe' 2>&1")
      print(f"loader probe: {probe.strip()!r}")
      assert "loader-probe: libGL loaded" in probe, (
          "a binary with an FHS interpreter and a DT_NEEDED on libGL.so.1 did "
          "not start; the nix-ld library set is not reaching the stub loader: "
          + probe)

      # envfs: the two paths every foreign script hardcodes. /bin/sh exists on
      # bare NixOS, so it proves nothing; /bin/bash and /usr/bin/env exist only
      # if envfs is mounted and resolving.
      machine.succeed("/bin/bash -c 'echo envfs resolved /bin/bash'")
      machine.succeed("/usr/bin/env true")
      print("envfs resolves /bin/bash and /usr/bin/env")

      # AppImage: only the binfmt registration is asserted -- the kernel will
      # hand an AppImage to the wrapper. Running a real AppImage would need one
      # built hermetically in-sandbox, and a fake with the right magic bytes
      # would test appimage-run's error path, not the feature. Execution stays
      # unproven; this line is the honest boundary.
      # Two registrations, by ELF magic: nixpkgs' programs.appimage names them
      # appimage_type_1 and appimage_type_2. Asserting a single "appimage" entry
      # was tried first and failed on this exact line -- the name was wrong, and
      # the failure is what said so.
      for reg in ("appimage_type_1", "appimage_type_2"):
          binfmt = machine.succeed("cat /proc/sys/fs/binfmt_misc/" + reg)
          print(reg + ": " + binfmt.splitlines()[0])
          assert "enabled" in binfmt, (
              "the " + reg + " binfmt registration is not enabled: " + binfmt)

      # ---- the kernel runs what the sysctl file says (#1615) ---------------
      # tcp_bbr and sch_fq are modules. One that cannot load leaves cubic and a
      # single journal line, and every evaluated value still reads as right.
      sysctl_conf = machine.succeed("cat /etc/sysctl.d/60-nixos.conf")
      for sysctl_key in ("net.ipv4.tcp_congestion_control", "net.core.default_qdisc"):
          sysctl_want = [
              entry.split("=", 1)[1]
              for entry in sysctl_conf.splitlines()
              if entry.startswith(sysctl_key + "=")
          ]
          assert sysctl_want, sysctl_key + " is not in 60-nixos.conf:\n" + sysctl_conf
          sysctl_running = machine.succeed(
              "cat /proc/sys/" + sysctl_key.replace(".", "/")).strip()
          print(sysctl_key + ": configured " + sysctl_want[0] + ", running " + sysctl_running)
          assert sysctl_running == sysctl_want[0], (
              sysctl_key + " is configured as " + sysctl_want[0]
              + " and the kernel runs " + sysctl_running)

      # ---- the menu extension belongs to the user (#210) ------------------
      # Omarchy reads two menu files and merges the second over the first: the
      # defaults in $OMARCHY_PATH, and ~/.config/omarchy/extensions. Nixarchy's
      # Install-row rewrites are in the DEFAULTS, so the extension is free --
      # upstream's shell/plugins/README.md points third-party plugins at it, and
      # people write rows in it by hand.
      #
      # That is true by construction now, which is exactly why it is asserted:
      # "nixarchy never writes that file" is what somebody says right before a
      # symlink reappears there. A row written into it must come back
      # byte-for-byte after activation has run again.
      menu = "/home/omarchy/.config/omarchy/extensions/omarchy-menu.jsonc"

      machine.wait_for_file(menu)
      machine.succeed("test -f " + menu + " -a ! -L " + menu)

      # And the machines that already carry the symlink an older nixarchy planted:
      # nothing writes this path any more, so without an explicit undo they would
      # keep an unwritable file forever -- the exact machines this is for.
      machine.succeed("ln -sfn /etc/nixarchy/omarchy-menu.jsonc " + menu)
      machine.succeed("systemctl restart home-manager-omarchy.service")
      machine.succeed("test -f " + menu + " -a ! -L " + menu)
      machine.succeed("grep -q 'Extend the Quickshell Omarchy menu' " + menu)
      print("an older nixarchy's symlink is handed back as a writable file")
      machine.succeed("su omarchy -c 'test -w " + menu + "'")

      machine.succeed(
          "su omarchy -c \"printf '%s\\n' '// mine' >> " + menu + "\"")
      before = machine.succeed("sha256sum < " + menu).split()[0]
      machine.succeed("systemctl restart home-manager-omarchy.service")
      after = machine.succeed("sha256sum < " + menu).split()[0]
      assert before == after, (
          "activation rewrote the user's menu extension; that file is theirs and "
          "their plugins', and nixarchy's rows belong in the defaults")
      print("the menu extension survived activation byte-for-byte")

      # The other half: the rewrites are in the defaults this session resolves,
      # and they are the generated ones rather than Omarchy's own. Read through
      # $OMARCHY_PATH, which is what the shell reads -- asserting against
      # /etc/nixarchy would prove the system built a file, not that anything
      # reads it.
      tree = machine.succeed(
          "su - omarchy -c 'echo $OMARCHY_PATH'").strip()
      defaults = tree + "/default/omarchy/omarchy-menu.jsonc"
      machine.succeed("grep -q nixarchy-app-enable " + defaults)
      machine.succeed("test ! -L " + tree + "/default/omarchy")
      # ...and the rest of the tree is still Omarchy's, reached through it.
      machine.succeed("test -d " + tree + "/config/hypr")
      machine.succeed("test -x " + tree + "/bin/omarchy-menu")
      print("OMARCHY_PATH resolves the generated defaults: " + tree)

      # A row in the extension overrides one in the defaults, which is the whole
      # reason this arrangement works -- upstream's merge, in the direction it
      # was designed for. Checked the way MenuModel.js does it, on both files.
      probe = "\n".join([
          "import json, os, re",
          "def load(p):",
          "    raw = open(p).read()",
          "    raw = re.sub(r'^\\s*//[^\\n]*(\\n|$)', str(), raw, flags=re.M)",
          "    return json.loads(re.sub(r',(\\s*[}\\]])', r'\\1', raw))",
          "rows = load(os.environ['OMARCHY_PATH']",
          "            + '/default/omarchy/omarchy-menu.jsonc')",
          "user = load(os.path.expanduser(",
          "    '~/.config/omarchy/extensions/omarchy-menu.jsonc'))",
          "rows.update(user)",
          "wired = [k for k, v in rows.items()",
          "         if str(v.get('action', str())).startswith('nixarchy-app-enable')]",
          "print('WIRED', len(wired))",
          "print('MERGED', rows['install.package']['action'])",
      ])
      machine.succeed("cat > /tmp/menumerge.py <<'PYEOF'\n" + probe + "\nPYEOF")

      machine.succeed(
          "su omarchy -c \"printf '%s\\n' "
          "'{\\\"install.package\\\": {\\\"label\\\": \\\"Mine\\\", "
          "\\\"action\\\": \\\"my-thing\\\"}}' > " + menu + "\"")
      out = machine.succeed("su - omarchy -c 'python3 /tmp/menumerge.py'")
      print(out.strip())
      assert "MERGED my-thing" in out, (
          "a row in the user's extension did not override the generated default; "
          "if that stops working, nothing the user writes reaches the menu")
      assert int(out.split("WIRED", 1)[1].split()[0]) > 20, (
          "the merged menu has almost no rows wired to nixarchy-app-enable, so "
          "the generated defaults are not being read: " + out)

      # Put it back the way login left it, since the rest of this test drives a
      # real menu.
      machine.succeed("rm -f " + menu)
      machine.succeed("systemctl restart home-manager-omarchy.service")

      # That the user's own configuration still imports nixarchy-apps.nix is
      # asserted in tests/install.nix, on an installed machine that has a
      # configuration.nix. This VM does not; its module comes from the flake.

      # ---- the greeter ---------------------------------------------------
      machine.wait_for_unit("display-manager.service")
      greetd_default = ${if greetdDefault then "True" else "False"}
      if greetd_default:
          machine.succeed("systemctl is-active --quiet greetd.service")

      # OCR rather than a unit or a file: what is being asserted is that a human
      # is actually being offered a login, which only the pixels can say.
      # logind knows when the greeter has a seat; OCR does not, and matching on
      # greeter text raced -- wait_for_text returned on a frame the greeter was
      # still painting, the keystrokes went nowhere, and the login never
      # happened.
      machine.wait_until_succeeds("loginctl list-sessions | grep -q greeter")

      # Quattro's after-sleep SDDM recovery (#1905), run the way systemd runs it,
      # while the greeter holds seat0: it must decide to leave SDDM alone. A
      # command its wrapper cannot resolve, or a wrong seat test, restarts SDDM,
      # which on a real machine ends the desktop session on every resume.
      with subtest("sleep units recover a stranded greeter (#1905)"):
          recover_units = ["systemd-suspend", "systemd-hibernate",
                           "systemd-hybrid-sleep", "systemd-suspend-then-hibernate"]
          expect_recovery = ${
            if
              !greetdDefault
              && (
                builtins.pathExists "${inputs.omarchy}/bin/omarchy-system-sddm-recover"
                || builtins.pathExists "${inputs.omarchy}/default/splash/ui/greeter.qml"
              )
            then
              "True"
            else
              "False"
          }
          recover_paths = set()
          for u in recover_units:
              show = machine.succeed(f"systemctl show -p ExecStopPost --value {u}.service")
              entries = [e for e in show.split("}") if "omarchy-sddm-recover" in e]
              if not expect_recovery:
                  assert not entries, f"{u} runs the SDDM recovery on a pin without the script: {show}"
                  continue
              assert entries, f"{u} does not run the SDDM recovery after sleep: {show!r}"
              assert "ignore_errors=yes" in entries[0], (
                  f"{u}'s SDDM recovery lost its '-' prefix, so its failure fails the sleep unit: {entries[0]}")
              recover_paths.add(entries[0].split("path=", 1)[1].split()[0])
          if expect_recovery:
              assert len(recover_paths) == 1, f"the sleep units run different hooks: {recover_paths}"
              hook = recover_paths.pop()
              # Reach the seat decision, not one of the script's early exits.
              machine.succeed("systemctl is-active --quiet display-manager.service")
              # The hook's own verdict on real loginctl output must be "seated" (#1908):
              # an unreadable list also leaves SDDM alone, and would pass below unseen.
              verdict = machine.succeed(
                  "s=$(loginctl list-sessions --no-legend) && "
                  "awk 'NF == 0 { next } NF < 4 || $2 !~ /^[0-9]+$/ || $4 !~ /^(seat|-$)/ { bad = 1 } "
                  "$4 ~ /^seat/ { seat = 1 } END { print (bad ? \"unreadable\" : seat ? \"seated\" : \"seatless\") }' "
                  "<<<\"$s\"").strip()
              assert verdict == "seated", (
                  f"the recovery probe reads this systemd's loginctl as {verdict}: "
                  + machine.succeed("loginctl list-sessions --no-legend"))
              before = machine.succeed(
                  "systemctl show -p InvocationID --value display-manager.service").strip()
              out = machine.succeed(
                  f"rc=0; systemd-run --quiet --wait --pipe --collect {hook} 2>/tmp/recover.err || rc=$?; "
                  "echo rc=$rc; cat /tmp/recover.err")
              assert out.strip() == "rc=0", f"the SDDM recovery hook did not run cleanly: {out}"
              # The restart is queued with --no-block, after the hook has exited.
              machine.wait_until_succeeds(
                  "j=$(systemctl list-jobs --no-legend) && [[ $j != *display-manager.service* ]]",
                  timeout=scaled(30))
              after = machine.succeed(
                  "systemctl show -p InvocationID --value display-manager.service").strip()
              machine.succeed("systemctl is-active --quiet display-manager.service")
              assert before == after, (
                  "the SDDM recovery restarted the display manager while the greeter held "
                  f"seat0 ({before} -> {after}); after a real resume that ends the session")

      # A blank greeter would still accept the password and log in, so assert
      # something was actually drawn. This theme OCRs badly -- a few characters
      # is all that comes back -- so the check is "not blank", not the wording.
      #
      # Retried rather than slept at. Eight seconds was enough here and not on a
      # CI runner, where this failed with "the greeter drew nothing" on a greeter
      # that was merely slower to paint. A fixed wait is a guess about how fast
      # the machine is; the same guess was wrong in tests/coexist.nix for the
      # same reason. Retrying still fails if it never draws.
      drawn = ""
      for attempt in range(math.ceil(scaled(45))):
          machine.sleep(4)  # why: screenshots are observed on the host
          machine.screenshot("greeter")
          drawn = machine.get_screen_text().strip()
          print(f"attempt {attempt}: greeter OCR {drawn!r}")
          if greeter_drawn(drawn):
              break

      assert greeter_drawn(drawn), (
          "the greeter never drew in 3 minutes; a user would see a blank screen or, "
          f"if this reads as boot text, the console (#2337): {drawn[:120]!r}")

      # The only user is preselected and the password field has focus.
      if greetd_default:
          for _ in range(12):
              for _ in range(12):
                  machine.send_key("backspace")
              machine.send_chars("omarchy\n")
              try:
                  ready(machine, "an omarchy session on seat0 after typing the password",
                        "loginctl list-sessions --no-legend | awk '$3 == \"omarchy\" && $4 == \"seat0\" { found = 1 } END { exit !found }'",
                        timeout=10)
              except AssertionError:
                  continue
              break
          else:
              raise AssertionError("greetd never accepted the password")
      else:
          machine.send_chars("omarchy\n")
          machine.wait_until_succeeds(
              "out=$(journalctl -b -u display-manager --no-pager); "
              "grep -q 'Authentication for user .*omarchy.* successful' <<<\"$out\"")

      # ---- session -------------------------------------------------------
      # systemd-logind starts user@1000.service asynchronously once the session
      # opens, so there is a window where the unit is inactive with no job queued
      # yet. wait_for_unit treats exactly that as a hard failure -- it raises
      # "is inactive and there are no pending jobs" immediately rather than
      # waiting -- so on a loaded runner it fails a session that was about to come
      # up fine. Poll for "active" instead, which tolerates the window.
      machine.wait_until_succeeds("systemctl is-active user@1000.service")

      # Long enough for omarchy-launch-shell to exhaust its supervision budget:
      # it gives up after 5 relaunches inside one minute.
      machine.sleep(75)  # why: the supervisor's own minute must elapse; never scaled

      # ---- greetd's session reaches Hyprland as class user (#2281) ------------
      if greetd_default and ${if sessionClassUser then "True" else "False"}:
          # Copied, never printed: the environment can hold secrets.
          pid = machine.succeed("pgrep -u omarchy -o Hyprland").strip()
          machine.copy_from_machine(f"/proc/{pid}/environ", "hyprland-env")
          env = (machine.out_dir / "hyprland-env" / "environ").read_bytes().split(b"\0")
          classes = [v.decode() for v in env if v.startswith(b"XDG_SESSION_CLASS=")]
          assert classes == ["XDG_SESSION_CLASS=user"], f"Hyprland's XDG_SESSION_CLASS: {classes}"

      # ---- the first start cut the seeded files (#1663) ----------------------
      # Before any block that sends notifications. By key, not by position: rows
      # that arrived since login may sit above the seeded ones. as_user is defined
      # further down, so this block has its own.
      # Shell IPC gets 10s, as in on_desktop below (#2264).
      def seed220_user(cmd):
          return ("su omarchy -c 'XDG_RUNTIME_DIR=/run/user/1000 OMARCHY_SHELL_IPC_TIMEOUT=" + f"{scaled(10):g}" + "s"
                  " DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus " + cmd + "'")
      seed220_hfile = seed220_dir + "/history.json"
      seed220_lfile = seed220_dir + "/live.json"
      seed220_empty = ('.summary == "" and .body == "" and .rawBody == ""'
                       ' and .execArgv == "" and .execActions == ""')
      # A cut writes the file (the row count changed), so wait for it.
      machine.wait_until_succeeds(
          "test -s " + seed220_hfile + " && " + seed220_jq
          + " -e 'all(.[]; .key != \"s220-stale\")' " + seed220_hfile, timeout=scaled(60))
      machine.succeed(
          seed220_jq + " -e '[.[] | select(.key | IN(\"s220-6\", \"s220-7\", \"s220-8\", \"s220-9\"))]"
          + " | length == 4 and all(" + seed220_empty + ")' " + seed220_hfile)
      machine.succeed(
          seed220_jq + " -e '.[6:] | all(.summary == \"Verification notification\" or ("
          + seed220_empty + "))' " + seed220_hfile)
      machine.wait_until_succeeds(
          "test -s " + seed220_lfile + " && " + seed220_jq
          + " -e 'all(.[]; .key != \"live-220-stale\")' " + seed220_lfile, timeout=scaled(30))
      machine.succeed(seed220_jq + " -e 'all(.[]; .key != \"live-220-stale\")' " + seed220_hfile)
      assert machine.succeed(seed220_user(
          "omarchy-shell notifications dismissKey live-220-fresh")).strip() == "ok", (
          "the seeded critical card was not on screen after the first start")
      print("the first start cut the seeded history and live files (#1663)")

      # #1342: the post-boot.d hook seeded it at login
      machine.wait_for_file("/home/omarchy/.config/hyprland-mimeapps.list")

      # Omarchy's own user units are gated on HYPRLAND_INSTANCE_SIGNATURE so they
      # stay out of other Wayland sessions (#1276). A gate on a variable this
      # session never exports would leave suspend unlocked with nothing failing,
      # so assert the two long-running ones actually came up here.
      for unit in ["omarchy-sleep-lock", "omarchy-crash-watch"]:
          machine.wait_until_succeeds(
              "su omarchy -c 'XDG_RUNTIME_DIR=/run/user/1000"
              f" systemctl --user is-active {unit}'", timeout=scaled(60))

      print("=========== hyprland ===========")
      print(machine.succeed("journalctl -b _UID=1000 -t Hyprland --no-pager || true"))

      print("=========== omarchy-shell ===========")
      print(machine.succeed("journalctl -b -t omarchy-shell --no-pager || true"))

      print("=========== user journal ===========")
      print(machine.succeed("journalctl -b _UID=1000 --no-pager | tail -100 || true"))

      print("=========== is the shell alive? ===========")
      print(machine.succeed("pgrep -a quickshell || echo 'NO QUICKSHELL PROCESS'"))

      # ---- the rebuild's password goes through the Omarchy dialog (#765) ----
      # Here and not in tests/plugin.nix: polkit resolves the subject and the
      # agent through the logind session, and only this file logs in through the
      # greeter. pkexec is started by Hyprland so it sits in that session, as a
      # menu-launched rebuild does.
      #
      # #1161: run 37042891405 timed out at the generic 90s
      # polkit-agent-helper@* wait with nothing to say why. The old probe's
      # "registered at any point since boot" grep can also match a dead
      # shell's line, because omarchy-launch-shell can relaunch Quickshell
      # mid-session (PolkitAgent.qml declares no IpcHandler, so the journal by
      # PID is the only way to ask "is *this* shell's agent up"). pkexec_probe
      # scopes stage 1 to the running shell's PID, checks the launch itself
      # (stage 2) instead of assuming it worked, and on a stage-3 timeout
      # prints what each stage actually saw instead of a bare timeout.
      def write_pkexec_runner(label, pkexec_cmd):
          # A standalone script, not the launch command's own argv or Lua
          # string: capturing pkexec's log and exit code needs a `;` and a
          # `$?`, and nesting those through su's, systemd-run's and Hyprland's
          # own quoting is a quote-escaping trap for no gain over a file.
          runner = f"/tmp/pkexec-{label}-run.sh"
          machine.succeed(
              f"cat > {runner} <<'RUN_EOF'\n"
              f"{pkexec_cmd} >/tmp/pkexec-{label}.log 2>&1\n"
              f"echo $? >/tmp/pkexec-{label}.rc\n"
              + "RUN_EOF")
          return runner

      def pkexec_probe(launch, label, ok_file):
          # Stage 1: the agent registered for the shell running right now.
          out = ready(
              machine, f"{label}: stage 1, the running omarchy-shell registers its polkit agent",
              "pid=$(pgrep -o quickshell) && echo \"omarchy-shell[$pid]\" && "
              "out=$(journalctl -b -t omarchy-shell _PID=$pid -o cat --no-pager) && "
              "grep -F -e 'not registered; another agent may be running'"
              " -e 'omarchy polkit agent registered' <<<\"$out\"",
              timeout=120, interval=2)
          pid = out.splitlines()[0]
          print(f"{label}: {pid} answered about its polkit agent")
          if "not registered; another agent may be running" in out:
              raise Exception(
                  f"{label}: stage 1 -- {pid} logged "
                  "'omarchy polkit agent is not registered; another "
                  "agent may be running'")

          # Stage 2: launch, checked -- `launch` raises itself if what it
          # measures (a dispatch reply, say) was not "ok".
          launch(label)

          # Stage 3: the dialog. Only a polkit agent starts polkit-agent-helper,
          # but the unit appears BEFORE the password field is focused and the
          # prompt live: keys sent then were lost and PAM got an empty password
          # (#1168 CI). Stage 3b below waits for the dialog itself. OCR was tried
          # first and cannot read this theme's dialog (see the greeter).
          try:
              machine.wait_until_succeeds(
                  "test -n \"$(systemctl list-units --no-legend 'polkit-agent-helper@*')\"",
                  timeout=scaled(90))
          except Exception:
              dispatch = machine.succeed(
                  f"cat /tmp/pkexec-{label}.dispatch 2>/dev/null "
                  "|| echo 'no dispatch file'")
              pklog = machine.succeed(
                  f"cat /tmp/pkexec-{label}.log 2>/dev/null || echo absent")
              pkrc = machine.succeed(
                  f"cat /tmp/pkexec-{label}.rc 2>/dev/null || echo absent")
              print(f"{label}: dispatch reply: {dispatch.strip()!r}")
              print(f"{label}: pkexec log: {pklog.strip()!r}")
              print(f"{label}: pkexec exit code: {pkrc.strip()!r}")
              print(machine.succeed("journalctl -b -u polkit --no-pager | tail -40"))
              print(machine.succeed(
                  "journalctl -b -t omarchy-shell --no-pager | tail -40"))
              raise Exception(
                  f"{label}: stage 3 timed out after 90s waiting for "
                  "polkit-agent-helper@*")

          # Stage 3b: the dialog's own layer (PolkitAgent.qml, namespace
          # omarchy-polkit, exclusive keyboard focus) is mapped. Then one second
          # for its Qt.callLater(refocus) to put focus in the field.
          machine.wait_until_succeeds(
              "su omarchy -c 'XDG_RUNTIME_DIR=/run/user/1000"
              " HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -1)"
              " hyprctl layers -j' > /tmp/pkexec-layers.json;"
              " grep -q omarchy-polkit /tmp/pkexec-layers.json", timeout=scaled(30))
          machine.sleep(1)  # why: the dialog's Qt.callLater(refocus) has nothing to observe

          # Stage 4: the password, and the command it authorises. The field takes
          # focus one Qt.callLater after the layer maps, so keys typed in between
          # reach the dialog's key catcher and PAM gets a short password (#2309).
          # A refusal is logged and the dialog re-prompts with the field focused,
          # so wait for either outcome and retype once on a refusal, saying so.
          authorised = f'test "$(stat -c %U {ok_file})" = root'
          for attempt in (1, 2):
              typed_at = machine.succeed("date +%s").strip()
              machine.send_chars("omarchy\n")
              refused = ("[[ $(journalctl -b --since=@" + typed_at + " --no-pager -o cat"
                         " -t polkit-agent-helper-1) == *'pam_authenticate failed'* ]]")
              try:
                  ready(machine, f"{label}: pkexec authorised or PAM refused the password",
                        authorised + " || " + refused, timeout=60)
              except AssertionError:
                  break
              if machine.execute(authorised)[0] == 0:
                  break
              if attempt == 1:
                  print(f"{label}: stage 4: PAM refused the first password, typed before"
                        " the field had focus (#2309); typing it again")
                  machine.sleep(2)  # why: the failure shake and Qt.callLater(refocus) have nothing to observe
          if machine.execute(authorised)[0] != 0:
              pam = machine.succeed(
                  f"journalctl -b --since=@{typed_at} --no-pager -o cat"
                  " -t polkit-agent-helper-1 || true")
              pklog = machine.succeed(
                  f"cat /tmp/pkexec-{label}.log 2>/dev/null || echo absent")
              pkrc = machine.succeed(
                  f"cat /tmp/pkexec-{label}.rc 2>/dev/null || echo absent")
              print(f"{label}: polkit-agent-helper since typing:\n{pam}")
              print(f"{label}: pkexec log: {pklog.strip()!r}, exit code: {pkrc.strip()!r}")
              cause = ("authentication failed: the password did not reach the"
                       " field intact" if "pam_authenticate failed" in pam
                       else "pkexec did not create it")
              raise Exception(f"{label}: stage 4 -- {ok_file} never appeared as"
                              f" root ({cause})")

      def launch_dispatch_pkexec(label):
          runner = write_pkexec_runner(
              label, "/run/wrappers/bin/pkexec env touch /tmp/pkexec-ok")
          # Lua-era Hyprland: dispatch takes a Lua expression, as upstream's
          # own omarchy-restart-shell does. hyprctl's reply is captured, not
          # assumed: anything but "ok" fails stage 2 at once.
          script = (
              "export XDG_RUNTIME_DIR=/run/user/1000\n"
              "export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -1)\n"
              f"echo \"$HYPRLAND_INSTANCE_SIGNATURE\" > /tmp/pkexec-{label}.sig\n"
              f"hyprctl dispatch 'hl.dsp.exec_cmd(\"sh {runner}\")' "
              f"> /tmp/pkexec-{label}.dispatch 2>&1\n"
              f"echo $? > /tmp/pkexec-{label}.dispatchrc\n"
          )
          print(f"{label}: dispatch script:\n{script}")
          machine.succeed(
              f"cat > /tmp/pkexec-probe-{label}.sh <<'PROBE_EOF'\n" + script
              + "PROBE_EOF")
          # execute, not succeed: a failing hyprctl must reach the stage-2
          # message below with its reply, not die as "exit code 4" (#1161 probe b).
          machine.execute(f"su omarchy -c 'bash /tmp/pkexec-probe-{label}.sh'")
          reply = machine.execute(f"cat /tmp/pkexec-{label}.dispatch")[1].strip()
          rc = machine.execute(f"cat /tmp/pkexec-{label}.dispatchrc")[1].strip()
          sig = machine.execute(f"cat /tmp/pkexec-{label}.sig")[1].strip()
          assert reply == "ok", (
              f"{label}: stage 2 -- hyprctl dispatch exited {rc or '?'} and "
              f"returned {reply!r} (HYPRLAND_INSTANCE_SIGNATURE={sig!r})")

      pkexec_probe(launch_dispatch_pkexec, "dispatch", "/tmp/pkexec-ok")
      print("the rebuild's elevation reaches the Omarchy polkit dialog")

      # The same, from a `systemd-run --user` unit, which is where a detached
      # rebuild runs (#765 PR 3): it lives under user@.service, outside the
      # login session, so this proves polkit still reaches the agent from there.
      # `pkexec touch`, not `env`: #776's rule keeps an `env` authorisation, and
      # a kept one would pass without a dialog.
      machine.wait_until_succeeds(
          "! systemctl list-units --no-legend 'polkit-agent-helper@*' | grep -q .", timeout=scaled(60))

      def launch_systemd_run_pkexec(label):
          runner = write_pkexec_runner(
              label, "/run/wrappers/bin/pkexec touch /tmp/unit-pkexec-ok")
          cmd = (
              "su omarchy -c 'XDG_RUNTIME_DIR=/run/user/1000"
              " DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus"
              " systemd-run --user --collect --unit=unit-pkexec-probe --"
              f" sh {runner}'"
          )
          print(f"{label}: launch command:\n{cmd}")
          machine.succeed(cmd)

      pkexec_probe(launch_systemd_run_pkexec, "unit", "/tmp/unit-pkexec-ok")
      print("pkexec from a user unit reaches the Omarchy polkit dialog")

      # Shell IPC gets 10s, not upstream's 2s: a loaded host answers late, and a
      # call that changes state cannot be retried (#2264). Same in seed220_user above and the helpers below.
      # Here and in as_user it is a prefix, so it reaches only cmd's first command: put shell IPC first.
      def on_desktop(cmd):
          return ("su omarchy -c 'XDG_RUNTIME_DIR=/run/user/1000 OMARCHY_SHELL_IPC_TIMEOUT=" + f"{scaled(10):g}" + "s"
                  " HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -1) "
                  + cmd + "'")

      # ---- gliff-server reaches Hyprland and negotiates a stream (#1226) ------
      # gliff is a default preinstall, so this is the server half of what a user
      # gets, up to capture and no further. The VM has no /dev/dri/renderD128 and
      # hypr-capture allocates its buffers with GBM there even on the CPU tier, so
      # capture ends in ENOENT here (measured). What this does prove: the server is
      # on PATH, reaches the compositor, creates its headless output through the
      # Lua config (#1031's failure class) and negotiates a stream. Frames are
      # verify.sh's `gliff-probe all` row. `--listen` is gliff's dev mode: no authentication, one connection.
      # It is acceptable HERE only because it binds loopback inside a throwaway
      # VM, and it is never documented for users (docs use ssh). CPU tier on both
      # ends: the VM has no GPU, and the GPU tier is verify.sh's row.
      # A transient unit, not a bare `&`, which hangs machine.succeed on the
      # inherited file descriptors. wait_for_open_port is not used: it connects,
      # and the server accepts exactly one connection.
      gliff_env = ("--setenv=XDG_RUNTIME_DIR=/run/user/1000"
                   " --setenv=DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus"
                   " --setenv=HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -1)")
      machine.succeed(on_desktop(
          "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus"
          " systemd-run --user --unit=gliff-probe-server " + gliff_env
          + " gliff-server --listen 127.0.0.1:9077 --headless --video cpu"))
      machine.wait_until_succeeds(
          "out=$(ss -ltn); grep -q '127.0.0.1:9077' <<<\"$out\"", timeout=scaled(60))
      _, gliff_out = machine.execute(on_desktop(
          "timeout " + f"{scaled(120):g}" + " gliff-probe --video cpu serve-test --connect 127.0.0.1:9077 --frames 10 2>&1"))
      # As root: a volatile journal keeps no per-user files for --user to read.
      _, gliff_log = machine.execute(
          "journalctl _SYSTEMD_USER_UNIT=gliff-probe-server.service --no-pager -o cat 2>&1")
      machine.execute(on_desktop("systemctl --user stop gliff-probe-server"))
      # The output name is the server's own (gliff-<pid>): only a headless output
      # it created answers with it.
      for needle in ("HelloAck: headless=true output=gliff-", "StreamConfig:"):
          assert needle in gliff_out, (
              "gliff-probe serve-test lacks " + repr(needle) + ":\n" + gliff_out
              + "\nserver log:\n" + gliff_log)
      print("gliff-server created its headless output and negotiated a stream")

      # ---- Hyprforge's saves reach the session (#1059) -----------------------
      # Hyprforge writes ~/.config/hypr/hyprforge.lua and relies on hyprland.lua
      # requiring it. The session runs the STORE hyprland.lua (--config), so
      # without pkgs/omarchy's hook a save previews live and is gone at login.
      # A value Omarchy never sets (its border_size is 2), in the form
      # Hyprforge's Engine.js emits, read back through the running Hyprland.
      import json
      forge = "/home/omarchy/.config/hypr/hyprforge.lua"
      machine.succeed(
          "printf '%s\\n' 'hl.config({ general = { border_size = 7 } })' > " + forge
          + " && chown omarchy: " + forge)
      machine.succeed(on_desktop("hyprctl reload"))

      # Parsed here, not `| grep -q`: docs/internals/tests/shell-traps.md#a-pipe-into-grep-q-can-fail-because-grep-matched
      # jq reads the captured reply whole, so no pipe can close early.
      def border_size_is(n, what):
          return json.loads(ready(machine, what,
              "out=$(" + on_desktop("hyprctl getoption general:border_size -j") + ") && "
              "printf '%s\\n' \"$out\" && "
              + "${pkgs.jq}/bin/jq -e 'any(.[]; . == " + str(n) + ")' <<<\"$out\" >/dev/null",
              timeout=30))

      seen = border_size_is(7,
          "#1059: general:border_size 7 from the saved ~/.config/hypr/hyprforge.lua"
          " (saved but never loaded)")
      print("Hyprforge's saved file is loaded by the session:", seen)
      machine.succeed("rm -f " + forge)
      machine.succeed(on_desktop("hyprctl reload"))

      # ---- layouts.lua loads after looknfeel (#1596) ----
      # The session runs the store hyprland.lua; the fresh home's seeded copy
      # must carry the hook too. A later layouts.lua setting must win over
      # looknfeel, so the require order is the property tested here.
      assert "hypr.layouts" in machine.succeed(
          "cat /home/omarchy/.config/hypr/hyprland.lua"), (
          "#1596: the seeded hyprland.lua does not load hypr.layouts")
      looknfeel = "/home/omarchy/.config/hypr/looknfeel.lua"
      layouts = "/home/omarchy/.config/hypr/layouts.lua"
      machine.succeed("cp -p " + looknfeel + " /tmp/looknfeel.lua.bak")
      machine.succeed(
          "printf '\\nhl.config({ general = { border_size = 5 } })\\n' >> " + looknfeel)
      machine.succeed(on_desktop("hyprctl reload"))
      border_size_is(5, "#1596 stage 1: general:border_size 5 from looknfeel.lua")

      machine.succeed(
          "printf '%s\\n' 'hl.config({ general = { border_size = 9 } })' > " + layouts
          + " && chown omarchy: " + layouts)
      machine.succeed(on_desktop("hyprctl reload"))
      border_size_is(9, "#1596: general:border_size 9 from layouts.lua, loaded after looknfeel")
      machine.succeed(
          "cp -p /tmp/looknfeel.lua.bak " + looknfeel
          + " && rm -f /tmp/looknfeel.lua.bak " + layouts)
      machine.succeed(on_desktop("hyprctl reload"))
      print("layouts.lua loads after looknfeel")

      # ---- generated binds files load from the store hyprland.lua (#2331) ----
      # Nixi's companion and ai-mirror write these from Home Manager; the store
      # hyprland.lua loads them when present. A marker setting shows each one ran.
      def border_size_now():
          out = machine.succeed(on_desktop("hyprctl getoption general:border_size -j"))
          return json.loads(out)["int"]

      def config_errors():
          return machine.succeed(on_desktop("hyprctl configerrors")).strip()

      base = border_size_now()
      hypr = "/home/omarchy/.config/hypr/"

      def write_hypr(name, text):
          machine.succeed(
              "cat > " + hypr + name + " <<'LUA'\n" + text + "\nLUA\n"
              + "chown omarchy: " + hypr + name)

      write_hypr("nixi-companion-binds.lua", "hl.config({ general = { border_size = 11 } })")
      machine.succeed(on_desktop("hyprctl reload"))
      border_size_is(11, "#2331: border_size 11 from ~/.config/hypr/nixi-companion-binds.lua")
      machine.succeed("rm -f " + hypr + "nixi-companion-binds.lua")

      write_hypr("ai-mirror-binds.lua", "hl.config({ general = { border_size = 13 } })")
      machine.succeed(on_desktop("hyprctl reload"))
      border_size_is(13, "#2331: border_size 13 from ~/.config/hypr/ai-mirror-binds.lua")
      machine.succeed("rm -f " + hypr + "ai-mirror-binds.lua")

      # Neither file: the optional hooks must not fail. Omarchy sets border_size
      # before they run, so only configerrors can see a failed require.
      machine.succeed(on_desktop("hyprctl reload"))
      border_size_is(base, "#2331: border_size back to the baseline with neither binds file")
      errors = config_errors()
      assert errors == "", f"#2331: config errors with neither binds file: {errors!r}"

      # Load once: a hand-written pcall line in bindings.lua runs first, and the
      # store hook must then be a no-op for that load. Hyprland's own autoreload
      # can add loads after a file write, so each load is bracketed: bindings.lua
      # logs B, the binds file logs x, and a toggles file (Omarchy loads those
      # after the hooks, on every reload) logs E. Only complete B..E loads count.
      counter = "/tmp/nixi-binds-loads"
      bindings = hypr + "bindings.lua"
      toggles = "/home/omarchy/.local/state/omarchy/toggles/hypr/"
      end_mark = toggles + "zz-nixi-binds-load-end.lua"
      machine.succeed("install -o omarchy -m 644 /dev/null " + counter)
      def log_line(mark):
          return 'local f = io.open("' + counter + '", "a"); if f then f:write("' + mark + '\\n"); f:close() end'
      write_hypr("nixi-companion-binds.lua",
          log_line("x") + "\n" + "hl.config({ general = { border_size = 11 } })")
      machine.succeed("su omarchy -c 'mkdir -p " + toggles + "'")
      machine.succeed(
          "cat > " + end_mark + " <<'LUA'\n" + log_line("E") + "\nLUA\n"
          + "chown omarchy: " + end_mark)
      machine.succeed("cp -p " + bindings + " /tmp/bindings.lua.bak")
      machine.succeed(
          "cat >> " + bindings + " <<'LUA'\n\n" + log_line("B")
          + '\npcall(require, "hypr.nixi-companion-binds")\nLUA\n')
      machine.succeed("truncate -c -s 0 " + counter)  # no O_CREAT: protected_regular refuses root on a user file in /tmp
      machine.succeed(on_desktop("hyprctl reload"))
      # One number per complete load: how many times the binds file ran in it.
      runs = ready(machine, "#2331: a complete config load logged B..E",
          "out=$(awk '/^B$/{s=1;n=0;next} /^x$/{if(s)n++;next} /^E$/{if(s){print n;s=0}}' "
          + counter + ") && [ -n \"$out\" ] && printf '%s\\n' \"$out\"",
          timeout=30).split()
      assert runs and all(r == "1" for r in runs), \
          f"#2331: nixi-companion-binds.lua runs per complete config load: {runs}"
      machine.succeed(
          "cp -p /tmp/bindings.lua.bak " + bindings
          + " && rm -f /tmp/bindings.lua.bak " + counter + " " + end_mark
          + " " + hypr + "nixi-companion-binds.lua")
      machine.succeed(on_desktop("hyprctl reload"))
      border_size_is(base, "#2331: border_size back to the baseline after the load-once probe")
      print("generated binds files load once from the store hyprland.lua")

      # ---- summoning the menu opens one (#1069) ------------------------------
      # Omarchy's own menu by default since #1283. nixarchy-menu, when switched
      # on, loads MenuModel.js from the system profile; when that path was
      # missing its palette never loaded and Super+Space opened nothing, with
      # the stock menu already disabled. Whichever menu is enabled answers
      # omarchy.menu and draws this layer; the #1283 probe below covers both.
      # Retried (#1203): after the reload above, Quickshell rebuilds its windows
      # and IPC can miss the client's 2 s timeout. Safe: summon is idempotent.
      try:
          machine.wait_until_succeeds(on_desktop("omarchy-menu summon install"), timeout=scaled(60))
      except Exception as e:
          raise AssertionError(
              "#1203: the shell did not answer IPC within 60 s of a hyprctl reload") from e
      def menu_layer(present):
          return ("out=$(" + on_desktop("hyprctl layers") + ") && "
                  + ("" if present else "! ") + "grep -qF 'namespace: omarchy-menu' <<<\"$out\"")
      ready(machine, "#1069: an omarchy-menu layer after omarchy-menu summon install"
            " (check the journal for 'MenuModel.js unavailable')", menu_layer(True), timeout=30)
      # Closed over IPC: omarchy-menu close -> shell call omarchy.menu dismiss
      # (#1070), falling back to hide.
      # Not wtype (on_desktop sets no WAYLAND_DISPLAY) and not a qemu Escape:
      # a menu summoned over IPC did not hold keyboard focus for it.
      machine.succeed(on_desktop("omarchy-menu close"))
      ready(machine, "#1069: the menu closes (it would sit over every later section)",
            menu_layer(False), timeout=10)
      # dismiss is nixarchy-menu's own close (#1070); the stock menu, the default
      # since #1283, has none and omarchy-menu close falls back to hide. It is
      # asserted in the #1283 probe below, while nixarchy-menu is the one on.
      print("summoning the menu opens one (#1069)")

      # ---- the menu switch: Omarchy's by default, nixarchy-menu one click away (#1283)
      # The two Setup > Defaults > Menu rows run exactly these commands. Each
      # direction must leave one menu loaded, and Super+Space's summon must
      # still draw it.
      def menus():
          # Retried: right after an enable the shell is still reloading its
          # plugins, and the list exits 1 with no output until it is back.
          plugins = json.loads(machine.wait_until_succeeds(on_desktop(
              "OMARCHY_SHELL_IPC_TIMEOUT=" + f"{scaled(10):g}" + "s omarchy-plugin-list --json"), timeout=scaled(60)))
          on = {p["id"]: p["enabled"] for p in plugins}
          return on.get("omarchy.menu"), on.get("nixarchy.menu")
      def summon_draws(why):
          machine.wait_until_succeeds(on_desktop("omarchy-menu summon install"), timeout=scaled(60))
          ready(machine, f"#1283: an omarchy-menu layer {why}", menu_layer(True), timeout=30)
          machine.succeed(on_desktop("omarchy-menu close"))
      # The rows' own action strings, read out of the menu this machine
      # generated, so the probe runs exactly what a click runs (marker included).
      import base64
      # OMARCHY_PATH is a login-session variable, as the #210 block above reads it.
      menu_tree = machine.succeed("su - omarchy -c 'echo $OMARCHY_PATH'").strip()
      # Through the shared dir, not `cat`: 111 KB over the shell came back
      # mangled under load twice (JSONDecodeError at char ~74k).
      machine.copy_from_machine(f"{menu_tree}/default/omarchy/omarchy-menu.jsonc", "menu")
      menu_text = (machine.out_dir / "menu" / "omarchy-menu.jsonc").read_text()
      rows = json.loads("\n".join(
          l for l in menu_text.splitlines() if not l.lstrip().startswith("//")))
      remove_sw = rows["remove.dictation.superwhisper"]["action"]
      setup_sw = rows.get("setup.dictation.engine.superwhisper", rows.get("setup.default.dictation.superwhisper"))["action"]
      assert "omarchy-remove-dictation-superwhisper" in remove_sw, f"Remove > Dictation > Superwhisper skips the removal script: {remove_sw}"
      assert "omarchy-default-dictation superwhisper" in setup_sw, f"Setup > Default > Dictation > Superwhisper skips the consent script: {setup_sw}"
      assert "nixarchy-app-enable" not in setup_sw and "nixarchy-app-disable" not in remove_sw
      machine.succeed("test -x " + menu_tree + "/bin/omarchy-install-dictation-superwhisper")
      machine.succeed("test -x " + menu_tree + "/bin/omarchy-remove-dictation-superwhisper")
      def click(row):
          action = rows[row]["action"]
          b64 = base64.b64encode(action.encode()).decode()
          machine.succeed(f"echo {b64} | base64 -d > /tmp/row.sh && chmod 755 /tmp/row.sh")
          machine.succeed(on_desktop("OMARCHY_SHELL_IPC_TIMEOUT=" + f"{scaled(30):g}" + "s bash /tmp/row.sh"))
      def quickshell_crashed(where):
          # #1313: a shell that crashed and restarted still fails. The journal
          # line is written at the crash; a stored core may never be.
          status, journal = machine.execute("journalctl -b -o cat --no-pager")
          assert status == 0, f"#1313: journalctl exited {status} {where}"
          hits = [l for l in journal.splitlines()
                  if ("(.quickshell-wra)" in l and "terminated abnormally" in l)
                  or "Quickshell has crashed" in l]
          crash_dir = "/home/omarchy/.cache/quickshell/crashes"
          found = machine.succeed(f"find {crash_dir} -mindepth 1 -maxdepth 1 2>/dev/null || true").strip()
          report = machine.succeed(f"find {crash_dir} -name report.txt -exec head -30 {{}} + 2>/dev/null || true") if found else ""
          assert not hits and not found, (
              f"#1313: Quickshell crashed during the session ({where}):\n"
              + "\n".join(hits[:10]) + "\n" + found + "\n" + report)
      marker = "/home/omarchy/.local/state/nixarchy/enabled-once/nixarchy.menu"
      stock, nix = menus()
      assert stock and not nix, (
          f"#1283: a new machine should start on Omarchy's menu with nixarchy-menu "
          f"installed and off; omarchy.menu={stock} nixarchy.menu={nix}")
      machine.fail(f"test -e {marker}")
      # 30 s, as the post-boot hook gives it: enabling reloads plugins, which
      # can outlast upstream's 2 s IPC budget.
      t_row = time.time()
      click("setup.default.menu.nixarchy")
      t_done = time.time()
      stock, nix = menus()
      print(f"#1313 timing: row {t_done - t_row:.2f}s, plugin-list answered {time.time() - t_done:.2f}s after it")
      quickshell_crashed("after enabling nixarchy-menu")
      assert nix and not stock, (
          f"#1283: the Nixarchy row left omarchy.menu={stock} nixarchy.menu={nix}")
      marked = machine.succeed(f"cat {marker}").strip()
      assert marked == "omarchy.menu", (
          f"#1283: the Nixarchy row left no restore marker ({marked!r}); removing "
          "nixarchy-menu later would leave no menu")
      summon_draws("after switching to nixarchy-menu")
      # #1070: nixarchy-menu's own close, so a scripted close never starts voice.
      machine.succeed(on_desktop("omarchy-menu summon install"))
      reply = machine.succeed(on_desktop("omarchy-shell shell call omarchy.menu dismiss '{}'")).strip()
      assert reply == "ok", f"#1070: dismiss answered {reply!r} with nixarchy-menu on; omarchy-menu close would fall back to hide, and to voice"
      click("setup.default.menu.omarchy")
      stock, nix = menus()
      assert stock and not nix, (
          f"#1283: the Omarchy row left omarchy.menu={stock} nixarchy.menu={nix} -- "
          "disabling the clone must restore the stock menu")
      summon_draws("after switching back to Omarchy's menu")
      print("the menu switch goes both ways and always leaves a menu (#1283)")

      machine.succeed("test -c /dev/ntsync")  # #2458

      # ---- nixarchy-apply --detach, against real systemd (#765 PR 3) ---------
      # Not a real switch: this VM is offline and cannot evaluate its flake. A
      # detach at a missing flake still proves the unit, its kept result and its
      # journal; a real unit of the same name proves the refusal.
      def as_user(cmd):
          return ("su omarchy -c 'XDG_RUNTIME_DIR=/run/user/1000 OMARCHY_SHELL_IPC_TIMEOUT=" + f"{scaled(10):g}" + "s"
                  " DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus " + cmd + "'")
      machine.succeed(as_user("NIXARCHY_FLAKE=/nonexistent nixarchy-apply --detach --yes"))
      machine.wait_until_succeeds(
          as_user("systemctl --user show -p Result --value nixarchy-rebuild | grep -qx exit-code"),
          timeout=scaled(60))
      missing_inv = machine.succeed(
          as_user("systemctl --user show -p InvocationID --value nixarchy-rebuild")).strip()
      assert missing_inv, "the missing-flake unit has no InvocationID"
      # Through --log, the panel's own read of the current run (#1209).
      invocation_journal(machine, as_user("nixarchy-apply --log"),
          "does not exist", missing_inv)
      print("a detached apply runs as nixarchy-rebuild, keeps its result, and logs to the journal")
      machine.succeed(as_user("systemctl --user reset-failed nixarchy-rebuild || true"))
      machine.succeed(as_user("systemctl --user stop nixarchy-rebuild || true"))

      # #1037: a checkout on a branch nobody chose. The --detach parent must NOT
      # refuse -- the panel ignores its output, so a refusal there is a click
      # that does nothing -- and the unit must, where the panel can see it.
      g = "${pkgs.git}/bin/git"
      machine.succeed(as_user(
          "rm -rf /tmp/bg /tmp/bg.origin && " + g + " init -q --bare -b main /tmp/bg.origin"
          " && " + g + " clone -q /tmp/bg.origin /tmp/bg 2>/dev/null && cd /tmp/bg"
          " && " + g + " symbolic-ref HEAD refs/heads/main && echo {} > flake.nix"
          " && " + g + " add -A && " + g + " -c user.email=t@t -c user.name=t commit -qm base"
          " && " + g + " push -q origin main && " + g + " remote set-head origin -a"
          " && " + g + " switch -q -c agent/unmerged"))
      def detached_log(env, expected):
          machine.succeed(as_user(env + " NIXARCHY_FLAKE=/tmp/bg nixarchy-apply --detach --yes"))
          machine.wait_until_succeeds(
              as_user("systemctl --user show -p Result --value nixarchy-rebuild | grep -qx exit-code"),
              timeout=scaled(60))
          inv = machine.succeed(
              as_user("systemctl --user show -p InvocationID --value nixarchy-rebuild")).strip()
          assert inv, "the detached unit has no InvocationID"
          # What the panel copies: --log, scoped to this run only (#1209).
          log = invocation_journal(machine, as_user("nixarchy-apply --log"), expected, inv)
          machine.succeed(as_user("systemctl --user reset-failed nixarchy-rebuild || true"))
          machine.succeed(as_user("systemctl --user stop nixarchy-rebuild || true"))
          return log
      log = detached_log("", "refusing to rebuild from 'agent/unmerged'")
      assert "refusing to rebuild from 'agent/unmerged'" in log, (
          "a detached rebuild of a feature branch did not refuse in the unit:\n" + log)
      print("a detached rebuild of a feature branch fails in the unit, with the refusal in its log")
      log = detached_log("ALLOW_BRANCH_DEPLOY=1", "Enabled apps:")
      assert "refusing to rebuild" not in log, (
          "ALLOW_BRANCH_DEPLOY=1 did not reach the detached unit:\n" + log)
      print("ALLOW_BRANCH_DEPLOY=1 reaches the detached unit")

      machine.succeed(as_user("systemd-run --user --unit=nixarchy-rebuild --collect sleep 300"))
      busy = machine.execute(as_user("NIXARCHY_FLAKE=/nonexistent nixarchy-apply --detach --yes"))[0]
      assert busy == 3, f"a detach while nixarchy-rebuild runs exited {busy}, want 3"
      print("a second detached apply is refused while one runs")

      # ---- the rebuild panel, over that running unit (#765 PR 5) -------------
      # The `sleep 300` unit above is still nixarchy-rebuild, so this runs
      # against a rebuild that is, as far as anything here can tell, going on.
      #
      # Asked over IPC, never by OCR: PR 1 found this theme unreadable to the
      # test's OCR and had to stop matching on the dialog's text. A panel drawn
      # in the same palette is no more readable.
      machine.wait_until_succeeds(
          as_user("nixarchy-rebuild-state") + " | grep -q running", timeout=scaled(60))
      print("nixarchy-rebuild-state reads a live unit as running")

      # A row that opens a plugin the machine has not installed, or has not
      # enabled, does nothing at all -- the failure nixarchy-plugin exists to
      # make loud. The precondition is asserted before the action, so "the
      # panel did not open" cannot be read as "the plugin was never there".
      machine.succeed(as_user("nixarchy-plugin --enabled nixarchy.rebuild"))
      machine.succeed(as_user("nixarchy-plugin nixarchy.rebuild"))
      machine.wait_until_succeeds(
          as_user("omarchy-shell nixarchy.rebuild.bar status") + " | grep -q running",
          timeout=scaled(30))
      print("Install > Apply's row opens the rebuild panel over the running unit")

      # ---- the panel's buttons, over IPC (#896) ------------------------------
      # The unit above is still running, so reattach, Open full log and Copy log
      # all have something real to act on. "Opening starts nothing" needs the
      # opposite, and comes after it is cleared.
      #
      # The mechanism first, because everything below rests on it: omarchy-shell
      # wraps `qs ipc call`, which exits 0 on IPC-level errors and writes them to
      # stdout. The wrapper repairs that by matching "Function not found." -- per
      # function name, which is why the panel has a verb per button rather than
      # one invoke(action) whose bad argument would return quietly.
      machine.fail(as_user("omarchy-shell nixarchy.rebuild.bar noSuchVerb"))
      print("an unknown panel verb fails rather than exiting 0")

      # Closing detaches, reopening reattaches. The panel keeps no state of its
      # own -- the unit is the source of truth -- so a regression that cached
      # state would break this and nothing else.
      machine.succeed(as_user("omarchy-shell nixarchy.rebuild.bar close"))
      machine.succeed(as_user("omarchy-shell nixarchy.rebuild.bar open"))
      machine.wait_until_succeeds(
          as_user("omarchy-shell nixarchy.rebuild.bar status") + " | grep -q running",
          timeout=scaled(30))
      print("a reopened panel reattaches to the running rebuild")

      # Open full log in terminal is NOT asserted, and tests/AGENTS.md says why.
      # The assertion written here matched
      # `pgrep -af omarchy-launch-floating-terminal-with-presentation`, and with
      # openInTerminal() gutted it still passed: the pattern is searched across
      # every process in the session, and something else already has one. It was
      # never measuring the button. Proven, not suspected -- the break ran and
      # came back green (#896).

      # Copy log is NOT asserted here, and tests/AGENTS.md says why: the
      # clipboard never matched the journal in two CI runs, while the two
      # assertions around it passed. The suspicion worth checking by hand is
      # that wl-copy's forked daemon does not survive the Quickshell Process
      # that spawned it -- which would make the button itself broken, not the
      # assertion. Dropping the row rather than retrying is the approved
      # fallback (spec, Risks; AGENTS.md §10).

      machine.succeed(as_user("systemctl --user stop nixarchy-rebuild || true"))
      machine.succeed(as_user("systemctl --user reset-failed nixarchy-rebuild || true"))
      machine.wait_until_succeeds(
          as_user("nixarchy-rebuild-state") + " | grep -q idle", timeout=scaled(30))

      # Opening the panel must start NOTHING. Install > Apply used to offer a
      # preview and then ask; a panel that rebuilt on the click would have turned
      # that into a one-click irreversible switch. Every other assertion here
      # still passes if that regressed, which is why this one exists.
      machine.succeed(as_user("omarchy-shell nixarchy.rebuild.bar close"))
      machine.succeed(as_user("omarchy-shell nixarchy.rebuild.bar open"))
      # A regression would need a moment to start the unit. The state must read.
      ready_absent(machine, "a rebuild started by opening the panel",
                   "out=$(" + as_user("nixarchy-rebuild-state") + ") && ! grep -q idle <<<\"$out\"", hold=5)
      machine.succeed(as_user("nixarchy-rebuild-state") + " | grep -q idle")
      print("opening the rebuild panel starts no rebuild")

      # Rebuild now. The VM is offline and cannot evaluate its own flake, so the
      # unit fails quickly -- as #805's own probe relies on. What is proven is
      # that the button STARTED it, never that a rebuild succeeded.
      machine.succeed(as_user("omarchy-shell nixarchy.rebuild.bar rebuild"))
      machine.wait_until_succeeds(
          as_user("systemctl --user show -p LoadState --value nixarchy-rebuild")
          + " | grep -qx loaded", timeout=scaled(60))
      print("Rebuild now starts the nixarchy-rebuild unit")

      # ---- a notification its sender closes leaves the screen (#1032) --------
      # CloseNotification from the app that posted it only forgot the live
      # reference, so a critical card (it never expires) stayed for good. The
      # shell writes live.json (cards on screen) and history.json (closed rows,
      # with closed_reason) under ~/.local/state/omarchy/notifications/, both
      # JSON arrays of rows, in batched writes: so wait for each, never read once.
      assert machine.succeed(as_user("omarchy-shell notifications isDnd")).strip() == "off", (
          "Do Not Disturb is on: no popup would appear, and this block would pass "
          "without testing anything")
      # Earlier blocks leave toasts up; clear them so this one is the only one on
      # screen. dismissAll archives them, and the assertions below name one row.
      machine.succeed(as_user("omarchy-shell notifications dismissAll"))
      state = "/home/omarchy/.local/state/omarchy/notifications"
      jq = "${pkgs.jq}/bin/jq"
      # test -s first: a file not written yet must fail the wait, not throw.
      live_has = ("test -s " + state + "/live.json && " + jq
          + " -e 'any(.[]; .summary == \"close-me-1032\")' " + state + "/live.json")
      nid = machine.succeed(as_user(
          "${pkgs.libnotify}/bin/notify-send -u critical -p -a nixarchy-probe"
          " -- close-me-1032 body")).strip()
      machine.wait_until_succeeds(live_has, timeout=scaled(30))
      machine.succeed(as_user(
          "busctl --user call org.freedesktop.Notifications /org/freedesktop/Notifications"
          " org.freedesktop.Notifications CloseNotification u " + nid))
      # Two waits, not one: a single compound test failed the same way whether
      # the card stayed (the bug) or left without reaching history (the
      # decision reversed), and could not say which. 60 s and 30 s are floors
      # for a loaded runner, not measurements of the shell.
      machine.wait_until_succeeds("! (" + live_has + ")", timeout=scaled(60))
      machine.wait_until_succeeds(
          "test -s " + state + "/history.json && " + jq
          + " -e 'any(.[]; .summary == \"close-me-1032\" and .closed_reason == \"closed\")' "
          + state + "/history.json", timeout=scaled(30))
      print("a critical notification closed by its sender left the screen, into history")

      # A sender default action only needs the key. An --exec hint needs the row,
      # so pass a distinct argument to the command on each row.
      activation_log = "/tmp/notification-activation.log"
      activation_target = "/tmp/notification-activation.sh"
      machine.succeed("printf '%s\\n' " + shlex.quote('echo "$1" >> ' + activation_log)
          + " > " + activation_target)
      activate_key = "omarchy-shell notifications activateKey "
      activation_lease = "omarchy-shell notifications delegate 8000"
      machine.succeed(as_user("omarchy-shell notifications delegate 0"))
      machine.succeed(as_user("omarchy-shell notifications dismissAll"))
      activation_keys = []
      for kind in ("visible", "delegated"):
          summary = "activation-" + kind
          if kind == "delegated":
              assert machine.succeed(as_user(activation_lease)).strip() == "[]", "unexpected queued notifications"
          machine.succeed(as_user(
              "omarchy-notification-send --app-name nixarchy-probe -t 30000 " + summary
              + " --exec ${pkgs.bash}/bin/bash " + activation_target + " " + kind))
          key_filter = " | " + jq + " -er '.[] | select(.summary == \"" + summary + "\") | .key'"
          if kind == "visible":
              key = machine.wait_until_succeeds("cat " + state + "/live.json" + key_filter, timeout=scaled(30)).strip()
          else:
              key = machine.wait_until_succeeds(as_user(activation_lease) + key_filter, timeout=scaled(30)).strip()
              machine.succeed(jq + " -e 'all(.[]; .key != " + json.dumps(key) + ")' " + state + "/live.json")
              assert machine.succeed(as_user("omarchy-shell notifications count")).strip() == "0", (
                  "the delegated key also had a toast")
          assert key and key not in activation_keys, "activation did not get a distinct live key"
          activation_keys.append(key)
          assert machine.succeed(as_user(activate_key + key)).strip() == "ok", kind + " activation"
          machine.wait_until_succeeds("grep -qx " + kind + " " + activation_log, timeout=scaled(30))
          if kind == "visible":
              machine.wait_until_succeeds(
                  jq + " -e 'all(.[]; .key != " + json.dumps(key) + ")' " + state + "/live.json", timeout=scaled(30))
          assert machine.succeed(as_user(activate_key + key)).strip() == "none", kind + " key was still live"
      assert machine.succeed("cat " + activation_log).splitlines() == ["visible", "delegated"]
      machine.succeed(as_user("omarchy-shell notifications delegate 0"))
      print("visible and delegated activations each ran their own argv once")

      # Check the deadline in the QML handler with a fixed order of events. The
      # private offscreen instance drops only the compositor surface, so neither
      # focus events nor an elapsed three-second deadline can clear the old intent.
      urgency_source = "${inputs.omarchy}/shell/plugins/notifications/Service.qml"
      urgency_pin = machine.succeed("test -r " + urgency_source
          + " && { grep -c '^  property double raiseUntil:' " + urgency_source
          + " || test \"$?\" -eq 1; }").strip()
      assert urgency_pin in ("0", "1"), "unexpected urgency declarations in " + urgency_source
      if urgency_pin == "1":
          urgency_qml = """
      import QtQuick
      import Quickshell
      import "plugins/notifications" as Notifications

      ShellRoot {
        Notifications.Service { id: notifications }
        Component.onCompleted: Qt.callLater(function() {
          var invoked = 0
          notifications.refs = { older: { actions: [{ identifier: "default", invoke: function() { invoked++ } }] } }
          if (!notifications.invokeSenderAction("older", "default") || invoked !== 1
              || notifications.raiseUntil <= Date.now()) {
            console.error("the older action did not arm the urgency deadline")
            Qt.exit(1)
            return
          }
          notifications.reserveLive("newer")
          notifications.activate("newer", true)
          if (notifications.raiseUntil !== 0) {
            console.error("newer activation left the older urgency deadline armed")
            Qt.exit(1)
            return
          }
          console.log("newer activation cleared the older urgency deadline")
          Qt.exit(0)
        })
      }
      """
          machine.succeed(
              "set -eu\n"
              "probe=$(mktemp -d /tmp/n1985.XXXXXX)\n"
              "trap 'rm -rf \"$probe\"' EXIT\n"
              "shell=${omarchyPkg}/share/omarchy/shell\n"
              "cd \"$probe\"\n"
              "mkdir -m 700 run home\n"
              "mkdir -p plugins\n"
              "ln -s \"$shell/Commons\" Commons\n"
              "cp -r \"$shell/plugins/notifications\" plugins/\n"
              "sed '/^  Variants {$/,$d' \"$shell/plugins/notifications/Service.qml\" > Service.qml\n"
              "printf '%s\\n' '  Item { id: surfaceVariants; property var instances: [] }' '}' >> Service.qml\n"
              "mv Service.qml plugins/notifications/\n"
              "printf '%s' " + shlex.quote(urgency_qml) + " > shell.qml\n"
              "env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE "
              "HOME=\"$probe/home\" XDG_RUNTIME_DIR=\"$probe/run\" XDG_STATE_HOME=\"$probe/home/state\" "
              "XDG_CONFIG_HOME=\"$probe/home/config\" XDG_CACHE_HOME=\"$probe/home/cache\" "
              "XDG_DATA_HOME=\"$probe/home/data\" QT_QPA_PLATFORM=offscreen "
              "timeout " + f"{scaled(15):g}" + " ${pkgs.dbus}/bin/dbus-run-session -- ${omarchyPkg.quickshell}/bin/qs -p \"$probe\"\n")

      # ---- the companion can take notifications over (#133) -------------------
      # While Nixi's snowflake holds a lease (`delegate <ms>`, renewed over the
      # shell's IPC) an ordinary notification is queued for it instead of popping
      # up; the call prints the queued rows as JSON and clears the queue. The
      # lease is what the companion renews every second, so each poll below also
      # renews it. History still gets the row, a critical one still pops up, and
      # a lapsed lease puts the queued rows back on screen.
      machine.succeed(as_user("omarchy-shell notifications dismissAll"))
      delegate = "omarchy-shell notifications delegate 8000"
      live_mentions = lambda s_: "test -s " + state + "/live.json && grep -q " + s_ + " " + state + "/live.json"
      assert machine.succeed(as_user(delegate)).strip() == "[]", "nothing was queued yet"
      machine.succeed(as_user(
          "${pkgs.libnotify}/bin/notify-send -a teams-for-linux -- delegated-133 hi"))
      # The poll that drains the row prints its key; 30 s is a floor, not a measurement.
      key = machine.wait_until_succeeds(as_user(delegate) + " | " + jq
          + " -e -r '.[] | select(.summary == \"delegated-133\" and .category == \"chat\""
          + " and (has(\"actions\") | not) and (has(\"image\") | not)"
          + " and (has(\"rich\") | not)) | .key'",
          timeout=scaled(30)).strip()
      # In history (batched write: wait), and never on screen.
      machine.wait_until_succeeds(
          "test -s " + state + "/history.json && grep -q delegated-133 " + state + "/history.json",
          timeout=scaled(30))
      machine.fail(live_mentions("delegated-133"))
      # Drained and never shown, its live slot expires like a card's would (else
      # 100 of them would make the shell drop new notifications). One probe, after
      # the deadline (12 s, or the card's own 16 s from quattro 5c7bdc3 on, plus a
      # one-second sweep): activateKey closes a live row, so polling it would
      # pass with expiry broken.
      machine.sleep(20)  # why: one probe after the 17 s at most; polling activateKey closes the row
      assert machine.succeed(as_user("omarchy-shell notifications activateKey " + key)).strip() == "none", \
          "a drained row's live slot never expired"
      # (The lease ran out during that wait: take it again.)
      assert machine.succeed(as_user(delegate)).strip() == "[]", "nothing was queued while it lapsed"
      # Give-back: a row the companion took but could not show pops up when it asks
      # (showKey). History has it already, so it is counted on screen, not in live.json.
      machine.succeed(as_user("omarchy-shell notifications dismissAll"))
      machine.succeed(as_user(
          "${pkgs.libnotify}/bin/notify-send -a teams-for-linux -- giveback-133 hi"))
      back = machine.wait_until_succeeds(as_user(delegate) + " | " + jq
          + " -e -r '.[] | select(.summary == \"giveback-133\") | .key'", timeout=scaled(30)).strip()
      assert machine.succeed(as_user("omarchy-shell notifications showKey " + back)).strip() == "ok"
      machine.wait_until_succeeds(
          "test \"$(" + as_user("omarchy-shell notifications count") + ")\" -ge 1", timeout=scaled(30))
      machine.succeed(as_user("omarchy-shell notifications dismissAll"))
      # Lapse: a lease, a row nobody collects, and the row appears as a popup.
      # Long enough that the row is queued first, not shown because the lease was already gone.
      # The patch caps a lease at 10 s, so the lease and the hold inside it stay unscaled.
      machine.succeed(as_user("omarchy-shell notifications delegate 8000"))
      machine.succeed(as_user(
          "${pkgs.libnotify}/bin/notify-send -a teams-for-linux -- lapse-133 hi"))
      # live.json is a batched write: give a popup time to land.
      ready_absent(machine, "a lapse-133 popup while its lease holds", live_mentions("lapse-133"), hold=3, scale=False)
      machine.sleep(5)  # why: the 8 s lease has to lapse; the time is the point
      machine.wait_until_succeeds(live_mentions("lapse-133"), timeout=scaled(30))
      machine.succeed(as_user("omarchy-shell notifications dismissAll"))
      # A sender's update replaces its queued row (one row, the new text), and a row
      # its sender withdraws before the companion polls never reaches it.
      assert machine.succeed(as_user(delegate)).strip() == "[]", "the lapse left nothing queued"
      nid = machine.succeed(as_user(
          "${pkgs.libnotify}/bin/notify-send -p -a teams-for-linux -- upd-133-old hi")).strip()
      machine.succeed(as_user(
          "${pkgs.libnotify}/bin/notify-send -r " + nid + " -a teams-for-linux -- upd-133-new hi"))
      gone = machine.succeed(as_user(
          "${pkgs.libnotify}/bin/notify-send -p -a teams-for-linux -- gone-133 hi")).strip()
      machine.succeed(as_user(
          "${pkgs.glib.bin}/bin/gdbus call --session --dest org.freedesktop.Notifications"
          + " --object-path /org/freedesktop/Notifications"
          + " --method org.freedesktop.Notifications.CloseNotification " + gone))
      for_companion = machine.succeed(as_user(delegate) + " | " + jq + " -c '[.[] | .summary]'").strip()
      assert for_companion == '["upd-133-new"]', "queued for the companion: " + for_companion
      machine.succeed(as_user("omarchy-shell notifications dismissAll"))
      # A critical one keeps its popup even under a lease.
      machine.succeed(as_user(delegate))
      machine.succeed(as_user(
          "${pkgs.libnotify}/bin/notify-send -u critical -a teams-for-linux -- crit-133 x"))
      machine.wait_until_succeeds(live_mentions("crit-133"), timeout=scaled(30))
      # #1558: one with a named action keeps its card, since the companion can
      # only fire "default"; a plain one in the same lease is still handed over.
      # -A waits for a reply, so it is backgrounded with every fd redirected.
      machine.succeed(as_user(delegate))
      machine.succeed(as_user(
          "${pkgs.libnotify}/bin/notify-send -t 3000 -a teams-for-linux -A more=More -- actions-1558 hi"
          + " >/dev/null 2>&1 </dev/null &"))
      machine.wait_until_succeeds(live_mentions("actions-1558"), timeout=scaled(30))
      machine.succeed(as_user(
          "${pkgs.libnotify}/bin/notify-send -a teams-for-linux -- plain-1558 hi"))
      for_companion = machine.wait_until_succeeds(as_user(delegate) + " | " + jq
          + " -e -c '[.[] | .summary] | select(index(\"plain-1558\"))'", timeout=scaled(30)).strip()
      assert "actions-1558" not in for_companion, "a row with buttons went to the companion: " + for_companion
      machine.succeed(as_user("omarchy-shell notifications delegate 0"))
      machine.succeed(as_user("omarchy-shell notifications dismissAll"))
      print("a notification is queued for the companion under a lease, and pops up when it lapses")

      # Rich leases carry sender actions. The plain lease above keeps the old
      # no-buttons contract; switch back to it here with a fresh sender.
      rich = "omarchy-shell notifications delegateRich 8000"
      assert machine.succeed(as_user(rich)).strip() == "[]"
      machine.succeed(as_user(
          "${pkgs.libnotify}/bin/notify-send -a teams-for-linux -A more=More -- rich-214 hi"
          + " >/tmp/rich-214-action 2>/tmp/rich-214-error </dev/null &"))
      rich_key = machine.wait_until_succeeds(as_user(rich) + " | " + jq
          + " -e -r '.[] | select(.summary == \"rich-214\" and .actions == [{\"id\":\"more\",\"text\":\"More\"}]"
          + " and .image == \"\" and .rich == \"hi\") | .key'",
          timeout=scaled(30)).strip()
      assert machine.succeed(as_user("omarchy-shell notifications invokeKey " + rich_key + " unknown")).strip() == "none"
      assert machine.succeed(as_user("omarchy-shell notifications invokeKey missing-214 more")).strip() == "none"
      # The hand-over, rather than the most recent lease renewal, starts this clock. No -t: the
      # row's own duration must not mask the 30 s hold (the plain floor is 12 s).
      machine.sleep(20)  # why: 20 s into the 30 s hold; an early probe would not test the hold
      assert machine.succeed(as_user("omarchy-shell notifications invokeKey " + rich_key + " more")).strip() == "ok"
      machine.wait_until_succeeds("test -s /tmp/rich-214-action && grep -qx more /tmp/rich-214-action", timeout=scaled(30))
      assert machine.succeed(as_user("omarchy-shell notifications invokeKey " + rich_key + " more")).strip() == "none"

      machine.succeed(as_user("omarchy-shell notifications dismissAll"))
      assert machine.succeed(as_user(delegate)).strip() == "[]"
      machine.succeed(as_user(
          "${pkgs.libnotify}/bin/notify-send -t 30000 -a teams-for-linux -A more=More -- plain-214 hi"
          + " >/dev/null 2>&1 </dev/null &"))
      machine.wait_until_succeeds(live_mentions("plain-214"), timeout=scaled(30))
      assert machine.succeed(as_user(delegate)).strip() == "[]", "a plain lease took a buttoned row"
      machine.succeed(as_user("omarchy-shell notifications dismissAll"))

      assert machine.succeed(as_user(rich)).strip() == "[]"
      machine.succeed(as_user(
          "${pkgs.libnotify}/bin/notify-send -t 30000 -a teams-for-linux"
          " -A one=One -A two=Two -A three=Three -A four=Four -- four-214 hi"
          + " >/dev/null 2>&1 </dev/null &"))
      machine.wait_until_succeeds(live_mentions("four-214"), timeout=scaled(30))
      assert machine.succeed(as_user(rich)).strip() == "[]", "four actions were handed over"
      machine.succeed(as_user("omarchy-shell notifications dismissAll"))

      # This hint gives the shell an argv button, which must stay on its own card.
      machine.succeed(as_user(
          "${pkgs.libnotify}/bin/notify-send -a teams-for-linux"
          " -h \"string:omarchy-actions:[{\\\"label\\\":\\\"Run\\\",\\\"argv\\\":[\\\"true\\\"]}]\""
          " -- exec-214 hi"))
      machine.wait_until_succeeds(live_mentions("exec-214"), timeout=scaled(30))
      assert machine.succeed(as_user(rich)).strip() == "[]", "execActions were handed over"
      machine.succeed(as_user("omarchy-shell notifications delegate 0"))
      machine.succeed(as_user("omarchy-shell notifications dismissAll"))
      print("rich leases carry named actions, keep argv buttons local, and hold a live sender for 30 seconds")

      # ---- the text window holds in quiet mode (#1663) ------------------------
      # Quiet mode writes history without a card, through the same retain() as
      # every other path: the 6 newest rows keep their text, the older ones do not.
      machine.succeed(as_user("omarchy-shell notifications setDnd on"))
      assert machine.succeed(as_user("omarchy-shell notifications isDnd")).strip() == "on"
      machine.succeed(as_user("omarchy-shell notifications dismissAll"))
      machine.wait_until_succeeds(
          "test \"$(" + as_user("omarchy-shell notifications count") + ")\" = 0", timeout=scaled(30))
      keys220 = {}
      for i220 in range(1, 9):
          machine.succeed(as_user(
              "${pkgs.libnotify}/bin/notify-send -a nixarchy-probe -- hist-220-" + str(i220) + " body-" + str(i220)))
          machine.wait_until_succeeds(
              "test -s " + state + "/history.json && test \"$(" + jq + " -r '.[0].summary' "
              + state + "/history.json)\" = hist-220-" + str(i220), timeout=scaled(30))
          keys220[i220] = machine.succeed(
              jq + " -r '.[0].key' " + state + "/history.json").strip()
      for i220 in range(3, 9):
          machine.succeed(
              jq + " -e --arg k " + shlex.quote(keys220[i220])
              + " 'any(.[]; .key == $k and .summary != \"\" and .body != \"\")' " + state + "/history.json")
      for i220 in (1, 2):
          machine.succeed(
              jq + " -e --arg k " + shlex.quote(keys220[i220])
              + " 'any(.[]; .key == $k and .summary == \"\" and .body == \"\" and .rawBody == \"\""
              + " and .execArgv == \"\" and .execActions == \"\" and .closed_reason != \"\")' "
              + state + "/history.json")
      machine.succeed(as_user("omarchy-shell notifications setDnd off"))
      machine.wait_until_succeeds(
          "test \"$(" + as_user("omarchy-shell notifications isDnd") + ")\" = off", timeout=scaled(30))
      print("quiet mode keeps text on the newest 6 history rows only (#1663)")

      # ---- the replay shows the rows that have text (#1663) -------------------
      # replayCount reads Store.HISTORY_TEXT_ROWS; here it has to resolve to 6.
      machine.succeed(as_user("omarchy-shell notifications dismissAll"))
      machine.succeed(as_user("omarchy-shell notifications showHistory"))
      machine.wait_until_succeeds(
          "test \"$(" + as_user("omarchy-shell notifications count") + ")\" = 6", timeout=scaled(30))
      ready_absent(machine, "the replay leaving 6 cards",
                   "n=$(" + as_user("omarchy-shell notifications count") + ") && test \"$n\" != 6", hold=2)
      assert machine.succeed(as_user("omarchy-shell notifications count")).strip() == "6", (
          "the replay did not stay at 6 cards")
      machine.succeed(as_user("omarchy-shell notifications dismissAll"))
      # Since boot: the binding runs when the component loads, so a cursor taken
      # just before the replay would miss a failure to resolve it.
      seed220_journal = machine.succeed("journalctl -b -t omarchy-shell -o cat --no-pager")
      seed220_bad = [l for l in seed220_journal.splitlines()
                     if re.search(r"notifications/Service\.qml.*(Unable to assign|HISTORY_TEXT_ROWS)", l)]
      assert not seed220_bad, "replayCount did not resolve: " + "\n".join(seed220_bad)
      print("the replay shows 6 cards and the shell logged no binding error (#1663)")

      # ---- power ----------------------------------------------------------
      # omarchy-powerprofiles-set autodetect reads this exact property, and it
      # reads it as `2>/dev/null` with a fallback: with no UPower the call fails
      # silently and every machine looks like it is on AC forever. So assert the
      # call succeeds, not that a unit is running -- UPower is DBus-activated,
      # so an activatable name is the whole contract.
      onbattery = machine.succeed(
          "busctl get-property org.freedesktop.UPower /org/freedesktop/UPower "
          "org.freedesktop.UPower OnBattery").strip()
      print(f"UPower OnBattery -> {onbattery}")
      assert onbattery.startswith("b "), (
          f"UPower did not answer on DBus (got {onbattery!r}); "
          "omarchy-powerprofiles-set autodetect would silently assume AC.")

      # The VM has no battery, so `false` is the correct answer here. This
      # asserts the channel works, not the value -- a real charge state can only
      # be checked on hardware.
      machine.succeed("powerprofilesctl get")

      # ---- theme reaches GTK ----------------------------------------------
      # The default theme is dark. Everything below is what carries that fact out
      # of Omarchy's own state and into apps it does not own, and every step of it
      # was silently broken: the schemas gsettings writes are installed but were
      # not on XDG_DATA_DIRS, so `gsettings set` was a no-op and a dark desktop
      # came up with light GTK apps and a light Chromium.
      #
      # Nothing is run by hand here on purpose -- login alone must be enough.
      user = ("su omarchy -c 'export XDG_RUNTIME_DIR=/run/user/1000 "
              "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus; %s'")

      mode = machine.succeed(
          user % "omarchy-theme-color --file "
                 "$HOME/.local/state/omarchy/current/theme/colors.toml mode").strip()
      assert mode == "dark", f"the default theme is not dark any more (got {mode!r})"

      machine.wait_until_succeeds(
          user % "gsettings get org.gnome.desktop.interface color-scheme"
                 " | grep -q prefer-dark")

      scheme = machine.succeed(
          user % "gsettings get org.gnome.desktop.interface color-scheme").strip()
      gtk = machine.succeed(
          user % "gsettings get org.gnome.desktop.interface gtk-theme").strip()
      icons = machine.succeed(
          user % "gsettings get org.gnome.desktop.interface icon-theme").strip()
      print(f"color-scheme {scheme} / gtk-theme {gtk} / icon-theme {icons}")

      # "No schemas installed" is what this returned before gsettings-desktop-schemas
      # was reachable, and gsettings exits 0 while saying it.
      assert "prefer-dark" in scheme, f"GTK was not told the theme is dark: {scheme}"

      # Adwaita-dark is not built into GTK 3; it comes from gnome-themes-extra. With the theme
      # engine's GTK target on, as on a host that names its user, the engine's adw-gtk3 applies.
      gtk_expected = "${
        if
          nodes.machine.programs.nixarchyThemeEngine.enable
          && nodes.machine.programs.nixarchyThemeEngine.targets.gtk
        then
          "adw-gtk3-dark"
        else
          "Adwaita-dark"
      }"
      assert gtk_expected in gtk, f"gtk-theme is {gtk}, expected {gtk_expected}"
      machine.succeed(f"test -d /run/current-system/sw/share/themes/{gtk_expected}")

      # Every theme names a Yaru variant, so the name must resolve to a real dir.
      theme_name = icons.strip("'")
      machine.succeed(f"test -d /run/current-system/sw/share/icons/{theme_name}")

      # What Chromium actually reads for BrowserColorScheme "device": 1 is
      # prefer-dark, and 0 -- "no preference" -- is what it read before, which
      # Chromium renders as light.
      portal = machine.succeed(
          user % ("busctl --user call org.freedesktop.portal.Desktop "
                  "/org/freedesktop/portal/desktop org.freedesktop.portal.Settings "
                  "ReadOne ss org.freedesktop.appearance color-scheme")).strip()
      print(f"portal color-scheme -> {portal}")
      assert portal == "v u 1", (
          f"the settings portal reports {portal!r}, not dark; Chromium and every "
          "other portal-reading app will come up light.")

      # ---- cursor and seeded configs --------------------------------------
      # Omarchy sets a cursor size but no cursor theme, so Hyprland fell back to
      # its own pointer and never followed a theme.
      cursor = machine.succeed(
          user % "gsettings get org.gnome.desktop.interface cursor-theme").strip()
      print(f"cursor-theme {cursor}")
      assert "Bibata" in cursor, f"cursor theme is {cursor}, not Bibata"
      # The dark default theme must get the white half of the pair.
      assert "Ice" in cursor, f"a dark theme should use Bibata-Modern-Ice, got {cursor}"
      machine.succeed(f"test -d /run/current-system/sw/share/icons/{cursor.strip(chr(39))}/cursors")

      # Change from Ice to Classic after login. Reading the login-time value
      # would pass a check that never updates a newly launched client.
      machine.succeed("install -d -o omarchy -g users /home/omarchy/cursor-probe-bin")
      machine.succeed(
          "printf '%s\\n' '#!/run/current-system/sw/bin/bash' 'echo light'"
          " > /home/omarchy/cursor-probe-bin/omarchy-theme-color; "
          "chmod 755 /home/omarchy/cursor-probe-bin/omarchy-theme-color")
      machine.succeed(on_desktop(
          "PATH=/home/omarchy/cursor-probe-bin:$PATH omarchy-cursor-set >/dev/null"))
      machine.succeed(
          "printf '%s\\n' 'hl.exec_cmd(\"printenv XCURSOR_THEME > "
          "/home/omarchy/cursor-theme-from-compositor\")'"
          " > /home/omarchy/cursor-probe.lua")
      machine.succeed(on_desktop(
          "hyprctl eval \"$(cat /home/omarchy/cursor-probe.lua)\""))
      machine.wait_until_succeeds("test -s /home/omarchy/cursor-theme-from-compositor")
      new_cursor = machine.succeed("cat /home/omarchy/cursor-theme-from-compositor").strip()
      assert new_cursor == "Bibata-Modern-Classic", (
          f"new compositor-launched client inherited {new_cursor!r}, not Classic")
      print("new compositor-launched client receives changed XCURSOR_THEME")

      # config/ was seeded in full, not just hypr and omarchy. These are the
      # three the manual points users at, and each was missing.
      machine.succeed("test -s /home/omarchy/.config/starship.toml")
      machine.succeed("test -s /home/omarchy/.config/tmux/tmux.conf")
      machine.succeed("test -s /home/omarchy/.config/foot/foot.ini")
      machine.succeed("su - omarchy -c '! command -v mise'")
      machine.succeed("test ! -e /etc/mise")
      closure = machine.succeed("nix-store -qR /run/current-system")
      assert "-mise-" not in closure, "mise is in the closure"

      # Agent skills, linked into all four agent homes by the activation script
      # in modules/home.nix rather than by omarchy-provision-user.
      #
      # provision-user does this too, and is guarded by a finalize-user marker, so
      # it runs once in a machine's life. That is fine on Arch, where the skill
      # directory is a fixed path overwritten in place, and wrong here: every bump
      # moves the package to a new store path, so a once-only link keeps pointing
      # at the previous one. A machine that took the omarchy -> nixarchy rename
      # went on serving the old Arch skill from a path nothing would update again,
      # which is what this asserts against.
      #
      # The names matter as much as the links: an agent keys on the directory
      # name, so `omarchy` still being here would mean the rename never reached
      # the only place it is read.
      # quattro e4635a4 renamed diagnose-crash to omarchy-diagnose-crash; take the
      # name from the script that opens it, so the link it needs is the one asserted.
      crash_skill = machine.succeed(
          "grep -oE 'agents/skills/(omarchy-)?diagnose-crash/SKILL.md' "
          "$(readlink -f /run/current-system/sw/bin/omarchy-agent-crash)").split("/")[2]
      skills = ["nixarchy", "nixos", "nixos-gpu", "nixos-ai",
                "nixos-services", "nixos-secrets", "nixos-performance",
                "nixos-security", "nixos-doctor", "nixos-config-repo",
                "devenv", crash_skill, "ai-mirror"]
      for home in [".agents/skills", ".claude/skills", ".pi/agent/skills"]:
          for skill in skills:
              machine.succeed(f"test -L /home/omarchy/{home}/{skill}")
              # -e follows the link: a link into a store path that is not in this
              # closure would pass -L and fail here, which is the stale case.
              machine.succeed(f"test -e /home/omarchy/{home}/{skill}/SKILL.md")
          machine.fail(f"test -e /home/omarchy/{home}/omarchy")
      print("agent skills linked into all three agent homes, under the new names")

      # And not into ~/.codex/skills: Codex reads ~/.agents/skills too and does not
      # merge same-named skills, so a link here listed each one twice. This covers
      # both writers, the activation loop and the patched provision-user.
      for skill in skills:
          machine.fail(f"test -e /home/omarchy/.codex/skills/{skill}")
      print("no agent skills in ~/.codex/skills")

      # The config-repo nudge, and the three ways it is supposed to stay silent.
      #
      # The hook is the whole delivery mechanism: default/hypr/autostart.lua ends
      # startup with `omarchy-hook post-boot`, which runs everything in this
      # directory. Without the file there is no nudge at all, and nothing else in
      # this test would notice.
      machine.succeed(
          "test -x /home/omarchy/.config/omarchy/hooks/post-boot.d/config-repo")

      # Every notification it can send must stand behind a check that decided to
      # send it. A hook that notifies unconditionally is the failure mode this
      # whole design exists to avoid, and it looks identical to a working one
      # until it annoys someone.
      #
      # Asserted by ordering rather than by matching the line, because there are
      # two conditions now and each has its own message: the first push is a
      # different thing to say than the fortnight of changes that piled up after
      # it. A grep for one exact line would pass while the second notification
      # fired unguarded.
      hook = machine.succeed(
          "cat /home/omarchy/.config/omarchy/hooks/post-boot.d/config-repo")
      sends = [i for i in range(len(hook)) if hook.startswith("omarchy-notification-send", i)]
      assert len(sends) == 2, f"expected two notifications in the hook, found {len(sends)}"
      guards = ("nixarchy-config-repo --check;", "nixarchy-config-repo --check-drift;")
      for guard, send in zip(guards, sends):
          assert guard in hook and hook.index(guard) < send, (
              f"a notification is sent before `{guard.strip()}` decided it should be")
      print("both post-boot notifications stand behind a check")

      # ...and the OTHER notification, the welcome one, stops coming back.
      #
      # That assertion above reads the hook's SHAPE -- each send sits behind a
      # guard. It cannot see whether a guard ever becomes true, and #278 was
      # exactly that failure: omarchy-provision-first-run marks itself done only
      # when EVERY step succeeded, two user units can never exist on NixOS, so
      # the marker was never written and first-run ran again at every login. A
      # welcome notification on every boot, for the life of the machine.
      #
      # Nothing checked it. There is no test in this repo that boots twice, so
      # the fix shipped verified only by reading the code that was changed.
      #
      # This checks the property WITHOUT a second boot, which would double the
      # cost of the most expensive check here: the marker is what a second login
      # consults, so asserting the marker exists and that a re-run declines is
      # the same question asked cheaply.
      #
      # Red before green: on the pre-#278 tree this fails on the first assertion,
      # because the marker is precisely what never got written.
      machine.succeed("su - omarchy -c 'omarchy-done check first-run-user'")
      machine.succeed("test -f /home/omarchy/.local/state/omarchy/done/superwhisper-notice")
      machine.fail("su - omarchy -c 'command -v superwhisper'")
      machine.fail("test -e /home/omarchy/.config/systemd/user/superwhisper.service")
      machine.fail("su - omarchy -c 'systemctl --user cat superwhisper.service'")
      # Run the installed first-run script twice with a selected, missing backend.
      # The stub records delivery, while the marker proves the second run is silent.
      machine.succeed("mkdir -p /tmp/sw-notice/bin /tmp/sw-notice/config/omarchy/defaults /tmp/sw-notice/state")
      machine.succeed("printf '%s\\n' '#!/bin/sh' 'printf x >> /tmp/sw-notice/calls' > /tmp/sw-notice/bin/omarchy-notification-send && chmod +x /tmp/sw-notice/bin/omarchy-notification-send")
      machine.succeed("printf '%s\\n' superwhisper > /tmp/sw-notice/config/omarchy/defaults/dictation")
      notice = ("HOME=/tmp/sw-notice XDG_CONFIG_HOME=/tmp/sw-notice/config "
                "XDG_STATE_HOME=/tmp/sw-notice/state PATH=/tmp/sw-notice/bin:/run/current-system/sw/bin "
                "bash " + tree + "/install/user/first-run/${
                  if builtins.pathExists "${omarchyPkg.src}/install/user/first-run/dictation.sh" then
                    "dictation"
                  else
                    "superwhisper"
                }.sh")
      machine.succeed(notice)
      machine.succeed(notice)
      machine.succeed("test -f /tmp/sw-notice/state/omarchy/done/superwhisper-notice && test $(wc -c < /tmp/sw-notice/calls) -eq 1")
      print("first-run wrote its completion marker")

      # And the marker is USED, not merely present. A machine that records
      # completion and re-provisions anyway would pass the line above.
      again = machine.succeed(
          "su - omarchy -c 'omarchy-provision-first-run 2>&1'")
      assert "already complete" in again, (
          "a second first-run did not decline; the welcome notification would "
          f"fire again on every login. It said:\n{again}")
      print("a second first-run declines, so the welcome notification is once-only")

      # Silence, gate zero: nixarchy did not write this machine.
      #
      # This VM imports nixosModules.nixarchy into a configuration of its own and
      # never touches installer/host.nix -- it IS a Mode A machine, which makes it
      # the right place to assert this and the reason the two gates below had to
      # be rearranged. The ownership question is asked before either of them, so
      # without the fixture further down they would both have gone on passing
      # while testing nothing at all.
      machine.fail("test -e /etc/nixarchy/managed")
      machine.fail("su - omarchy -c 'nixarchy-config-repo --check'")
      refusal = machine.fail("su - omarchy -c 'nixarchy-config-repo' 2>&1")
      assert "not one Nixarchy wrote" in refusal, (
          "the command did not refuse a configuration nixarchy does not own; "
          f"it said: {refusal}")
      assert "nixos-config-repo" in refusal, (
          "the refusal names no way for the user to do it themselves")
      print("config-repo refuses, and nudges nobody, on a machine nixarchy did not write")

      # And now the fixture that makes the rest of this block reachable: the
      # marker as a real machine would carry it. Written by hand rather than by
      # setting programs.nixarchy.installerManaged, because this VM has to stay a
      # Mode A machine for the assertions above -- and because installer/host.nix
      # is the only configuration allowed to set that option, which is itself
      # asserted in tests/options.nix.
      machine.succeed("mkdir -p /etc/nixarchy && touch /etc/nixarchy/managed")

      # Silence, gate one: no default agent. Omarchy deliberately ships without
      # one, so this is the state of every machine whose owner has not finished
      # setting up -- exactly who must not be interrupted. /etc/nixos here is a
      # bare directory (activationScripts.testFlakeDir), so there is genuinely
      # something to nudge about; the agent gate is the only reason it is quiet,
      # which is what makes this an honest test of that gate.
      machine.succeed("su - omarchy -c 'test -z \"$(omarchy-default-agent)\"'")
      machine.fail("su - omarchy -c 'nixarchy-config-repo --check'")
      print("config-repo nudge stays silent until an agent is set up")

      # Silence, gate two: a configuration already in git with a remote. Nothing
      # here is left for the nudge to offer, and asking anyway is how a user
      # learns to dismiss Nixarchy's notifications without reading them.
      #
      # Checked against a repo of its own rather than /etc/nixos, so the assertion
      # is about the detection and not about what the installer happens to leave
      # behind. The done marker is removed first: --check short-circuits on it,
      # which would let this pass without testing anything.
      machine.succeed("su - omarchy -c 'rm -f ~/.local/state/omarchy/done/config-repo'")
      machine.succeed(
          "su - omarchy -c '"
          "mkdir -p ~/donerepo && cd ~/donerepo && "
          "git init -q && git config user.email t@example.com && "
          "git config user.name Test && "
          "echo \"{ }\" > flake.nix && git add -A && git commit -qm init && "
          "git remote add origin https://example.com/x.git'")
      machine.fail(
          "su - omarchy -c 'NIXARCHY_FLAKE=$HOME/donerepo nixarchy-config-repo --check'")

      # And having decided that, it says so permanently: a machine that arrived
      # already in git costs its owner zero notifications, on this boot and every
      # one after it.
      machine.succeed(
          "su - omarchy -c 'test -f ~/.local/state/omarchy/done/config-repo'")
      print("config-repo nudge marks itself done on an already-published config")

      # bin/omarchy-agent-crash reads this path literally, so the rename must
      # never reach it: the skill it names has to be one the agents are given.
      machine.succeed(f"test -f /home/omarchy/.agents/skills/{crash_skill}/SKILL.md")

      # btop.conf asks for a theme literally named "current"; without the link
      # btop starts with no theme at all.
      machine.succeed("test -L /home/omarchy/.config/btop/themes/current.theme")
      machine.succeed("test -s /home/omarchy/.config/btop/themes/current.theme")

      # btop.theme is rendered from default/themed/*.tpl, and nothing was: the
      # first-run theme-set ran without the package on PATH, so every sibling it
      # calls by bare name was silently not found. foot.ini and gum_env.lua come
      # from the same pass, so they stand in for the rest of it.
      for generated in ${builtins.toJSON themedFiles}:
          machine.succeed(
              f"test -s /home/omarchy/.local/state/omarchy/current/theme/{generated}")


      # ---- the shell chain, in zsh -----------------------------------------
      # Omarchy's aliases and functions are a bash rc chain upstream; a zsh user
      # got none of them. Asserted by running zsh the way a login shell would,
      # rather than by checking a file exists somewhere.
      # Double quotes inside: the `user` template wraps its argument in su -c
      # '...', so a single quote here closes it early and su runs something
      # else entirely.
      zsh_probe = (
          'zsh -ic "type tdl >/dev/null 2>&1 && echo HAVE_TDL; '
          'type compress >/dev/null 2>&1 && echo HAVE_COMPRESS; '
          'alias ls >/dev/null 2>&1 && echo HAVE_LS_ALIAS" 2>&1')
      shell_out = machine.succeed(user % zsh_probe)
      print(f"zsh: {shell_out.split()}")
      assert "HAVE_TDL" in shell_out, (
          f"the tmux layout functions did not reach zsh: {shell_out}")
      assert "HAVE_COMPRESS" in shell_out, (
          f"Omarchy's functions did not reach zsh: {shell_out}")
      assert "HAVE_LS_ALIAS" in shell_out, (
          f"Omarchy's aliases did not reach zsh: {shell_out}")

      # fish gets the same names, by a different route: it cannot source any of
      # upstream's files, so its rc derives them from the same bash instead --
      # the functions stay bash implementations behind a fish wrapper.
      # Written to a file rather than passed inline. Three of these probes have
      # now been broken by the same thing: the `user` template wraps its
      # argument in su -c '...', and any single quote in a fish or zsh one-liner
      # closes it early and runs something else entirely.
      machine.succeed(
          "cat > /tmp/fish-probe.fish <<'PROBE'\n"
          "functions -q compress; and echo HAVE_COMPRESS\n"
          "functions -q tdl; and echo HAVE_TDL\n"
          "alias | string match -q '*cd ..*'; and echo HAVE_ALIASES\n"
          "test -n \"$BAT_THEME\"; and echo HAVE_ENV\n"
          "PROBE\n")
      fish_out = machine.succeed(
          user % "fish -i -c \"source /tmp/fish-probe.fish\" 2>&1")
      print(f"fish: {fish_out.split()}")
      for marker in ["HAVE_COMPRESS", "HAVE_TDL", "HAVE_ALIASES", "HAVE_ENV"]:
          assert marker in fish_out, f"{marker} missing from fish: {fish_out}"

      # A wrapper that only defines the name is worthless -- run one and check
      # it reaches upstream's bash implementation.
      ran = machine.succeed(
          user % 'fish -i -c "compress" 2>&1 || true')
      # Upstream's function runs tar, or from f327c2d on asks for a name first (#2432).
      assert "tar" in ran or "Usage: compress" in ran, (
          f"the fish wrapper did not reach the bash implementation: {ran}")

      # And the same in bash, which must not have regressed.
      bash_out = machine.succeed(
          user % 'bash -ic "type tdl >/dev/null 2>&1 && echo HAVE_TDL" 2>&1')
      assert "HAVE_TDL" in bash_out, f"bash regressed: {bash_out}"

      # ---- Arch package names get nixpkgs answers --------------------------
      # Every omarchy-install-* script routes through omarchy-pkg-add, so this is
      # the one place that decides whether an Install row is useful or a dead
      # end. Asserted in a real session rather than by running the binary on a
      # workstation: what matters is that the table and fontconfig are reachable
      # from where the menu actually calls it.
      advice = machine.succeed(user % "omarchy-pkg-add ttf-firacode-nerd 2>&1 || true")
      print(advice)
      assert "nerd-fonts.fira-code" in advice, "font not mapped to nixpkgs"
      assert "fonts.packages" in advice, (
          "a font in environment.systemPackages installs and is still not found "
          "by fontconfig, so the advice has to name the right option")

      # The app half of the table is generated from data/apps.nix.
      advice = machine.succeed(user % "omarchy-pkg-add php 2>&1 || true")
      assert "nixarchy-app-enable php" in advice, f"php not answered as an app: {advice}"

      # PHP extensions are not packages to add beside PHP.
      advice = machine.succeed(user % "omarchy-pkg-add xdebug 2>&1 || true")
      assert "withExtensions" in advice, f"xdebug not answered as an extension: {advice}"

      # And a name nothing maps still gets the generic answer rather than a
      # traceback.
      advice = machine.succeed(
          user % "omarchy-pkg-add some-unmapped-thing 2>&1 || true")
      assert "search.nixos.org" in advice, advice

      # ---- bluetooth --------------------------------------------------------
      # The bar's Bluetooth widget and both omarchy-bluetooth-* commands talk to
      # org.bluez, and nothing here was enabling the service -- the same shape as
      # UPower: tools installed, daemon not.
      #
      # What is asserted is the configuration, not a running daemon. This VM has
      # no radio, so bluetooth.service skips itself on
      # ConditionPathIsDirectory=/sys/class/bluetooth and org.bluez can never
      # appear. Waiting for the bus here would be waiting for hardware, and
      # dropping the check to make it pass would leave the actual bug -- the
      # service never being enabled -- untested again.
      machine.succeed("systemctl is-enabled bluetooth.service")

      # And why it is not running: no radio. Checked as the absence of the
      # directory the unit conditions on, not by looking for the "skipped"
      # message -- systemd logs that only when something tries to start the
      # unit, so on a run where nothing does, grepping for it finds nothing and
      # proves nothing.
      #
      # If this ever fails, the VM has grown Bluetooth and the assertion above
      # should become the stronger one: that org.bluez answers.
      machine.succeed("test ! -d /sys/class/bluetooth")
      print("bluetooth.service enabled; inert here only for having no radio")

      # ---- the browser accent -----------------------------------------------
      # Chromium reads policy only from /etc/<browser>/policies/managed, so
      # upstream's script skipped it on NixOS and the accent never applied.
      # Asserted on the file it writes, not on the directory existing.
      machine.succeed("test -d /etc/chromium/policies/managed")
      user_theme = machine.succeed(user % "omarchy-theme-set-browser 2>&1 || true")
      machine.wait_until_succeeds("test -s /etc/chromium/policies/managed/color.json")
      policy = machine.succeed("cat /etc/chromium/policies/managed/color.json")
      print(f"chromium policy: {policy.strip()}")
      assert "BrowserThemeColor" in policy, policy

      # The colour has to be the current theme's, not the script's fallback
      # grey -- writing #1c2027 for every theme would satisfy a weaker check.
      expected = machine.succeed(
          "cat /home/omarchy/.local/state/omarchy/current/theme/chromium.theme"
          " 2>/dev/null || true").strip()
      if expected:
          r, g, b = (int(x) for x in expected.split(","))
          assert f"#{r:02x}{g:02x}{b:02x}" in policy.lower(), (
              f"policy has the fallback colour, not the theme's: {policy}")
          print(f"accent matches the theme: {expected}")

      # ---- Chromium's seeded flags and native hosts (#1491) -------------------
      # nixpkgs' chromium wrapper ignores ~/.config/chromium-flags.conf, so the
      # extensions it names never loaded; and hosts registered at a store path
      # dangle after a GC. Asserted on what Chromium actually runs: the policy
      # file, the host manifests, and the extensions' service workers.
      machine.succeed("test -s /etc/chromium/policies/managed/omarchy.json")
      for manifest in ("com.omarchy.copy_url", "com.omarchy.ytdlp"):
          f = f"/home/omarchy/.config/chromium/NativeMessagingHosts/{manifest}.json"
          host = machine.succeed(f"${pkgs.jq}/bin/jq -r .path {f}").strip()
          assert host.startswith("/run/current-system/sw/bin/"), (
              f"#1491: {manifest} registers {host!r}, a path that dangles after a GC")
          machine.succeed(f"test -x {host}")
          print(f"{manifest}: host {host}")

      # Backgrounded with every fd redirected, or machine.succeed hangs on them.
      machine.succeed(user % (
          "d=$(mktemp -d); chromium --headless=new --remote-debugging-port=9223"
          " --user-data-dir=$d --no-first-run about:blank"
          " >/tmp/chromium-1491.log 2>&1 </dev/null & echo $! >/tmp/chromium-1491.pid"))
      try:
          machine.wait_until_succeeds(
              "targets=$(curl -s localhost:9223/json/list) && "
              "grep -q chrome-extension://bgpiichlckmfanooecilcjemknkcpngb/ <<<\"$targets\" && "
              "grep -q chrome-extension://dedjgknigfeelejglamclffonmophnfl/ <<<\"$targets\"",
              timeout=scaled(90))
      except Exception:
          print(machine.execute("tail -20 /tmp/chromium-1491.log; curl -s localhost:9223/json/list")[1])
          raise AssertionError(
              "#1491: Chromium did not load the copy-url and yt-dlp extensions; "
              "chromium-flags.conf is not reaching it")
      print(machine.succeed("curl -s localhost:9223/json/list | grep chrome-extension://"))
      machine.succeed("kill $(cat /tmp/chromium-1491.pid)")

      # #1498: PipeWire clients, the shell among them, get their hard RLIMIT_RTTIME
      # from rtkit's budget; without rtkit the portal hands out 0 and the kernel
      # SIGKILLs the first realtime thread.
      # The limit first: with rtkit off the unit does not exist, and the red
      # proof must fail on the zero, not on a missing unit.
      pid = machine.succeed("pgrep -o quickshell").strip()
      hard = machine.succeed(f"awk '/^Max realtime timeout/ {{print $5}}' /proc/{pid}/limits").strip()
      if hard == "0":
          raise AssertionError(f"#1498: quickshell hard RLIMIT_RTTIME is {hard!r}")
      print(f"#1498: quickshell hard RLIMIT_RTTIME: {hard}")
      machine.wait_until_succeeds("systemctl is-active rtkit-daemon", timeout=scaled(60))

      # ---- the gaming rows --------------------------------------------------
      # Three rows, three different shapes. Battle.net and GeForce NOW route
      # through omarchy-pkg-add and are answered from the table; Xbox Cloud is a
      # web app and touches no package manager at all.
      advice = machine.succeed(
          user % "omarchy-pkg-add umu-launcher lib32-nvidia-utils 2>&1 || true")
      assert "pkgs.umu-launcher" in advice, advice
      assert "hardware.graphics.enable32Bit" in advice, (
          "the 32-bit driver halves are a system option on NixOS, not packages, "
          f"and saying systemPackages would send someone nowhere: {advice}")

      advice = machine.succeed(user % "omarchy-pkg-add flatpak 2>&1 || true")
      assert "services.flatpak.enable" in advice, advice

      # Xbox Cloud only fails here for want of a network -- the icon download is
      # under `set -e`. What matters is that it gets that far: no pacman, no
      # shim, nothing NixOS-specific in its way. Asserted as "the failure is the
      # icon fetch", because "it failed" alone would also be true if it were
      # dying on a package manager.
      out = machine.succeed(
          user % ('omarchy-webapp-install "Test App" "https://example.invalid" '
                  '"https://example.invalid/icon.png" 2>&1 || true'))
      print(f"webapp-install offline: {out.strip()[:120]}")
      assert "pacman" not in out and "omarchy-pkg-add" not in out, (
          f"the web app path reached a package manager: {out}")

      # ---- switching to a font that is already installed --------------------
      # Upstream's row is `omarchy-pkg-add <pkg> && omarchy-font-set '<family>'`,
      # so the switch never ran here even when the font was present. This module
      # installs JetBrainsMono Nerd Font, so the positive branch is real.
      out = machine.succeed(
          user % ("omarchy-install-font \"JetBrains Mono\" ttf-jetbrains-mono-nerd "
                  "\"JetBrainsMono Nerd Font\" 2>&1 || true"))
      print(out)
      assert "already installed" in out, (
          "a font this system ships was reported missing -- fc-list is either "
          "not on PATH or the check is losing to SIGPIPE under pipefail")

      # ---- the menu knows what is already installed -------------------------
      # An Install row used to offer an app the machine already had. The row's
      # `disabled` is a shell command the menu runs, so the invariant is
      # checkable directly: for every app whose command is on PATH, that command
      # must succeed -- meaning the row draws dim rather than offering to install
      # what is already there.
      #
      # Driven off the generated menu rather than a list written here, so an app
      # added to data/apps.nix is covered without touching this check.
      # Written as an explicit list of unindented lines. A triple-quoted block
      # with a hand-rolled dedent turned `print` into `t(` -- the lines did not
      # all carry the same indent, so slicing a fixed number of characters off
      # each one cut into the code.
      probe = "\n".join([
          "import json, re, shutil, subprocess",
          "raw = open('/etc/nixarchy/omarchy-menu.jsonc').read()",
          # str() rather than an empty-string literal: this whole probe lives
          # inside a Nix indented string, which two apostrophes terminate --
          # including two inside a comment, as this comment first proved.
          "raw = re.sub(r'^\\s*//[^\\n]*(\\n|$)', str(), raw, flags=re.M)",
          "raw = re.sub(r',(\\s*[}\\]])', r'\\1', raw)",
          "rows = json.loads(raw)",
          "bad = []",
          "checked = 0",
          "for key, row in rows.items():",
          "    if not key.startswith('install.') or 'disabled' not in row:",
          "        continue",
          "    m = re.search(r'command -v (\\S+)', row['disabled'])",
          "    if not m or shutil.which(m.group(1)) is None:",
          "        continue",
          "    checked += 1",
          "    if subprocess.run(['bash', '-c', row['disabled']]).returncode != 0:",
          "        bad.append(key)",
          "print('CHECKED', checked)",
          "print('BAD', ' '.join(bad))",
      ])
      machine.succeed(
          "cat > /tmp/menuprobe.py <<'PYEOF'\n" + probe + "\nPYEOF")
      out = machine.succeed(user % "python3 /tmp/menuprobe.py")
      print(out.strip())
      bad = [w for w in out.split("BAD", 1)[1].split()] if "BAD" in out else []
      assert not bad, (
          f"these Install rows offer an app that is already on PATH: {bad}")

      # The count matters as much as the verdict. With nothing installed outside
      # the selection this loop checks almost nothing and passes for that reason
      # -- it read CHECKED 1 before the machine was given a vim of its own.
      assert int(out.split("CHECKED", 1)[1].split()[0]) >= 2, (
          "the menu probe found almost nothing on PATH to check, so its verdict "
          "means almost nothing")

      # And vim specifically, since it is the one this machine installs the way a
      # user would -- through systemPackages, with the selection none the wiser.
      machine.succeed(
          user % "grep -q vim $HOME/.config/nixarchy/apps.nix && ! grep -qE "
                 "'^[[:space:]]*vim\\.enable[[:space:]]*=[[:space:]]*true' "
                 "$HOME/.config/nixarchy/apps.nix")
      print("vim is offered by the selection, not selected, and already on PATH")

      # ---- what the seed puts in a new user's home --------------------------
      # Each of these was absent on a real machine, and each broke something
      # quietly.
      root = ("$(dirname $(dirname $(readlink -f "
              "/run/current-system/sw/bin/omarchy)))")

      # flags.lua, and *only* flags.lua. For these toggles presence is
      # enablement -- seeding the directory wholesale brings the desktop up with
      # no window gaps and every window forced square, which is the obvious
      # wrong fix. The directory itself is what the bar's FileView watches, and
      # a watch on a directory that does not exist never fires: omarchy-toggle-bar
      # wrote bar-off and the bar stayed on screen until the shell restarted.
      machine.succeed(
          "test -f /home/omarchy/.local/state/omarchy/toggles/hypr/flags.lua")
      for absent in ["window-no-gaps", "single-window-aspect-ratio"]:
          machine.succeed(
              f"test ! -e /home/omarchy/.local/state/omarchy/toggles/hypr/{absent}.lua")
      print("the toggle state directory is seeded, with only flags.lua in it")

      # Branding. Without about.txt the About window opens with a blank logo
      # column; without screensaver.txt the screensaver has no art. Both must be
      # writable -- a store file copied verbatim lands read-only, and these exist
      # to be edited.
      for f in ["about.txt", "screensaver.txt"]:
          machine.succeed(f"test -s /home/omarchy/.config/omarchy/branding/{f}")
          machine.succeed(f"test -w /home/omarchy/.config/omarchy/branding/{f}")
      # Compared byte-for-byte against the package's own logo.txt rather than
      # grepped for "NIXARCHY": the banner is block-character art, so the word
      # never appears as text. This pins that the branded banner this repo
      # builds is what gets seeded, not upstream's.
      machine.succeed(
          f"cmp -s {root}/logo.txt "
          "/home/omarchy/.config/omarchy/branding/screensaver.txt")
      machine.succeed(
          f"cmp -s {root}/icon.txt "
          "/home/omarchy/.config/omarchy/branding/about.txt")
      print("branding files are seeded, writable, and ours")

      # ---- the scripts that write into a home directory ---------------------
      # omarchy-refresh-applications copied store files with a plain cp, so they
      # landed 444 and the *next* run could not overwrite them. That aborted
      # omarchy-provision-user under pipefail before it marked finalize-user, so
      # the whole first-run sequence re-ran and re-failed on every login.
      # nix-bin's replacement skips existing files instead; checks.provision-launchers
      # runs it twice.
      refresh = machine.succeed(
          f"cat {root}/bin/omarchy-refresh-applications")
      assert "--no-preserve=mode" in refresh, (
          "omarchy-refresh-applications still copies store files with their mode")
      print("refresh-applications copies without the store's read-only mode")

      # Every shipped bash script parses. This is the check that would have
      # caught omarchy-install-service-1password, whose heredoc terminator landed
      # indented by a patch in this repo -- a hard syntax error that shipped
      # because nobody ever ran bash -n over the result.
      machine.succeed(
          "cat > /tmp/parseprobe.sh <<'PPEOF'\n"
          "root=$(dirname $(dirname $(readlink -f /run/current-system/sw/bin/omarchy)))\n"
          "for f in \"$root/bin\"/*; do\n"
          "  head -1 \"$f\" 2>/dev/null | grep -q bash || continue\n"
          "  bash -n \"$f\" 2>/dev/null || basename \"$f\"\n"
          "done\n"
          "PPEOF")
      unparseable = machine.succeed("bash /tmp/parseprobe.sh").split()
      assert not unparseable, (
          f"these shipped scripts are not valid bash: {unparseable}")
      print("every shipped bash script parses")

      # ---- every keybinding launches something that exists ------------------
      # A key bound to a missing program fails only when somebody presses it,
      # with a notification naming the program and nothing else. SUPER + SHIFT +
      # ALT + M did that for cliamp.
      #
      # Checked in the VM rather than at build time on purpose: the answer is
      # what is on the session PATH, and a build sandbox cannot see the system
      # profile. Tried there first and it reported btop, cliamp and obsidian
      # missing on a machine that has all three.
      #
      # Two forms: `omarchy = "x"` runs omarchy-launch-x, `launch`/`tui` run x
      # directly. Only the first word is a program; the rest are flags.
      machine.succeed(
          "cat > /tmp/bindprobe.sh <<'BPEOF'\n"
          "root=$(dirname $(dirname $(readlink -f /run/current-system/sw/bin/omarchy)))\n"
          "for f in \"$root/default/hypr/bindings\"/*.lua; do\n"
          "  grep -oE '(omarchy|launch|tui) *= *\"[^\"]+\"' \"$f\" 2>/dev/null |\n"
          "    sed -E 's/ *= *\"/ /; s/\"$//' | while read -r kind target; do\n"
          # awk, not a parameter expansion: this file is a Nix indented string
          # and a dollar-brace is interpolated even inside a quoted fragment.
          "      cmd=$(echo \"$target\" | awk '{print $1}')\n"
          "      [ \"$kind\" = omarchy ] && cmd=\"omarchy-launch-$cmd\"\n"
          "      command -v \"$cmd\" >/dev/null 2>&1 || echo \"$cmd\"\n"
          "    done\n"
          "done | sort -u\n"
          "BPEOF")
      machine.succeed("chmod 0755 /tmp/bindprobe.sh")
      dead = machine.succeed(user % "bash /tmp/bindprobe.sh").split()

      # One is absent on purpose, and named rather than tolerated so it
      # surfaces the day it stops being true.
      #
      # obsidian is unfree, so it is opt-in through apps.obsidian rather than
      # preinstalled -- an unfree package in the always-on set aborts the whole
      # rebuild rather than failing on its own. Its key works on a machine that
      # enables it; this one does not.
      expected_absent = {"obsidian"}
      dead = [d for d in dead if d not in expected_absent]
      assert not dead, (
          f"these keybindings launch something that does not exist: {dead}. "
          "Install it, or name it here with the reason.")
      print("every keybinding launches something that exists")

      # ---- every binary the seeded config names exists ----------------------
      # The probe above asks this of default/hypr/bindings. Nothing asked it of
      # config/, which is the tree seeded into ~/.config -- and #202 lived
      # there: config/hypr/xdph.conf names
      # `custom_picker_binary = hyprland-preview-share-picker`, Arch installs
      # that binary from install/omarchy-base.packages alongside the file, and
      # nothing on NixOS reads that list. So xdg-desktop-portal-hyprland execed
      # a command that did not exist, read `SHAREDATA returned selection -1` and
      # destroyed the session: screen sharing failed in every application, with
      # no dialog, no error, and the one line saying why in the portal's journal.
      #
      # The class rather than the line. A config file arrives from the package
      # and the binary it names arrives from a module, by different routes, and
      # the two can disagree in silence. So scan the whole seeded tree for the
      # forms it actually uses -- hyprland's `key = binary`, imv's `= exec
      # binary`, yaml `command:`, .desktop Exec=, and lua launch_on_start() --
      # and resolve every name on the real session PATH, which is the same
      # reason the keybinding probe runs in the VM rather than at build time.
      #
      # Comment lines go first: autostart.lua and hyprsunset.conf both ship a
      # commented sample (`o.launch_on_start("my-service")`), which names
      # nothing.
      machine.succeed(
          "cat > /tmp/cfgprobe.sh <<'CPEOF'\n"
          "root=$(dirname $(dirname $(readlink -f /run/current-system/sw/bin/omarchy)))\n"
          "cd $root/config || exit 1\n"
          "grep -rhIvE '^[[:space:]]*(#|--|//)' . 2>/dev/null |\n"
          "  sed -nE"
          " -e 's/^[[:space:]]*custom_picker_binary[[:space:]]*=[[:space:]]*//p'"
          " -e 's/^[[:space:]]*(exec|exec-once)[[:space:]]*=[[:space:]]*//p'"
          " -e 's/^[[:space:]]*command:[[:space:]]*//p'"
          " -e 's/.*=[[:space:]]*exec[[:space:]]+//p'"
          " -e 's/^(Try)?Exec=//p'"
          " -e 's/.*launch_on_start\\((.*)\\).*/\\1/p' |\n"
          # Strip the quoting off both ends rather than naming a quote
          # character: this is a bash heredoc inside a python string inside a
          # Nix indented string, and every layer wants its own escape.
          "  sed -E 's|^[^A-Za-z0-9_./-]+||' |\n"
          "  awk '{print $1}' |\n"
          "  sed -E 's|[^A-Za-z0-9_./-]+$||' |\n"
          "  sort -u\n"
          "CPEOF")
      machine.succeed("chmod 0755 /tmp/cfgprobe.sh")
      named = machine.succeed("bash /tmp/cfgprobe.sh").split()
      print(f"binaries named by the seeded config: {named}")

      # The guard that makes this a check rather than a green light. Every
      # pattern above is a grep against upstream's file layout, and a grep that
      # matches nothing passes silently -- which is #133's failure mode, and the
      # reason AGENTS.md opens the way it does. If an Omarchy bump moves
      # xdph.conf or renames the setting, this line goes red and somebody looks,
      # instead of the whole probe quietly measuring nothing.
      assert "hyprland-preview-share-picker" in named, (
          "the seeded config no longer names the share picker -- either upstream "
          f"dropped it, or these patterns stopped matching (found {named})")

      # Empty since #204: tensaku-edit was the one entry, and imv's Ctrl+E now
      # names satty-edit, which the omarchy package ships. Kept as the escape
      # hatch the assertion below points at -- a name goes in here with its
      # reason, the way obsidian is named in the sibling keybinding probe.
      expected_absent = set()
      # Absent on nixos-26.05, where weekly.yml runs this check (#1199);
      # modules/nixos.nix leaves the picker out there on purpose.
      if not ${if pkgs ? hyprland-preview-share-picker then "True" else "False"}:
          expected_absent.add("hyprland-preview-share-picker")
      missing = [
          n for n in named
          if n not in expected_absent
          and machine.execute(user % f"command -v {n} >/dev/null 2>&1")[0] != 0
      ]
      assert not missing, (
          f"the seeded config names binaries nothing provides: {missing}. "
          "Add them where the session's packages are (modules/nixos.nix), or "
          "name them here with the reason.")
      print("every binary the seeded config names is on the session PATH")

      # ---- Omarchy 4.5's default apps and floating-workspace titlebars (#1572) --
      # The apps come by default, following preinstalls; dua is gone because
      # upstream replaced Disk Usage with disktree.
      # One name per call: `command -v a b` succeeds if ANY of them resolves.
      for app in ["hype", "signed", "monologue", "cards", "checkmate", "omacalc", "omacut", "omawrite", "aether", "disktree"]:
          machine.succeed(user % f"command -v {app}")
      machine.fail(user % "command -v dua")
      # This machine has real vim, whose vi beats the wrapper; checks.coexistence holds the wrapper.
      machine.succeed(user % "vi --version > /dev/null")
      # Left with Omarchy 4.5 (#1612). obs-studio's binary is obs.
      for app in ["obs", "kdenlive", "xournalpp"]:
          machine.fail(user % f"command -v {app}")
      # The new apps claim these types (#1612); adding them must not move the handler.
      # Markdown is not asserted: upstream sets no default for it.
      mimes = [("application/pdf", "${omarchyPkg.passthru.pdfDesktop}"),
               ("video/mp4", "${
                 if (omarchyPkg.passthru.hasOmaview or false) then "omaview.desktop" else "mpv.desktop"
               }"),
               # From hasPlain, not editorDesktop: the probe must not share the value it tests.
               ("text/plain", "${
                 if omarchyPkg.passthru.hasPlain then "plain.desktop" else "nvim.desktop"
               }")]
      if ${if omarchyPkg.passthru.hasFiles then "True" else "False"}:
          mimes.append(("inode/directory", "folio.desktop"))
      for mime, want in mimes:
          got = machine.succeed(user % (
              "XDG_CURRENT_DESKTOP=Hyprland "
              "XDG_DATA_DIRS=/run/current-system/sw/share:/etc/profiles/per-user/omarchy/share "
              f"xdg-mime query default {mime}")).strip()
          assert got == want, f"{mime} opens with {got!r}, not {want}"
      # Files and Plain, through the launchers the bindings use (#1750). A fresh
      # home has its ported migrations marked done, so 1794341736 writes no
      # editor state and omarchy-launch-editor resolves upstream's plain.
      if ${if omarchyPkg.passthru.hasPlain then "True" else "False"}:
          machine.wait_until_succeeds(
              "test -e /home/omarchy/.local/state/omarchy/migrations/1794341736.sh", timeout=scaled(120))
          machine.fail("test -e /home/omarchy/.local/state/omarchy/defaults/editor")
      for flag, launcher, cls in [
              (${
                if omarchyPkg.passthru.hasFiles then "True" else "False"
              }, "omarchy-launch-files", "folio"),
              (${
                if omarchyPkg.passthru.hasPlain then "True" else "False"
              }, "omarchy-launch-editor", "plain")]:
          if not flag:
              continue
          machine.succeed(
              "cat > /tmp/launch-" + cls + ".sh <<'PROBE_EOF'\n"
              "export XDG_RUNTIME_DIR=/run/user/1000\n"
              "export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -1)\n"
              f"hyprctl dispatch 'hl.dsp.exec_cmd(\"{launcher} 2>/tmp/launch-{cls}.err\")' "
              f"> /tmp/launch-{cls}.txt 2>&1 </dev/null\n"
              "PROBE_EOF")
          machine.execute(f"su omarchy -c 'bash /tmp/launch-{cls}.sh'")
          reply = machine.execute(f"cat /tmp/launch-{cls}.txt")[1].strip()
          assert reply == "ok", f"hyprctl dispatch did not accept {launcher}: {reply!r}"
          # #2205: a binding resolves the name in Hyprland's PATH, where envs.lua
          # puts $OMARCHY_PATH/bin first; a login shell's PATH can differ.
          machine.succeed(
              "cat > /tmp/resolve-" + cls + ".sh <<'PROBE_EOF'\n"
              "export XDG_RUNTIME_DIR=/run/user/1000\n"
              "export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -1)\n"
              f"hyprctl dispatch 'hl.dsp.exec_cmd(\"sh -c \\\"command -v {launcher} > /tmp/resolve-{cls}.txt\\\"\")' "
              "</dev/null\n"
              "PROBE_EOF")
          machine.succeed(f"su omarchy -c 'bash /tmp/resolve-{cls}.sh'")
          machine.wait_until_succeeds(f"test -s /tmp/resolve-{cls}.txt", timeout=scaled(30))
          resolved = machine.succeed(f"cat /tmp/resolve-{cls}.txt").strip()
          assert resolved == "${nodes.machine.programs.nixarchy.tree}/bin/" + launcher, (
              f"Hyprland resolves {launcher} to {resolved!r}, not the Omarchy tree's")
          clients = (
              "su omarchy -c 'XDG_RUNTIME_DIR=/run/user/1000"
              " HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -1)"
              f" hyprctl clients -j' > /tmp/clients-{cls}.json")
          try:
              machine.wait_until_succeeds(
                  clients + f" && ${pkgs.jq}/bin/jq -e 'any(.[]; .class == \"{cls}\")' /tmp/clients-{cls}.json",
                  timeout=scaled(60))
          except Exception:
              print(f"{launcher} stderr: " + machine.execute(f"cat /tmp/launch-{cls}.err")[1])
              raise
          pid = machine.succeed(
              f"${pkgs.jq}/bin/jq -r 'first(.[] | select(.class == \"{cls}\") | .pid)' /tmp/clients-{cls}.json").strip()
          machine.succeed(f"kill {pid}")
      # aether's page runs in WebKit's sandbox, which a build cannot start: 5.2.0
      # can pass its install checks and still abort at start (#2394). Upstream
      # shows the window only once the page has loaded.
      machine.succeed(
          "cat > /tmp/run-aether.sh <<'PROBE_EOF'\n"
          "echo $$ > /tmp/launch-aether.pid\n"
          "exec aether > /tmp/launch-aether.err 2>&1\n"
          "PROBE_EOF")
      machine.succeed(
          "cat > /tmp/launch-aether.sh <<'PROBE_EOF'\n"
          "export XDG_RUNTIME_DIR=/run/user/1000\n"
          "export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -1)\n"
          "hyprctl dispatch 'hl.dsp.exec_cmd(\"sh /tmp/run-aether.sh\")' </dev/null\n"
          "PROBE_EOF")
      machine.succeed("su omarchy -c 'bash /tmp/launch-aether.sh'")
      machine.wait_until_succeeds("test -s /tmp/launch-aether.pid", timeout=scaled(30))
      aether_pid = machine.succeed("cat /tmp/launch-aether.pid").strip()
      # The started process owns the window; a second aether would hand over and exit.
      aether_window = (
          on_desktop("hyprctl clients -j")
          + f" | ${pkgs.jq}/bin/jq -e 'any(.[]; .class == \"li.oever.aether\" and .mapped and .pid == {aether_pid})'")
      try:
          machine.wait_until_succeeds(aether_window, timeout=scaled(60))
          time.sleep(10)  # why: tells a window that stays from one that maps and then crashes
          machine.succeed(aether_window)
      except Exception:
          print("aether: " + machine.execute("grep -v '^r[0-9a-z]* ' /tmp/launch-aether.err | head -40")[1])
          raise
      machine.succeed(f"kill {aether_pid}")
      print("aether opens its window and stays up")

      # Qt themes through qtengine on Omarchy builds that ship it (#1736). qtdiag
      # runs inside Hyprland's environment: a plain su shell lacks envs.lua's
      # QT_QPA_PLATFORMTHEME and WAYLAND_DISPLAY and would fail a working session.
      if ${if omarchyPkg.passthru.hasQtengine then "True" else "False"}:
          colors = "/home/omarchy/.local/state/omarchy/current/theme/qtengine.colors"
          machine.wait_until_succeeds(f"test -s {colors}")
          machine.succeed("touch /tmp/qtdiag.out && chmod 666 /tmp/qtdiag.out")
          runner = "${pkgs.qt6.qttools}/bin/qtdiag > /tmp/qtdiag.out 2>&1\n"
          dispatch = (
              "export XDG_RUNTIME_DIR=/run/user/1000\n"
              "export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -1)\n"
              "hyprctl dispatch 'hl.dsp.exec_cmd(\"sh /tmp/qtdiag-run.sh\")'\n"
          )
          machine.succeed("cat > /tmp/qtdiag-run.sh <<'QTDIAG_EOF'\n" + runner + "QTDIAG_EOF")
          machine.succeed("cat > /tmp/qtdiag-dispatch.sh <<'QTDIAG_EOF'\n" + dispatch + "QTDIAG_EOF")
          machine.succeed("su omarchy -c 'bash /tmp/qtdiag-dispatch.sh'")
          machine.wait_until_succeeds("grep -q QPalette /tmp/qtdiag.out")
          diag = machine.succeed("cat /tmp/qtdiag.out")
          ini = machine.succeed(f"cat {colors}")
          want = None
          section = ""
          for line in ini.splitlines():
              line = line.strip()
              if line.startswith("["):
                  section = line
              elif section == "[Colors:Window]" and line.startswith("BackgroundNormal="):
                  want = "".join(f"{int(v):02x}" for v in line.split("=", 1)[1].split(","))
          # qtdiag's Theme block: "Platforms requested" is the integration's own list
          # (hyprland,generic), not QT_QPA_PLATFORMTHEME, so it cannot show qtengine;
          # "Styles requested" comes from the active platform theme. Roles print in enum
          # order, WindowText before Window.
          got = None
          styles = available = ""
          lines = diag.splitlines()
          for i, line in enumerate(lines):
              s = line.strip()
              if s.startswith("QPalette::Window:"):
                  got = s.split("#", 1)[1].split()[0][-6:].lower()
              elif s.startswith("Platforms requested"):
                  if i + 1 < len(lines) and lines[i + 1].strip().startswith("available"):
                      available = lines[i + 1].split(":", 1)[1]
              elif s.startswith("Styles requested"):
                  styles = s.split(":", 1)[1]
          env_block = diag[diag.find("Environment"):] if "Environment" in diag else diag
          assert "qtengine" in styles.replace(",", " ").split(), (
              f"the active platform theme asks for styles {styles.strip()!r}, not qtengine's. Its output:\n{env_block}")
          assert "qtengine" in available.replace(",", " ").split(), (
              f"qtdiag found platform themes {available.strip()!r}, no qtengine. Its output:\n{env_block}")
          assert want is not None and got == want, (
              f"QPalette::Window is {got!r}, qtengine.colors [Colors:Window] BackgroundNormal is {want!r}. "
              f"qtdiag's output:\n{diag}")
          print("Qt apps take their palette from qtengine")

      # LC_ALL and QT_QPA_PLATFORM only on this command (pkgs/AGENTS.md: a parsed
      # tool run in the C locale warns on stdout).
      machine.succeed(user % "LC_ALL=C.UTF-8 QT_QPA_PLATFORM=offscreen hype check --help")

      # Floating a workspace is what loads the plugin: SUPER+ALT+L runs this from
      # dwindle, and workspace-modes.lua's TITLEBARS path is the /run/current-system
      # one only because pkgs/omarchy/default.nix rewrites it.
      machine.succeed(on_desktop("omarchy-hyprland-workspace-layout-toggle back"))
      machine.wait_until_succeeds(
          on_desktop("hyprctl plugin list | grep hyprbars >/dev/null"), timeout=scaled(60))
      # Back to tiling, so what follows sees the layout it always saw.
      machine.succeed(on_desktop("omarchy-hyprland-workspace-layout-toggle"))
      print("hype, signed, monologue, cards, checkmate, omacalc, omacut, omawrite, aether and disktree are on PATH; dua, obs, kdenlive and xournalpp are absent; PDF, MP4 and plain-text handlers are unchanged; a floating workspace loads hyprbars")

      # ---- the shell rc files know where they live --------------------------
      # All three opened with a fallback to /usr/share/omarchy for when
      # OMARCHY_PATH is unset, which on NixOS can never exist. Anything sourcing
      # one without the variable already set -- a systemd unit, a container, ssh
      # with a restricted environment -- got
      #
      #   no such file or directory: /usr/share/omarchy/default/bash/envs
      #
      # and none of the aliases or functions. It worked from a login only because
      # environment.sessionVariables puts OMARCHY_PATH in /etc/set-environment
      # and the login path reads that first.
      #
      # Tested with the variable explicitly unset, because that is the case that
      # was broken; sourcing it from a normal login proves nothing here.
      # Written to a file rather than quoted inline: this needs a shell command
      # inside a Python string inside a Nix indented string, and hand-quoting
      # that produced an empty result the first time -- which the check then
      # reported as the fallback being wrong.
      machine.succeed(
          "cat > /tmp/rcprobe.sh <<'RCEOF'\n"
          # dirname twice, not a parameter expansion: this file is a Nix
          # indented string and a dollar-brace is interpolated even inside a
          # quoted shell fragment.
          "root=$(dirname $(dirname $(readlink -f /run/current-system/sw/bin/omarchy)))\n"
          "unset OMARCHY_PATH\n"
          ". \"$root/default/$1/rc\" >/dev/null 2>&1\n"
          "echo \"$OMARCHY_PATH\"\n"
          "RCEOF")
      for shell in ["bash", "zsh"]:
          out = machine.succeed(
              f"env -i PATH=/run/current-system/sw/bin {shell} /tmp/rcprobe.sh {shell}"
          ).strip()
          assert out.startswith("/nix/store/"), (
              f"the {shell} rc fell back to a path that cannot exist here: {out!r}")
      print("the bash and zsh rc files locate themselves with no environment")

      # ---- no shipped command still reaches into /usr -----------------------
      # The sweep that found the version string, Vulkan detection, both app
      # launchers and RetroArch's asset paths, kept as a check so the next one
      # cannot creep back in unnoticed.
      #
      # Comment lines are stripped first. Several of these scripts explain in
      # prose what upstream does with /usr, and matching those was what first
      # made this scan accuse a file we had already rewritten.
      #
      # The exceptions are named rather than the check weakened: each is a
      # command that only means anything on Arch, and each already refuses or
      # explains itself when run here.
      allowed = ["omarchy-upgrade-to-quattro", "omarchy-system-factory-reset",
                 "omarchy-migrate", "omarchy-plymouth-set",
                 "omarchy-refresh-plymouth", "omarchy-refresh-sddm",
                 "omarchy-provision-owner", "omarchy-provision-user",
                 "omarchy-apply-hardware", "omarchy-apply-system",
                 "omarchy-dns", "omarchy-hibernation-setup",
                 "omarchy-toggle-hybrid-gpu",
                 # Tries /usr/bin/omarchy-windows-vm as the first candidate for a
                 # trustworthy path to re-exec itself as root, then falls back to
                 # a PATH lookup. The first simply does not exist here and the
                 # loop moves on; the store path it finds instead is root-owned
                 # and mode 555, which is exactly what its own check demands.
                 "omarchy-windows-vm",
                 # Sources /usr/share/uwsm/env.d when it exists, else
                 # $OMARCHY_PATH/default/uwsm/env.d/10-omarchy, which is the
                 # branch here; the native-session subtest proves it ran (#2258).
                 "omarchy-system-session",
                 "omarchy-remove-service-1password",
                 "omarchy-remove-launcher-entry", "omarchy-remove-dev-env",
                 "omarchy-chromium-copy-url-host", "omarchy-chromium-ytdlp-host",
                 "omarchy-launch-docker-tui", "omarchy-hyprland-reload-guard",
                 "omarchy-setup-security-fingerprint", "omarchy-theme-set-vscode",
                 "omarchy-install-browser", "omarchy-install-gaming-lutris",
                 "omarchy-install-service-sunshine", "omarchy-plymouth-current",
                 "omarchy-dev-link", "omarchy-dev-pkg-test", "omarchy-dev-status",
                 "omarchy-dev-unlink",
                 # New in quattro. Every /usr is inside the AppImage it just
                 # extracted (squashfs-root/usr/...), or a string compared with
                 # the target of a ~/.local/bin/t3 link an Arch package made.
                 "omarchy-install-t3code-app", "omarchy-remove-ai-t3-code",
                 # Quattro. Reads /usr/share/omarchy-platform/fingerprint-readers
                 # behind -r: a file only a platform package (omarchy-mac, Apple
                 # Silicon) writes. Absent here, so detection is the USB scan, as
                 # on every non-Mac Omarchy.
                 "omarchy-hw-fingerprint",
                 # These four spell /usr/share/omarchy only as the default in
                 # a shell parameter expansion on OMARCHY_PATH, or compare against
                 # tell a packaged install from a checkout. OMARCHY_PATH is always
                 # set here, so the fallback is unreachable and the comparison
                 # always takes the branch it should.
                 "omarchy-version", "omarchy-version-branch",
                 "omarchy-update-dev", "omarchy-update-system-pkgs",
                 # fwupd's EFI capsule lives wherever the fwupd package puts it;
                 # on NixOS that is services.fwupd's business, not a path this
                 # repo should pin.
                 "omarchy-update-firmware",
                 # New in Omarchy 4.0.3. The only /usr in it is an ICON path,
                 # /usr/lib/node_modules/openclaw/.../apple-touch-icon.png,
                 # handed to omarchy-webapp-install as its icon reference.
                 #
                 # Harmless because that script tests it with `elif [[ -f
                 # $ICON_REF ]]` (omarchy-webapp-install:194) and falls through
                 # to its bundled-icon branch when the file is absent. The web
                 # app still installs; it gets the fallback icon. Pinning the
                 # path into the nixpkgs openclaw package instead would tie this
                 # port to that package's internal layout, which is a worse
                 # trade for an icon.
                 "omarchy-install-ai-openclaw",
                 # Also new in 4.0.3, and unusable here by construction: the
                 # whole script is a wrapper around /usr/share/hermes-desktop/
                 # install.sh and runtime.patch, files that come from the Arch
                 # `hermes-desktop` package. nixpkgs has no hermes and no
                 # hermes-cli, which is why install.ai.hermes is recorded in
                 # data/menu-exceptions.nix as well.
                 #
                 # It refuses cleanly rather than half-running: line 16 tests
                 # both files with -r and exits 1 with "The installed Hermes
                 # package cannot prepare in-app updates", and its first line is
                 # `omarchy-pkg-add hermes-desktop`, which reaches this port's
                 # pacman shim and says so. Patching the paths would point at
                 # files that do not exist either.
                 "omarchy-install-ai-hermes",
                 # Hardened privileged helpers that pin /usr/bin binaries. Their
                 # callers are upstream's update, pacman and channel flows, which
                 # nixarchy replaces, and the passwordless-sudo row edge hides; so
                 # none is reached, and patching their bash-identity checks would
                 # be an untestable change to a privilege check.
                 "omarchy-security-functions", "omarchy-update-stay-awake",
                 "omarchy-refresh-pacman", "omarchy-update-keyring",
                 "omarchy-provision-hardware",
                 # Patched where reached; the /usr left is the aarch64-apple
                 # implementation path, which x86_64 never selects.
                 "omarchy-lifecycle-dispatch",
                 # Read omarchy-platform's hardware data, an Arch package with no
                 # port. Every read is guarded (-r, 2>/dev/null), so they fall back.
                 "omarchy-brightness-display", "omarchy-hw-display",
                 "omarchy-menu-keybindings",
                 # /usr only as a fallback default or a match pattern: XDG_DATA_DIRS
                 # is always set here, update-restart's loop is patched off the
                 # variable, and an unmatched browser path falls back to a plain
                 # launch.
                 "omarchy-cmd-default-browser", "omarchy-update-restart",
                 "omarchy-cmd-browser-handoff",
                 # quattro 1381fa0 (#1447): the launchers read XDG_DATA_DIRS the
                 # same way, with the same /usr default.
                 "omarchy-launch-browser", "omarchy-launch-webapp",
                 # quattro 723072a (#1776): the app grid's version list reads
                 # XDG_DATA_DIRS with the same default; its pacman -Qo fails here.
                 "omarchy-launch-versions",
                 # Arch installers for apps that are mapped, excepted or absent
                 # here: Claude Desktop (data/menu-exceptions.nix), its Chromium
                 # extension, and the hermes/openclaw CLIs: omarchy-default-agent
                 # installs openclaw from nixpkgs and declines hermes.
                 "omarchy-install-ai-claude", "omarchy-install-chromium-claude",
                 "omarchy-install-dictation-voxtype",
                 "omarchy-install-hermes-cli", "omarchy-install-openclaw-cli",
                 # The /usr/bin/python3 here runs on the REMOTE machine an account is
                 # transferred to. The loopback copy below runs it for real (#1616).
                 "omarchy-agent-account-transfer",
                 # Upstream's Limine default-kernel switcher (#1423). Its one
                 # caller, Update > Kernel, shows only when /usr/lib/modules/*/
                 # pkgbase lists two kernels, and NixOS has no such files.
                 "omarchy-kernel",
                 # quattro a69b19f's Slack theme chain (#1552): the Install >
                 # Service > Slack row runs nixarchy's app toggle (data/apps.nix),
                 # so nothing reaches install-service-slack, the setup that
                 # writes the launcher override, or the launcher it points at.
                 "omarchy-install-service-slack", "omarchy-setup-slack",
                 "omarchy-launch-slack",
                 # quattro 36b70f1 (#1760): a hidden maintainer tool that repacks
                 # Omarchy's own Chrome CRXs with keys from Omarchy's 1Password
                 # vault. No menu row or user path reaches it; Chrome's extras
                 # are a follow-up to #1760.
                 "omarchy-dev-pack-chrome-extensions",
                 # quattro (#1823): writes the Snapdragon UKI's device-tree list,
                 # defaulting to the aarch64 systemd-stub-omarchy under /usr. Its
                 # callers are the Arch Qualcomm installer and a migration that
                 # exits unless omarchy-hw-aarch64-qualcomm; x86_64 reaches neither.
                 "omarchy-update-qualcomm-device-trees",
                 # 39d35ba. Reads /usr/lib/modules to list the NVIDIA N1x GPU modules
                 # for Arch's installer (install/hardware/n1x.sh), its only caller;
                 # an aarch64 board this port does not target (#2155).
                 "omarchy-n1x-gpu-modules",
                 # quattro c6945de (#1847): the hybrid GPU switch now stages files
                 # with /usr/bin/mktemp, install and mv, and writes its sleep hook
                 # under /usr/lib/systemd/system-sleep. Both menu rows that run it
                 # are dimmed to `true` (modules/apps.nix), so nothing reaches it.
                 "omarchy-device-gpu-hybrid",
                 # Quattro's camera relay unit is not installed on NixOS (#1610).
                 # Its /usr/bin/v4l2-relayd fallback is unreachable without that unit.
                 "omarchy-camera-relay",
                 # quattro e3802fd (#1896): finds the terminal's .desktop file under
                 # XDG_DATA_DIRS, falling back to /usr/local/share:/usr/share only when
                 # it is unset. A NixOS session always sets it.
                 "omarchy-launch-terminal",
                 # Quattro's crash watcher uses the same XDG_DATA_DIRS fallback.
                 "omarchy-crash-watch",
                 # 39d35ba. Reads /usr/lib/modules to list the NVIDIA N1x GPU modules
                 # for Arch's installer (install/hardware/n1x.sh), its only caller;
                 # an aarch64 board this port does not target (#2155).
                 "omarchy-n1x-gpu-modules",
                 # quattro d10a208 (#2184): writes a drop-in running /usr/bin/ssh-tpm-agent
                 # when it turns the TPM agent on. Its callers are rows made inert in
                 # modules/apps.nix, a first-run step emptied in pkgs/omarchy/default.nix
                 # and declined migration 1796630073; --disable-gcr never reaches it.
                 "omarchy-security-ssh-agent",
                 # quattro 71f8737 (#2281): defaults OMARCHY_PATH to /usr/share/omarchy for
                 # the MacBookPro12,1 hibernate drop-in, its only caller, which nixarchy does
                 # not install; checks.hardware-gates fails if any unit runs it.
                 "omarchy-system-sleep-brcmfmac",
                 # quattro 2346d40 (#2281): runs /usr/bin/timedatectl, then
                 # /usr/bin/omarchy-apply-wifi-country, as root under sudo. Its two shell
                 # callers are patched to the time.timeZone guidance (#1304), and the
                 # elsewhen panel's sudo -n of the /usr/bin path fails here.
                 "omarchy-apply-timezone",
                 # quattro 2346d40 (#2281): writes the Wi-Fi regulatory country to
                 # /etc/conf.d/wireless-regdom from /usr/share/zoneinfo. Reached only from
                 # omarchy-apply-timezone above, omarchy-provision-owner (unreachable,
                 # data/bin-ledger.nix) and a migration omarchy-migrate never runs here.
                 "omarchy-apply-wifi-country",
                 # Quattro 237a63e (#2281), none of them a path to run: a fallback
                 # for an unset XDG_DATA_DIRS, a Flatpak's own icon folder, and
                 # /usr/bin/env, which NixOS has.
                 "omarchy-agent", "omarchy-cursors", "omarchy-install-service-once",
                 # Quattro aae6cbc (#2432): the same unset-XDG_DATA_DIRS fallback in three
                 # more, and the theme program, whose splash and login commands are replaced.
                 "omarchy-agent-app-id", "omarchy-agent-desktop", "omarchy-dock", "omarchy-theme-core",
                 # quattro 237a63e (#2281): omarchy-sudo-prompt, which it goes
                 # through, takes tailscale from the system profile.
                 "omarchy-install-service-tailscale", "omarchy-sudo-prompt",
                 # quattro 237a63e (#2281): only the disk lock panel's root half, which
                 # nothing opens here; checks.quattro-boot-refusals.
                 "omarchy-security-tpm",
                 # Quattro compares this fallback with -ef after a failed IPC call.
                 # The fallback path does not exist here, so the redirect is skipped.
                 "omarchy-shell"]
      # The offender list comes back from one plain shell command and the
      # filtering happens here. A first version did the allowlisting in shell
      # too, with a grep -v -x -F against a generated list, and it matched
      # nothing at all -- removing an entry from `allowed` did not fail the
      # check, which is how a check that inspects nothing looks from outside.
      offenders = machine.succeed(
          # readlink -f already lands inside share/omarchy/bin, because bin/omarchy
          # is a symlink to it. Appending ../share/omarchy/bin to that pointed at
          # nothing, the cd failed, and the trailing `true` turned an empty
          # result into a pass -- the check inspected zero files and said so to
          # nobody.
          "cd $(dirname $(readlink -f /run/current-system/sw/bin/omarchy)) && "
          "for f in *; do "
          "  code=$(grep -v '^[[:space:]]*#' \"$f\" 2>/dev/null || true); "
          "  [[ $code == *'/usr/'* ]] && basename \"$f\"; "
          "done; true").split()
      assert len(offenders) > 5, (
          f"the /usr scan inspected almost nothing ({offenders}); it is looking "
          "in the wrong directory again")
      found = sorted(set(offenders) - set(allowed))
      assert not found, (
          "these shipped commands still reach into /usr in code: "
          + " ".join(found)
          + ". Either point them at what NixOS actually uses, or add them to the "
          "named exceptions with a command that explains itself.")
      print("no unexpected command reaches into /usr")

      # ---- account copy, over a real sshd (#1616) ---------------------------
      with subtest("account copy reaches a default destination (#1616)"):
          machine.wait_for_unit("sshd.service")
          rc, out = machine.execute(as_user("${accountCopyProbe}"))
          print(out)
          assert rc == 0, f"account copy over loopback ssh failed: {out}"
          # The import starts this detached, and it writes under the state removed
          # below. The brackets stop pgrep's own shell wrapper matching.
          machine.wait_until_fails(
              "pgrep -u omarchy -f '[o]marchy-agent-usage-update'", timeout=scaled(120))
          machine.succeed(
              "cd /home/omarchy && rm -rf .local/state/omarchy/agents/accounts "
              ".local/state/omarchy/agents/usage .ssh/id_ed25519 "
              ".ssh/id_ed25519.pub .ssh/authorized_keys .ssh/known_hosts")
          print("an account copy over ssh reaches the far side, mode 600")

      # ---- the Network Speed Test reaches its packaged client (#1485) -------
      # The script execs ''${OMARCHY_SPEEDTEST_BINARY:-<path>}; on NixOS the
      # default must be a store path substituted at build time. The VM is
      # offline, so the client runs and then fails on the network.
      with subtest("speed test reaches its client (#1485)"):
          import re

          script = machine.succeed("cat $(readlink -f /run/current-system/sw/bin/omarchy-network-speedtest)")
          m = re.search(r'client=\$\{OMARCHY_SPEEDTEST_BINARY:-([^}]+)\}', script)
          assert m, "omarchy-network-speedtest no longer reads its client from OMARCHY_SPEEDTEST_BINARY; this probe would check nothing"
          client = m.group(1)
          assert client.startswith("/nix/store/"), f"the speed test client is not a store path: {client}"
          machine.succeed(f"test -x {client}")

          # Negative control: the missing-client message the run half refuses must
          # still be upstream's wording, or that assertion would pass on anything.
          rc, got = machine.execute(as_user("OMARCHY_SPEEDTEST_BINARY=/nonexistent timeout " + f"{scaled(20):g}" + " omarchy-network-speedtest down 2>&1; echo rc=$?"))
          assert "speed test client is missing" in got, f"the missing-client message changed; update this probe: {got}"

          rc, got = machine.execute(as_user("timeout " + f"{scaled(20):g}" + " omarchy-network-speedtest down 2>&1; echo rc=$?"))
          assert "speed test client is missing" not in got, f"speed test client is missing: {got}"
          m = re.search(r"rc=(\d+)", got)
          assert m, f"no rc= line: {got}"
          code = int(m.group(1))
          assert code not in (126, 127), f"speed test client could not run (rc={code}): {got}"
          print("the Network Speed Test reaches its packaged client")

      # ---- the native screensaver maps its overlay and dismisses on a key (#1485)
      # quattro's omarchy-launch-screensaver execs a Wayland layer-shell program.
      # The namespace is the one its README says Omarchy's tools find it by.
      # A property of the pin, not of the guest: v4.5.0 runs the screensaver in a
      # terminal and ships no omarchy-screensaver, so there is no overlay to map (#1896).
      if ${
        if builtins.elem "omarchy-screensaver" omarchyPkg.passthru.basePackages then "True" else "False"
      }:
          with subtest("screensaver maps its overlay (#1485)"):
              ns = "org.omarchy.screensaver"
              # The screensaver exits as "already running" when any process's
              # cmdline contains its app id, so no guest command may spell it out.
              ns_re = "org[.]omarchy[.]screensaver"
              layers_cmd = (
                  "su omarchy -c 'XDG_RUNTIME_DIR=/run/user/1000"
                  " HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -1)"
                  " hyprctl layers -j' > /tmp/screensaver-layers.json")
              machine.succeed(layers_cmd)
              before = machine.succeed("cat /tmp/screensaver-layers.json")
              assert ns not in before, f"{ns} is mapped before the screensaver was launched"
              script = (
                  "export XDG_RUNTIME_DIR=/run/user/1000\n"
                  "export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -1)\n"
                  "hyprctl dispatch 'hl.dsp.exec_cmd(\"omarchy-launch-screensaver force 2>/tmp/screensaver.err\")' "
                  "> /tmp/screensaver-dispatch.txt 2>&1 </dev/null\n"
              )
              machine.succeed(
                  "cat > /tmp/screensaver-probe.sh <<'PROBE_EOF'\n" + script + "PROBE_EOF")
              machine.execute("su omarchy -c 'bash /tmp/screensaver-probe.sh'")
              reply = machine.execute("cat /tmp/screensaver-dispatch.txt")[1].strip()
              assert reply == "ok", f"hyprctl dispatch did not accept the launch: {reply!r}"
              # && throughout: a failed hyprctl leaves an empty file, which must fail
              # the poll rather than read as "the layer is gone".
              try:
                  machine.wait_until_succeeds(
                      layers_cmd + f" && grep -q '{ns_re}' /tmp/screensaver-layers.json", timeout=scaled(30))
              except Exception:
                  print("screensaver stderr: " + machine.execute("cat /tmp/screensaver.err")[1])
                  raise
              # Still running once mapped, so a client that maps and then crashes
              # cannot pass for one that left because of the key.
              ready_absent(machine, "the screensaver client exiting before any key",
                           "! pgrep -f [l]ib/omarchy-screensaver/omarchy-screensaver", hold=2)
              machine.succeed("pgrep -f [l]ib/omarchy-screensaver/omarchy-screensaver")
              # A key sent before the overlay takes keyboard focus can be lost, so
              # it is resent; the probe fails only if none of them dismisses it.
              for _ in range(math.ceil(scaled(5))):
                  machine.send_key("esc")
                  gone, _ = machine.execute(
                      layers_cmd + f" && ! grep -q '{ns_re}' /tmp/screensaver-layers.json")
                  if gone == 0:
                      break
                  machine.sleep(2)  # why: one Esc per attempt; a key sent before focus is lost
              else:
                  raise Exception(f"{ns} was still mapped after {scaled(5)} Esc presses")
              machine.wait_until_fails(
                  "pgrep -f [l]ib/omarchy-screensaver/omarchy-screensaver", timeout=scaled(15))
              print("the native screensaver maps its overlay and leaves on a key")
      else:
          print("skipped: screensaver maps its overlay (#1485): this pin ships no native "
                "omarchy-screensaver (it runs the screensaver in a terminal)")

      # ---- a screensaver picked from the menu, and Theme Studio (#2281) ------
      # The VM renders in software, where omarchy-launch-screensaver keeps to the
      # native one, so the runner is called as the launcher would call it.
      if ${
        if builtins.pathExists "${omarchyPkg.src}/bin/omarchy-screensaver-run" then "True" else "False"
      }:
          with subtest("a shader screensaver compiles and maps (#2281)"):
              machine.succeed(as_user("omarchy-screensaver-set medusa"))
              machine.succeed(as_user("test $(omarchy-screensaver-current) = medusa"))
              machine.succeed(
                  "cat > /tmp/shader-saver.sh <<'PROBE_EOF'\n"
                  "export XDG_RUNTIME_DIR=/run/user/1000\n"
                  "export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -1)\n"
                  "hyprctl dispatch 'hl.dsp.exec_cmd(\"omarchy-screensaver-run medusa 2>/tmp/shader-saver.err\")'\n"
                  "PROBE_EOF")
              machine.succeed("su omarchy -c 'bash /tmp/shader-saver.sh'")
              try:
                  machine.wait_until_succeeds(
                      layers_cmd + f" && grep -q '{ns_re}' /tmp/screensaver-layers.json", timeout=scaled(60))
              except Exception:
                  print("shader screensaver: " + machine.execute(
                      "cat /tmp/shader-saver.err /run/user/1000/omarchy-screensaver-run.*/log")[1])
                  raise
              machine.succeed("ls /run/user/1000/omarchy-screensaver-run.*/scene/water.frag.qsb")
              machine.succeed("pkill -f '[b]in/omarchy-screensaver-run'")
              machine.wait_until_succeeds(
                  layers_cmd + f" && ! grep -q '{ns_re}' /tmp/screensaver-layers.json", timeout=scaled(30))
              machine.succeed(as_user("omarchy-screensaver-set terminal-effects"))
              print("a shader screensaver compiles, maps and stops")

          with subtest("Theme Studio's server answers (#2281)"):
              # A stub takes the window's place and keeps the address it was given.
              machine.succeed(
                  "mkdir -p /tmp/studio && printf '%s\\n' '#!/bin/sh' 'echo \"$1\" > /tmp/studio/url' "
                  "> /tmp/studio/omarchy-launch-webapp && chmod +x /tmp/studio/omarchy-launch-webapp "
                  "&& chown -R omarchy /tmp/studio")
              # Upstream gives the server five seconds, and a busy runner can need more; it
              # also drops what the server says. Both commands come from PATH.
              machine.succeed(
                  "cd /tmp/studio && sw=/run/current-system/sw/bin "
                  f"&& printf '#!/bin/sh\\nshift\\nexec %s {scaled(30):g} \"$@\"\\n' $sw/timeout > timeout "
                  "&& printf '#!/bin/sh\\nexec %s \"$@\" > /tmp/studio/log 2>&1\\n' $sw/setsid > setsid "
                  "&& chmod +x timeout setsid")
              rc, got = machine.execute(as_user("PATH=/tmp/studio:$PATH omarchy-studio theme 2>&1"))
              said = machine.execute("cat /tmp/studio/log /proc/loadavg")[1]
              assert rc == 0, f"omarchy-studio theme exited {rc}: {got}; the server and the load: {said}"
              machine.wait_until_succeeds("test -s /tmp/studio/url", timeout=scaled(15))
              machine.succeed(
                  "curl -fsSL -c /tmp/studio/jar -o /tmp/studio/page \"$(cat /tmp/studio/url)\" "
                  "&& grep -qi 'theme studio' /tmp/studio/page")
              machine.succeed("pkill -f '[s]tudio/theme-server.mjs'")
              print("Theme Studio's server answers")
      else:
          print("skipped: shader screensavers and Theme Studio (#2281): this pin ships neither")

      # ---- launchers must look on PATH, not in /usr/bin ---------------------
      # Clicking Spotify offered to install Spotify. Both launchers decide
      # whether the app is present by testing `-x /usr/bin/<app>`, which is never
      # true on NixOS -- so someone with apps.spotify enabled got the install
      # flow, with the real binary on their PATH the whole time.
      #
      # Asserted on the shipped script rather than by launching: the VM has the
      # launchers but not the apps, and a `-x /usr/bin` test is wrong here
      # whether or not anything is installed. A grep is the honest shape of the
      # claim -- the bug was a hardcoded path, so the check is that the path is
      # gone.
      for launcher in ["spotify", "signal"]:
          script = machine.succeed(
              f"cat $(readlink -f /run/current-system/sw/bin/omarchy-launch-{launcher})")
          assert "/usr/bin/" not in script, (
              f"omarchy-launch-{launcher} still tests a /usr/bin path; on NixOS "
              "that is never true and the menu offers to install an app the user "
              "already has.")
          assert "command -v" in script, (
              f"omarchy-launch-{launcher} no longer looks the app up on PATH")
      print("the Spotify and Signal launchers look on PATH")

      # ---- migrations refuse to run -----------------------------------------
      # The one finding in this sweep that could have done damage. Omarchy ships
      # 86 migration scripts that bring an older Arch install forward -- 29 use
      # sudo, 12 write under /usr, 8 call pacman -- and with no state directory
      # every one of them counts as pending. `omarchy migrate` on a machine
      # installed today would have run all 86 as root.
      #
      # Asserted on the explanation and a ZERO exit: the explanation IS the
      # answer, and a non-zero exit made Omarchy print "Failed (exit code 1)"
      # underneath it, which contradicts the text a person just read.
      status, out = machine.execute(user % "omarchy migrate 2>&1")
      assert status == 0, (
          f"omarchy migrate exited {status}: being told why is the answer, not a failure")
      assert "not how a NixOS install moves forward" in out, (
          f"omarchy migrate ran or said something unexpected: {out!r}")
      print("omarchy migrate explains and exits 0")

      # --pending still answers the way the bar asks, because nothing is pending
      # -- a refusal where a caller expects a list would be a worse answer than
      # the true one.
      assert not machine.succeed(
          user % "omarchy migrate --pending").strip(), (
          "omarchy migrate --pending should be silent")
      print("and --pending answers the bar honestly")

      # ---- installing a theme from a git URL --------------------------------
      # The sibling of `omarchy plugin add`, and it was the larger untested
      # surface: it clones a real repository into ~/.config/omarchy/themes at
      # runtime and then applies it. Everything the plugin flow needs, this needs
      # too -- a writable config directory, git on PATH, the URL gate -- plus one
      # thing plugins never touch: the theme has to actually be *applied*, which
      # runs the whole template chain across foot, btop, gtk, chromium and the
      # wallpaper.
      #
      # file:// for the clone, as in tests/plugin.nix: a real transport in
      # omarchy-git-url-check's allowlist, with the scheme itself checked
      # separately below since that is the only part file:// cannot exercise.
      machine.succeed(user % "omarchy-git-url-check "
                      "https://github.com/OldJobobo/omarchy-lumon-theme.git")
      print("the https theme URL from omarchy.org/themes is accepted")

      # The current theme is named in current/theme.name, which is what
      # `omarchy theme current` reads. Not the current/theme path: that is a
      # staging directory theme-set *populates* with the files a theme is allowed
      # to contribute, so it never moves and reads as success no matter what
      # happened.
      before = machine.succeed(user % "omarchy theme current").strip()

      print(machine.succeed(
          user % "omarchy theme install file:///srv/lumon 2>&1", timeout=scaled(300)))

      # Cloned where the CLI and the menu both look for user themes.
      machine.succeed("test -f /home/omarchy/.config/omarchy/themes/lumon/colors.toml")

      # And actually applied. `omarchy theme install` ends by calling
      # omarchy-theme-set, so a clone that installed without applying would leave
      # the desktop on tokyo-night and still look like success.
      after = machine.succeed(user % "omarchy theme current").strip()
      assert after != before, (
          f"installing a theme did not change the current theme (still {after!r})")
      assert "lumon" in after.lower(), (
          f"the current theme is {after!r}, not the one just installed")
      print(f"current theme moved from {before!r} to {after!r}")

      # The wallpaper is the visible half, and the one that would break quietly:
      # a theme's backgrounds live in the clone, not in the store, so this is the
      # first thing in the whole session reading an image from outside /nix/store.
      # Matched by filename against the clone's own backgrounds directory, not by
      # looking for the theme's name in the path: the background resolves through
      # current/theme/backgrounds, the staging directory, so the theme name never
      # appears in it however well the install went.
      paper = machine.succeed(
          user % "readlink -f $HOME/.local/state/omarchy/current/background").strip()
      machine.succeed(f"test -s {paper}")
      machine.succeed(
          "test -f /home/omarchy/.config/omarchy/themes/lumon/backgrounds/"
          + paper.split("/")[-1])
      print(f"wallpaper came from the cloned theme: {paper.split('/')[-1]}")

      # ---- what `omarchy version` reports -----------------------------------
      # It said "dev". Upstream reads the version from `pacman -Q omarchy` and
      # treats any OMARCHY_PATH that is not /usr/share/omarchy as a developer
      # running from a git checkout -- which, on a store path with no .git, is
      # every nixarchy machine.
      #
      # Checked here rather than trusted to the build patch because the value is
      # user-visible: /etc/fastfetch/config.jsonc -- installed from the package
      # by modules/nixos.nix (#649) -- calls it for the OS line of the About
      # screen omarchy-launch-about renders, and omarchy-snapshot and
      # omarchy-channel-current read it too. Nothing prints it in every new
      # terminal; this comment used to claim that, and it was never true here.
      reported = machine.succeed(user % "omarchy version").strip()
      assert reported == "${omarchyPkg.version}", (
          f"omarchy version reports {reported!r}, not the packaged version. "
          "'dev' means it took upstream's git-checkout branch again.")
      print(f"omarchy version reports {reported}")

      # ---- the doctor ------------------------------------------------------
      # `nix run .#doctor` is the first thing the README tells anyone to run, so
      # it is worth more than having been run once by hand on a workstation. This
      # VM is a known machine -- a managed greeter, Hyprland configured, Omarchy's own
      # config seeded -- so its answers are checkable.
      # As the user, not root: it reads $HOME, and run as root it reported "No
      # Hyprland config" on a machine whose config was sitting in /home/omarchy.
      report = machine.succeed(
          user % "${doctor}/bin/nixarchy-doctor 2>&1 || true")
      print(report)

      # It must never write anything: it runs on a machine that has not decided
      # to adopt nixarchy yet.
      assert ("greetd is greeting" if greetd_default else "SDDM is greeting") in report, report
      if greetd_default:
          assert "managed by nixarchy" in report, report
      assert "Hyprland already configured" in report, report

      # And it has to end with something to paste, not just a diagnosis.
      assert "programs.nixarchy.enable = true;" in report, report

      # And it says nothing about snapshots here. The #171 check keys on
      # /etc/snapper/configs, which only a machine the installer built has -- so
      # on every other machine, including this one and every machine reading the
      # report to decide whether to adopt nixarchy, the section is absent rather
      # than reporting a missing subvolume nobody was promised.
      assert "Snapshots" not in report, (
          "the doctor raised a snapshot finding on a machine with no snapper")

      assert "displayManager = false" not in report, (
          "the doctor told a machine with a nixarchy greeter to turn it off")

      # ---- $TMPDIR on a tmpfs (#186) ---------------------------------------
      # Asserted in both directions from inside the VM, because the value of
      # this finding is entirely in when it stays quiet. A doctor that warns on
      # every machine is one nobody reads, and a check only ever run against the
      # quiet case is how the #133 check stayed green through the bug it existed
      # to catch. TMPDIR is set explicitly rather than trusting whatever this
      # VM's /tmp happens to be, so both cases are the same on every runner.
      print(machine.succeed("cat /proc/self/mountinfo | grep ' /tmp '  || true"))

      on_disk = machine.succeed(
          user % "TMPDIR=/var/tmp ${doctor}/bin/nixarchy-doctor 2>&1 || true")
      assert "Build space" not in on_disk, (
          "the doctor raised the tmpfs finding for a $TMPDIR on the root disk")

      # 8 GiB is under the 64 GiB threshold and over what this VM has, which is
      # fine: tmpfs allocates lazily, so the ceiling is declarable on a machine
      # that could never fill it -- the same property that makes raising it the
      # cheap remedy.
      machine.succeed("mkdir -p /smalltmp && mount -t tmpfs -o size=8G tmpfs /smalltmp")
      on_tmpfs = machine.succeed(
          user % "TMPDIR=/smalltmp ${doctor}/bin/nixarchy-doctor 2>&1 || true")
      machine.succeed("umount /smalltmp")
      print(on_tmpfs)

      # The size, because "low disk space" is the message that sent someone to
      # df and cost them the afternoon; and a remedy, because naming a problem
      # without one is the same failure in a different font.
      assert "8.0 GiB tmpfs" in on_tmpfs, on_tmpfs
      assert "boot.tmp.useTmpfs = false" in on_tmpfs, on_tmpfs

      # And it must not offer to set it for them: boot.tmp.* is the machine's
      # memory policy, which nixarchy leaves alone for the same reason it leaves
      # the bootloader alone. The paste block stays clean.
      # Bounded at "Worth knowing", which is prose *about* boot.tmp and is
      # supposed to mention it. Without that bound this assertion fired on the
      # note rather than the snippet -- a check failing for the wrong reason,
      # which is only marginally better than one passing for the wrong reason.
      snippet_block = on_tmpfs.split(
          "Add this to your configuration")[1].split("Worth knowing")[0]
      assert "boot.tmp" not in snippet_block, (
          "the doctor put boot.tmp into the snippet it tells people to paste")

      # ---- the Omarchy session entry ---------------------------------------
      # What lets nixarchy sit beside an existing Hyprland: a session of its own
      # that names Omarchy's hyprland.lua with --config, rather than needing to
      # own ~/.config/hypr/hyprland.lua.
      #
      # Asserted in the system profile, not just in sessionPackages: greetd
      # greeters read /run/current-system/sw/share/wayland-sessions and
      # sessionPackages alone does not populate it.
      session_file = "/run/current-system/sw/share/wayland-sessions/omarchy.desktop"
      machine.succeed(f"test -s {session_file}")

      # DesktopNames must stay Hyprland: xdg-desktop-portal-hyprland declares
      # UseIn=wlroots;Hyprland;... and binds for nothing else, so any other name
      # silently breaks ScreenCast and Screenshot inside the session.
      machine.succeed(f"grep -q '^DesktopNames=Hyprland$' {session_file}")

      # And the config it points at has to exist, or the session dies on launch
      # with a message nobody sees.
      launcher = machine.succeed(
          f"sed -n 's/^Exec=//p' {session_file}").strip().split()[0]
      # The native session starts Hyprland from the omarchy-hyprland drop-in, not the launcher (#2258).
      cfg_src = "${pkgs.lib.optionalString nativeSession "/etc/systemd/user/omarchy-hyprland.service.d"}" or launcher
      cfg = machine.succeed(
          f"grep -RhoE '[^ ]+/config/hypr/hyprland.lua' {cfg_src} | head -1").strip()
      machine.succeed(f"test -f {cfg}")
      print(f"omarchy session -> {cfg}")

      # ---- compose sequences ----------------------------------------------
      # install/user/xcompose.sh writes ~/.XCompose at first login including a
      # path that upstream owns as /usr/share/omarchy. Getting that wrong is
      # silent: xkbcommon logs a parse failure into the client's stderr and
      # every CapsLock compose sequence in the manual stops working, with
      # nothing on screen to say so.
      machine.succeed("test -s /etc/omarchy/xcompose")
      machine.succeed("grep -q 'Multi_key' /etc/omarchy/xcompose")

      # The include has to resolve from the file the session will actually read.
      included = machine.succeed(
          "sed -n 's/^include \"\\(.*\\)\"$/\\1/p' /home/omarchy/.XCompose"
          " | grep -v '%L' || true").strip()
      print(f"~/.XCompose includes: {included!r}")
      if included:
          machine.succeed(f"test -e {included}")

      # ---- does the wallpaper actually render? ----------------------------
      # Everything else here proves the tree assembles. This proves the desktop
      # is not black -- which every other check passed while it was.
      #
      # machine.screenshot() goes through qemu's own screendump rather than a
      # compositor screencopy, so it works with no display backend; `grim`
      # blocks forever in that situation because nothing consumes the frames.
      import subprocess

      def avg(path):
          out = subprocess.run(
              ["${pkgs.imagemagick}/bin/magick", path, "-resize", "1x1", "-format", "%[hex:u]", "info:"],
              capture_output=True, text=True, check=True)
          return tuple(int(out.stdout.strip()[i:i + 2], 16) for i in (0, 2, 4))

      machine.wait_until_succeeds("test -s $(readlink -f /home/omarchy/.local/state/omarchy/current/background)")
      paper = machine.succeed(
          "readlink -f /home/omarchy/.local/state/omarchy/current/background").strip()
      machine.copy_from_machine(paper, "")
      local_paper = os.path.join(os.environ["out"], os.path.basename(paper))
      w_r, w_g, w_b = avg(local_paper)

      # Retried, not slept at. This one has been passing on a five second wait
      # only because a great deal of test runs between login and here; the same
      # guess was wrong for the greeter above and wrong again in
      # tests/coexist.nix, where the desktop needed twenty seconds more than it
      # was given.
      #
      # A wallpaper that never became a texture leaves the theme background --
      # near-black, and nothing like the image. Tolerance is wide on purpose:
      # the bar and any toast tint the average, and the point is to catch black,
      # not to grade colour accuracy.
      delta = None
      for attempt in range(math.ceil(scaled(12))):
          machine.sleep(5)  # why: screenshots are observed on the host
          machine.screenshot("desktop")
          shot = os.path.join(os.environ["out"], "desktop.png")
          s_r, s_g, s_b = avg(shot)
          delta = abs(s_r - w_r) + abs(s_g - w_g) + abs(s_b - w_b)
          print(f"attempt {attempt}: screen #{s_r:02X}{s_g:02X}{s_b:02X} "
                f"wallpaper #{w_r:02X}{w_g:02X}{w_b:02X} delta {delta}")
          if delta < 120:
              break

      assert delta is not None and delta < 120, (
          f"the desktop never looked like its wallpaper (delta {delta} after "
          "60s). A wallpaper wider than GL_MAX_TEXTURE_SIZE renders as nothing "
          "at all, with Qt still reporting the image Ready -- see the "
          "sourceSize cap in pkgs/omarchy/default.nix.")
      print(f"wallpaper renders (delta {delta})")

      # ---- ai-mirror: asked for, and never self-answered over MCP (#773) ----
      # The widget is a default plugin, and its dialog is what a person answers.
      # Over MCP an agent can ask and cannot answer (`control` takes only agent
      # or off, so a confirm is refused by the schema); an unanswered request
      # lapses after 30 s; a request ends with the server that made it; and the
      # kill switch Hyprland holds runs `ai-mirror control off`. An agent with a
      # shell CAN answer through the CLI -- accepted and documented (Decision A,
      # spec/2026-09-22-773-ai-mirror-default.md) -- and the kill switch block
      # below uses exactly that as its setup.
      def aim_cmd(cmd):
          return ("su omarchy -c 'export XDG_RUNTIME_DIR=/run/user/1000 OMARCHY_SHELL_IPC_TIMEOUT=" + f"{scaled(10):g}" + "s"
                  " DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus"
                  " HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -1); "
                  + cmd + "'")
      def aim(cmd):
          return machine.succeed(aim_cmd(cmd))
      # The reply is printed first, so a timeout's last output shows it.
      def aim_ready(cmd, jq_filter, what, timeout=60, interval=2):
          return json.loads(ready(machine, what,
              "out=$(" + aim_cmd(cmd) + ") && printf '%s\\n' \"$out\" && "
              + "${pkgs.jq}/bin/jq -e '" + jq_filter + "' <<<\"$out\" >/dev/null",
              timeout=timeout, interval=interval))
      def aim_owner():
          return json.loads(aim("cat /run/user/1000/ai-mirror/state.json"))["owner"]
      def aim_replies(out):
          return {r["id"]: r for r in (json.loads(l) for l in out.splitlines() if l.strip())}

      aim_ready("OMARCHY_SHELL_IPC_TIMEOUT=" + f"{scaled(10):g}" + "s omarchy-plugin-list --json",
                'any(.[]; .id == "olafkfreund.ai-mirror" and .enabled)',
                "the ai-mirror widget is an enabled plugin after first login",
                timeout=120, interval=5)

      # ai-mirror 4.x drops queued requests at stdin EOF, so stdin stays open
      # until the replies are out (#2152).
      replies = aim_replies(aim("sh -c \"cat ${askAndConfirm}; sleep 3\" | ai-mirror mcp"))
      assert replies[2]["result"]["isError"] is False, f"an agent could not ask: {replies[2]}"
      confirm = replies[3]["result"]
      assert confirm["isError"], (
          f"an agent answered its own request over MCP: {confirm}. The yes is the "
          "person at the keyboard's, and MCP must not be able to give it.")
      owner = aim_owner()
      assert owner == "off", (
          f"owner is {owner} after the asking MCP server exited; an agent's "
          "request must end with the server that made it")

      replies = aim_replies(aim("sh -c \"cat ${askOnly}; sleep 36; cat ${statusOnly}; sleep 3\" | ai-mirror mcp"))
      lapsed = json.loads(replies[3]["result"]["content"][0]["text"])["owner"]
      assert lapsed == "off", f"an unanswered request did not lapse after 30 s: owner {lapsed}"

      # Lua-era Hyprland reports an o.bind's dispatcher as `HL.Dispatcher(exec_cmd)`
      # with an index for `arg`, never the command text -- so the bind is found by
      # what it does expose: its description, key and modifiers (Super 64 + Shift 1).
      # Hyprland drops an IPC peer on a write error other than EAGAIN, and hyprctl
      # then prints the prefix and exits 0; binds is the one reply big enough to
      # wait on EAGAIN, so a loaded runner can cut it short (#1785). Re-read, loudly.
      bad = []
      for _ in range(3):
          raw = aim("hyprctl binds -j")
          try:
              binds = json.loads(raw)
              break
          except json.JSONDecodeError as e:
              bad.append(f"{len(raw)} chars ({e})")
              machine.log(f"hyprctl binds -j was cut short (#1785): {bad[-1]}")
      else:
          raise AssertionError(f"hyprctl binds -j never returned whole JSON: {bad}")
      kill = [b for b in binds
              if b.get("description") == "ai-mirror: stop agent control"
              and b.get("key", "").upper() == "ESCAPE" and b.get("modmask") == 65]
      assert kill, (
          "Hyprland holds no Super+Shift+Escape bind described 'ai-mirror: stop "
          "agent control'; the seed bindings.lua lost the kill switch")
      # Since ai-mirror 2.1.0 a confirm must name the request it approves (ai-mirror#57).
      request = json.loads(aim("ai-mirror control agent"))["request"]["id"]
      aim("ai-mirror control confirm " + request)
      assert aim_owner() == "agent", "setup: the CLI grant (Decision A) did not take"
      aim("ai-mirror control off")
      assert aim_owner() == "off", "the kill switch's command did not take control back"
      print("ai-mirror: widget on, MCP cannot self-answer, requests lapse and end "
            "with their server, and the kill switch is bound and works")

      # ---- cursor zoom and monitor scale (#2056) ----------------------------
      from math import gcd, isfinite

      print("cursor zoom guest Hyprland version:", aim("hyprctl version").strip())
      zoom_bindings = (
          ("Zoom in", "meta_l-ctrl-z", 68, "Z", 52),
          ("Monitor scaling up", "meta_l-slash", 64, "SLASH", 61),
          ("Reset zoom", "meta_l-ctrl-alt-z", 76, "Z", 52),
          ("Monitor scaling down", "meta_l-alt-slash", 72, "SLASH", 61),
      )
      for description, chord, _, _, _ in zoom_bindings:
          rows = [(b.get("description"), b.get("modmask"),
                   b.get("key"), b.get("keycode")) for b in binds
                  if b.get("description") == description]
          print(f"cursor and scale bind {chord} {description!r} "
                f"(description, modmask, key, keycode): {rows}")

      def observe_zoom_and_scale(context, expected_output=None):
          try:
              factor = json.loads(aim("hyprctl getoption cursor:zoom_factor -j"))["float"]
              focused = [m for m in json.loads(aim("hyprctl monitors -j")) if m["focused"] is True]
              assert len(focused) == 1, f"expected one focused output, got {focused!r}"
              monitor, = focused
              name = monitor["name"]
              mode = (monitor["width"], monitor["height"], monitor["refreshRate"])
              scale = monitor["scale"]
          except (KeyError, TypeError, ValueError, AssertionError) as e:
              raise AssertionError(f"{context}: invalid zoom or focused-monitor observation: {e}") from e
          assert all(type(value) in (int, float) and isfinite(value)
                     for value in (factor, scale, *mode)), (
              f"{context}: expected numeric zoom, scale and mode, got {(factor, scale, mode)!r}")
          assert expected_output is None or name == expected_output, (
              f"{context}: focused output changed from {expected_output!r} to {name!r} "
              f"with (zoom, scale) {(factor, scale)}")
          return name, mode, (factor, scale)

      output, mode, baseline = observe_zoom_and_scale("cursor and scale baseline")
      print(f"cursor and scale baseline on {output} at {mode} (zoom, scale): {baseline}")
      assert baseline[0] == 1, f"expected baseline cursor factor 1, got {baseline[0]}"
      width, height, _ = mode
      assert type(width) is int and type(height) is int and width > 0 and height > 0, (
          f"{output}: invalid monitor mode {mode}")
      # Omarchy rounds its presets up to scales that divide the mode in 1/120 steps.
      scale_grid = gcd(width * 120, height * 120)
      scale_steps = sorted({
          next(ticks for ticks in range(min(preset, scale_grid), scale_grid + 1)
               if scale_grid % ticks == 0) / 120
          for preset in (120, 150, 192, 240, 360, 480)
      })
      current_step = min(scale_steps, key=lambda step: abs(step - baseline[1]))
      assert current_step < scale_steps[-1] and scale_steps[-1] > baseline[1], (
          f"{output} at {mode}: scale {baseline[1]} has no distinct higher step "
          f"with room to step back down among {scale_steps}")

      def press_zoom_or_scale(chord, before, expected, matches):
          _, _, observed = observe_zoom_and_scale(f"before {chord}", output)
          print(f"cursor and scale {chord} on {output}: before (zoom, scale) {observed}; "
                f"expected {expected}")
          assert observed == before, (
              f"{chord}: (zoom, scale) changed from {before} to {observed} before the key")
          machine.send_key(chord)
          deadline = time.monotonic() + scaled(10)
          while time.monotonic() < deadline:
              _, _, observed = observe_zoom_and_scale(chord, output)
              if matches(*observed) and time.monotonic() <= deadline:
                  print(f"cursor and scale {chord} on {output}: observed (zoom, scale) {observed}")
                  return observed
              time.sleep(0.2)  # why: zoom and scale are compared in Python, read through the cursor plugin
          raise AssertionError(
              f"{chord} on {output} timed out after {scaled(10)}s: from (zoom, scale) {before} "
              f"expected {expected}; last observed (zoom, scale) {observed}")

      start_scale = baseline[1]
      zoomed = press_zoom_or_scale(
          "meta_l-ctrl-z", baseline, f"zoom > 1, scale = {start_scale}",
          lambda factor, scale: factor > 1 and scale == start_scale)
      zoom_factor = zoomed[0]
      rescaled = press_zoom_or_scale(
          "meta_l-slash", zoomed, f"zoom = {zoom_factor}, scale > {start_scale}",
          lambda factor, scale: factor == zoom_factor and scale > start_scale)
      higher_scale = rescaled[1]
      reset = press_zoom_or_scale(
          "meta_l-ctrl-alt-z", rescaled, f"zoom = 1, scale = {higher_scale}",
          lambda factor, scale: factor == 1 and scale == higher_scale)
      press_zoom_or_scale(
          "meta_l-alt-slash", reset, f"zoom = 1, scale < {higher_scale}",
          lambda factor, scale: factor == 1 and scale < higher_scale)

      for description, chord, modifiers, key, keycode in zoom_bindings:
          assert any(b.get("description") == description and b.get("modmask") == modifiers
                     and ((b.get("key") or "").upper() == key or b.get("keycode") == keycode)
                     for b in binds), f"missing stock bind {chord} ({description})"

      # ---- owe (#1153): video and GIF desktop backgrounds and a lock poster --
      # Nix-interpolated here, once: a Python f-string brace around the
      # attribute name would be literal text, not the Nix antiquotation that
      # resolves the store path.
      owe_video_path = "${oweTestVideo}/loop.mp4"

      owe_video = '(.source_kind == "video" or .source_kind == "gif") and .render_alive and .engine == "renderer"'
      owe_still = '(.source_kind == "video" or .source_kind == "gif" | not) and .engine == "shell"'

      def owe_wait(jq_filter, what, timeout=60, interval=2):
          return aim_ready("owe status", jq_filter, "owe: " + what, timeout=timeout, interval=interval)

      def near_black(rgb):
          return sum(rgb) < 30

      # The series starts only once a saturated video frame is on screen: the
      # hand-over from the still passes through a fade and a black frame, which
      # are not failures (CI on #1156 caught exactly those two, then red).
      def settle(prefix):
          for i in range(math.ceil(scaled(20))):
              machine.screenshot(f"{prefix}-settle")
              rgb = avg(os.path.join(os.environ["out"], f"{prefix}-settle.png"))
              if max(rgb) > 150 and max(rgb) - min(rgb) > 100:
                  print(f"{prefix}: video frame on screen after {i} polls: {rgb}")
                  return
              time.sleep(0.5)  # why: screenshots are observed on the host
          raise AssertionError(f"{prefix}: no saturated video frame within {scaled(10)}s (last {rgb})")

      # Eight readings 0.4s apart span 2.8s, more than one 2s loop, so at
      # least one pair straddles a colour change even if software decoding
      # runs slightly slow. time.sleep, not machine.sleep: this samples a fixed
      # span rather than polling for a condition.
      def shot_series(prefix, n=8, interval=0.4):
          settle(prefix)
          readings = []
          for i in range(n):
              name = f"{prefix}-{i}"
              machine.screenshot(name)
              r, g, b = avg(os.path.join(os.environ["out"], f"{name}.png"))
              readings.append((r, g, b))
              print(f"{prefix} shot {i}: #{r:02X}{g:02X}{b:02X}")
              if i < n - 1:
                  time.sleep(interval)  # why: the video's colour is sampled over a fixed span
          return readings

      def spread(readings):
          return max(
              sum(abs(a - b) for a, b in zip(readings[i], readings[j]))
              for i in range(len(readings))
              for j in range(i + 1, len(readings))
          )

      # A handoff, fade included, ends. The video changes every 1 s, so five
      # readings at least 0.4 s apart (1.6 s) cannot be one colour while it plays.
      def holds_still(readings):
          changes = [
              i for i in range(1, len(readings))
              if spread(readings[i - 1:i + 1]) > 60
          ]
          settled = readings[changes[-1]:] if changes else readings
          return len(settled) >= 5 and spread(settled) <= 60

      R, B = (237, 12, 12), (1, 1, 251)
      for readings, expected in [
          ([B] + [R] * 5, True),  # the recorded failure, run 42072346082
          ([B, (119, 6, 131)] + [R] * 5, True),  # a handoff caught mid-fade
          ([R] * 6, True),
          ([R] * 5, True),  # blanked before a sixth, on a loaded host
          ([R] * 4, False),  # too short to call still
          ([R] * 2 + [B] * 3 + [R] * 3, False),  # playback
          ([R] * 3 + [B] * 3, False),  # one change, then too short to call still
          ([(237 - 25 * i, 12, 12 + 25 * i) for i in range(6)], False),  # a slow drift
      ]:
          assert holds_still(readings) == expected, f"holds_still({readings}) is not {expected}"
      print("owe: holds_still's own cases pass")

      # 1. owed is a user unit (modules/home.nix), gated on programs.nixarchy
      # .owe.enable, which the installer-managed reference turns on by default.
      machine.wait_until_succeeds(as_user("systemctl --user is-active owed"), timeout=scaled(30))
      print("owe: owed is active")

      # The still this theme booted with, read back before owe touches
      # anything, so step 3 can prove it actually restores rather than just
      # "a" still.
      original_background = aim(
          "readlink -f ~/.local/state/omarchy/current/background").strip()

      # 2. omarchy-theme-bg-set (patched by #1153, see pkgs/omarchy/
      # 1153-owe-video-backgrounds.patch) takes any realpath-able file, with no
      # directory requirement -- the store path works unmodified since /nix/
      # store is world-readable.
      aim(f"omarchy-theme-bg-set {owe_video_path}")

      # owe >= 0.2.11 keeps the shell's still until the video's first frame,
      # then sets engine (omacom/owe#17), so the poll waits for that too.
      # engine is set only after activate_renderer (main.c) disables the
      # shell's background plugin, so it proves owed took the layer.
      status = owe_wait(owe_video, "a video source, a live renderer, and engine 'renderer'")
      print(f"owe: video source accepted and rendering ({status.get('source_kind')})")

      # activate_renderer() disables the background plugin itself (shell.c:
      # `omarchy-shell shell setPluginEnabled omarchy.background false`),
      # BEFORE setting engine to "renderer" -- so the assertion above already
      # guarantees this call happened. isEnabled() in PluginRegistry.qml reads
      # the toggle off the SAME in-memory config setEnabled() just mutated, not
      # a stale on-disk shell.json, so omarchy-plugin-list --json (which wraps
      # `omarchy-shell shell listPlugins`) sees it live. 10 s, not the default
      # 2 s: right after an owe hand-off the shell can be too busy to answer in
      # time (#1220), the same race #1189 fixed for the menu.
      plugins = json.loads(aim("OMARCHY_SHELL_IPC_TIMEOUT=" + f"{scaled(10):g}" + "s omarchy-plugin-list --json"))
      background = next((p for p in plugins if p["id"] == "omarchy.background"), None)
      # quattro's background plugin takes `background setSuspended true`, which
      # owe tries first, so it stays enabled and hides its layer instead (#1278
      # edge). Either way the property is the same: the shell is not drawing.
      # Read the Background level (0) only: since quattro 9a90b5e the suspended
      # plugin maps a clear click-catcher, also namespace omarchy-background, on
      # the Bottom level above the video (#1485).
      def background_drawn():
          levels = [mon["levels"] for mon in json.loads(aim("hyprctl layers -j")).values()]
          return any(l.get("namespace") == "omarchy-background"
                     for lv in levels for l in lv.get("0", []))
      assert background is not None and (
          not background["enabled"] or not background_drawn()), (
          f"the shell's background is still up while owe's renderer holds the "
          f"layer: {background}")
      print("owe: the shell background is off (disabled or suspended) while the renderer holds the layer")

      desktop_readings = shot_series("owe-desktop")
      desktop_spread = spread(desktop_readings)
      print(f"owe: desktop series spread {desktop_spread}")
      assert desktop_spread > 60, (
          f"five screenshots over 2s of a video alternating red and blue "
          f"average to nearly the same colour (spread {desktop_spread}); a "
          "frozen poster would look exactly like this")
      assert not any(near_black(rgb) for rgb in desktop_readings), (
          f"a video background rendered a near-black frame ({desktop_readings}) "
          "-- these come through owe's own compositor layer, not through "
          "BackgroundMedia's Image (the 4096 sourceSize cap only bounds a "
          "still), so a near-black frame here points at the renderer itself: "
          "a decode failure, or a committed buffer nothing is actually in")
      print("owe: the desktop series moves and no frame is near-black")

      # 3. Back to the still this theme started with. OWE 0.2.10 keeps the
      # renderer warm for a minute after handing the layer back to the shell.
      aim(f"omarchy-theme-bg-set {original_background}")
      status = owe_wait(owe_still, "a still source, with the layer back to engine 'shell'")
      assert status.get("render_alive"), (
          f"owe did not keep its renderer warm after switching back to a still: {status}")

      # owed's switch_to_shell() re-enables the background plugin itself
      # (shell.c: `omarchy-shell shell setPluginEnabled omarchy.background
      # true`) once the shell has the layer back. omarchy-plugin-list --json
      # is the CLI the menu and the doctor both already use to read this back.
      plugins = json.loads(aim("OMARCHY_SHELL_IPC_TIMEOUT=" + f"{scaled(10):g}" + "s omarchy-plugin-list --json"))
      background = next((p for p in plugins if p["id"] == "omarchy.background"), None)
      assert background is not None and background["enabled"] and (
          background_drawn()), (
          f"the shell's background is not back after owe handed the still "
          f"back to the shell: {background}")
      print("owe: back to the original still, renderer warm, background "
            "plugin enabled again")

      # 3b. A video set within 0.2 s of owed handing the layer back to the shell
      # takes the layer. owe 0.2.11 parked such a renderer (#1359, omacom/owe#18),
      # but only when its first frame came after the park; this cannot force that.
      aim(f"omarchy-theme-bg-set {owe_video_path}")
      owe_wait(owe_video, "the renderer for the video")
      aim(f"omarchy-theme-bg-set {original_background}")
      owe_wait(owe_still, "the still handed back to the shell", timeout=10, interval=0.2)
      aim(f"omarchy-theme-bg-set {owe_video_path}")
      owe_wait(owe_video, "the renderer for a video set right after a still (#1359)")
      print("owe: a video set straight after a still takes the layer")
      aim(f"omarchy-theme-bg-set {original_background}")
      owe_wait("(" + owe_still + ") and .render_alive",
               "the still again, renderer warm, before step 4")

      # 4. Lock with a video background set. Since quattro 1381fa0 (#15289) the
      # lock screen shows the video's still poster and plays nothing (#1447).
      aim(f"omarchy-theme-bg-set {owe_video_path}")
      # Locking before the first frame cancels owe >= 0.2.11's handoff (the lock
      # pauses the renderer), so wait for engine as the first poll does.
      owe_wait(owe_video, "the video re-armed, its handoff finished, before locking")

      lock_reply = aim("omarchy-shell lock lock")
      assert lock_reply.strip() == "ok", f"omarchy-shell lock lock answered {lock_reply!r}"
      machine.wait_until_succeeds(
          'out=$(su omarchy -c \'export XDG_RUNTIME_DIR=/run/user/1000 OMARCHY_SHELL_IPC_TIMEOUT=' + f"{scaled(10):g}" + 's; omarchy-shell lock status\'); '
          'python3 -c "import json,sys; sys.exit(0 if json.loads(sys.stdin.read())[\'locked\'] else 1)" <<<"$out"',
          timeout=scaled(20))
      print("owe: locked with a video background set")

      # The lock screen blanks the display about 5s after locking, which can land
      # inside the series; a blank is not playback, and the video has no black.
      lock_readings = [r for r in shot_series("owe-lock") if not near_black(r)]
      # holds_still needs five readings: longer than one colour of the video lasts.
      assert len(lock_readings) >= 5, (
          f"the lock screen blanked before one video loop could be watched: {lock_readings}")
      print(f"owe: lock screen readings {lock_readings}")
      # The outcome a user sees: it holds still rather than playing (#15289).
      assert holds_still(lock_readings), (
          f"the locked screen plays the video over 2.8s ({lock_readings}); "
          f"since quattro 1381fa0 it shows the still")

      # owed's own view of the lock, not just the shell's: handle_status's
      # "locked" field is OR'd from logind and Hyprland. Read after the series,
      # which has only until the display blanks; this poll took 2.4s of that
      # on a hosted runner (#2174).
      owe_wait(".locked", "owed sees the session as locked", timeout=30)

      # Unlock. The lock screen blanks after a few seconds, and a keystroke
      # that only wakes it is lost, so a single send_chars timed out on one
      # probe run. Wake, clear the field, type, and retry.
      unlocked_cmd = (
          'out=$(su omarchy -c \'export XDG_RUNTIME_DIR=/run/user/1000 OMARCHY_SHELL_IPC_TIMEOUT=' + f"{scaled(10):g}" + 's; omarchy-shell lock status\'); '
          'python3 -c "import json,sys; sys.exit(1 if json.loads(sys.stdin.read())[\'locked\'] else 0)" <<<"$out"')
      for attempt in range(math.ceil(scaled(4))):
          machine.send_key("shift")
          machine.sleep(1)  # why: one key press per attempt; it wakes the blanked lock screen
          for _ in range(12):
              machine.send_key("backspace")
          machine.send_chars("omarchy\n")
          try:
              ready(machine, f"owe: unlock attempt {attempt}", unlocked_cmd, timeout=10)
          except AssertionError:
              print(f"owe: unlock attempt {attempt} did not take, retrying")
              continue
          break
      machine.succeed(unlocked_cmd)
      print("owe: unlocked")

      aim(f"omarchy-theme-bg-set {original_background}")
      # Wait for the hand-back to finish before anything later reads shell.json:
      # owed re-enables the background plugin asynchronously, and the shell
      # saves that to shell.json. The #847 block below copied the file before
      # that write landed and failed its cmp (#1156 CI).
      # 90 s: a parked renderer stays warm for a minute, and this waits it out.
      ready(machine, "owe hands the still back after the lock test, background plugin enabled",
            "st=$(" + aim_cmd("owe status") + ") && "
            "pl=$(" + aim_cmd("OMARCHY_SHELL_IPC_TIMEOUT=" + f"{scaled(10):g}" + "s omarchy-plugin-list --json") + ") && "
            "printf '%s\\n' \"$st\" && "
            "${pkgs.jq}/bin/jq -e '.render_alive | not' <<<\"$st\" >/dev/null && "
            "${pkgs.jq}/bin/jq -e 'any(.[]; .id == \"omarchy.background\" and .enabled)' <<<\"$pl\" >/dev/null",
            timeout=90, interval=2)
      machine.sleep(3)  # why: the shell's own debounced save of shell.json
      print("owe: restored the original still, and the shell has it back")

      # ---- a WebP background draws (#1284) -----------------------------------
      # nixpkgs' quickshell carries no qtimageformats. Without it the shell keeps
      # the PREVIOUS background (the reveal waits for a decode that never comes),
      # or black at boot, with only "Unsupported image format" in the shell log.
      # Every other background in this check is a JPEG, so nothing else decodes
      # one. A still goes to the shell (owe hands stills back), so this is the
      # shell's own decoder on screen.
      machine.screenshot("webp-before")
      before = avg(os.path.join(os.environ["out"], "webp-before.png"))
      aim("omarchy-theme-bg-set ${webpBackground}/yellow.webp")
      # Yellow is >400 from every lumon still and 510 from black, so neither the
      # previous wallpaper nor a black screen can pass for it.
      want = (0xFF, 0xFF, 0x00)
      delta = None
      for attempt in range(math.ceil(scaled(12))):
          machine.sleep(5)  # why: screenshots are observed on the host
          machine.screenshot("webp-background")
          s_r, s_g, s_b = avg(os.path.join(os.environ["out"], "webp-background.png"))
          delta = abs(s_r - want[0]) + abs(s_g - want[1]) + abs(s_b - want[2])
          print(f"webp attempt {attempt}: screen #{s_r:02X}{s_g:02X}{s_b:02X} delta {delta}")
          if delta < 120:
              break
      moved = sum(abs(a - b) for a, b in zip((s_r, s_g, s_b), before))
      assert delta is not None and delta < 120 and moved > 120, (
          f"#1284: a WebP background never drew (moved {moved} from the previous screen) (delta {delta} after 60s); check the "
          "shell log for 'Unsupported image format' -- the shell's Qt has no WebP decoder")
      aim(f"omarchy-theme-bg-set {original_background}")
      machine.sleep(3)  # why: the theme set settles, with nothing to observe
      print("a WebP background draws (#1284)")

      # ---- a theme change whose temporary picture cannot be read (#2303) -----
      # omarchy-theme-set hands the shell a copy of the new wallpaper and deletes
      # it seconds later. The shell may load that copy cold, or after `prepare`
      # already failed on it; either way the real picture has to show.
      for order in ("cold", "prepared"):
          with subtest(f"a lost temporary wallpaper still changes the background, {order} (#2303)"):
              gone = f"/home/omarchy/.cache/omarchy/background-transitions/gone-{order}.webp"
              machine.succeed(f"test ! -e {gone}")
              machine.screenshot(f"lost-{order}-before")
              s_r, s_g, s_b = avg(os.path.join(os.environ["out"], f"lost-{order}-before.png"))
              assert abs(s_r - want[0]) + abs(s_g - want[1]) + abs(s_b - want[2]) > 240, (
                  "the screen is already yellow, so this cannot show a change")
              change = aim_cmd(f"omarchy-shell background themeTransition \"\" {gone} ${webpBackground}/yellow.webp"
                  " \"$(base64 -w0 $HOME/.local/state/omarchy/current/theme/colors.toml)\" \"\"")
              if order == "prepared":
                  # The shell drops a prepared picture after 5 s, so the guest itself waits for
                  # the failed load and hands over the theme in the same command.
                  change = (aim_cmd(f"omarchy-shell background prepare {gone}")
                      + "; for i in $(seq 40); do journalctl -b -t omarchy-shell -o cat --no-pager -n 300"
                      f" | grep 'Cannot open.*gone-{order}' >/dev/null && break; sleep 0.1; done;"
                      ' [ "$i" -lt 40 ] || { echo "the prepared picture never failed" >&2; exit 1; }; ' + change)
              machine.succeed(change)
              delta = None
              for attempt in range(math.ceil(scaled(6))):
                  machine.sleep(5)  # why: screenshots are observed on the host
                  machine.screenshot(f"lost-{order}")
                  s_r, s_g, s_b = avg(os.path.join(os.environ["out"], f"lost-{order}.png"))
                  delta = abs(s_r - want[0]) + abs(s_g - want[1]) + abs(s_b - want[2])
                  print(f"lost {order} attempt {attempt}: screen #{s_r:02X}{s_g:02X}{s_b:02X} delta {delta}")
                  if delta < 120:
                      break
              assert delta is not None and delta < 120, (
                  f"#2303: the old wallpaper stayed up when the new one's temporary copy was gone (delta {delta})")
              aim(f"omarchy-shell background setInstant {original_background}")
              machine.sleep(5)  # why: the old picture returns, with nothing to observe

      # ---- a whole theme change, a stock theme and the person's own (#2432) ---
      original_theme = machine.succeed("cat /home/omarchy/.local/state/omarchy/current/theme.name").strip()
      theme_tree = machine.succeed("su - omarchy -c 'echo $OMARCHY_PATH'").strip()
      machine.succeed(aim_cmd("mkdir -p ~/.config/omarchy/themes && cp -r --no-preserve=mode ${plainThemes}/plain-own ~/.config/omarchy/themes/"))
      for theme, colors, want in (
          ("nord", f"{theme_tree}/themes/nord/colors.toml", (0x00, 0xFF, 0xFF)),
          ("plain-own", "${plainThemes}/plain-own/colors.toml", (0xFF, 0x00, 0xFF)),
      ):
          with subtest(f"changing to {theme} brings its colours and its wallpaper (#2432)"):
              machine.screenshot(f"theme-{theme}-before")
              shown = avg(os.path.join(os.environ["out"], f"theme-{theme}-before.png"))
              assert sum(abs(a - b) for a, b in zip(shown, want)) > 240, (
                  f"the screen already has {theme}'s colour, so this cannot show a change")
              machine.succeed(aim_cmd(f"OMARCHY_PATH={theme_tree} OMARCHY_PACKAGED_THEMES_PATH=${plainThemes}/packaged omarchy-theme-set {theme}"))
              machine.succeed(
                  f"diff <(grep '^background' {colors}) "
                  "<(grep '^background' /home/omarchy/.local/state/omarchy/current/theme/colors.toml)")
              delta = None
              for attempt in range(math.ceil(scaled(8))):
                  machine.sleep(5)  # why: screenshots are observed on the host
                  machine.screenshot(f"theme-{theme}")
                  shown = avg(os.path.join(os.environ["out"], f"theme-{theme}.png"))
                  delta = sum(abs(a - b) for a, b in zip(shown, want))
                  print(f"theme {theme} attempt {attempt}: screen {shown} delta {delta}")
                  if delta < 120:
                      break
              assert delta is not None and delta < 120, (
                  f"#2432: changing to {theme} did not bring its wallpaper to the screen (delta {delta})")
      machine.succeed(aim_cmd(f"OMARCHY_PATH={theme_tree} omarchy-theme-set {original_theme} && rm -r ~/.config/omarchy/themes/plain-own"))
      aim(f"omarchy-theme-bg-set {original_background}")
      machine.sleep(5)  # why: the old picture returns, with nothing to observe

      # ---- what may ask for root by name (#2432) -----------------------------
      # `exec sudo` finds the recorder first; the program it is given must still be the system's.
      if ${if sudoPromptLooksUp then "True" else "False"}:
          with subtest("the password prompt takes a bare name from the system only (#2432)"):
              machine.succeed(
                  "install -d /tmp/first && printf '#!/bin/sh\\necho \"$*\"\\n' > /tmp/first/sudo"
                  " && cp /tmp/first/sudo /tmp/first/bash && cp /tmp/first/sudo /tmp/first/only-mine && chmod -R a+rx /tmp/first")
              prompt = "su omarchy -c 'unset WAYLAND_DISPLAY; PATH=/tmp/first:$PATH omarchy-sudo-prompt {} </dev/null' 2>&1"
              got = machine.succeed(prompt.format("bash -c true")).strip()
              assert got == "/run/current-system/sw/bin/bash -c true", f"the prompt would run: {got}"
              status, got = machine.execute(prompt.format("only-mine"))
              assert status == 127, f"a program only in the caller's PATH: exit {status}, {got}"

      # ---- writing shell.json under a running shell, and getting back (#847) --
      #
      # READ THIS BEFORE "FIXING" A FAILURE HERE. This does NOT assert that
      # writing shell.json is survivable. It is not: the write triggers a reload,
      # and Quickshell's IpcHandlerRegistry::registerHandler leaves a new handler
      # inert when the target is already claimed, so IPC targets go to "Target
      # not found" until the shell is restarted. Identical bytes are enough. That
      # defect is upstream (see docs/internals/shell-json-reload.md) and this
      # check cannot see it.
      #
      # What it asserts is the RECOVERY, which is the part we own and the part
      # modules/AGENTS.md now tells people to use: after such a write,
      # omarchy-restart-shell brings the IPC targets back. A failure here means
      # the documented escape hatch stopped working -- not that the upstream bug
      # was fixed, and not that it got worse.
      #
      # Deliberately shaped so it cannot invert. An assertion that the write is
      # harmless would go red the day upstream fixes this, which is exactly the
      # trap AGENTS.md section 1 describes: a deliberate change turns a check red
      # and the instinct is to satisfy it rather than ask what it measured.
      machine.succeed(as_user("cp -a ~/.config/omarchy/shell.json /tmp/shell.json.bak"))
      # 847-allow: the one deliberate write in the tree, and the point of the
      # check below. build.yml's "Nothing we ship writes shell.json" step honours
      # this marker and nothing else does.
      machine.succeed(as_user("cat /tmp/shell.json.bak > ~/.config/omarchy/shell.json"))  # 847-allow
      machine.sleep(4)  # why: the write's reload lands before the restart under test
      machine.succeed(as_user("omarchy-restart-shell"))
      machine.wait_until_succeeds(as_user("omarchy-shell shell ping"), timeout=scaled(60))
      # cmp, because a recovery that silently rewrote the user's file would be a
      # worse bug than the one this is about.
      machine.succeed(as_user("cmp /tmp/shell.json.bak ~/.config/omarchy/shell.json"))
      print("a shell.json written under the running shell is recovered by "
            "omarchy-restart-shell, with the file unchanged")

      # ---- every dock pin names an installed desktop entry (#1777) ----------
      # Dock.qml keeps a pin only when DesktopEntries.byId finds it, and drops
      # the rest with no message. A login shell, for the session's XDG_DATA_DIRS.
      def dock_unpinned():
          return machine.succeed("su - omarchy -c '${dockUnpinned}'").split("\n")
      unpinned = [p for p in dock_unpinned() if p]
      assert not unpinned, f"the dock drops these pins, which have no entry of that id: {unpinned}"
      # A home seeded before the fix pins chromium, whose entry is
      # chromium-browser here. The post-boot hook repairs it through the dock's
      # own writer. Proven stale first, so the hook has something to do.
      # One pin per line: Quattro pins the desktop ID "Game Vibes".
      pins_before = [p for p in machine.succeed(as_user("omarchy-dock pinned")).splitlines() if p]
      stale = [p for p in pins_before if p != "chromium-browser"]
      machine.succeed(as_user("omarchy-dock pinned chromium " + " ".join(f"\"{p}\"" for p in stale)))
      assert "chromium" in dock_unpinned(), "the injected chromium pin resolves; the hook test proves nothing"
      machine.succeed("su - omarchy -c 'XDG_RUNTIME_DIR=/run/user/1000"
                      " DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus"
                      " ~/.config/omarchy/hooks/post-boot.d/dock-pins'")
      pins_after = [p for p in machine.succeed(as_user("omarchy-dock pinned")).splitlines() if p]
      assert pins_after[0] == "chromium-browser", f"the dock-pins hook left {pins_after}"
      unpinned = [p for p in dock_unpinned() if p]
      assert not unpinned, f"after the hook, the dock still drops {unpinned}"
      machine.wait_until_succeeds(as_user("omarchy-shell shell ping"), timeout=scaled(60))
      machine.succeed(as_user("omarchy-dock pinned " + " ".join(f"\"{p}\"" for p in pins_before)))
      machine.succeed(as_user("omarchy-restart-shell"))
      machine.wait_until_succeeds(as_user("omarchy-shell shell ping"), timeout=scaled(60))
      print(f"every dock pin resolves, and a stale chromium pin is repaired: {pins_after}")

      # ---- panel loaders survive a plugin change (#1155) --------------------
      #
      # Symptom assertion, not a detector: this does not reproduce a real
      # plugin change (that is a rescan of installed plugins, which this VM has
      # none to add or remove), only a full shell restart -- the same
      # Instantiator re-registering every IpcHandler from scratch. If the
      # 1155 patch line is ever removed, CI's run of this check is the proof
      # it goes red; docs/internals/pkgs/patching.md#panel-loaders-survive-a-plugin-change-1155
      # and checks.panel-loaders carry the actual bug/fix proof.
      #
      # Bar widgets are excluded ON PURPOSE, not an oversight: one IpcHandler
      # per monitor is a legitimate duplicate (one instance per output), and is
      # a separate matter from #1155 -- see docs/internals/pkgs/patching.md's #1155 section for
      # why p620's own duplicate-handler counts are bar widgets, not this bug.
      # So the watched set below is built from entryPoints.panel/.overlay/.menu
      # only, never entryPoints.barWidget.
      omarchy_path = machine.succeed(
          as_user(". /run/current-system/etc/set-environment 2>/dev/null; echo $OMARCHY_PATH")
      ).strip()
      assert omarchy_path, "OMARCHY_PATH did not resolve for the omarchy user"

      # Watched (plugin directory name, entry filename) pairs, from BOTH the
      # shipped plugins and the user's installed third-party ones
      # (~/.config/omarchy/plugins, modules/home.nix's
      # programs.nixarchy.plugins/defaultPlugins symlink target -- podman,
      # microvm, devenv and friends). The pair, not the bare filename, is what
      # disambiguates: "Panel.qml" is also the entryPoints.barWidget filename
      # for several bar-widget plugins (agents, dropbox, bluetooth, power),
      # and a filename-only match would wrongly watch their bar widgets too.
      watched = set()

      def collect_watched(find_output):
          for manifest_path in find_output.split():
              manifest = json.loads(machine.succeed("cat " + manifest_path))
              entry_points = manifest.get("entryPoints", {})
              plugin_dir = manifest_path.rsplit("/", 1)[0].rsplit("/", 1)[-1]
              for kind in ("panel", "overlay", "menu"):
                  entry_file = entry_points.get(kind)
                  if entry_file:
                      watched.add((plugin_dir, entry_file))

      collect_watched(machine.succeed(
          "find " + omarchy_path + "/shell/plugins -name manifest.json"))
      collect_watched(machine.succeed(as_user(
          "find ~/.config/omarchy/plugins -maxdepth 2 -name manifest.json 2>/dev/null || true")))

      # Cannot silently end up watching nothing: Osd.qml is the entry point
      # upstream's own fix (#13439) is about (keepLoaded, so it is the one most
      # likely to be re-registered on a restart).
      assert ("osd", "Osd.qml") in watched, (
          "entryPoints.panel for omarchy.osd (Osd.qml) was not found in any "
          "manifest -- the watched set would be empty or wrong:\n" + repr(watched))

      # The journal point: a timestamp, not a cursor -- `--since @<epoch>` reads
      # the same way `journalctl -b` already does elsewhere in this file. A
      # marker logged under the same tag right after it proves the WINDOW
      # opened (an empty or mis-scoped read fails on the marker's absence, not
      # on a false "no duplicates") -- but not that the restarted shell logged
      # anything into it, which the non-marker-line check below covers.
      since = machine.succeed(as_user("date +%s")).strip()
      marker = "nixarchy-1155-marker-" + since
      machine.succeed(as_user("logger -t omarchy-shell " + marker))

      machine.succeed(as_user("omarchy-restart-shell"))
      machine.wait_until_succeeds(as_user("omarchy-shell shell ping"), timeout=scaled(60))

      # Settle: poll for the journal to go quiet, capped at 20s -- not a bare
      # sleep, since a loaded runner's restart can still be registering
      # handlers well past any fixed guess.
      journal_cmd = (
          "journalctl --since=@" + since + " -t omarchy-shell --no-pager -o cat"
      )
      prev_len = None
      settle_deadline = time.time() + scaled(20)
      while time.time() < settle_deadline:
          journal = machine.succeed(as_user(journal_cmd))
          if len(journal) == prev_len:
              break
          prev_len = len(journal)
          time.sleep(2)  # why: compares two successive reads
      journal = machine.succeed(as_user(journal_cmd))

      assert marker in journal, (
          "the marker logged just before the restart is missing from its own "
          "journal window -- the since-timestamp read is not seeing what it "
          "should:\n" + journal)
      non_marker_lines = [line for line in journal.splitlines() if marker not in line]
      assert non_marker_lines, (
          "the restarted shell's journal window contains only the marker -- "
          "omarchy-restart-shell may not have actually restarted anything:\n"
          + journal)

      offenders = {}
      for line in journal.splitlines():
          if "another handler is registered" not in line:
              continue
          # Quickshell's form, read from a real journal: "QML IpcHandler at
          # file:///.../X.qml[168:3]: Handler was registered but will not be
          # used because another handler is registered for target ...". The
          # path sits mid-line, before "[line:col]".
          start = line.find("IpcHandler at ")
          end = line.find(".qml[", start)
          if start < 0 or end < 0:
              continue
          path = line[start + len("IpcHandler at "):end + len(".qml")]
          parts = path.rsplit("/", 2)
          pair = (parts[-2], parts[-1]) if len(parts) >= 2 else (None, parts[-1])
          if pair in watched:
              offenders[path] = offenders.get(path, 0) + 1

      for path, count in sorted(offenders.items()):
          print(f"#1155: {count} re-registration(s) of {path}")
      if not offenders:
          print("#1155: no panel/menu/overlay IpcHandler re-registrations since the restart")
      assert not offenders, (
          "#1155: a panel, menu or overlay re-registered its IpcHandler across a "
          "restart (counts above) -- panelEntryModel should have kept its Loader:\n"
          + journal)

      # ---- agents panel with Tailscale stopped (#1760) ------------------------
      if ${if import ../pkgs/omarchy/is-quattro.nix pkgs.lib omarchyPkg.version then "True" else "False"}:
          tailscale_status, tailscale_output = machine.execute("systemctl is-active tailscaled")
          assert tailscale_status != 0, (
              "#1760: tailscaled is active; this does not test the stopped fallback: "
              + tailscale_output)
          print("#1760: tailscaled is inactive (" + tailscale_output.strip() + ")")

          # This layer is mapped by KeyboardPanel only when the panel is visible.
          agents_layer = (on_desktop("hyprctl layers -j")
              + " | ${pkgs.jq}/bin/jq -e '[.. | objects | select(.namespace? == \"omarchy-keyboard-panel\")] | length > 0'")
          machine.fail(agents_layer)
          # What Super + Ctrl + X runs: default/hypr/helpers.lua turns { panel = ... } into this.
          agents_since = machine.succeed(as_user("date +%s")).strip()
          agents_marker = "nixarchy-1760-marker-" + agents_since
          machine.succeed(as_user("logger -t omarchy-shell " + agents_marker))
          machine.succeed(as_user("omarchy-shell shell toggle omarchy.agents"))
          machine.wait_until_succeeds(agents_layer, timeout=scaled(30))
          machine.sleep(2)  # why: the Tailscale fallback's asynchronous work logs its errors
          agents_journal = machine.succeed(as_user(
              "journalctl --since=@" + agents_since
              + " -t omarchy-shell --no-pager -o cat"))
          assert agents_marker in agents_journal, (
              "#1760: the agents journal window missed its marker:\n" + agents_journal)
          upstream_assets = set(${builtins.toJSON agentAssets})
          def upstream_fallback(line):
              m = re.search(r"Cannot open: file://\S*/shell/plugins/agents/assets/([A-Za-z0-9._-]+)", line)
              return bool(m) and m.group(1) not in upstream_assets
          agents_errors = [line for line in agents_journal.splitlines()
              if ("/agents/" in line or "/panels/tailscale/" in line)
              and re.search(r"qml:|TypeError|ReferenceError|is not defined|Cannot", line)
              and not upstream_fallback(line)]
          assert not agents_errors, (
              "#1760: agents or Tailscale QML errors:\n" + "\n".join(agents_errors))
          machine.succeed(as_user("omarchy-shell shell toggle omarchy.agents"))
          machine.wait_until_fails(agents_layer, timeout=scaled(30))
          print("#1760: agents panel draws and closes with Tailscale stopped")

      # ---- live input methods, through compositor keys (#1614) -------------
      # export, not a prefix: a prefix reaches neither $(...), nor && and |, nor
      # the command's own $OMARCHY_PATH.
      def desktop_user(cmd):
          return ("su omarchy -c 'export XDG_RUNTIME_DIR=/run/user/1000 OMARCHY_SHELL_IPC_TIMEOUT=" + f"{scaled(10):g}" + "s"
                  " HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -1)"
                  " DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus"
                  " OMARCHY_PATH=" + omarchy_path +
                  " PYTHONPATH=" + omarchy_path + "/default/input-methods; " + cmd + "'")

      import re
      picker_source = machine.succeed(desktop_user(
          "cat $OMARCHY_PATH/default/input-methods/typing_setup.py"))
      picker_interpreter = re.search(r'on_change = \["([^"]+)",', picker_source)
      assert picker_interpreter, "the patched picker interpreter was not found"
      interpreter = picker_interpreter.group(1)
      assert interpreter.startswith("/nix/store/") and interpreter.endswith("/bin/python3"), (
          "the patched picker interpreter is missing: " + repr(interpreter))

      def input_driver(action, name=""):
          return machine.succeed(desktop_user(
              interpreter + " ${inputMethodDriver} " + action + (" " + name if name else "")))

      def group():
          return json.loads(input_driver("group"))

      # /tmp/typed proves cat opened its file, not that its terminal holds focus;
      # keys sent before Hyprland focuses it go to another window (#1699).
      def open_typing_terminal():
          machine.succeed("rm -f /tmp/typed")
          before = {c["address"] for c in json.loads(
              machine.succeed(desktop_user("hyprctl clients -j")))}
          input_driver("terminal")
          machine.wait_for_file("/tmp/typed")
          # Parsed here, not by jq inside desktop_user: its su -c '...' wrapper
          # cannot carry a quoted jq program (#1699).
          ready(machine, "the new typing terminal takes focus",
                "out=$(" + desktop_user("hyprctl activewindow -j") + ") && printf '%s\\n' \"$out\" && "
                "${pkgs.jq}/bin/jq -e '.address as $a | $a != null and ($a | IN("
                + json.dumps(sorted(before)) + "[]) | not)' <<<\"$out\" >/dev/null",
                timeout=30, interval=0.5)

      # Return commits Mozc's and Chewing's conversion. Committed text and raw keys
      # are not ordered against each other, so the terminal is non-canonical (each
      # byte lands at once), newlines are ignored, and ctrl-c ends it (#1715).
      def finish_typing(keys, expected, label):
          # 50 ms a key, not the driver's 10: a key lost on a loaded host turns
          # pinyin's nihao into nhao, where 您好 ranks first (#2290).
          machine.send_chars(keys, delay=datetime.timedelta(milliseconds=50))
          machine.send_key("ret")
          ready(machine, f"{label}: {expected!r} typed",
                "out=$(tr -d '\\n' < /tmp/typed) && printf '%s' \"$out\" && test \"$out\" = "
                + shlex.quote(expected), timeout=30, interval=0.5)
          machine.send_key("ctrl-c")
          typed = machine.succeed("cat /tmp/typed").replace("\n", "")
          assert typed == expected, f"{label}: expected {expected!r}, got {typed!r}"

      # The new terminal has no input context until it is focused, and a picker
      # apply restarts fcitx5: retry until the focused context holds the method.
      def select_method(method):
          machine.wait_until_succeeds(desktop_user(
              'fcitx5-remote -s ' + method + ' && test "$(fcitx5-remote -n)" = ' + method), timeout=scaled(60))

      def type_keys(keys, expected, label, method):
          open_typing_terminal()
          select_method(method)
          finish_typing(keys, expected, label)

      unitctl = "systemctl --user "
      machine.wait_until_succeeds(desktop_user(unitctl + "is-active omarchy-fcitx5"), timeout=scaled(60))
      for engine, keys, expected in (
          ("mozc", "nihon ", "日本"),
          # Return commits the syllable; a typed space could land before it (#2109).
          ("hangul", "dkssud", "안녕"),
          ("pinyin", "nihao ", "你好"),
          ("chewing", "su3cl3", "你好"),
          ("cangjie5", "a ", "日"),
      ):
          input_driver("input", engine)
          open_typing_terminal()
          select_method(engine)
          try:
              finish_typing(keys, expected, engine)
          except AssertionError as first:
              # One retry of the typing alone, in a fresh terminal and said aloud:
              # a ranking change fails both, a key lost to a starved guest does
              # not (#2290). A terminal or method that never comes up is not retried.
              machine.send_key("ctrl-c")
              print(f"#2290: {engine}: first attempt failed, typing again: {first}")
              type_keys(keys, expected, engine, engine)
          print(f"#1614: {engine} composed {expected}")

      # With the terminal focused, cycle through the shell's QML input reader.
      input_driver("input", "mozc")
      open_typing_terminal()
      select_method("mozc")
      before = machine.succeed(desktop_user("fcitx5-remote -n")).strip()
      machine.succeed(desktop_user("omarchy-input-method cycle"))
      machine.wait_until_succeeds(desktop_user(
          "test $(fcitx5-remote -n) != " + before), timeout=scaled(30))
      machine.send_key("ctrl-c")
      print("#1614: the shell input reader cycles the focused terminal")

      input_driver("keyboard", "de")
      machine.wait_until_succeeds(desktop_user(
          "hyprctl -j getoption input:kb_layout | grep de"), timeout=scaled(30))
      type_keys("y", "z", "German keyboard picker", "keyboard-de")
      open_typing_terminal()
      select_method("mozc")
      active = machine.succeed(desktop_user("fcitx5-remote -n")).strip()
      machine.send_key("shift")
      machine.wait_until_succeeds(desktop_user(
          "test $(fcitx5-remote -n) != " + active), timeout=scaled(30))
      finish_typing("y", "z", "German keys after leaving Mozc")
      print("#1614: Shift returns from Mozc to German keyboard input")

      # The daemon writes its profile on exit; seed a stock one only while stopped.
      machine.succeed(desktop_user(unitctl + "stop omarchy-fcitx5"))
      input_driver("stock-profile")
      machine.succeed(desktop_user(unitctl + "start omarchy-fcitx5"))
      machine.wait_until_succeeds(desktop_user("fcitx5-remote -q"), timeout=scaled(60))
      assert group()[1] == "de", "ExecStartPre did not align the stock profile to de: " + repr(group())
      input_driver("input", "hangul")
      machine.succeed(desktop_user("grep -qx Layout=us ~/.config/fcitx5/profile"))
      type_keys("dkssud", "안녕", "Hangul with profile alignment", "hangul")
      type_keys("dy", "요", "Hangul layout override on German keys", "hangul")
      print("#1614: a stock profile aligns to de and keeps Hangul on us")

      # A rebuild changes PATH before it restarts this unit: reproduce that stale unit.
      dropin = "/run/user/1000/systemd/user/omarchy-fcitx5.service.d"
      machine.succeed("mkdir -p " + dropin)
      machine.succeed("printf '%s\\n' '[Service]' 'ExecStart=' "
          "'ExecStart=${pkgs.qt6Packages.fcitx5-with-addons}/bin/fcitx5 --disable notificationitem' "
          "> " + dropin + "/stale.conf")
      machine.succeed(desktop_user(unitctl + "daemon-reload && " + unitctl + "restart omarchy-fcitx5"))
      machine.wait_until_succeeds(desktop_user("fcitx5-remote -q"), timeout=scaled(60))
      stale_exec = machine.succeed(desktop_user(unitctl + "show -p ExecStart --value omarchy-fcitx5"))
      assert "${pkgs.qt6Packages.fcitx5-with-addons}/bin/fcitx5" in stale_exec, (
          "the stale unit did not load the addon-less daemon: " + stale_exec)
      stale_pid = machine.succeed(desktop_user(unitctl + "show -p MainPID --value omarchy-fcitx5")).strip()
      machine.succeed("rm " + dropin + "/stale.conf && rmdir " + dropin)
      machine.succeed(desktop_user(unitctl + "daemon-reload"))
      assert machine.succeed(desktop_user(
          unitctl + "show -p MainPID --value omarchy-fcitx5")).strip() == stale_pid, (
          "removing the drop-in unexpectedly restarted the stale daemon")
      input_driver("input", "mozc")
      # fcitx5-remote -n is empty until something focused has an input context.
      open_typing_terminal()
      select_method("mozc")
      machine.send_key("ctrl-c")
      print("#1614: picking Mozc replaces a stale addon-less unit")

      machine.succeed(desktop_user(unitctl + "stop omarchy-fcitx5"))
      machine.succeed(desktop_user("rm -f ~/.config/omarchy/keyboard-layouts"))
      machine.succeed(desktop_user("hyprctl reload"))
      input_driver("stock-profile")
      machine.succeed(desktop_user(unitctl + "start omarchy-fcitx5"))
      machine.wait_until_succeeds(desktop_user("fcitx5-remote -q"), timeout=scaled(60))
      theme_dir = "/home/omarchy/.local/share/fcitx5/themes/omarchy"

      def check_fcitx5_images(label):
          names = machine.succeed(desktop_user(
              "sed -n \"s/^Image=//p\" " + theme_dir + "/theme.conf")).splitlines()
          assert names, label + ": theme.conf has no Image= entries"
          for name in names:
              assert re.fullmatch(r"[A-Za-z0-9_-]+\.(svg|png)", name), (
                  label + ": unexpected Image= value " + repr(name))
              status, _ = machine.execute(desktop_user("test -e " + theme_dir + "/" + name))
              assert status == 0, label + ": Image=" + name + " names a file that does not exist"

      machine.succeed(desktop_user("rm -f " + theme_dir + "/*.svg " + theme_dir + "/*.png"))
      machine.succeed(desktop_user("omarchy-theme-set-fcitx5 --activate"))
      check_fcitx5_images("generated theme")

      # The same PNG-only fixture exercises the stable layout on both channels.
      png_theme = "/tmp/fcitx5-png-only"
      machine.succeed("mkdir -p " + png_theme + " && touch " +
          " ".join(png_theme + "/" + name + ".png" for name in
                   ("prev", "next", "radio", "arrow")))
      machine.succeed(desktop_user("rm -f " + theme_dir + "/*.svg " + theme_dir + "/*.png"))
      machine.succeed(desktop_user(
          "OMARCHY_FCITX5_PACKAGED_THEME=" + png_theme + " omarchy-theme-set-fcitx5 --activate"))
      check_fcitx5_images("PNG-only packaged theme")

      # Recreate an existing machine's missing glyphs, then run the login hook.
      machine.succeed(desktop_user("rm -f " + theme_dir + "/*.svg " + theme_dir + "/*.png"))
      machine.succeed(desktop_user(
          "cp $HOME/.local/state/omarchy/current/theme/fcitx5-theme.conf " + theme_dir + "/theme.conf"))
      hook = "/home/omarchy/.config/omarchy/hooks/post-boot.d/fcitx5-glyphs"
      machine.succeed(desktop_user("bash " + hook))
      check_fcitx5_images("post-boot repair")
      mtime = machine.succeed("stat -c %y " + theme_dir).strip()
      machine.succeed(desktop_user("bash " + hook))
      assert machine.succeed("stat -c %y " + theme_dir).strip() == mtime, (
          "the Fcitx5 repair hook touched an already repaired theme")
      print("#1624: the candidate window's theme has its glyphs")
      print("#1614: keyboard and input-method state restored")

      # Folio's chooser opens through the portal and cancelling returns 1 (#1793).
      if ${if (omarchyPkg.passthru.fileChooserPortal or false) then "True" else "False"}:
          machine.succeed(desktop_user(
              "GI_TYPELIB_PATH=${pkgs.glib.out}/lib/girepository-1.0:"
              "${pkgs.gobject-introspection.out}/lib/girepository-1.0 "
              "${pkgs.python3.withPackages (p: [ p.pygobject3 ])}/bin/python3 "
              "${portalProbe} > /tmp/portal-probe.out 2>&1 < /dev/null &"))
          folio_clients = (desktop_user("hyprctl clients -j")
              + " | ${pkgs.jq}/bin/jq -e 'any(.[]; (.class // \"\" | ascii_downcase | contains(\"folio\")))'")
          try:
              machine.wait_until_succeeds(folio_clients, timeout=scaled(60))
              folio_addr = machine.succeed(desktop_user("hyprctl clients -j")
                  + " | ${pkgs.jq}/bin/jq -r 'first(.[] | select((.class // \"\" | ascii_downcase | contains(\"folio\"))) | .address)'").strip()
              assert re.fullmatch(r"0x[0-9a-f]+", folio_addr), (
                  "#1793: unexpected Folio window address " + repr(folio_addr))
              # Hyprland's dispatch takes Lua; close by address as omarchy-hyprland-window-close-all does.
              machine.succeed(desktop_user(
                  'hyprctl dispatch "hl.dsp.window.close({ window = \\"address:' + folio_addr + '\\" })"'))
              machine.wait_until_succeeds("grep -qx 'response 1' /tmp/portal-probe.out", timeout=scaled(60))
          except Exception as exc:
              raise AssertionError("#1793: Folio portal chooser did not open and cancel with response 1: "
                  + machine.execute("cat /tmp/portal-probe.out")[1]) from exc

      # ---- the agent desktop tool lists the person's windows (#2295) --------
      if ${
        if builtins.pathExists "${omarchyPkg.src}/bin/omarchy-agent-computer" then "True" else "False"
      }:
          open_typing_terminal()
          # The terminal just took focus, so it is mapped: the tool lists mapped
          # windows only, and another client may come or go between two reads.
          term = json.loads(machine.succeed(desktop_user("hyprctl activewindow -j")))["address"]
          shown = json.loads(machine.succeed(desktop_user(
              "omarchy-agent-computer windows --foreground --json")))
          listed = {w["address"] for w in shown["windows"]}
          machine.send_key("ctrl-c")
          assert term in listed, (
              "#2295: omarchy-agent-computer windows does not list the focused terminal "
              + term + ": " + repr(sorted(listed)))
          print("#2295: omarchy-agent-computer lists the focused terminal among " + str(len(listed)) + " windows")

      # ---- More themes opens on its catalogue (#2281) -----------------------
      if ${if builtins.pathExists "${omarchyPkg.src}/bin/omarchy-theme-browse" then "True" else "False"}:
          # A list under an hour old is shown without asking the site.
          machine.succeed("install -d -o omarchy /home/omarchy/.cache/omarchy /home/omarchy/.cache/omarchy/theme-catalog"
              " && install -m 644 -o omarchy ${themeCatalog} /home/omarchy/.cache/omarchy/theme-catalog/themes.json"
              " && cd /home/omarchy/.cache/omarchy/theme-catalog && touch themes.json"
              # Its install counts are a second download, which a VM waits on in vain.
              " && echo '{\"themes\":{\"demo\":{\"total\":1,\"week\":1}}}' | install -m 644 -o omarchy /dev/stdin metrics.json")
          listed_themes = json.loads(machine.succeed(desktop_user("omarchy-theme-catalog")))
          assert [t["name"] for t in listed_themes] == ["demo"], repr(listed_themes)
          browser_layer = (on_desktop("hyprctl layers -j")
              + " | ${pkgs.jq}/bin/jq -e '[.. | objects | select(.namespace? == \"omarchy-theme-browser\")] | length > 0'")
          machine.fail(browser_layer)
          machine.succeed(desktop_user("omarchy-theme-browse"))
          machine.wait_until_succeeds(browser_layer, timeout=scaled(30))
          machine.succeed(desktop_user("omarchy-shell shell hide omarchy.theme-browser"))
          machine.wait_until_fails(browser_layer, timeout=scaled(30))
          print("#2281: More themes opens and closes")

      # ---- the agent works an app on its own desktop (#2281) ----------------
      # The Go program starts a nested Hyprland and the AT-SPI helpers itself; a helper
      # it cannot start leaves the desktop up with no controls to list.
      if ${
        if builtins.pathExists "${omarchyPkg.src}/cmd/omarchy-computer/go.mod" then "True" else "False"
      }:
          # desktop_user takes the newest Hyprland, which is the agent's once it is up.
          person = machine.succeed("ls -t /run/user/1000/hypr | head -1").strip()

          def beside_agent(cmd):
              return desktop_user(cmd).replace("$(ls -t /run/user/1000/hypr | head -1)", person)

          manager_display = beside_agent("systemctl --user show-environment | grep -E \"^(WAYLAND_DISPLAY|HYPRLAND_INSTANCE_SIGNATURE)=\"")
          display_before = machine.succeed(manager_display)
          own = "omarchy-agent-computer "
          machine.succeed(beside_agent("timeout 90 " + own
              + "launch ${pkgs.zenity}/bin/zenity --entry --title=agent-2281 --text=agent-2281 > /tmp/agent-launch.out 2>&1"
              + " || { cat /tmp/agent-launch.out; exit 1; }"))
          try:
              machine.wait_until_succeeds(beside_agent(
                  "timeout 30 " + own + "controls --window agent-2281 > /tmp/agent-controls.out 2>&1")
                  + " && grep -q OK /tmp/agent-controls.out", timeout=scaled(90))
          except Exception as exc:
              raise AssertionError("#2281: the agent's desktop listed no controls: "
                  + machine.execute("cat /tmp/agent-launch.out /tmp/agent-controls.out")[1]) from exc
          people = machine.succeed(beside_agent("hyprctl clients -j"))
          assert "agent-2281" not in people, "#2281: the agent's app opened on the person's desktop"
          assert machine.succeed(manager_display) == display_before, (
              "#2281: the agent's desktop replaced the person's display: " + machine.succeed(manager_display))
          # End it, so the newest Hyprland is the person's again.
          # Closing its window is the way that also stops its portal; an exit leaves that to crash.
          agent_pids = {i["pid"] for i in json.loads(machine.succeed(beside_agent("hyprctl instances -j")))
                        if i["instance"] != person}
          agent_windows = [c["address"] for c in json.loads(people) if c["pid"] in agent_pids]
          assert len(agent_windows) == 1, "#2281: not one agent desktop window: " + people
          machine.succeed(beside_agent(
              'hyprctl dispatch "hl.dsp.window.close({ window = \\"address:' + agent_windows[0] + '\\" })"'))
          machine.wait_until_succeeds(beside_agent("hyprctl instances -j")
              + " | ${pkgs.jq}/bin/jq -e 'length == 1'", timeout=scaled(30))
          machine.succeed("cd /run/user/1000/hypr && for d in *; do test $d = " + person + " || rm -rf $d; done")
          print("#2281: the agent's own desktop lists its app's controls")

      # ---- power actions ask before closing windows (#1659) -----------------
      import shlex
      power_rule = "/etc/polkit-1/rules.d/00-test-power-1659.rules"
      power_marker = "/home/omarchy/.local/state/omarchy/reboot-required"
      power_live = "/home/omarchy/.local/state/omarchy/notifications/live.json"
      power_schedule = ("busctl get-property org.freedesktop.login1"
          " /org/freedesktop/login1 org.freedesktop.login1.Manager ScheduledShutdown")

      def power_cancel(verb):
          # Run from the driver even when an assertion or a guest command fails.
          machine.succeed("systemctl " + verb + " --when=cancel")

      def power_empty():
          return '""' in machine.succeed(power_schedule)

      def power_notification(verb):
          title_key = "system.rebootFailed" if verb == "reboot" else "system.shutdownFailed"
          title = machine.succeed(desktop_user("omarchy-i18n " + title_key)).strip()
          assert title, f"{verb}: the failure title is empty"
          machine.wait_until_succeeds(
              "test -s " + power_live + " && ${pkgs.jq}/bin/jq -e --arg title "
              + shlex.quote(title) + " 'any(.[]; .summary == $title and .urgency == 2)' "
              + power_live,
              timeout=scaled(30))

      def power_window(label):
          machine.succeed(desktop_user(
              "hyprctl clients -j | ${pkgs.jq}/bin/jq -e "
              '"any(.[]; .class == \\"power-1659-' + label + '\\")"'))

      def power_dispatch(command, label):
          # Use the same checked Lua exec_cmd path as launch_dispatch_pkexec:
          # the new process belongs to the desktop login session for polkit.
          runner = "/tmp/power-1659-" + label + ".sh"
          machine.succeed("printf '%s\\n' " + shlex.quote(command) + " > " + runner)
          reply = machine.succeed(desktop_user(
              'hyprctl dispatch "hl.dsp.exec_cmd(\\"sh ' + runner + '\\")"')).strip()
          assert reply == "ok", f"{label}: Hyprland refused dispatch: {reply!r}"

      def power_rule_for(result):
          rule = ("polkit.addRule(function(action, subject) {\n"
              "  if (action.id.indexOf('org.freedesktop.login1.reboot') === 0 ||\n"
              "      action.id.indexOf('org.freedesktop.login1.power-off') === 0)\n"
              "    return polkit.Result." + result + ";\n"
              "});\n")
          machine.succeed("printf '%s' " + shlex.quote(rule) + " > "
              + power_rule + ".tmp && mv " + power_rule + ".tmp " + power_rule)
          machine.sleep(1)  # why: polkit reloads changed rules asynchronously

      def power_cleanup(action):
          try:
              power_cancel(action)
          finally:
              machine.succeed("rm -f " + power_rule)
              machine.sleep(1)  # why: polkit reloads changed rules asynchronously

      def power_agent_registered():
          # The shell may have restarted since the earlier pkexec probe.
          shell_pid = machine.succeed("pgrep -o quickshell").strip()
          agent_log = machine.succeed(
              "journalctl -b -t omarchy-shell _PID=" + shell_pid + " -o cat --no-pager")
          assert "omarchy polkit agent registered" in agent_log, (
              "the current shell has no registered polkit agent")

      for verb, action in (("reboot", "reboot"), ("shutdown", "poweroff")):
          power_rule_for("NO")
          try:
              machine.succeed(desktop_user("omarchy-shell notifications dismissAll"))
              power_dispatch("foot --app-id=power-1659-denied-" + verb
                  + " -e sleep 300", "window-denied-" + verb)
              machine.wait_until_succeeds(desktop_user(
                  "hyprctl clients -j | ${pkgs.jq}/bin/jq -e "
                  '"any(.[]; .class == \\"power-1659-denied-' + verb
                  + '\\")"'), timeout=scaled(30))
              machine.succeed(desktop_user("omarchy-state set reboot-required"))
              status, output = machine.execute(desktop_user(
                  "omarchy-system " + verb + " --execute 2>&1"))
              assert status != 0, f"{verb}: denied action succeeded: {output}"
              power_window("denied-" + verb)
              machine.succeed("test -e " + power_marker)
              power_notification(verb)
              assert power_empty(), f"{verb}: denied action was scheduled"
          finally:
              power_cleanup(action)
          print(f"#1659: {verb} denial kept the window and marker")

          power_rule_for("AUTH_ADMIN")
          try:
              power_agent_registered()
              machine.succeed(desktop_user("omarchy-shell notifications dismissAll"))
              power_dispatch("foot --app-id=power-1659-timeout-" + verb
                  + " -e sleep 300", "window-timeout-" + verb)
              machine.wait_until_succeeds(desktop_user(
                  "hyprctl clients -j | ${pkgs.jq}/bin/jq -e "
                  '"any(.[]; .class == \\"power-1659-timeout-' + verb
                  + '\\")"'), timeout=scaled(30))
              machine.succeed(desktop_user("omarchy-state set reboot-required"))
              since = machine.succeed("date +%s").strip()
              power_dispatch("OMARCHY_SYSTEM_TIMEOUT=" + f"{scaled(5):g}" + "s omarchy-system " + verb,
                  "timeout-" + verb)
              machine.wait_until_succeeds(
                  "test -n \"$(systemctl list-units --no-legend"
                  " 'polkit-agent-helper@*')\"", timeout=scaled(4))
              machine.wait_until_succeeds(
                  desktop_user("journalctl --user --since=@" + since
                      + " --no-pager -o cat")
                  + " | grep -E \"run-[^: ]+\\.service: Failed with result 'timeout'\"",
                  timeout=scaled(45))
              power_notification(verb)
              power_window("timeout-" + verb)
              machine.succeed("test -e " + power_marker)
              assert power_empty(), f"{verb}: timed-out action was scheduled"
          finally:
              power_cleanup(action)
          print(f"#1659: {verb} timed out with its window and marker intact")

          try:
              # No test rule: the real session's default logind policy decides.
              power_dispatch("omarchy-system " + verb, "allowed-" + verb)
              machine.wait_until_succeeds(
                  power_schedule + " | grep -F '\"" + action + "\"'", timeout=scaled(4))
          finally:
              power_cleanup(action)
          assert power_empty(), f"{verb}: the scheduled action was not cancelled"
          print(f"#1659: {verb} scheduled and cancelled")

      # A QML engine that resolves a singleton to the wrong type (omarchy#14811,
      # Qt 6.12.0) leaves the shell running with every surface black or
      # uncoloured; only these lines say so. None appear on Qt 6.11.2.
      qml_errors = [
          line for line in machine.succeed(
              "journalctl -b -t omarchy-shell --no-pager -o cat").splitlines()
          if "TypeError" in line or "Unable to assign [undefined]" in line]
      assert not qml_errors, (
          "the shell logged QML type errors this boot:\n" + "\n".join(qml_errors[:40]))
      quickshell_crashed("at the end of the session")
      ${pkgs.lib.optionalString nativeSession ''
        # Last, because it logs out (#2258).
        with subtest("quattro's native session runs without uwsm, and logout clears it (#2258)"):
            sess = ("su omarchy -c 'export XDG_RUNTIME_DIR=/run/user/1000"
                    " DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus"
                    " HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -1); ")
            # One unit per call: is-active with several succeeds when any one is active.
            for u in ["omarchy-hyprland.service", "graphical-session.target"]:
                machine.succeed(sess + "systemctl --user is-active " + u + "'")
            machine.fail("pgrep -f '/bin/uwsm( |$)'")
            # Where greeters list sessions; uwsm used to be what linked it.
            machine.succeed("test -e /run/current-system/sw/share/wayland-sessions/omarchy.desktop")
            env = machine.succeed(sess + "systemctl --user show-environment'")
            for want in ["WAYLAND_DISPLAY=", "MESA_SHADER_CACHE_MAX_SIZE=4G", "NIXARCHY_SESSION_PROBE=user-env"]:
                assert want in env, f"the user manager lacks {want}:\n{env}"
            unit = machine.succeed(sess + "systemctl --user cat omarchy-hyprland.service'")
            assert "\nExecStart=\n" in unit and "start-hyprland -- --config /nix/store/" in unit, unit
            # The compositor's own argv, found by executable in the unit's cgroup:
            # start-hyprland's argv carries the same --config whether or not it forwards it.
            config = unit.split("start-hyprland -- --config ", 1)[1].split()[0]
            cgroup = machine.succeed(sess + "systemctl --user show -p ControlGroup --value omarchy-hyprland.service'").strip()
            argv = machine.succeed(
                f"for p in $(cat /sys/fs/cgroup{cgroup}/cgroup.procs); do"
                " case $(readlink /proc/$p/exe) in */bin/Hyprland|*/bin/.Hyprland-wrapped)"
                " tr '\\0' '\\n' < /proc/$p/cmdline; exit 0 ;; esac; done; exit 1").splitlines()
            assert config in argv and argv[argv.index(config) - 1] == "--config", (config, argv)
            machine.succeed("grep -rqF 'omarchy-launch-app -- gliff' ${nodes.machine.programs.nixarchy.tree}/default/omarchy/")

            # Each launch is checked by the window it opens and that window's process:
            # a count of scopes let an unrelated one stand in, and a browser that
            # reuses its process leaves no new scope.
            def window_pids():
                return {c["address"]: c["pid"] for c in json.loads(machine.succeed(sess + "hyprctl clients -j'"))}
            for launch in ["omarchy-launch-terminal", "omarchy-launch-browser",
                           "omarchy-launch-files", "omarchy-launch-webapp https://example.invalid"]:
                before = window_pids()
                machine.succeed(sess + "hyprctl dispatch \"hl.dsp.exec_cmd(\\\"" + launch + "\\\")\"'")
                opened = {}
                def appeared(_last):
                    opened.update({a: p for a, p in window_pids().items() if a not in before})
                    return bool(opened)
                retry(appeared, timeout_seconds=90)
                pid = next(iter(opened.values()))
                cg = machine.succeed(f"cat /proc/{pid}/cgroup").strip()
                # Chromium moves itself into its own app-org.chromium.Chromium-<pid>.scope,
                # as it does on Arch; omarchy-launch-app's scope keeps only its helpers.
                chromium = "omarchy-launch-browser" in launch or "omarchy-launch-webapp" in launch
                ok = ("/app-graphical.slice/app-" in cg
                      or (chromium and "/app.slice/app-org.chromium.Chromium-" in cg))
                assert ok and cg.endswith(".scope"), f"{launch}: its window's process {pid} is in {cg}"
                print(f"#2258: {launch} -> {cg.rsplit('/', 1)[-1]}")

            # A container started from the desktop claims to be the unit's main process
            # (podman's --sdnotify=container), and its end then ended the session (#2474).
            def unit_prop(name):
                return machine.succeed(
                    sess + "systemctl --user show -p " + name + " --value omarchy-hyprland.service'").strip()
            before = unit_prop("MainPID")
            machine.succeed(sess + "hyprctl dispatch \"hl.dsp.exec_cmd(\\\"${claimMainPid}\\\")\"'")
            machine.wait_until_succeeds("test -e /tmp/claim", timeout=scaled(30))
            claim = machine.succeed("cat /tmp/claim").strip()
            assert claim.startswith("rc=0 socket=set ") and claim.endswith("/omarchy-hyprland.service"), \
                f"the probe itself did not work, so it says nothing about #2474: {claim}"
            after = unit_prop("MainPID")
            assert before == after, \
                f"#2474: a process started by the desktop became the unit's main process ({before} -> {after})"
            assert unit_prop("NotifyAccess") == "exec", unit_prop("NotifyAccess")
            invocation = unit_prop("InvocationID")
            first_login = machine.succeed(
                "loginctl list-sessions --no-legend | awk '$3 == \"omarchy\" && $4 == \"seat0\" { print $1 }'").strip()
            assert first_login.isalnum(), f"expected one omarchy session on seat0: {first_login!r}"

            machine.succeed("loginctl enable-linger omarchy")
            manager = machine.succeed("systemctl show -p MainPID --value user@1000.service").strip()
            env = machine.succeed(sess + "systemctl --user show-environment'")
            assert "WAYLAND_DISPLAY=" in env and "HYPRLAND_INSTANCE_SIGNATURE=" in env, env
            machine.execute(sess + "omarchy-system logout' >/dev/null 2>&1 &")
            # Not is-active: it fails while deactivating, before ExecStopPost's cleanup-env has run.
            machine.wait_until_succeeds(
                sess + "[ $(systemctl --user show -p ActiveState --value omarchy-hyprland.service) = inactive ]'",
                timeout=90)
            result = machine.succeed(sess + "systemctl --user show -p Result --value omarchy-hyprland.service'").strip()
            assert result == "success", f"the compositor did not stop cleanly: Result={result}"
            assert machine.succeed("systemctl show -p MainPID --value user@1000.service").strip() == manager, \
                "the lingering user manager was replaced"
            env = machine.succeed(sess + "systemctl --user show-environment'")
            for gone in ["WAYLAND_DISPLAY=", "HYPRLAND_INSTANCE_SIGNATURE="]:
                assert gone not in env, f"logout left {gone} in the user manager:\n{env}"
            print("#2258: native session up without uwsm; apps in app-graphical.slice; logout cleared it")

            # The next login must still hear the compositor's READY=1 (#2474).
            # Only the password is retried: a login whose compositor fails must not get another try.
            for _ in range(12):
                for _ in range(12):
                    machine.send_key("backspace")
                machine.send_chars("omarchy\n")
                try:
                    ready(machine, "a new omarchy session on seat0",
                          "loginctl list-sessions --no-legend | awk -v old=" + first_login
                          + " '$1 != old && $3 == \"omarchy\" && $4 == \"seat0\" { found = 1 } END { exit !found }'",
                          timeout=10)
                except AssertionError:
                    continue
                break
            else:
                raise AssertionError("#2474: no second login")
            ready(machine, "the compositor after the second login",
                  sess + "systemctl --user is-active omarchy-hyprland.service'", timeout=60)
            assert unit_prop("InvocationID") != invocation, "this is still the first session"
            machine.wait_until_succeeds(sess + "hyprctl version'", timeout=scaled(30))
            assert unit_prop("NotifyAccess") == "exec", unit_prop("NotifyAccess")
            assert machine.succeed("systemctl show -p MainPID --value user@1000.service").strip() == manager, \
                "the second login replaced the lingering user manager"
            print("#2474: nothing takes over the session's unit, and a second login works")
      ''}

    '';
}
