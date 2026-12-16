{ inputs, pkgs }:
# The published VM image (#2158): installed with image=yes, inspected offline,
# compressed to the output, then booted twice as a person would boot it.
# Why: docs/internals/tests/vm-boot.md#checksvm-image
#
# Two derivations. `base` installs from the network image (install-iso-net's
# harness), inspects the disk read-only before it has ever booted, and writes
# nixarchy-vm.qcow2.zst. The check itself boots that file: clone A is driven
# through the tty1 wizard to a Hyprland session and back after a reboot, and
# clone B proves the two copies did not share a machine-id. Splitting them is
# what lets the boot half iterate without reinstalling.
let
  inherit (pkgs) lib;

  iso = inputs.self.nixosConfigurations.iso-net.config.system.build.isoImage;
  isoName = "${inputs.self.nixosConfigurations.iso-net.config.image.baseName}.iso";

  qemuCommon = import "${inputs.nixpkgs}/nixos/lib/qemu-common.nix" {
    inherit (pkgs) lib stdenv;
  };

  # install-iso-net's stub certificate, for the same probes.
  ca = ./fixtures/iso-net-stub-cert;

  # What the installer will write, evaluated here so the stub cache can serve
  # its parts: the image host from installer/template/host-image, no account.
  image = inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    specialArgs = { inherit inputs; };
    modules = [
      inputs.self.nixosModules.nixarchy
      inputs.home-manager.nixosModules.home-manager
      inputs.disko.nixosModules.disko
      {
        imports = [
          (import ../installer/host.nix {
            hostname = "nixarchy";
            username = null;
          })
          (import ../installer/disk-config.nix {
            device = "/dev/vda";
            encrypt = false;
          })
          ../installer/template/host-image/configuration.nix
        ];
      }
    ];
  };
  inherit (image.config.programs.nixarchy) displayManagerBackend;

  user = "nixtester";
  password = "image-test-9";

  answersImage =
    pkgs.runCommand "nixarchy-vm-image-answers.img"
      {
        nativeBuildInputs = [
          pkgs.dosfstools
          pkgs.mtools
        ];
      }
      ''
        cat > answers <<'EOF'
        device=/dev/vda
        encrypt=no
        image=yes
        hostname=nixarchy
        timezone=UTC
        keymap=us
        EOF

        cat > drive <<'EOF'
        #!/bin/sh
        # install-iso-net's step/serial-marker shape.
        step() {
          tag=$1
          shift
          echo "$tag-START" > /dev/ttyS0
          "$@" > /tmp/out 2>&1
          rc=$?
          cat /tmp/out > /dev/ttyS0
          echo "$tag-$rc-X" > /dev/ttyS0
          [ $rc -eq 0 ] && return 0
          [ -f /var/log/nixarchy-install.log ] &&
            tail -80 /var/log/nixarchy-install.log > /dev/ttyS0
          exit 1
        }

        step STOPPED systemctl stop nixarchy-installer.service
        export SSL_CERT_FILE=/a/ca.pem NIX_SSL_CERT_FILE=/a/ca.pem
        step LEASED sh -c 'ip -4 addr show | grep "192\.168\.1\."'
        NIX_CONFIG="require-sigs = false
        substituters = http://192.168.1.1:5000"
        export NIX_CONFIG
        (tail -f /var/log/nixarchy-install.log > /dev/ttyS0 2>/dev/null &)

        step INSTALLED nixarchy-install --answers /a/answers
        step FALLBACK test -f /mnt/boot/EFI/BOOT/BOOTX64.EFI

        # ---- the base disk, offline and read-only, before it ever boots ----
        # Unmounted, the block devices set read-only, and btrfs told not to
        # replay its log: nothing below can write to what ships.
        step UNMOUNTED umount -R /mnt
        step READONLY sh -c 'for d in /dev/vda /dev/vda?*; do blockdev --setro "$d" || exit 1; done'
        root=$(lsblk -lnpo PATH,FSTYPE /dev/vda | awk '$2 == "btrfs" { print $1 }')
        esp=$(lsblk -lnpo PATH,FSTYPE /dev/vda | awk '$2 == "vfat" { print $1 }')
        mkdir -p /r
        step MOUNTED sh -c "mount -o ro,rescue=nologreplay,subvol=@ $root /r &&
          mount -o ro,rescue=nologreplay,subvol=@home $root /r/home &&
          mount -o ro $esp /r/boot"

        step BASE-HOME sh -c '! ls -A /r/home | grep -vx .snapshots'
        # A person's account has a home under /home; nixbld* (uid 30001+) do not.
        step BASE-PASSWD awk -F: '$6 ~ /^\/home\// { bad = 1 } END { exit bad }' /r/etc/passwd
        # An empty field is a passwordless login, worse than a hash.
        step BASE-SHADOW awk -F: '$2 == "" || substr($2, 1, 1) == "$" { bad = 1 } END { exit bad }' /r/etc/shadow
        step BASE-HASHFILE sh -c '! test -e /r/var/lib/nixarchy/password.hash'
        step BASE-MACHINEID sh -c 'test -e /r/etc/machine-id && ! test -s /r/etc/machine-id'
        # A machine-id is 32 hex digits; nix store hashes are base32 and never are.
        step BASE-ESP sh -c '! { find /r/boot | grep -Ei "[0-9a-f]{32}"; grep -rEilw "[0-9a-f]{32}" /r/boot/loader; }'
        step BASE-SSHKEYS sh -c '! ls /r/etc/ssh/ssh_host_* 2>/dev/null | grep .'
        step UNMOUNTED2 umount -R /r
        EOF

        truncate -s 1M $out
        mkfs.vfat -n NIXANSWERS $out
        mcopy -i $out answers ::answers
        mcopy -i $out drive ::drive
        mcopy -i $out ${ca}/cert.pem ::ca.pem
      '';

  installerCommand = lib.concatStringsSep " " [
    (qemuCommon.qemuBinary pkgs.qemu_test)
    "-m 8192 -smp 4"
    "-drive if=pflash,format=raw,unit=0,readonly=on,file=${pkgs.OVMF.firmware}"
    "-device virtio-scsi-pci,id=scsi0"
    "-drive id=cd0,if=none,media=cdrom,readonly=on,format=raw,file=${iso}/iso/${isoName}"
    "-device scsi-cd,bus=scsi0.0,drive=cd0,bootindex=0"
  ];

  base = pkgs.testers.runNixOSTest {
    name = "nixarchy-vm-image-base";
    globalTimeout = 2 * 60 * 60;

    # install-iso-net's stub internet; see that file for every choice here.
    nodes.cache =
      { pkgs, ... }:
      {
        virtualisation.vlans = [ 1 ];
        virtualisation.additionalPaths = [
          image.config.system.build.toplevel
          image.config.system.build.diskoScript
          image.config.system.build.toplevel.inputDerivation
          image.config.system.build.initialRamdisk.inputDerivation
          image.config.system.build.etc.inputDerivation
          image.config.system.modulesTree
        ]
        ++ (with pkgs; [
          kmod
          kmod.dev
          libcap
          nukeReferences
          libxslt.bin
          lndir
          stdenv
          stdenvNoCC
          stdenv.cc
          gnumake
          gnutar
          diffutils
          patchelf
          file
          findutils
          gawk
          gnused
          gnugrep
          gzip
          xz
          bash
          bashInteractive
          coreutils
          perl
          python3
          jq
        ]);
        networking.firewall.enable = false;
        services = {
          dnsmasq = {
            enable = true;
            settings = {
              interface = "eth1";
              bind-interfaces = true;
              dhcp-range = "192.168.1.100,192.168.1.200,12h";
              address = [
                "/cache.nixos.org/192.168.1.1"
                "/nixarchy.cachix.org/192.168.1.1"
                "/hyprland.cachix.org/192.168.1.1"
              ];
            };
          };
          nginx = {
            enable = true;
            virtualHosts."cache.nixos.org" = {
              serverAliases = [
                "nixarchy.cachix.org"
                "hyprland.cachix.org"
              ];
              onlySSL = true;
              sslCertificate = "${ca}/cert.pem";
              sslCertificateKey = "${ca}/key.pem";
              locations."/nix-cache-info".return = "200 'StoreDir: /nix/store\\n'";
            };
          };
          harmonia.cache = {
            enable = true;
            settings.bind = "0.0.0.0:5000";
          };
        };
      };

    testScript = builtins.readFile ./vm-cleanup.py + ''
      import shutil
      import subprocess

      cache.start()
      cache.wait_for_unit("multi-user.target")
      cache.wait_for_unit("dnsmasq.service")
      cache.wait_for_unit("nginx.service")
      cache.wait_for_unit("harmonia.socket")
      cache.succeed("ip -4 addr show eth1 | grep 192.168.1.1/")

      efi_vars = os.path.abspath("efi-vars.fd")
      shutil.copyfile("${pkgs.OVMF.variables}", efi_vars)
      os.chmod(efi_vars, 0o644)
      net = (" -netdev vde,id=n1,sock=" + os.path.abspath("vde1.ctl")
             + " -device virtio-net-pci,netdev=n1")
      vms = []
      try:
          disk = os.path.abspath("base.qcow2")
          subprocess.check_call(
              ["${pkgs.qemu_test}/bin/qemu-img", "create", "-f", "qcow2", disk, "32G"])
          installer = create_machine(
              "exec ${installerCommand}"
              + f" -drive if=pflash,format=raw,unit=1,readonly=off,file={efi_vars}" + net
              + f" -drive file={disk},if=none,id=target,format=qcow2,werror=report"
              " -device virtio-blk-pci,drive=target,serial=nixarchy-vm-image-target"
              " -drive file=${answersImage},if=none,id=answers,format=raw,readonly=on"
              " -device virtio-blk-pci,drive=answers",
              name="installer")
          vms.append(installer)
          installer.start()
          installer.wait_for_console_text(r"login: nixos \(automatic login\)", timeout=datetime.timedelta(minutes=15))
          installer.send_key("alt-f2")
          time.sleep(8)
          installer.send_chars("\n")
          time.sleep(2)
          installer.send_chars("sudo mkdir -p /a\n")
          time.sleep(2)
          installer.send_chars("sudo mount -L NIXANSWERS /a\n")
          time.sleep(4)
          installer.send_chars("sudo sh /a/drive\n")

          def step(tag, minutes, note):
              installer.wait_for_console_text(rf"{tag}-\d+-X", timeout=datetime.timedelta(minutes=minutes))
              assert f"{tag}-0-X" in installer.get_console_log(), f"{tag}: {note}"

          step("STOPPED", 5, "the installer service would not stop")
          step("LEASED", 5, "no DHCP lease from the stub internet")
          step("INSTALLED", 90, "the image=yes install failed")
          step("FALLBACK", 2, "no removable-media bootloader: fresh OVMF variables could not boot it")
          step("UNMOUNTED", 2, "the installed disk would not unmount")
          step("READONLY", 1, "the base disk could not be set read-only")
          step("MOUNTED", 2, "the base disk would not mount read-only")
          step("BASE-HOME", 60, "the base disk carries a home directory")
          step("BASE-PASSWD", 60, "the base disk's /etc/passwd has an account")
          step("BASE-SHADOW", 60, "the base disk's /etc/shadow has a password hash or an empty password, or cannot be read")
          step("BASE-HASHFILE", 60, "the base disk carries /var/lib/nixarchy/password.hash")
          step("BASE-MACHINEID", 60, "the base disk's /etc/machine-id is not empty: every copy would share it")
          step("BASE-ESP", 60, "the ESP names a machine-id")
          step("BASE-SSHKEYS", 60, "the base disk carries SSH host keys")
          step("UNMOUNTED2", 60, "the inspection mounts would not unmount")
          print("the base disk carries no account, no secret and no identity")

          installer.send_chars("sudo poweroff\n")
          installer.wait_for_console_text(
              r"[Pp]ower(ing)? off|System is powering down|reboot: Power down", timeout=datetime.timedelta(minutes=5))
          time.sleep(5)
          try:
              installer.send_monitor_command("quit")
          except Exception:
              pass
          time.sleep(3)
      finally:
          reap_owned_vms(vms)

      # What ships: the disk exactly as the installer left it, never booted.
      image = os.path.join(str(driver.out_dir), "nixarchy-vm.qcow2.zst")
      subprocess.check_call(["${pkgs.zstd}/bin/zstd", "-19", "-T0", "-q", disk, "-o", image])
      print(f"nixarchy-vm.qcow2.zst: {os.path.getsize(image)} bytes "
            f"({os.path.getsize(image) / 2**30:.2f} GiB)")
    '';
  };

  # A root shell for the driver that is not in the image: systemd reads units
  # from SMBIOS credentials (systemd-debug-generator), so the clones are booted
  # from the shipped bytes and still answer machine.succeed. The protocol is
  # nixpkgs' test-instrumentation backdoor.
  shell = pkgs.writeText "nixarchy-test-shell.service" ''
    [Unit]
    ConditionPathExists=!/etc/initrd-release
    Requires=dev-hvc0.device dev-ttyS0.device
    After=dev-hvc0.device dev-ttyS0.device
    [Service]
    KillSignal=SIGHUP
    ExecStart=/run/current-system/sw/bin/bash -c 'export USER=root HOME=/root PAGER= PATH=/run/wrappers/bin:/run/current-system/sw/bin; cd /tmp; exec < /dev/hvc0 > /dev/hvc0; while ! exec 2> /dev/ttyS0; do sleep 0.1; done; stty -F /dev/hvc0 raw -echo; echo "Spawning backdoor root shell..."; PS1= exec /run/current-system/sw/bin/bash --norc /dev/hvc0'
  '';
  # nixpkgs' instrumentation disables these gettys (test-instrumentation.nix);
  # the image has none, so one would hang up the shell's console.
  noGetty = pkgs.writeText "nixarchy-test-no-getty.conf" "[Unit]\nConditionPathExists=/nonexistent-nixarchy-test\n";
  wants = pkgs.writeText "nixarchy-test-shell.conf" ''
    [Unit]
    Wants=nixarchy-test-shell.service
  '';

  cloneCommand = lib.concatStringsSep " " [
    (qemuCommon.qemuBinary pkgs.qemu_test)
    "-cpu max -m 8192 -smp 4 -nic none"
    "-drive if=pflash,format=raw,unit=0,readonly=on,file=${pkgs.OVMF.firmware}"
  ];
in
pkgs.testers.runNixOSTest {
  name = "nixarchy-vm-image";
  globalTimeout = 2 * 60 * 60;
  nodes = { };
  enableOCR = true;

  testScript = builtins.readFile ./vm-cleanup.py + ''
    import base64
    import shutil
    import subprocess

    def credential(name, path):
        with open(path, "rb") as f:
            data = base64.b64encode(f.read()).decode()
        return f" -smbios type=11,value=io.systemd.credential.binary:{name}={data}"

    shell = (credential("systemd.extra-unit.nixarchy-test-shell.service", "${shell}")
             + credential("systemd.unit-dropin.multi-user.target~nixarchy-test-shell", "${wants}")
             + credential("systemd.unit-dropin.serial-getty@hvc0.service~nixarchy-test", "${noGetty}")
             + credential("systemd.unit-dropin.serial-getty@ttyS0.service~nixarchy-test", "${noGetty}"))

    # The file the release uploads, decompressed as the launchers do.
    base = os.path.abspath("nixarchy-vm.qcow2")
    subprocess.check_call(["${pkgs.zstd}/bin/zstd", "-d", "-q",
                           "${base}/nixarchy-vm.qcow2.zst", "-o", base])

    vms = []

    def clone(name):
        """A copy of the image: a throwaway overlay, fresh OVMF variables, no NIC."""
        overlay = os.path.abspath(f"{name}.qcow2")
        subprocess.check_call(["${pkgs.qemu_test}/bin/qemu-img", "create", "-q", "-f", "qcow2",
                               "-b", base, "-F", "qcow2", overlay])
        efi_vars = os.path.abspath(f"{name}-vars.fd")
        shutil.copyfile("${pkgs.OVMF.variables}", efi_vars)
        os.chmod(efi_vars, 0o644)
        machine = create_machine(
            "exec ${cloneCommand}"
            + f" -drive if=pflash,format=raw,unit=1,readonly=off,file={efi_vars}"
            + f" -drive file={overlay},if=virtio,werror=report" + shell,
            name=name)
        vms.append(machine)
        return machine

    def wizard_waiting(machine, widget):
        # Running and reading: gum puts tty1 in raw mode when it takes input.
        machine.wait_until_succeeds(
            f"pgrep -t tty1 -f 'gum[ ]{widget}' && grep -q -- -icanon <<<\"$(stty -F /dev/tty1 -a)\"")

    def machine_id(machine):
        mid = machine.succeed("cat /etc/machine-id").strip()
        assert re.fullmatch(r"[0-9a-f]{32}", mid), f"machine-id not populated: {mid!r}"
        return mid

    def login(machine):
        machine.wait_for_unit("display-manager.service")
        machine.wait_until_succeeds("out=$(loginctl list-sessions); grep -q greeter <<<\"$out\"")
        # Chosen in Python: a spliced Nix string loses its indentation (#2158).
        if "${displayManagerBackend}" == "greetd":
            for _ in range(12):
                for _ in range(12):
                    machine.send_key("backspace")
                machine.send_chars("${password}\n")
                for _ in range(10):
                    if machine.execute("loginctl list-sessions --no-legend | awk '$3 == \"${user}\" { f = 1 } END { exit !f }'")[0] == 0:
                        break
                    machine.sleep(1)
                else:
                    continue
                break
            else:
                raise AssertionError("greetd never accepted ${user}'s password")
        else:
            machine.sleep(10)
            machine.send_chars("${password}\n")
            machine.wait_until_succeeds(
                "out=$(journalctl -b -u display-manager --no-pager); "
                "grep -q 'Authentication for user .*${user}.* successful' <<<\"$out\"")
        machine.wait_until_succeeds("pgrep -u ${user} -f Hyprland")

    try:
        # ---- clone A: the wizard, paused at its first question ---------
        a = clone("clone-a")
        a.start()
        wizard_waiting(a, "choose")
        a.execute("systemctl is-system-running --wait")
        state = a.succeed(
            "systemctl is-active greetd.service display-manager.service getty@tty1.service || true")
        print(f"greetd, display-manager, getty@tty1: {state.split()}")
        assert state.split() == ["inactive"] * 3, (
            f"with no account yet: greetd, display-manager, getty@tty1 = {state.split()}")
        units = a.succeed("ps -t tty1 -o unit= | sort -u").split()
        assert units == ["nixarchy-firstboot.service"], f"tty1 belongs to {units}"
        a.succeed("[ \"$(cat /sys/class/tty/tty0/active)\" = tty1 ]")
        sessions = a.succeed("loginctl list-sessions --no-legend").strip()
        assert sessions == "", f"a session exists before any account: {sessions!r}"
        id_a = machine_id(a)
        print("paused at the keyboard question: no login screen, no getty, no session")

        # ---- the wizard, answered on tty1 -------------------------------
        def answer(text):
            a.send_chars(text, delay=datetime.timedelta(milliseconds=50))

        answer("\n")  # the first keymap: English (US)
        wizard_waiting(a, "input")
        answer("${user}\n")
        wizard_waiting(a, "input.*Password")
        answer("${password}\n")
        wizard_waiting(a, "input.*Confirm")
        answer("${password}\n")
        wizard_waiting(a, "input.*Hostname")
        answer("imagetest\n")
        wizard_waiting(a, "filter")
        answer("\n")  # UTC
        wizard_waiting(a, "confirm")
        answer("\n")

        # The offline switch: this boot has no NIC, so every build input it
        # needs is one the image carried.
        rc, _ = a.execute("for i in $(seq 1800); do test -e /var/lib/nixarchy/provisioned && exit 0; "
                          "systemctl is-active -q nixarchy-firstboot || exit 1; sleep 1; done; exit 1",
                          timeout=datetime.timedelta(minutes=32))
        print(a.execute("tail -60 /var/log/nixarchy-firstboot.log")[1])
        assert rc == 0, "first boot did not provision the account offline"
        a.succeed("getent passwd ${user}")
        login(a)
        print("clone A: the wizard made ${user}, and ${user} reached Hyprland")

        # ---- clone A again, after a reboot ------------------------------
        a.shutdown()
        a.start()
        a.wait_for_unit("multi-user.target")
        a.succeed("test \"$(systemctl show -p ConditionResult --value nixarchy-firstboot)\" = no")
        login(a)
        listening = a.succeed("ss -Htln 'sport = :22'").strip()
        assert listening == "", f"something listens on 22: {listening}"
        assert machine_id(a) == id_a, "clone A's machine-id changed across a reboot"
        print("clone A after a reboot: no wizard, ${user} logs in again, nothing on 22")
        a.shutdown()

        # ---- clone B: another copy, another identity --------------------
        b = clone("clone-b")
        b.start()
        wizard_waiting(b, "choose")
        id_b = machine_id(b)
        assert id_a != id_b, f"clones A and B share a machine-id: {id_a}"
        print(f"clone A {id_a}, clone B {id_b}: each copy made its own machine-id")
        b.shutdown()
    finally:
        reap_owned_vms(vms)

    # The release uploads this file; it is the base this check booted.
    os.symlink("${base}/nixarchy-vm.qcow2.zst", os.path.join(str(driver.out_dir), "nixarchy-vm.qcow2.zst"))
  '';
}
