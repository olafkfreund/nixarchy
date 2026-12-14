{
  inputs,
  pkgs,
}:
let
  # Quattro's native session stops through its own helper, not uwsm (#2258).
  stopSession =
    if builtins.pathExists "${inputs.omarchy}/bin/omarchy-system-session" then
      "omarchy-system-session stop"
    else
      "uwsm stop";
  resolution = {
    x = 1280;
    y = 1024;
  };

  common =
    { lib, ... }:
    {
      imports = [
        inputs.self.nixosModules.nixarchy
        inputs.home-manager.nixosModules.home-manager
      ];

      programs.nixarchy = {
        enable = true;
        user = "omarchy";
        greeterThemeUser = "omarchy";
        flake = "/etc/nixos";
      };

      boot.plymouth.enable = lib.mkForce false;
      environment.sessionVariables.WLR_RENDERER_ALLOW_SOFTWARE = "1";

      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        sharedModules = [ inputs.self.homeManagerModules.nixarchy ];
        users.omarchy = {
          programs.nixarchy.enable = true;
          home.stateVersion = "25.05";
        };
      };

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
        inherit resolution;
        memorySize = 4096;
        cores = 2;
      };

      system.activationScripts.testFlakeDir = ''
        mkdir -p /etc/nixos
        chmod 0777 /etc/nixos
      '';
    };

  suspendGuest = { lib, ... }: {
    boot.consoleLogLevel = lib.mkForce 8;
    boot.kernelParams = [
      "mem_sleep_default=s2idle"
      "no_console_suspend"
      "pm_debug_messages"
    ];
    services.logind.settings.Login.HandlePowerKey = "ignore";
    # The kernel rejects suspend when any virtio-fs devices are attached.
    virtualisation = {
      useNixStoreImage = true;
      writableStore = true;
      sharedDirectories = lib.mkForce { };
      qemu.virtioKeyboard = false;
      qemu.options = lib.optionals pkgs.stdenv.hostPlatform.isx86 [
        "-device usb-kbd,bus=usb-bus.0"
      ];
    };
  };
in
pkgs.testers.runNixOSTest {
  name = "nixarchy-greetd";
  globalTimeout = 60 * 60;

  nodes = {
    machine = {
      imports = [
        common
        suspendGuest
      ];
      programs.nixarchy.displayManagerBackend = "greetd";
      users.users.without-password = {
        isNormalUser = true;
        hashedPassword = "";
      };
    };

    autologin = {
      imports = [
        common
        suspendGuest
      ];
      programs.nixarchy = {
        displayManagerBackend = "greetd";
        greeterThemeUser = pkgs.lib.mkForce null;
      };
      # Fail once after the service launcher selects its TOML, before starting greetd itself.
      services.greetd.package = pkgs.writeShellScriptBin "greetd" ''
        if [ -e /var/lib/nixarchy-greetd-interrupt ]; then
          rm /var/lib/nixarchy-greetd-interrupt
          echo "nixarchy-greetd-test: interrupted before greetd startup"
          exit 42
        fi
        exec ${pkgs.lib.getExe pkgs.greetd} "$@"
      '';
      services.displayManager.autoLogin = {
        enable = true;
        user = "omarchy";
      };
    };

    rollback = {
      imports = [ common ];
      programs.nixarchy.displayManagerBackend = pkgs.lib.mkDefault "sddm";
      boot.loader.systemd-boot.enable = true;
      virtualisation = {
        useBootLoader = true;
        useEFIBoot = true;
        mountHostNixStore = true;
      };
      specialisation.greetd.configuration.programs.nixarchy.displayManagerBackend = "greetd";
    };
  };

  testScript =
    { nodes, ... }:
    builtins.readFile ./vm-cleanup.py
    + ''
      import json
      import shlex
      import subprocess

      PUBLISH_UNIT = "nixarchy-greeter-publish.service"
      INBOX = "/var/lib/nixarchy-greeter/inbox"
      OUT = "/var/lib/nixarchy-greeter/out"

      def session_cmd(cmd):
          return (
              "su omarchy -c 'XDG_RUNTIME_DIR=/run/user/1000 "
              "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus "
              "HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -1) "
              + cmd + "'"
          )

      def sessions(node):
          return json.loads(node.succeed("loginctl list-sessions --json=short"))

      def user_session_ids(node, user):
          # Logind can retain the user manager after the TTY session closes.
          return {
              row["session"] for row in sessions(node)
              if row["user"] == user and row["class"] not in ("manager", "manager-early")
          }

      def has_user_session(node, user, baseline=frozenset()):
          return bool(user_session_ids(node, user) - baseline)

      def new_wayland_session(node, baseline):
          for sid in sorted(user_session_ids(node, "omarchy") - baseline):
              props = node.succeed(f"loginctl show-session {sid} -p Name -p Seat -p Class -p Type")
              if {"Name=omarchy", "Seat=seat0", "Class=user", "Type=wayland"} <= set(props.splitlines()):
                  print(f"Graphical login session {sid}: {props}")
                  return sid
          return None

      def wait_for_greeter_seat(node, timeout=60):
          node.wait_for_unit("display-manager.service", timeout=timeout)
          node.wait_until_succeeds("loginctl list-sessions --no-legend | grep greeter >/dev/null", timeout=timeout)

      def assert_greeter_color(node, label, expected, region="1x1+20+20"):
          shot = os.path.join(os.environ["out"], f"{label}.png")
          for _ in range(15):
              node.screenshot(label)
              colors = subprocess.check_output([
                  "${pkgs.imagemagick}/bin/magick", shot, "-crop", region, "-depth", "8", "rgb:-"
              ])
              if any(
                  all(abs(actual - want) <= 5 for actual, want in zip(colors[offset:offset + 3], expected, strict=True))
                  for offset in range(0, len(colors), 3)
              ):
                  return
              node.sleep(2)
          raise AssertionError(f"{label}: {expected} was not found in {region}")

      def assert_desktop_ready(node, label, sid=None):
          node.wait_until_succeeds("systemctl is-active user@1000.service", timeout=60)
          node.wait_until_succeeds(session_cmd("hyprctl monitors >/dev/null"), timeout=60)
          if sid is None:
              sid = node.succeed(
                  "loginctl list-sessions --no-legend | awk '$3 == \"omarchy\" && $4 == \"seat0\" { print $1; exit }'"
              ).strip()
          assert sid, f"{label}: no seated logind session for omarchy"
          props = node.succeed(f"loginctl show-session {sid} -p Type -p Seat -p Active -p State")
          for want in ("Type=wayland", "Seat=seat0", "Active=yes", "State=active"):
              assert want in props, f"{label}: session {sid} missing {want}: {props!r}"

      def compositor_identity(node):
          instances = json.loads(node.succeed(session_cmd("hyprctl -j instances")))
          assert len(instances) == 1, f"expected one user compositor, got {instances!r}"
          return instances[0]["pid"], instances[0]["instance"]

      def greeter_login(node, password="omarchy", baseline=None):
          for attempt in range(12):
              node.sleep(3)
              for _ in range(16):
                  node.send_key("backspace")
              node.send_chars(password + "\n")
              for _ in range(10):
                  if baseline is not None:
                      sid = new_wayland_session(node, baseline)
                      if sid is not None:
                          assert_desktop_ready(node, f"login-attempt-{attempt}", sid=sid)
                          return
                  elif has_user_session(node, "omarchy"):
                      assert_desktop_ready(node, f"login-attempt-{attempt}")
                      return
                  node.sleep(1)
              if baseline is not None and has_user_session(node, "omarchy", baseline):
                  raise AssertionError("login opened an omarchy session without an active seat0 Wayland login")
          node.screenshot("greeter-login-failed")
          print(node.succeed("cat /sys/class/tty/tty0/active; loginctl seat-status seat0; journalctl -u display-manager.service -n 60 --no-pager"))
          raise AssertionError("the greeter never accepted the password in 12 tries")

      def logout_session(node):
          rc, _ = node.execute(session_cmd("${stopSession}"))
          if rc != 0:
              node.succeed("loginctl terminate-user omarchy")
          node.wait_until_succeeds(
              "! loginctl list-sessions --no-legend | awk '$3 == \"omarchy\" { found = 1 } END { exit !found }'",
              timeout=60,
          )

      def read_cursor(node, unit="display-manager"):
          out = node.succeed(f"journalctl -u {unit} --show-cursor -n0 --no-pager")
          for line in reversed(out.splitlines()):
              if line.startswith("-- cursor: "):
                  return line.split("-- cursor: ", 1)[1].strip()
          raise AssertionError(f"no journal cursor in: {out!r}")

      def current_gen(node):
          return node.succeed(f"readlink {OUT}/current || true").strip()

      def trigger_publish(node, kind="ok"):
          idle = (
              f"systemctl show -p ActiveState --value {PUBLISH_UNIT} "
              "| grep -xE 'inactive|failed'"
          )
          node.wait_until_succeeds(idle, timeout=60)
          node.sleep(1)
          node.wait_until_succeeds(idle, timeout=60)
          before = current_gen(node)
          cursor = read_cursor(node, PUBLISH_UNIT)
          nonce = str(time.time_ns())
          node.succeed(
              "su - omarchy -c '"
              f"inbox={INBOX}; "
              f"echo {nonce} > \"$inbox/.tmp.ready\" && "
              "chmod 0644 \"$inbox/.tmp.ready\" && "
              "mv -f -- \"$inbox/.tmp.ready\" \"$inbox/ready\"'"
          )
          if kind == "unsafe":
              node.wait_until_succeeds(
                  f"journalctl -u {PUBLISH_UNIT} --after-cursor='{cursor}' --no-pager "
                  "| grep 'nixarchy-greeter-publish: '",
                  timeout=30,
              )
              after = current_gen(node)
              assert after == before, f"unsafe inbox input changed out/current from {before!r} to {after!r}"
              return
          node.wait_until_succeeds(
              f"test \"$(readlink {OUT}/current)\" != '{before}' "
              f"&& test \"$(cat {OUT}/current/request)\" = '{nonce}'",
              timeout=30,
          )

      def suspend_and_resume(node):
          success = "/sys/power/suspend_stats/success"
          before = int(node.succeed(f"cat {success}"))
          console_start = len(node.full_console_log)
          node.succeed("systemctl --no-block suspend")
          deadline = time.monotonic() + 45
          while time.monotonic() < deadline:
              console = "\n".join(node.full_console_log[console_start:])
              if "PM: suspend-to-idle" in console:
                  if "PM: suspend exit" in console:
                      break
                  node.send_monitor_command("system_powerdown")
              time.sleep(0.5)
          else:
              raise AssertionError("guest did not finish suspend-to-idle")
          node.wait_until_succeeds(f'test "$(cat {success})" -gt {before}', timeout=60)

      def resume_greeter(node):
          wait_for_greeter_seat(node)
          old = node.succeed("loginctl show-seat seat0 -p ActiveSession --value").strip()
          assert re.fullmatch(r"[A-Za-z0-9]+", old), f"unexpected greeter session {old!r}"
          assert node.succeed(f"loginctl show-session {old} -p Class --value").strip() == "greeter"
          suspend_and_resume(node)
          node.wait_until_succeeds(
              "new=$(loginctl show-seat seat0 -p ActiveSession --value); "
              f"test -n \"$new\" && test \"$new\" != {old} && "
              "loginctl show-session \"$new\" -p Class --value | grep -x greeter",
              timeout=30,
          )

      # =========================================================================
      # 1. Machine: greeter identity, alternate VT, palettes, auth rejections,
      #    login, UWSM, keyring, first-run, logout/re-login, suspend/resume
      # =========================================================================
      machine.start()
      wait_for_multi_user(machine)
      machine.wait_until_succeeds(f"! systemctl is-active --quiet {PUBLISH_UNIT}")
      machine.succeed(f"rm -rf {INBOX}/* {OUT}/*")

      machine.succeed("systemctl reset-failed display-manager")
      machine.succeed("systemctl restart display-manager")
      machine.succeed("systemctl is-active --quiet greetd.service")
      wait_for_greeter_seat(machine)

      # Dedicated greeter identity and isolation
      machine.wait_until_succeeds("pgrep -u greeter -f Hyprland >/dev/null", timeout=30)
      machine.fail("runuser -u greeter -- test -r /home/omarchy")
      machine.fail(f"runuser -u greeter -- test -r {INBOX}")
      assert_greeter_color(machine, "greetd-default-palette", (26, 27, 38))

      # Verify the recovery console from the greeter, before any graphical login.
      machine.succeed("chvt 2")
      # Logind queues the getty after the VT switch returns.
      machine.wait_until_succeeds(
          "systemctl is-active --quiet getty@tty2.service && "
          "test \"$(cat /sys/class/tty/tty0/active)\" = tty2 && grep -Fq 'login:' /dev/vcs2",
          timeout=30,
      )
      machine.send_chars("omarchy\n")
      machine.wait_until_succeeds("grep -Fq 'Password:' /dev/vcs2", timeout=30)
      machine.send_chars("omarchy\n")
      tty2_session = (
          "for sid in $(loginctl list-sessions --no-legend | awk '$3 == \"omarchy\" { print $1 }'); do "
          'if [ "$(loginctl show-session "$sid" -p TTY --value)" = tty2 ]; then echo "$sid"; exit 0; fi; '
          "done; exit 1"
      )
      tty2_sid = machine.wait_until_succeeds(tty2_session, timeout=30).strip()
      # logind can list a session before PAM has finished starting its scope.
      machine.wait_until_succeeds(
          f'test "$(loginctl show-session {tty2_sid} -p State --value)" = active && '
          f"systemctl is-active --quiet session-{tty2_sid}.scope",
          timeout=30,
      )
      print(f"Authenticated recovery session {tty2_sid} on tty2")
      machine.succeed(f"loginctl terminate-session {tty2_sid}")
      deadline = time.monotonic() + 30
      while any(row["session"] == tty2_sid for row in sessions(machine)):
          assert time.monotonic() < deadline, f"recovery session {tty2_sid} still listed after termination"
          machine.sleep(1)
      print(f"Recovery session {tty2_sid} disappeared")
      machine.succeed("chvt 1")
      wait_for_greeter_seat(machine)
      baseline = user_session_ids(machine, "omarchy")
      print(f"Pre-credential omarchy session IDs: {sorted(baseline)}")
      assert tty2_sid not in baseline, f"recovery session {tty2_sid} in credential baseline"

      # Published palette and malformed input rejection
      machine.succeed(
          "su - omarchy -c '"
          f"inbox={INBOX}; "
          "rm -f \"$inbox\"/*; "
          "printf \"%s\\n\" "
          "  \"background = \\\"#112233\\\"\" "
          "  \"foreground = \\\"#ccddee\\\"\" "
          "  \"accent = \\\"#ff8800\\\"\" "
          "  \"red = \\\"#ff3344\\\"\" "
          "  > \"$inbox/colors.toml\"'"
      )
      trigger_publish(machine, "ok")

      machine.succeed(
          "su - omarchy -c '"
          f"inbox={INBOX}; "
          "ln -sf /etc/shadow \"$inbox/colors.toml\"'"
      )
      trigger_publish(machine, "unsafe")

      machine.succeed("systemctl reset-failed display-manager")
      machine.succeed("systemctl restart display-manager")
      wait_for_greeter_seat(machine)
      machine.succeed(f"runuser -u greeter -- test -r {OUT}/current")
      assert_greeter_color(machine, "greetd-published-palette", (17, 34, 51))

      # Prove the account has an empty password field before testing the actual PAM policy.
      assert machine.succeed("getent shadow without-password").startswith("without-password::"), "expected an empty password field"
      machine.fail("printf '\\n' | ${pkgs.pamtester}/bin/pamtester nixarchy-greetd without-password authenticate")

      # The QML greeter cancels empty input during the PAM conversation, so
      # wait for its error color to prove the Return key actually reached it.
      machine.send_chars("\n")
      assert_greeter_color(machine, "greetd-empty-password", (255, 51, 68), "400x200+440+412")
      assert not has_user_session(machine, "omarchy", baseline), "empty password opened a session"
      wait_for_greeter_seat(machine)

      def reject_password(node, password, reason, baseline):
          cursor = read_cursor(node, "greetd.service")
          node.send_chars(password + "\n")
          node.wait_until_succeeds(
              f"journalctl -u greetd.service --after-cursor='{cursor}' --no-pager "
              "| grep -F 'pam_unix(nixarchy-greetd:auth): authentication failure' | grep -F 'user=omarchy'",
              timeout=30,
          )
          assert_greeter_color(node, f"greetd-{reason.replace(' ', '-')}", (255, 51, 68), "400x200+440+412")
          assert not has_user_session(node, "omarchy", baseline), f"{reason} opened a session"

      reject_password(machine, "wrongpass", "wrong password", baseline)
      machine.succeed("passwd -l omarchy")
      reject_password(machine, "omarchy", "locked account", baseline)
      machine.succeed("passwd -u omarchy")

      # Successful graphical password login
      greeter_login(machine, "omarchy", baseline=baseline)

      # Wayland/UWSM and keyring
      machine.wait_until_succeeds("pgrep -u 1000 -f gnome-keyring-daemon >/dev/null", timeout=30)
      # Read Locked only once both XDG autostart helpers have run and exited:
      # mid-handover, gnome-keyring aborts on that read (#2171). Their units'
      # exit timestamps, not pgrep, which passes in the gap before the second starts.
      env = "XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus"
      machine.wait_until_succeeds(
          f"su omarchy -c '{env} busctl --user call org.freedesktop.DBus /org/freedesktop/DBus "
          "org.freedesktop.DBus NameHasOwner s org.freedesktop.secrets' | grep -x 'b true' >/dev/null && "
          f"su omarchy -c '{env} systemctl --user show -p ExecMainExitTimestampMonotonic --value "
          '"app-gnome\\x2dkeyring\\x2dsecrets@autostart.service" '
          '"app-gnome\\x2dkeyring\\x2dpkcs11@autostart.service"\' '
          "| awk '$1 > 0 { n++ } END { exit n != 2 }'",
          timeout=30,
      )
      locked = machine.succeed(
          "su omarchy -c 'XDG_RUNTIME_DIR=/run/user/1000 "
          "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus "
          "busctl --user get-property org.freedesktop.secrets "
          "/org/freedesktop/secrets/collection/login "
          "org.freedesktop.Secret.Collection Locked'"
      ).strip()
      assert locked == "b false", f"login keyring remained locked: {locked!r}"

      # First-run launch
      machine.wait_until_succeeds("su - omarchy -c 'omarchy-done check first-run-user'", timeout=120)

      # Live-session suspend/resume preserves session and display-manager
      dm_before = machine.succeed("systemctl show -p InvocationID --value display-manager.service").strip()
      hypr_before = compositor_identity(machine)
      suspend_and_resume(machine)
      dm_after = machine.succeed("systemctl show -p InvocationID --value display-manager.service").strip()
      assert dm_before == dm_after, f"display-manager restarted during live-session suspend ({dm_before} -> {dm_after})"
      assert_desktop_ready(machine, "post-live-resume")
      assert compositor_identity(machine) == hypr_before, "Hyprland restarted on resume"

      # Logout and re-login
      logout_session(machine)
      wait_for_greeter_seat(machine)
      greeter_login(machine)

      # Refresh the greeter that was already sitting on the seat before sleep.
      logout_session(machine)
      resume_greeter(machine)
      greeter_login(machine, "omarchy")

      machine.shutdown()

      # =========================================================================
      # 2. Autologin: one-attempt per boot, logout, same-boot restart,
      #    interrupted first launch before greetd marker, and cold-boot restore
      # =========================================================================
      autologin.start()
      wait_for_multi_user(autologin)
      assert_desktop_ready(autologin, "autologin-first-boot")

      # Logout must not autologin again
      logout_session(autologin)
      wait_for_greeter_seat(autologin)
      assert_greeter_color(autologin, "greetd-no-theme-publisher", (26, 27, 38))
      assert not has_user_session(autologin, "omarchy"), "autologin replayed after logout"

      # The resume-triggered greetd restart must not replay consumed autologin.
      resume_greeter(autologin)
      autologin.sleep(3)
      assert not has_user_session(autologin, "omarchy"), "autologin replayed after greeter resume"

      # Same-boot service restart must require password
      autologin.succeed("systemctl reset-failed display-manager")
      autologin.succeed("systemctl restart display-manager")
      wait_for_greeter_seat(autologin)
      autologin.sleep(3)
      assert not has_user_session(autologin, "omarchy"), "autologin replayed on same-boot restart"
      greeter_login(autologin, "omarchy")
      logout_session(autologin)

      # Cold boot restores the one automatic attempt
      autologin.shutdown()
      autologin.start()
      wait_for_multi_user(autologin)
      assert_desktop_ready(autologin, "autologin-cold-boot-restored")

      # Interrupted first launch before greetd records its own marker:
      # Arm a one-shot failure in the greetd executable, after the launcher claims the boot attempt.
      autologin.succeed("touch /var/lib/nixarchy-greetd-interrupt")
      autologin.shutdown()
      autologin.start()
      wait_for_multi_user(autologin)
      autologin.wait_until_succeeds(
          "journalctl -b -u greetd.service --no-pager | grep -F 'interrupted before greetd startup'",
          timeout=30,
      )
      wait_for_greeter_seat(autologin)
      autologin.sleep(3)
      assert not has_user_session(autologin, "omarchy"), (
          "autologin replayed after an interrupted first launch before greetd wrote its marker"
      )
      greeter_login(autologin, "omarchy")
      autologin.shutdown()

      # =========================================================================
      # 3. Persistent disk: SDDM -> greetd -> inject greeter failure ->
      #    boot previous SDDM generation with the same credentials
      # =========================================================================
      rollback.start()
      wait_for_multi_user(rollback)
      rollback.wait_until_succeeds("pgrep -x sddm", timeout=60)
      wait_for_greeter_seat(rollback)
      greeter_login(rollback, "omarchy")
      logout_session(rollback)

      sddm_system = "${nodes.rollback.system.build.toplevel}"
      greetd_system = "${nodes.rollback.specialisation.greetd.configuration.system.build.toplevel}"
      rollback.succeed(f"nix-env -p /nix/var/nix/profiles/system --set {sddm_system}")
      rollback.succeed(f"nix-env -p /nix/var/nix/profiles/system --set {greetd_system}")
      rollback.succeed(f"{greetd_system}/bin/switch-to-configuration boot")
      rollback.succeed("sync")
      rollback.shutdown()

      # Boot greetd generation
      rollback.start()
      wait_for_multi_user(rollback)
      rollback.succeed("systemctl is-active --quiet greetd.service")
      wait_for_greeter_seat(rollback)
      greeter_login(rollback, "omarchy")
      logout_session(rollback)

      # Inject greeter failure and recover to previous SDDM generation
      rollback.succeed("mkdir -p /run/systemd/system/greetd.service.d")
      rollback.succeed(
          "printf '%s\\n' '[Service]' 'ExecStart=' 'ExecStart=${pkgs.coreutils}/bin/false' "
          "> /run/systemd/system/greetd.service.d/broken.conf"
      )
      rollback.succeed("systemctl daemon-reload")
      rollback.succeed("systemctl reset-failed display-manager")
      rollback.execute("systemctl restart display-manager")
      rollback.wait_until_succeeds("! systemctl is-active --quiet greetd.service", timeout=30)
      assert not has_user_session(rollback, "omarchy")

      # The bootloader rebuild can replace entries whose IDs hash their contents.
      sddm_entry = rollback.succeed(
          f"grep -lF '{sddm_system}/init' /boot/loader/entries/*.conf "
          "| head -n 1 | xargs -r -n 1 basename"
      ).strip()
      assert sddm_entry, "the rebuilt boot menu has no SDDM generation"
      rollback.succeed(f"bootctl set-oneshot {shlex.quote(sddm_entry)}")
      rollback.succeed("sync")
      rollback.shutdown()

      # Previous SDDM generation boots and accepts the same credentials
      rollback.start()
      wait_for_multi_user(rollback)
      rollback.succeed(f'test "$(readlink -f /run/booted-system)" = {sddm_system}')
      rollback.fail("systemctl is-active --quiet greetd.service")
      rollback.wait_until_succeeds("pgrep -x sddm", timeout=60)
      wait_for_greeter_seat(rollback)
      greeter_login(rollback, "omarchy")
      rollback.shutdown()
    '';
}
