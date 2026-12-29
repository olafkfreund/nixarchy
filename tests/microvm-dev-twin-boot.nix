# Boot the same Home Manager selection as a declared guest and through the
# disposable CLI. Only the included control retains the hostOnly module.
{
  inputs,
  pkgs,
  twinFixture,
}:
let
  # nixpkgs' own test-only snakeoil keypair (RFC 9500) -- reused rather than
  # minting one here, because a keypair generated at build time would need
  # `builtins.readFile` on a derivation output (IFD) to reach the guest's
  # authorized_keys at evaluation.
  keys = import "${pkgs.path}/nixos/tests/ssh-keys.nix" pkgs;

  sshPort = 2222;
  selected = twinFixture.guestModule [ "hostOnly" ];
  devKey.users.users.dev.openssh.authorizedKeys.keys = [ keys.snakeOilEd25519PublicKey ];
  # The nested QEMU test needs a reference timer for the guest kernel.
  # The shipped microvm machine remains covered by the separate work-slot test.
  testTcg =
    { lib, ... }:
    {
      imports = [ ../modules/microvm/disposable-tcg.nix ];
      microvm.qemu.machine = "q35";
      microvm.qemu.machineOpts = lib.mkForce { accel = "tcg"; };
      # Nested TCG: activation takes 3.5 of Home Manager's 5 minutes, and a loaded host ran out (#2207).
      systemd.services.home-manager-dev.serviceConfig.TimeoutStartSec = lib.mkForce "15min";
      # The user manager took 49-80 s here against systemd's default 90, and one night ran out (#2435).
      systemd.services."user@".serviceConfig.TimeoutStartSec = "5min";
    };
  declaredSshProbe =
    { pkgs, ... }:
    {
      # Reuse a public test key so every cold TCG boot skips RSA key generation.
      services.openssh = {
        generateHostKeys = false;
        hostKeys = [
          {
            path = "/etc/ssh/ssh_host_ed25519_key";
            type = "ed25519";
          }
        ];
      };
      environment.etc."ssh/ssh_host_ed25519_key" = {
        source = keys.snakeOilEd25519PrivateKey;
        mode = "0600";
      };
      systemd.services.twin-boot-report = {
        wantedBy = [ "multi-user.target" ];
        after = [ "sshd.service" ];
        path = [ pkgs.iproute2 ];
        serviceConfig = {
          DynamicUser = true;
          NoNewPrivileges = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          StandardOutput = "journal+console";
        };
        script = ''
          while true; do
            {
              set +e
              echo 'guest uptime (/proc/uptime)'
              cat /proc/uptime
              echo 'guest IPv4 addresses'
              ip -brief -4 address show
              echo 'guest firewall units'
              timeout -k 1s 5s systemctl show -p Id -p LoadState -p ActiveState -p SubState firewall.service nftables.service
              echo 'guest port 22 listener'
              ss -ltn 'sport = :22'
            } 2>&1 | sed -u 's/^/twin boot: /'
            sleep 60
          done
        '';
      };
    };
  mkRunner =
    selection:
    inputs.self.lib.mkMicrovm {
      system = pkgs.stdenv.hostPlatform.system;
      template = ../modules/microvm/templates/shell.nix;
      modules = [
        ../modules/microvm/work-slots.nix
        testTcg
        selection
        { users.users.dev.linger = true; }
      ];
    };
  # -n matters: without it ssh reads the test driver's own stdin, and the
  # second ssh call in the script deadlocks the backdoor shell (observed --
  # the first call exited before it could eat anything, the second hung for
  # twelve minutes on `mount`).
  ssh = "ssh -n -i /root/snakeoil -o BatchMode=yes -o ConnectTimeout=30 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -p ${toString sshPort} dev@localhost";
in
pkgs.testers.runNixOSTest {
  name = "nixarchy-microvm-dev-twin-boot";

  nodes.machine = {
    imports = [ inputs.self.nixosModules.nixarchy ];

    programs.nixarchy = {
      enable = true;
      session = false;
      displayManager = false;
      services.microvm = {
        enable = true;
        user = null;
        profiles.portable.tcg = mkRunner selected;
        profiles.included.tcg = mkRunner (twinFixture.guestModule [ ]);
        machines.sandbox = {
          template = "shell";
          inherit sshPort;
          modules = [
            testTcg
            declaredSshProbe
            selected
            devKey
          ];
        };
      };
    };

    users.users.owner.isNormalUser = true;
    systemd.services.twin-sources = {
      requiredBy = [ "microvm@sandbox.service" ];
      before = [ "microvm@sandbox.service" ];
      after = [ "systemd-tmpfiles-setup.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = "owner";
      };
      script = ''
        umask 077
        mkdir -p ~/.ssh ~/.gnupg ~/.credentials ~/.local/state/home-manager
        ssh-agent -a "$HOME/.ssh/agent"
        export GNUPGHOME="$HOME/.gnupg"
        gpg-connect-agent /bye
        gpgconf --list-dirs agent-extra-socket > /srv/twin-state/gpg-socket
        test -S "$(cat /srv/twin-state/gpg-socket)"
        head -c 32 /dev/urandom | base64 > /home/owner/.credentials/PROJECT_TOKEN
        touch /home/owner/.local/state/home-manager/active
        echo visible > /srv/project/readme
        tar --sort=name -cf - -C /home/owner . | sha256sum > /srv/twin-state/home.sha256
      '';
      path = [
        pkgs.gnutar
        pkgs.openssh
        pkgs.gnupg
      ];
    };
    systemd.tmpfiles.rules = [
      "d /srv/project 0700 owner users -"
      "d /srv/twin-state 0700 owner users -"
    ];

    virtualisation = {
      writableStore = true;
      memorySize = 4096;
      # The guest's TCG and I/O threads share these cores with the host's userspace.
      cores = 4;
    };
  };

  testScript = ''
    from contextlib import contextmanager
    from datetime import timedelta
    import json
    import os
    import re
    import shlex
    import time

    started = time.monotonic()
    machine.wait_for_unit("multi-user.target")

    sandbox_unit = "microvm@sandbox.service"
    machine.wait_for_unit(sandbox_unit, timeout=300)

    # A TCG guest boots in minutes, not seconds. sshd is one of the last
    # things multi-user brings up, so this wait covers the whole guest boot.
    machine.succeed("install -m 600 ${keys.snakeOilEd25519PrivateKey} /root/snakeoil")

    def report_boot_failure(unit, transport):
        # The driver's command timeout runs inside the outer VM.
        shell = machine.shell
        assert shell is not None, "outer VM backdoor is unavailable"
        previous_timeout = shell.gettimeout()
        unit_arg = shlex.quote(unit)
        ssh_checks = f"""
            echo 'Outer port ${toString sshPort} listener'
            timeout -k 1s 4s ss -ltnp 'sport = :${toString sshPort}'
            echo 'Recent guest reports'
            timeout -k 1s 4s journalctl --no-pager -o cat -n 24 -g 'twin boot: ' -u {unit_arg}
        """ if transport == "SSH" else ""
        shell.settimeout(25)
        try:
            status, output = machine.execute(f"""
                exec 2>&1
                set +e
                echo 'Outer launch unit'
                timeout -k 1s 4s systemctl show -p ActiveState -p SubState -p Result -p MainPID -p CPUUsageNSec {unit_arg}
                echo 'Outer CPU pressure and cumulative steal ticks'
                cat /proc/pressure/cpu
                awk '$1 == "cpu" {{ print "steal_ticks=" $9; exit }}' /proc/stat
            """ + ssh_checks, timeout=timedelta(seconds=20))
        finally:
            shell.settimeout(previous_timeout)
        print(f"{unit} {transport} diagnostics, exit {status}:\n{output}", flush=True)

    @contextmanager
    def boot_diagnostics(unit, transport):
        try:
            yield
        except Exception:
            try:
                report_boot_failure(unit, transport)
            except Exception as error:
                print(f"{unit} {transport} diagnostics failed: {error}", flush=True)
            raise

    with boot_diagnostics(sandbox_unit, "SSH"):
        machine.wait_until_succeeds("${ssh} true", timeout=timedelta(seconds=1200))
    print(f"sandbox (including host boot) reached SSH in {time.monotonic() - started:.1f}s", flush=True)

    active_disposable = None

    def guest_command(command):
        argument = shlex.quote(command)
        if active_disposable is None:
            return "${ssh} " + argument
        return f"{cli} exec {active_disposable} -- bash -lc {argument} </dev/null"

    def guest(command):
        return machine.succeed(guest_command(command)).strip()

    marker = "${twinFixture.marker}"
    def assert_excluded(observed):
        assert observed == ("no", "not-found", False), f"host-only file, unit, closure marker: {observed}"

    def check_twin(included=False):
        machine.wait_until_succeeds(
            guest_command("systemctl is-active --quiet home-manager-dev.service || systemctl is-failed --quiet home-manager-dev.service"),
            timeout=180,
        )
        guest("systemctl show -p ActiveState -p Result -p ExecMainStatus home-manager-dev.service")
        guest("systemctl is-active --quiet home-manager-dev.service")
        guest('test "$USER:$HOME" = dev:/home/dev && test "$(stat -c %U "$HOME")" = dev && touch ~/twin-write')
        guest('test "$(twin-tool)" = portable && test "$(cat ~/.config/twin/setting)" = portable')
        guest("""test "$(basename "$(getent passwd dev | cut -d: -f7)")" = bash && test "$(bash -ic twin)" = portable""")
        try:
            machine.wait_until_succeeds(guest_command("systemctl --user is-active default.target"), timeout=330)
        except Exception:
            # Slow or stuck: the unit's own journal is what tells them apart (#2435).
            print(machine.execute(guest_command("systemctl status --no-pager -l user@1000.service; journalctl --no-pager -b -u user@1000.service"))[1])
            raise
        limit = guest("systemctl show user@1000.service -p TimeoutStartUSec --value")
        assert limit == "5min", f"user manager start limit: {limit}"
        unit = "twin-host-only.service"
        load = guest(f"systemctl --user show {unit} -p LoadState --value")
        active = guest(f"systemctl --user show {unit} -p ActiveState --value")
        present = guest("if test -e ~/.host-only || test -L ~/.host-only; then echo yes; else echo no; fi")
        top = guest("readlink -e /run/current-system")
        assert top.startswith("/nix/store/") and "/" not in top[len("/nix/store/"):], top
        refs = machine.succeed("nix-store -qR " + shlex.quote(top)).splitlines()
        assert top in refs, top
        observed = (present, load, marker in refs)
        unit_file = f"~/.config/systemd/user/{unit}"
        if included:
            guest(f'test -f {unit_file} && test "$(readlink -f ~/.host-only)" = {marker} && systemctl --user cat {unit}')
            assert observed == ("yes", "loaded", True), observed
        else:
            assert_excluded(observed)
            assert active == "inactive", active
            guest(f"test ! -e {unit_file} && test ! -L {unit_file}")
        return observed

    def check_isolation(vm_dir, extra):
        # Read the running QEMU and virtiofsd arguments in L1. Connect each
        # guest tag to its fsdev or socket and compare the exact source.
        probe = """
    import json, os
    from pathlib import Path
    processes = []
    secret = Path("/home/owner/.credentials/PROJECT_TOKEN").read_bytes().strip()
    for proc in Path('/proc').glob('[0-9]*'):
        try:
            exe = (proc / "exe").readlink().name.lstrip(".")
            if not (exe.startswith('qemu-system-') or exe == 'virtiofsd'):
                continue
            raw = (proc / 'cmdline').read_bytes()
            assert secret not in raw, "the synthetic credential reached a runner's arguments"
            args = raw.decode(errors='replace').split(chr(0))
            if exe.startswith('qemu-system-'):
                processes.append([exe, os.readlink(proc / 'cwd'), args])
            elif exe == 'virtiofsd':
                processes.append([exe, None, args])
        except (FileNotFoundError, PermissionError, ProcessLookupError):
            continue
    print(json.dumps(processes))
    """
        processes = json.loads(machine.succeed("${pkgs.python3}/bin/python3 -c " + shlex.quote(probe)))
        qemu, = [args for exe, cwd, args in processes if exe.startswith('qemu-system-') and cwd == vm_dir]
        sockets = {}
        # Only one L2 guest runs at a time. The daemon's sandbox can change
        # its cwd after binding, so match the running QEMU's socket basename.
        for exe, _, args in processes:
            if exe == "virtiofsd":
                opts = dict(arg.split("=", 1) for arg in args if arg.startswith("--") and "=" in arg)
                if "--shared-dir" in opts:
                    socket = os.path.basename(opts["--socket-path"])
                    source = opts["--shared-dir"]
                    assert sockets.setdefault(socket, source) == source, socket
        paths = {}
        exports = {}
        read_only_9p = set()
        for flag, value in zip(qemu, qemu[1:]):
            opts = dict(item.split("=", 1) for item in value.split(",") if "=" in item)
            if flag in ("-chardev", "-fsdev") and "path" in opts:
                paths[opts["id"]] = os.path.normpath(os.path.join(vm_dir, opts["path"]))
                if flag == "-fsdev" and opts.get("readonly") in ("on", "true"):
                    read_only_9p.add(opts["id"])
            if flag == "-device" and "mount_tag" in opts:
                exports[opts["mount_tag"]] = paths[opts["fsdev"]]
                if opts["mount_tag"] in ("ro-store", "nixarchy-launch"):
                    assert opts["fsdev"] in read_only_9p, f"{opts['mount_tag']} exporter is writable"
            if flag == "-device" and "tag" in opts and "chardev" in opts:
                socket = paths[opts["chardev"]]
                assert os.path.dirname(socket) == vm_dir, socket
                machine.succeed("test -S " + shlex.quote(socket))
                exports[opts["tag"]] = sockets[os.path.basename(socket)]
        expected = {"ro-store": "/nix/store", "hostdir": vm_dir + "/share", **extra}
        # Canonical equality rejects parent exports as well as private children.
        actual = {tag: machine.succeed("realpath -e -- " + shlex.quote(path)).strip()
                  for tag, path in exports.items()}
        assert actual == expected, (actual, expected)
        mounts = guest("${pkgs.util-linux}/bin/findmnt -rn -t 9p,virtiofs -o SOURCE,TARGET")
        mounted = {target: source.split("[")[0] for source, target in
                   (row.split() for row in mounts.splitlines())}
        assert set(mounted.values()) == set(expected), mounts
        targets = {"hostdir": "/mnt/host", "ro-store": "/nix/.ro-store"}
        if "secrets" in extra:
            targets.update({f"work{i}": f"/mnt/.work/{i}" for i in range(4)})
            targets["secrets"] = "/run/nixarchy-secrets"
            targets["nixarchy-launch"] = "/run/nixarchy-private/launch"
            launch_opts = guest("${pkgs.util-linux}/bin/findmnt --nocanonicalize -rn -M /run/nixarchy-private/launch -o OPTIONS")
            assert "ro" in launch_opts.split(","), launch_opts
        assert all(mounted.get(target) == tag for tag, target in targets.items()), mounts
        store = guest("${pkgs.util-linux}/bin/findmnt -rn -M /nix/.ro-store -o SOURCE,FSTYPE,OPTIONS").split()
        assert store[:2] == ["ro-store", "9p"] and "ro" in store[2].split(","), store
        guest('test ! -e /home/owner && test ! -e /run/nixarchy-secrets/PROJECT_TOKEN')
        guest('test -d "$XDG_RUNTIME_DIR" && test -z "$SSH_AUTH_SOCK" && test ! -S "$XDG_RUNTIME_DIR/nixarchy-ssh-agent.sock"')
        guest('socket=$(gpgconf --list-dirs agent-socket) && test -n "$socket" && test ! -S "$socket"')

    def check_host_home():
        machine.succeed("set -o pipefail; tar --sort=name -cf - -C /home/owner . | sha256sum | cmp - /srv/twin-state/home.sha256")
        machine.succeed("test -s /home/owner/.credentials/PROJECT_TOKEN && test -S /home/owner/.ssh/agent && test -S \"$(cat /srv/twin-state/gpg-socket)\"")

    check_twin()
    check_isolation("/var/lib/microvms/sandbox", {})
    check_host_home()
    # Run one TCG guest at a time on the 4096 MiB host.
    machine.succeed("systemctl stop microvm@sandbox.service")

    state = "/srv/twin-state/nixarchy/microvm"
    # Hosts that expose nested KVM still exercise the disposable TCG path.
    machine.succeed("if test -e /dev/kvm; then chmod 0600 /dev/kvm; fi")
    machine.fail("runuser -u owner -- test -w /dev/kvm")
    env = ("env HOME=/home/owner XDG_STATE_HOME=/srv/twin-state XDG_CACHE_HOME=/srv/twin-state/cache "
           "SSH_AUTH_SOCK=/home/owner/.ssh/agent GNUPGHOME=/home/owner/.gnupg NIX_REMOTE=daemon "
           "PATH=/run/wrappers/bin:/run/current-system/sw/bin")
    cli = f"runuser -u owner -- {env} nixarchy vm"

    def owns_current(current, runner_path):
        # An indirect root has two links: the daemon registry owns current,
        # and current owns the runner. A second root for the runner is irrelevant.
        roots = machine.succeed("nix-store --query --roots " + shlex.quote(runner_path)).splitlines()
        return f"{current} -> {runner_path}" in roots

    # No host generation references this synthetic runner.
    machine.succeed(
        "mkdir -p /run/probe-runner/bin && "
        "printf '%s\\n' '#!${pkgs.bash}/bin/bash' 'exit 0' > /run/probe-runner/bin/microvm-run && "
        "chmod 0755 /run/probe-runner/bin/microvm-run"
    )
    probe_runner = machine.succeed("nix-store --add /run/probe-runner").strip()
    machine.succeed(f"${pkgs.jq}/bin/jq --arg r {probe_runner} '. + {{probe: {{tcg: $r}}}}' /etc/nixarchy/microvm-profiles.json > /run/probe-registry")
    probe_cli = ("systemd-run --pipe --wait --quiet -p User=owner "
                 "-p BindReadOnlyPaths=/run/probe-registry:/etc/nixarchy/microvm-profiles.json "
                 + env + " nixarchy vm")
    machine.succeed(f"{probe_cli} create probe --template probe")
    current = f"{state}/probe/current"
    machine.succeed(f"runuser -u owner -- ln -s {probe_runner} {current}")
    assert not owns_current(current, probe_runner), "plain symlink unexpectedly registered"
    machine.succeed(f"rm {current} && {probe_cli} run probe")
    assert owns_current(current, probe_runner), f"daemon did not register {current}"

    # One launch per profile: included is the non-shared path, project-twin the
    # portable exclusion plus the share. A third TCG boot overran the nightly's 50 minutes (#2356).
    for name in ["included", "project-twin"]:
        shared = name == "project-twin"
        included = name == "included"
        profile = "included" if included else "portable"
        share_arg = " --share /srv/project:/workspace:ro" if shared else ""
        machine.succeed(f"{cli} create {name} --template {profile}{share_arg}")
        assert not machine.succeed(f"{cli} secret list {name}").strip()
        started = time.monotonic()
        vm_dir = f"{state}/{name}"
        unit = f"{name}.service"
        machine.succeed(f"systemd-run --unit={unit} -p User=owner {env} nixarchy vm run {name}")
        with boot_diagnostics(unit, "command channel"):
            machine.wait_until_succeeds(f"test -s {shlex.quote(vm_dir + '/.generation')}", timeout=timedelta(seconds=120))
            remaining = int(1200 - (time.monotonic() - started))
            assert remaining > 0, f"{name} exhausted its launch readiness budget"
            machine.succeed(f"{cli} wait-ready {name} --timeout {remaining} </dev/null", timeout=timedelta(seconds=remaining + 30))
        print(f"{name} reached the packaged command channel in {time.monotonic() - started:.1f}s", flush=True)
        active_disposable = name
        runner = machine.succeed(f"${pkgs.jq}/bin/jq -er .{profile}.tcg /etc/nixarchy/microvm-profiles.json").strip()
        assert machine.succeed(f"readlink {vm_dir}/current").strip() == runner
        assert owns_current(vm_dir + "/current", runner)
        observed = check_twin(included)
        if included:
            try:
                assert_excluded(observed)
            except AssertionError as error:
                print(f"Expected failure with hostOnly included: {error}")
            else:
                raise AssertionError("exclusion probe accepted the included control")
        slots = {f"work{i}": vm_dir + "/work-empty" for i in range(4)}
        if shared:
            slots["work0"] = "/srv/project"
            guest('test "$(cat /workspace/readme)" = visible && test "$(cat /mnt/.work/0/readme)" = visible')
            guest('! echo changed >> /mnt/.work/0/readme')
            machine.succeed('test "$(cat /srv/project/readme)" = visible')
        else:
            guest("test ! -e /workspace")
        launch, cid, instance = json.loads(machine.succeed(f"cat {vm_dir}/.generation"))
        assert re.fullmatch(r"[.]launch-[a-zA-Z0-9_-]+", launch), launch
        assert instance == machine.succeed(f"cat {vm_dir}/instance").strip()
        assert cid == int(machine.succeed(f"cat {vm_dir}/vsock-cid"))
        launch_dir = f"{vm_dir}/{launch}"
        machine.succeed(f"test ! -L {launch_dir} && test -d {launch_dir} && test $(stat -c %U:%a {launch_dir}) = owner:700")
        # The command channel has its own key. No forwarding record or project credential is granted.
        assert machine.succeed(f"ls -A {launch_dir}").splitlines() == ["commands.json"]
        record = f"{launch_dir}/commands.json"
        machine.succeed(f"test -f {record} && test ! -L {record}")
        machine.succeed("${pkgs.jq}/bin/jq -e 'keys == [\"key\"] and (.key | test(\"^[0-9a-f]{64}$\"))' "
                        + record + " >/dev/null")
        # grep status 1 proves absence, while a read error fails the check.
        machine.succeed(f"if grep -qFf /home/owner/.credentials/PROJECT_TOKEN {record}; then exit 1; else test $? = 1; fi")
        secrets = f"{state}/.snapshots/{name}/export"
        assert not machine.succeed(f"ls -A {secrets}").strip()
        check_isolation(vm_dir, {**slots, "secrets": secrets, "nixarchy-launch": launch_dir})
        guest('entries=$(ls -A /run/nixarchy-secrets) && test -z "$entries"')
        check_host_home()
        # The nested fixture owns this unit. The live command check covers ACPI shutdown.
        machine.succeed(f"systemctl stop {unit}", timeout=timedelta(seconds=205))
        lock = shlex.quote(vm_dir + "/.lock")
        machine.wait_until_succeeds(
            f"test $(systemctl show -p MainPID --value {unit}) = 0 && "
            f"test -f {lock} && ${pkgs.util-linux}/bin/flock -sn {lock} true",
            timeout=timedelta(seconds=180),
        )
  '';
}
