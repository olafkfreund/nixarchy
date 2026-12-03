# Boots a MicroVM. checks.microvm-template reads a runner without ever
# starting a kernel; this is the other half of #228 -- a declared machine
# (modules/services/microvm.nix) actually reaching multi-user inside a NixOS
# test VM, on GitHub's own runners.
#
# ## Why this can run in CI at all
#
# ubuntu-latest x86_64 runners have had /dev/kvm since 2023, so the test node
# (L1) runs accelerated. The MicroVM inside it (L2) cannot: there is no
# nested virtualisation, and `-enable-kvm` is passed hard by the default
# runner with no TCG fallback -- which is exactly why the `-tcg` variant
# (`microvm.cpu = "max"`; the same `cpu != null` branch that changes `-cpu`
# also removes `-enable-kvm`) is a shipped artifact and the one this check
# boots. The KVM path -- what nearly every user runs -- is pkgs/verify.sh's
# job, on real hardware; #221 says outright it is not provable here.
#
# ## What is asserted, from inside a running guest
#
#   * `microvm@sandbox.service` comes up under systemd -- the declarative
#     half's whole promise. Breaking this looks like `autostart = false`
#     (proved red exactly that way for the PR).
#   * ssh over the forwarded SLiRP port reaches the guest -- `sshPort` is
#     compiled into this machine's own closure (#221's argument for why SSH
#     belongs only to the declarative half), so this is the door working.
#   * `ro-store on /nix/.ro-store type 9p` appears in the guest's mounts --
#     the claim that the store is SHARED and no image was built, verified
#     from a running guest rather than by reading a command line the way
#     checks.microvm-template does. Breaking this looks like mkForce'ing the
#     ro-store share away, which builds an erofs and still boots: ssh
#     succeeds, this grep fails.
#
# Timeout provenance, and where this check now runs. Its first two real CI
# executions -- runs 33940632899 and 33941923132; everything earlier died at
# workflow startup, so this check and #304's fixed artifact had never met --
# measured genuine TCG at L2 on a 4-core ubuntu-latest runner: the guest
# kernel at 13.2 guest-seconds after 74.8 host-seconds (~5.7x, before
# userspace init pays its 20-40x), sshd unreached at 600s and then at 1200s.
# The same check reaches "sandbox login: dev" in 113s where L1 has KVM. That
# ratio is why the job moved to nightly.yml's self-hosted KVM runners: L2 is
# still the pinned accel=tcg artifact, only L1 stops being emulated. The
# 1200s below is a generous ceiling for that home, not a hosted-runner hope.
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
  agentSshPort = 2223;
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
        devKey
        {
          services.openssh.enable = true;
          microvm.forwardPorts = [
            {
              from = "host";
              host.port = sshPort;
              guest.port = 22;
            }
          ];
        }
      ];
    };
  # -n matters: without it ssh reads the test driver's own stdin, and the
  # second ssh call in the script deadlocks the backdoor shell (observed --
  # the first call exited before it could eat anything, the second hung for
  # twelve minutes on `mount`).
  ssh = "ssh -n -i /root/snakeoil -o BatchMode=yes -o ConnectTimeout=30 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -p ${toString sshPort} dev@localhost";
  # 30, not 3: a TCG guest still finishing boot can take longer than 3 s to
  # send its banner, so a call right after the readiness probe raced it (#1264).
  agentDevSsh = "ssh -n -i /root/snakeoil -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=30 -p ${toString agentSshPort} dev@localhost";
  agentRootSsh = "ssh -n -i /root/snakeoil -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=30 -p ${toString agentSshPort} root@localhost";
in
pkgs.testers.runNixOSTest {
  name = "nixarchy-microvm-boot";

  nodes.machine = {
    imports = [ inputs.self.nixosModules.nixarchy ];

    # A minimal host: no desktop, no Hyprland. What is under test is the
    # microvm service, and the session has its own checks.
    programs.nixarchy = {
      enable = true;
      session = false;
      displayManager = false;
      services.microvm = {
        enable = true;
        # No session user on this host to grant `kvm` to -- and L1 has no
        # working /dev/kvm anyway; the guest below is the -tcg runner.
        user = null;
        profiles.portable.tcg = mkRunner selected;
        profiles.included.tcg = mkRunner (twinFixture.guestModule [ ]);
        machines.sandbox = {
          template = "shell";
          inherit sshPort;
          shares = [
            {
              source = "/home/alice/src";
              mountPoint = "/srv/share";
              tag = "private-src";
            }
            {
              source = "/srv/rw-src";
              mountPoint = "/srv/writable";
              readOnly = false;
            }
          ];
          modules = [
            testTcg
            selected
            {
              users.users.dev = {
                uid = 1000;
                openssh.authorizedKeys.keys = [ keys.snakeOilEd25519PublicKey ];
              };
            }
            (
              { pkgs, ... }:
              {
                # #2039: an ordinary service, no After= on nixarchy-work-mounts.
                # The overlay is not a .mount unit at boot, so RequiresMountsFor
                # only reaches /; the default local-fs.target ordering must be
                # enough to put this after the shares.
                systemd.services.share-consumer = {
                  wantedBy = [ "multi-user.target" ];
                  unitConfig.RequiresMountsFor = [ "/srv/share" ];
                  path = [ pkgs.util-linux ];
                  serviceConfig = {
                    Type = "oneshot";
                    RemainAfterExit = true;
                  };
                  script = ''
                    printf '%s\n' "$(cat /srv/share/f 2>&1)" "$(findmnt -n -o FSTYPE /srv/share)" \
                      > /run/share-consumer-result
                  '';
                };
              }
            )
          ];
        };
        machines.agent-sandbox = {
          template = "agent";
          autostart = false;
          sshPort = agentSshPort;
          modules = [
            testTcg
            {
              users.users.dev.openssh.authorizedKeys.keys = [ keys.snakeOilEd25519PublicKey ];
              # Root only reads the guest journal; mutation attempts use dev.
              users.users.root.openssh.authorizedKeys.keys = [ keys.snakeOilEd25519PublicKey ];
            }
          ];
        };
      };
    };

    virtualisation.writableStore = true;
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
    users.users.alice = {
      isNormalUser = true;
      uid = 1000;
      homeMode = "700";
    };
    systemd.tmpfiles.rules = [
      "d /srv/project 0700 owner users -"
      "d /srv/twin-state 0700 owner users -"
      "d /home/alice/src 0700 alice users -"
      "f /home/alice/src/f 0600 alice users - original"
      "d /srv/rw-src 0700 alice users -"
    ];

    # Room for a 1 GiB guest plus the host itself, and a second core so the
    # emulated guest does not starve the node running it.
    virtualisation.memorySize = 4096;
    # All four of the runner's cores: the single TCG vCPU thread, qemu's
    # I/O threads and the host's own userspace were sharing two.
    virtualisation.cores = 4;
  };

  testScript = ''
    import json
    import os
    import shlex
    import time

    started = time.monotonic()
    machine.wait_for_unit("multi-user.target")

    # The declared machine came up under systemd. `autostart = true` (the
    # default) wants it from microvms.target; a machine that fails to exec
    # its runner fails this unit, loudly.
    # 300s, not the driver's 900s default: the unit is started at boot, so
    # three minutes late is already "not coming", and an autostart regression
    # should fail in five minutes rather than fifteen.
    machine.wait_for_unit("microvm@sandbox.service", timeout=300)

    # A TCG guest boots in minutes, not seconds. sshd is one of the last
    # things multi-user brings up, so this wait covers the whole guest boot.
    machine.succeed("install -m 600 ${keys.snakeOilEd25519PrivateKey} /root/snakeoil")
    machine.wait_until_succeeds("${ssh} true", timeout=1200)

    def guest(command):
        return machine.succeed("${ssh} " + shlex.quote(command)).strip()

    marker = "${twinFixture.marker}"
    def assert_excluded(observed):
        assert observed == ("no", "not-found", False), f"host-only file, unit, closure marker: {observed}"

    def check_twin(included=False):
        machine.wait_until_succeeds(
            "${ssh} 'systemctl is-active --quiet home-manager-dev.service || systemctl is-failed --quiet home-manager-dev.service'",
            timeout=180,
        )
        guest("systemctl show -p ActiveState -p Result -p ExecMainStatus home-manager-dev.service")
        guest("systemctl is-active --quiet home-manager-dev.service")
        guest('test "$USER:$HOME" = dev:/home/dev && test "$(stat -c %U "$HOME")" = dev && touch ~/twin-write')
        guest('test "$(twin-tool)" = portable && test "$(cat ~/.config/twin/setting)" = portable')
        guest("""test "$(basename "$(getent passwd dev | cut -d: -f7)")" = bash && test "$(bash -ic twin)" = portable""")
        machine.wait_until_succeeds("${ssh} systemctl --user is-active default.target", timeout=60)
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
                if flag == "-fsdev" and opts.get("readonly") == "true":
                    read_only_9p.add(opts["id"])
            if flag == "-device" and "mount_tag" in opts:
                exports[opts["mount_tag"]] = paths[opts["fsdev"]]
                if opts["mount_tag"] == "ro-store":
                    assert opts["fsdev"] in read_only_9p, "host store exporter is writable"
            if flag == "-device" and "tag" in opts and "chardev" in opts:
                socket = paths[opts["chardev"]]
                assert os.path.dirname(socket) == vm_dir, socket
                machine.succeed("test -S " + shlex.quote(socket))
                exports[opts["tag"]] = sockets[os.path.basename(socket)]
        expected = {"ro-store": "/nix/store", "hostdir": vm_dir + "/share", **extra}
        # Canonical equality rejects parent exports as well as private children.
        actual = {tag: machine.succeed("realpath -e -- " + shlex.quote(path)).strip()
                  for tag, path in exports.items()}
        assert actual == expected, actual
        mounts = guest("${pkgs.util-linux}/bin/findmnt -rn -t 9p,virtiofs -o SOURCE,TARGET")
        mounted = {target: source.split("[")[0] for source, target in
                   (row.split() for row in mounts.splitlines())}
        assert set(mounted.values()) == set(expected), mounts
        targets = {"hostdir": "/mnt/host", "ro-store": "/nix/.ro-store"}
        if "secrets" in extra:
            targets.update({f"work{i}": f"/mnt/.work/{i}" for i in range(4)})
            targets["secrets"] = "/run/nixarchy-secrets"
        else:
            targets.update({tag: "/mnt/.share/" + tag for tag in extra})
        assert all(mounted.get(target) == tag for tag, target in targets.items()), mounts
        store = guest("${pkgs.util-linux}/bin/findmnt -rn -M /nix/.ro-store -o SOURCE,FSTYPE,OPTIONS").split()
        assert store[:2] == ["ro-store", "9p"] and "ro" in store[2].split(","), store
        guest('test ! -e /home/owner && test ! -e /run/nixarchy-secrets/PROJECT_TOKEN')
        guest('test -n "$XDG_RUNTIME_DIR" && test -z "$SSH_AUTH_SOCK" && test ! -S "$XDG_RUNTIME_DIR/nixarchy-ssh-agent.sock"')
        guest('socket=$(gpgconf --list-dirs agent-socket) && test -n "$socket" && test ! -S "$socket"')

    def check_host_home():
        machine.succeed("set -o pipefail; tar --sort=name -cf - -C /home/owner . | sha256sum | cmp - /srv/twin-state/home.sha256")
        machine.succeed("test -s /home/owner/.credentials/PROJECT_TOKEN && test -S /home/owner/.ssh/agent && test -S \"$(cat /srv/twin-state/gpg-socket)\"")

    print(f"sandbox reached SSH in {time.monotonic() - started:.1f}s")
    check_twin()
    check_isolation("/var/lib/microvms/sandbox", {"private-src": "/home/alice/src", "writable": "/srv/rw-src"})
    check_host_home()

    # #1076: the guest's /mnt/host is <state>/share, never the state directory
    # holding `current`. sudo, because the 9p root is microvm's, not dev's.
    machine.succeed("${ssh} sudo touch /mnt/host/probe-1076")
    machine.succeed("test -f /var/lib/microvms/sandbox/share/probe-1076")
    machine.fail("test -e /var/lib/microvms/sandbox/probe-1076")
    # #1549: ours, not upstream's 10-microvm 0775. A group-writable VM
    # directory lets kvm replace `current`, which ExecStopPost runs as root.
    vm = "/var/lib/microvms/sandbox"
    modes = machine.succeed(f"stat -c '%n %U:%G %a' {vm} {vm}/share {vm}/policy").strip().splitlines()
    want = [f"{vm} microvm:kvm 750", f"{vm}/share microvm:kvm 770", f"{vm}/policy microvm:kvm 750"]
    assert modes == want, f"#1076/#1549: the sandbox directories are {modes!r}, not {want!r}"

    # The store is shared, not imaged -- asserted from inside the guest.
    mounts = machine.succeed("${ssh} mount")
    assert "ro-store on /nix/.ro-store type 9p" in mounts, (
        "the guest's store is not the host's 9p share:\n" + mounts
    )

    # #2039: what a guest service saw when it started, not what is there now.
    def check_share_consumer():
        machine.wait_until_succeeds("${ssh} systemctl is-active share-consumer", timeout=120)
        seen = machine.succeed("${ssh} cat /run/share-consumer-result")
        assert seen == "original\noverlay\n", (
            f"share-consumer started before the overlay was on /srv/share: {seen!r}"
        )
        # systemd breaks an ordering cycle by dropping a job and only logs it.
        journal = machine.succeed("${ssh} sudo journalctl -b --no-pager -q")
        assert "ordering cycle" not in journal, "the guest logged a systemd ordering cycle"

    machine.succeed("test $(stat -c %a /home/alice) = 700")
    before = machine.succeed("sha256sum /home/alice/src/f")
    check_share_consumer()
    machine.wait_until_succeeds("${ssh} 'mountpoint -q /srv/share && mountpoint -q /srv/writable'", timeout=60)
    machine.succeed("${ssh} 'test \"$(cat /srv/share/f)\" = original'")
    machine.succeed("${ssh} 'echo changed > /srv/share/f && echo new > /srv/share/g'")
    machine.succeed("${ssh} 'test \"$(cat /srv/share/f)\" = changed && test \"$(cat /srv/share/g)\" = new'")
    machine.succeed("${ssh} 'test \"$(cat /mnt/.share/private-src/f)\" = original && ! echo raw >> /mnt/.share/private-src/f'")
    machine.succeed("${ssh} 'echo guest-write > /srv/writable/from-guest'")
    machine.succeed("test \"$(cat /srv/rw-src/from-guest)\" = guest-write")
    assert machine.succeed("sha256sum /home/alice/src/f") == before
    machine.succeed("test ! -e /home/alice/src/g")

    machine.succeed("systemctl restart microvm@sandbox.service")
    machine.wait_until_succeeds("${ssh} 'mountpoint -q /srv/share'", timeout=1200)
    machine.succeed("${ssh} 'test \"$(cat /srv/share/f)\" = original && test ! -e /srv/share/g'")
    check_share_consumer()
    assert machine.succeed("sha256sum /home/alice/src/f") == before

    # Run one TCG guest at a time on the 4096 MiB host.
    machine.succeed("systemctl stop microvm@sandbox.service")
    machine.succeed(
        "mv /home/alice/src /home/alice/src-before-swap "
        "&& mkdir -p /home/alice/.ssh && ln -s /home/alice/.ssh /home/alice/src"
    )
    machine.succeed("systemctl start --no-block microvm-virtiofsd@sandbox.service")
    machine.wait_until_succeeds(
        "journalctl -u microvm-virtiofsd@sandbox.service --no-pager "
        "| grep -F 'share source /home/alice/.ssh overlaps protected path /home/alice/.ssh'",
        timeout=30,
    )
    machine.fail("systemctl is-active --quiet microvm-virtiofsd@sandbox.service")
    machine.succeed("systemctl stop microvm-virtiofsd@sandbox.service")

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

    for name in ["included", "twin", "project-twin"]:
        shared = name == "project-twin"
        included = name == "included"
        profile = "included" if included else "portable"
        share_arg = " --share /srv/project:/workspace:ro" if shared else ""
        machine.succeed(f"{cli} create {name} --template {profile}{share_arg}")
        assert not machine.succeed(f"{cli} secret list {name}").strip()
        started = time.monotonic()
        machine.succeed(f"systemd-run --unit={name} -p User=owner {env} nixarchy vm run {name}")
        machine.wait_until_succeeds("${ssh} true", timeout=1200)
        print(f"{name} reached SSH in {time.monotonic() - started:.1f}s")
        vm_dir = f"{state}/{name}"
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
            guest('test "$(cat /workspace/readme)" = visible')
        else:
            guest("test ! -e /workspace")
        check_isolation(vm_dir, {**slots, "secrets": f"{state}/.snapshots/{name}/export"})
        guest('test -z "$(ls -A /run/nixarchy-secrets)"')
        check_host_home()
        machine.succeed(f"timeout 205 {cli} stop {name}")
        machine.wait_until_succeeds(f"test $(systemctl show -p ActiveState --value {name}.service) = inactive", timeout=180)

    policy = "/var/lib/microvms/agent-sandbox/policy/allow-hosts"
    share = "/var/lib/microvms/agent-sandbox/share"
    machine.succeed(f"echo allowed.example > {policy}")
    machine.succeed(f"chown root:root {policy} && chmod 0644 {policy}")
    machine.succeed(f"echo legacy.example > {share}/allow-hosts")
    machine.succeed("systemctl start microvm@agent-sandbox.service")
    machine.wait_until_succeeds("${agentRootSsh} true", timeout=1200)
    filt = machine.succeed("${agentRootSsh} cat /run/nixarchy-agent/allow.filter")
    assert "allowed\\.example" in filt and "legacy" not in filt, filt

    # Make Unix permissions permissive for this subcase. Both read-only
    # barriers must be real; without either, dev would be able to write.
    machine.succeed(f"chmod 0777 {policy.rsplit('/', 1)[0]} && chmod 0666 {policy}")
    machine.succeed("${agentDevSsh} true")
    modes = machine.succeed("${agentDevSsh} stat -c %a /mnt/agent-policy /mnt/agent-policy/allow-hosts").split()
    assert modes == ["777", "666"], modes
    before = machine.succeed(f"sha256sum {policy}").split()[0]
    # Negate inside the guest, not with machine.fail: ssh that cannot connect
    # exits 255, and machine.fail would read that as the write being refused.
    machine.succeed("${agentDevSsh} '! echo evil.example >> /mnt/agent-policy/allow-hosts'")
    machine.succeed("${agentDevSsh} '! mv /mnt/agent-policy/allow-hosts /mnt/agent-policy/renamed'")
    machine.succeed(f"ln -s /mnt/agent-policy/allow-hosts {share}/policy-link")
    machine.succeed("${agentDevSsh} '! echo evil.example >> /mnt/host/policy-link'")
    assert machine.succeed(f"sha256sum {policy}").split()[0] == before
    machine.succeed(f"chmod 0750 {policy.rsplit('/', 1)[0]} && chmod 0644 {policy}")

    machine.succeed(f"echo changed.example > {policy}")
    machine.succeed("systemctl restart microvm@agent-sandbox.service")
    machine.wait_until_succeeds("${agentRootSsh} true", timeout=1200)
    filt = machine.succeed("${agentRootSsh} cat /run/nixarchy-agent/allow.filter")
    assert "changed\\.example" in filt and "allowed" not in filt, filt

    machine.succeed(f"chmod 000 {policy}")
    machine.succeed("systemctl restart microvm@agent-sandbox.service")
    machine.wait_until_succeeds("${agentRootSsh} true", timeout=1200)
    journal = machine.succeed("${agentRootSsh} journalctl -u nixarchy-agent-allowlist -b --no-pager")
    assert "allow-hosts: cannot read /mnt/agent-policy/allow-hosts" in journal, journal
    machine.succeed("${agentRootSsh} '! systemctl is-active --quiet tinyproxy'")
    machine.succeed(f"chmod 0644 {policy}")
  '';
}
