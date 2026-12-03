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
{ inputs, pkgs }:
let
  # nixpkgs' own test-only snakeoil keypair (RFC 9500) -- reused rather than
  # minting one here, because a keypair generated at build time would need
  # `builtins.readFile` on a derivation output (IFD) to reach the guest's
  # authorized_keys at evaluation.
  keys = import "${pkgs.path}/nixos/tests/ssh-keys.nix" pkgs;

  sshPort = 2222;
  agentSshPort = 2223;
  # -n matters: without it ssh reads the test driver's own stdin, and the
  # second ssh call in the script deadlocks the backdoor shell (observed --
  # the first call exited before it could eat anything, the second hung for
  # twelve minutes on `mount`).
  ssh = "ssh -n -i /root/snakeoil -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -p ${toString sshPort} dev@localhost";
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
            {
              # The -tcg runner, exactly as flake.nix builds `microvm-*-tcg`:
              # this is the one artifact a host without /dev/kvm can boot,
              # and CI is such a host (no nested virtualisation).
              microvm.cpu = "max";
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
            {
              microvm.cpu = "max";
              users.users.dev.openssh.authorizedKeys.keys = [ keys.snakeOilEd25519PublicKey ];
              # Root only reads the guest journal; mutation attempts use dev.
              users.users.root.openssh.authorizedKeys.keys = [ keys.snakeOilEd25519PublicKey ];
            }
          ];
        };
      };
    };

    users.users.alice = {
      isNormalUser = true;
      uid = 1000;
      homeMode = "700";
    };
    systemd.tmpfiles.rules = [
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
