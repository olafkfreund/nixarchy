{ inputs, pkgs }:
# An apply that goes back unless somebody confirms it (#2513), on a real boot loader and over real ssh.
# Why: docs/internals/tests/vm-boot.md#apply-undo
let
  inherit (pkgs) lib;
  testLib = import ./lib.nix { inherit inputs; };
  apply = testLib.vmPackage "nixarchy-apply";
  keys = import "${pkgs.path}/nixos/tests/ssh-keys.nix" pkgs;
  marker = name: { environment.etc.which.text = lib.mkForce name; };
in
pkgs.testers.runNixOSTest {
  name = "nixarchy-apply-undo";
  globalTimeout = 50 * 60;

  nodes.client.environment.systemPackages = [ pkgs.openssh ];

  nodes.machine = {
    imports = [ ../modules/confirm.nix ];
    # The module's only condition; the desktop itself is not needed here.
    options.programs.nixarchy.enable = lib.mkEnableOption "nixarchy" // {
      default = true;
    };

    config = {
      boot.loader = {
        timeout = 0;
        systemd-boot = {
          enable = true;
          # So that an older generation has no entry.
          configurationLimit = 3;
        };
      };
      virtualisation = {
        useBootLoader = true;
        useEFIBoot = true;
        mountHostNixStore = true;
      };
      # What nixarchy sets: an undo that inherits it is cut off.
      systemd.settings.Manager.DefaultTimeoutStopSec = "5s";

      services.openssh.enable = true;
      users.users = {
        alice = {
          isNormalUser = true;
          # Or a switch meets the end of a session, and has status 4.
          linger = true;
          extraGroups = [ "wheel" ];
          openssh.authorizedKeys.keys = [ keys.snakeOilPublicKey ];
        };
        bob.isNormalUser = true;
      };
      security.sudo.wheelNeedsPassword = false;

      environment.systemPackages = [
        apply
        pkgs.git
        pkgs.jq
        pkgs.curl
        # What `nh os build` would have built is named by the caller: a sandbox has no flake to build.
        (pkgs.writeShellScriptBin "try" ''
          export system=$1; shift
          nh() {
            while [ $# -gt 0 ]; do
              if [ "$1" = --out-link ]; then ln -sfn "$system" "$2"; return; fi
              shift
            done
            echo "nh was not asked to build" >&2; return 1
          }
          export -f nh
          export NIXARCHY_FLAKE=$HOME/flake NH_ELEVATION_STRATEGY=sudo
          exec nixarchy-apply --yes --no-preview --confirm-within "$@"
        '')
      ];
      environment.etc.which.text = "base";

      # Only slow or broken when the test asks.
      system.activationScripts.slowly = "[ ! -e /run/slow-activation ] || ${pkgs.coreutils}/bin/sleep 8";
      system.preSwitchChecks.broken = ''[ "$2" != test ] || [ ! -e /run/cannot-go-back ]'';
      systemd.services = {
        # Every switch starts it again, so one that is broken fails again in each.
        old-trouble = {
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = "[ ! -e /run/trouble ]";
        };
        # Started by hand, so no switch starts them again. `answers` stops after `first`, which is slow:
        # it still runs, with its stop waiting in PID 1, when the switch that asked is dead.
        answers.serviceConfig.ExecStart = "${pkgs.busybox}/bin/busybox httpd -f -p 8099 -h /etc";
        first = {
          after = [ "answers.service" ];
          partOf = [ "answers.service" ];
          serviceConfig = {
            ExecStart = "${pkgs.coreutils}/bin/sleep infinity";
            ExecStop = "${pkgs.runtimeShell} -c '[ ! -e /run/slow-stop ] || ${pkgs.coreutils}/bin/sleep 40'";
            TimeoutStopSec = 60;
          };
        };
      };

      specialisation = {
        open.configuration = marker "open";
        other.configuration = marker "other";
        closed.configuration = {
          imports = [ (marker "closed") ];
          services.openssh.openFirewall = false;
        };
        fails.configuration = {
          imports = [ (marker "fails") ];
          systemd.services.fails = {
            wantedBy = [ "multi-user.target" ];
            serviceConfig.Type = "oneshot";
            script = "exit 1";
          };
        };
        # Hangs while units stop, so before /run/current-system moves.
        stops.configuration = {
          imports = [ (marker "stops") ];
          systemd.services.answers.enable = false;
          systemd.services.first.enable = false;
        };
        # Hangs while units start, so after it moved; deaf to SIGTERM.
        hangs.configuration = {
          imports = [ (marker "hangs") ];
          systemd.services.hangs = {
            wantedBy = [ "multi-user.target" ];
            serviceConfig = {
              Type = "oneshot";
              TimeoutStartSec = "infinity";
            };
            script = "trap : TERM; while :; do ${pkgs.coreutils}/bin/sleep 1; done";
          };
        };
        # As a system from before this feature.
        unchecked.configuration = {
          imports = [ (marker "unchecked") ];
          system.preSwitchChecks = lib.mkForce { };
        };
      };
    };
  };

  testScript = ''
    import json

    key = "${keys.snakeOilPrivateKey}"
    SSH = "ssh -i /root/key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=3 -o BatchMode=yes"
    TEST = "/run/nixarchy-confirm/test"
    LINK = "readlink -f /run/current-system"
    PROFILE = "readlink -f /nix/var/nix/profiles/system"

    def system(name):
        return machine.succeed(f"readlink -f {base}/specialisation/{name}").strip()

    def status():
        return json.loads(machine.succeed("nixarchy-confirm status"))

    def wait_state(name, timeout=120):
        machine.wait_until_succeeds(f"nixarchy-confirm status | jq -e '.state == \"{name}\"'", timeout=timeout)

    def login_works(timeout=60):
        client.wait_until_succeeds(f"{SSH} alice@machine true", timeout=timeout)

    def login_fails():
        client.fail(f"{SSH} alice@machine true")

    def boot_default():
        """The system the loader starts when nobody chooses, read from the disk."""
        entry = machine.succeed("sed -n 's/^default //p' /boot/loader/loader.conf").strip()
        text = machine.succeed(f"cat /boot/loader/entries/{entry}")
        return text.split("init=")[1].split("/init")[0]

    def is_back(reason):
        s = status()
        assert s["state"] == "undone" and s["reason"] == reason, f"not undone by {reason}: {s}"
        assert s["notRestored"] == [], f"units did not come back: {s}"
        on_base()

    def on_base():
        for what, got in {
            "running": machine.succeed(LINK).strip(),
            "profile": machine.succeed(PROFILE).strip(),
            "boot default": boot_default(),
        }.items():
            assert got == base, f"{what} is {got}, not the system from before, {base}"

    def stops_slowly():
        machine.succeed("systemctl start answers.service first.service")
        machine.wait_until_succeeds("curl -sf localhost:8099/which", timeout=30)
        machine.succeed("touch /run/slow-stop")

    def hold(step):
        machine.succeed(f"mkdir -p {TEST} && rm -f {TEST}/reached-{step} && touch {TEST}/hold-{step}")

    def reached(step):
        machine.wait_until_succeeds(f"test -e {TEST}/reached-{step}", timeout=120)

    def release(step):
        machine.succeed(f"rm {TEST}/hold-{step}")

    def limit(name, value):
        machine.succeed(f"mkdir -p {TEST} && echo {value} > {TEST}/{name}")

    def start(name, seconds=86400):
        """From the console, as root would: the cases that are not about ssh."""
        machine.succeed(f"nixarchy-confirm start {system(name)} {seconds} >&2")

    def crash():
        machine.crash()
        machine.start(allow_reboot=True)
        machine.wait_for_unit("multi-user.target")

    def restarts(booted):
        """Nobody here asks for the restart."""
        machine.wait_for_console_text("Linux version")
        machine.connected = False
        machine.connect()
        machine.wait_for_unit("multi-user.target")
        assert machine.succeed("cat /proc/sys/kernel/random/boot_id").strip() != booted, "it did not restart"

    def reset():
        machine.succeed(f"nix-env -p /nix/var/nix/profiles/system --set {base} && {base}/bin/switch-to-configuration switch >&2")
        on_base()

    # The driver starts a machine that ends at its first reboot, unless told.
    machine.start(allow_reboot=True)
    client.start()
    machine.wait_for_unit("multi-user.target")
    machine.wait_for_unit("sshd.service")
    client.wait_for_unit("multi-user.target")
    client.succeed(f"install -m 600 {key} /root/key")
    base = machine.succeed(LINK).strip()
    machine.succeed(f"nix-env -p /nix/var/nix/profiles/system --set {base}")
    for user in ("alice", "bob"):
        machine.succeed(f"su {user} -c 'mkdir -p ~/flake ~/.config/nixarchy && echo {{}} > ~/.config/nixarchy/apps.nix && echo {{}} > ~/flake/flake.nix'")
    login_works()

    with subtest("nobody confirms, and the caller is gone: the old system comes back"):
        # The loader names another system, as after a `boot` that somebody took back by half.
        machine.succeed(f"nix-env -p /nix/var/nix/profiles/system --set {system('other')} && {system('other')}/bin/switch-to-configuration boot >&2")
        machine.succeed(f"nix-env -p /nix/var/nix/profiles/system --set {base}")
        assert boot_default() != base, "the loader must start from something else"
        hold("activating")
        client.succeed(f"{SSH} alice@machine try {system('closed')} 40s >/tmp/try.log 2>&1 &")
        reached("activating")
        client.succeed("pkill -x ssh")
        release("activating")
        wait_state("waiting")
        login_fails()
        assert 0 < status()["secondsLeft"] <= 40
        wait_state("undone")
        login_works()
        is_back("timeout")
        machine.reboot()
        machine.wait_for_unit("multi-user.target")
        on_base()

    with subtest("a confirmation over the connection that started it proves nothing"):
        login_works()
        client.succeed(f"{SSH} -fNM -S /tmp/ssh-mux alice@machine")
        out = client.succeed(f"{SSH} -S /tmp/ssh-mux alice@machine try {system('open')} 10m 2>&1")
        assert "goes back by itself in 10m" in out, out
        out = client.fail(f"{SSH} -S /tmp/ssh-mux alice@machine NH_ELEVATION_STRATEGY=sudo nixarchy-apply --confirm 2>&1")
        assert "Open a new ssh login" in out, out
        assert status()["state"] == "waiting", status()
        machine.succeed("systemctl daemon-reexec")
        assert status()["state"] == "waiting", status()
        out = client.succeed(f"{SSH} alice@machine NH_ELEVATION_STRATEGY=sudo nixarchy-apply --confirm 2>&1")
        assert "Confirmed" in out, out
        assert status()["state"] == "confirmed", status()
        assert boot_default() == system("open") == machine.succeed(PROFILE).strip()
        machine.reboot()
        machine.wait_for_unit("multi-user.target")
        machine.succeed("grep -x open /etc/which")
        reset()

    with subtest("the service keeps what it needs, and everyone can read the state"):
        machine.succeed("rm -rf /var/lib/nixarchy")
        hold("preparing")
        machine.succeed(f"systemd-run -p UMask=0077 nixarchy-confirm start {system('open')} 86400")
        reached("preparing")
        roots = machine.succeed(f"nix-store -q --roots {system('open')}")
        assert "gcroots/nixarchy-confirm" in roots, f"only these keep it from garbage collection: {roots}"
        release("preparing")
        wait_state("waiting")
        out = machine.succeed("su bob -c 'nixarchy-confirm status'")
        assert json.loads(out)["state"] == "waiting", out
        machine.succeed("nixarchy-confirm undo >&2")
        is_back("asked")
        machine.fail("test -e /nix/var/nix/gcroots/nixarchy-confirm")

    with subtest("the system before is an old generation, without a boot entry"):
        first = machine.succeed("readlink /nix/var/nix/profiles/system").strip().split("-")[1]
        for name in ("open", "other", "closed", "fails"):
            machine.succeed(f"nix-env -p /nix/var/nix/profiles/system --set {system(name)}")
        machine.succeed(f"nix-env -p /nix/var/nix/profiles/system --switch-generation {first}")
        start("open")
        assert boot_default() == base
        machine.succeed("nixarchy-confirm undo >&2")
        is_back("asked")

    with subtest("--undo goes back at once"):
        login_works()
        client.succeed(f"{SSH} alice@machine try {system('open')} 10m >&2")
        out = client.succeed(f"{SSH} alice@machine NH_ELEVATION_STRATEGY=sudo nixarchy-apply --undo 2>&1")
        assert "Went back" in out, out
        is_back("asked")

    with subtest("every other switch is refused while a change waits"):
        start("open")
        other = system("other")
        machine.succeed(f"nix-env -p /nix/var/nix/profiles/system --set {other}")
        out = machine.fail(f"{other}/bin/switch-to-configuration switch 2>&1")
        assert "Pre-switch check 'nixarchyConfirm' failed" in out, out
        machine.fail(f"nixarchy-confirm start {other} 60")
        out = machine.fail(f"su alice -c 'try {other} 60s' 2>&1")
        assert "nothing was copied or built" in out, out
        assert machine.succeed(LINK).strip() == system("open")
        machine.succeed("nixarchy-confirm undo >&2")
        is_back("asked")
        # The same switch, with nothing waiting: it was the check that refused it.
        machine.succeed(f"{other}/bin/switch-to-configuration test >&2")
        machine.succeed("grep -x other /etc/which")

    with subtest("a system that is not the one that boots cannot be promised back"):
        s = json.loads(machine.succeed(f"nixarchy-confirm start {system('open')} 60"))
        assert s["state"] == "refused" and "not the one that boots" in s["reason"], s
        machine.succeed("grep -x other /etc/which")
        reset()
        machine.succeed("bootctl set-default nixos-generation-1.conf >&2")
        s = json.loads(machine.succeed(f"nixarchy-confirm start {system('open')} 60"))
        assert s["state"] == "refused" and "bootctl set-default" in s["reason"], s
        machine.succeed('bootctl set-default "" >&2')
        on_base()

    with subtest("a system without the check wins, and is left alone"):
        start("open")
        machine.succeed(f"{system('unchecked')}/bin/switch-to-configuration test >&2")
        wait_state("superseded")
        machine.succeed("grep -x unchecked /etc/which")
        reset()

    with subtest("somebody switches while it tries to go back"):
        limit("pause", 20)
        start("open")
        machine.succeed("touch /run/cannot-go-back")
        machine.succeed("systemd-run nixarchy-confirm undo")
        machine.wait_until_succeeds("journalctl -b -u nixarchy-confirm.service | grep 'going back, try 1'", timeout=60)
        machine.succeed(f"{system('unchecked')}/bin/switch-to-configuration test >&2")
        machine.succeed("rm /run/cannot-go-back")
        wait_state("superseded")
        machine.succeed("grep -x unchecked /etc/which")
        machine.succeed(f"rm {TEST}/pause")
        reset()

    with subtest("only who may switch may start, and a refusal leaves no trace"):
        before = machine.succeed("cat /var/lib/nixarchy/confirm/state.json")
        out = machine.fail(f"su bob -c 'nixarchy-confirm start {system('open')} 60' 2>&1")
        assert "needs root" in out, out
        out = machine.fail(f"su bob -c 'try {system('open')} 60s' 2>&1 </dev/null")
        assert "sudo" in out, out
        for bad in ("/etc", "/nix/store/../../etc", f"{base}/specialisation/open"):
            machine.fail(f"nixarchy-confirm start {bad} 60")
        machine.fail(f"nixarchy-confirm start {system('open')} 5")
        assert machine.succeed("cat /var/lib/nixarchy/confirm/state.json") == before
        on_base()

    with subtest("a switch that fails is undone at once"):
        machine.succeed(f"nixarchy-confirm start {system('fails')} 86400 >&2")
        is_back("activation-failed")

    with subtest("a unit that had failed before is not the new system's fault"):
        machine.succeed("touch /run/trouble")
        machine.fail("systemctl restart old-trouble.service")
        start("open")
        assert status()["state"] == "waiting", status()
        machine.succeed("nixarchy-confirm undo >&2")
        is_back("asked")
        machine.succeed("systemctl is-failed old-trouble.service")
        machine.succeed("rm /run/trouble && systemctl restart old-trouble.service")

    with subtest("a hang while units stop: what PID 1 still stops comes back too"):
        limit("activation", "5s")
        stops_slowly()
        machine.succeed(f"nixarchy-confirm start {system('stops')} 86400 >&2")
        machine.succeed("rm /run/slow-stop")
        is_back("activation-failed")
        machine.wait_until_succeeds("curl -sf localhost:8099/which", timeout=30)

    with subtest("a hang after the link moved, deaf to signals"):
        limit("activation", "15s")
        machine.succeed(f"nixarchy-confirm start {system('hangs')} 86400 >&2")
        is_back("activation-failed")
        machine.succeed(f"rm {TEST}/activation")

    with subtest("the service is killed while a switch holds the lock, and the undo is slow"):
        machine.succeed(f"systemd-run --unit=caller nixarchy-confirm start {system('hangs')} 86400")
        machine.wait_until_succeeds("grep -x hangs /etc/which && systemctl show -P ActiveState hangs.service | grep -x activating", timeout=60)
        machine.succeed("touch /run/slow-activation")
        machine.succeed("systemctl kill --kill-whom=main -s KILL nixarchy-confirm.service")
        wait_state("undone", timeout=240)
        machine.succeed("rm /run/slow-activation")
        is_back("interrupted")
        machine.wait_until_fails("nixarchy-confirm busy", timeout=30)
        start("open")
        machine.succeed("nixarchy-confirm undo >&2")
        is_back("asked")

    with subtest("the service is killed after it read a confirmation"):
        hold("request")
        start("open")
        machine.succeed("systemd-run --unit=asks --remain-after-exit nixarchy-confirm confirm")
        reached("request")
        machine.succeed("systemctl kill --kill-whom=main -s KILL nixarchy-confirm.service")
        wait_state("undone")
        is_back("interrupted")
        machine.wait_until_succeeds("systemctl show -P SubState asks.service | grep -x exited", timeout=30)
        release("request")

    with subtest("restarted by hand, the service does not activate again"):
        start("open")
        # A stop that the undo waits for, which waits for the undo, would end at the activation's limit.
        machine.succeed("timeout 60 systemctl restart nixarchy-confirm.service")
        machine.wait_until_fails("nixarchy-confirm busy", timeout=60)
        is_back("interrupted")

    with subtest("a crash while it waits ends on the old system"):
        start("closed")
        crash()
        is_back("restarted")
        login_works()

    with subtest("a crash in the middle of a confirmation is told as it is"):
        for step, boots, answer in (
            ("confirming", "base", "undo"),
            ("profile", "base", "undo"),
            ("boot-entry", "open", "confirm"),
        ):
            hold(step)
            start("open")
            machine.succeed("systemd-run nixarchy-confirm confirm")
            reached(step)
            crash()
            s = status()
            assert s["state"] == "interrupted", f"after {step}: {s}"
            names = base if step == "confirming" else system("open")
            assert s["profile"] == names and s["running"] == machine.succeed(LINK).strip(), f"after {step}: {s}"
            machine.succeed(f"grep -x {boots} /etc/which")
            out = machine.fail(f"nixarchy-confirm start {system('other')} 60 2>&1")
            assert "Finish it first" in out, out
            s = json.loads(machine.succeed(f"nixarchy-confirm {answer}"))
            if answer == "undo":
                assert s["state"] == "undone", s
                on_base()
            else:
                assert s["state"] == "confirmed", s
                assert boot_default() == system("open")
                reset()

    with subtest("interrupted, and then somebody switched to a third system for good"):
        hold("profile")
        start("open")
        machine.succeed("systemd-run nixarchy-confirm confirm")
        reached("profile")
        machine.succeed("systemctl kill --kill-whom=main -s KILL nixarchy-confirm.service")
        machine.wait_until_fails("nixarchy-confirm busy", timeout=30)
        release("profile")
        other = system("other")
        machine.succeed(f"nix-env -p /nix/var/nix/profiles/system --set {other} && {other}/bin/switch-to-configuration switch >&2")
        assert json.loads(machine.succeed("nixarchy-confirm undo"))["state"] == "superseded"
        assert boot_default() == other == machine.succeed(PROFILE).strip()
        reset()

    with subtest("a failed undo is not called done because the link never moved"):
        limit("activation", "5s")
        limit("pause", 1)
        stops_slowly()
        hold("undoing")
        machine.succeed(f"systemd-run nixarchy-confirm start {system('stops')} 86400")
        reached("undoing")
        assert machine.succeed(LINK).strip() == base
        machine.succeed("touch /run/cannot-go-back")
        booted = machine.succeed("cat /proc/sys/kernel/random/boot_id").strip()
        release("undoing")
        restarts(booted)
        is_back("restarted")

    with subtest("when it cannot go back while running, it restarts into the old system"):
        limit("pause", 1)
        start("closed")
        machine.succeed("touch /run/cannot-go-back")
        booted = machine.succeed("cat /proc/sys/kernel/random/boot_id").strip()
        machine.execute("systemd-run nixarchy-confirm undo")
        restarts(booted)
        is_back("restarted")
        login_works()
  '';
}
