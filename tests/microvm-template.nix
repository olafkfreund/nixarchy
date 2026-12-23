# Builds a runner and reads it. Boots nothing.
#
# What a runner *is* -- which hypervisor, whether the store is shared or
# imaged, whether the network needs root -- is written into the package and
# the qemu command line, and those decide whether `nixarchy vm run` works as
# the desktop user with no rebuild and nothing that needs `/dev/kvm`. #221's
# whole argument rests on properties that never boot a kernel to see: this
# check reads them off the built derivation instead.
#
# Two things are read here. `templates` is every entry of
# data/microvm-templates.nix, built both ways (KVM and -tcg) by
# `lib.mkMicrovm` -- the runner itself. `nixarchyVm` is the CLI built over it
# (pkgs/microvm.nix) -- the two behaviours #221 calls load-bearing,
# `nix build --out-link` and the per-name flock, neither of which the runner
# package alone can prove.
{
  pkgs,
  fixturePkgs,
  lib,
  reference,
  templates,
  nixarchyVm,
  serialDisabledHasUnit,
  nonX86HasUnit,
  controlSockets,
}:
let
  # One template is enough to prove the runner's shape -- data/microvm-templates.nix
  # carries only `shell` until #225. Every template gets asserted, so a new
  # one is covered for free.
  names = builtins.attrNames templates;

  # #225: "checks.microvm-template should cover at least one template with a
  # volume, since autoCreate and the relative path are exactly what a rename
  # would break silently." The image basename each volume-carrying template
  # writes into `microvm.volumes` -- lib/runners/qemu.nix (the pinned commit,
  # read above) puts this string into `-drive ...,file=${image},...`
  # VERBATIM, with no path resolution of its own, so a template that grew an
  # absolute path here would only fail at boot, on real hardware, never here.
  volumeImages = {
    podman = "var-lib-containers.img";
    persistent = "home.img";
    k3s = "var-lib-rancher.img";
  };

  # The CLI as a machine built from a DIRTY checkout evaluates it: no
  # `self.rev`, only `self.dirtyRev` -- the underlying commit with "-dirty"
  # appended, which is not a ref GitHub can resolve. `nixarchyVm` above is
  # built from whatever state CI's own checkout happens to be in, so the
  # dirty case has to be pinned here or it is only ever tested by accident --
  # and it shipped broken exactly that way: `run` handed
  # `github:olafkfreund/nixarchy/<rev>-dirty` to `nix build`, which 404s with
  # nothing to say why.
  dirtyRev = "0000000000000000000000000000000000000000";
  dirtyVm = pkgs.callPackage ../pkgs/microvm.nix {
    cloneSeed = "unused-in-this-check";
    self = {
      dirtyRev = "${dirtyRev}-dirty";
    };
  };

  # The host can resolve its prebuilt runner against a different nixpkgs pin.
  stubRunner = fixturePkgs.runCommandLocal "microvm-stub-runner" { } ''
    mkdir -p "$out/bin"
    cat > "$out/bin/microvm-run" <<'RUNNER'
    #!${pkgs.bash}/bin/bash
    echo "stub guest running" > run.marker
    exec sleep "''${STUB_RUN_SECONDS:-30}"
    RUNNER
    printf '%s\n' '#!${pkgs.bash}/bin/bash' true > "$out/bin/microvm-shutdown"
    chmod +x "$out/bin/"*
  '';
  prebuiltVm =
    variantForTest:
    pkgs.callPackage ../pkgs/microvm.nix {
      cloneSeed = "unused-in-this-check";
      inherit variantForTest;
      profileRegistry = pkgs.writeText "microvm-profiles.json" (
        builtins.toJSON {
          twin = {
            kvm = stubRunner;
            tcg = stubRunnerUnfree;
          };
          fast.kvm = stubRunner;
          broken.kvm = pkgs.writeTextDir "bin/microvm-run" "unexecutable";
        }
      );
      self.rev = dirtyRev;
      prebuilt.shell = stubRunner;
    };
  # A separate store path, so the test sees which runner an unfree run took.
  stubRunnerUnfree = fixturePkgs.runCommandLocal "microvm-stub-runner-unfree" { } ''
    cp -r ${stubRunner} "$out"
    chmod u+w "$out/bin" "$out/bin/microvm-run"
    substituteInPlace "$out/bin/microvm-run" --replace-fail "stub guest running" "second stub running"
  '';
  prebuiltVmUnfree = pkgs.callPackage ../pkgs/microvm.nix {
    cloneSeed = "unused-in-this-check";
    variantForTest = "kvm";
    self.rev = dirtyRev;
    prebuilt.shell = stubRunner;
    prebuiltUnfree.shell = stubRunnerUnfree;
  };
  # A dirty tree has no `rev`: the prebuilt runner is never used (#2088 review).
  prebuiltVmNoRev = pkgs.callPackage ../pkgs/microvm.nix {
    cloneSeed = "unused-in-this-check";
    variantForTest = "kvm";
    self.dirtyRev = "${dirtyRev}-dirty";
    prebuilt.shell = stubRunner;
  };
  # No prebuilt runner, so every start takes the flake or the saved runner (#2404).
  otherRev = lib.concatStrings (lib.genList (_: "b") 40);
  reuseVm =
    args:
    pkgs.callPackage ../pkgs/microvm.nix (
      {
        cloneSeed = "unused-in-this-check";
        variantForTest = "kvm";
        self.rev = dirtyRev;
      }
      // args
    );
  otherSystemStdenv = pkgs.stdenv // {
    hostPlatform = pkgs.stdenv.hostPlatform // {
      system = "other-linux";
    };
  };

  permanentHost =
    user: machines:
    (reference.extendModules {
      modules = [
        {
          users.users.alice.isNormalUser = true;
          programs.nixarchy.services.microvm = {
            enable = true;
            inherit user machines;
          };
        }
      ];
    }).config;
  machine = source: tag: {
    template = "shell";
    shares = [
      {
        inherit source tag;
        mountPoint = "/srv/share";
      }
    ];
  };
  allowedHost = permanentHost "alice" { allowed = machine "/home/alice/src" "project"; };
  allowedGuest = allowedHost.microvm.vms.allowed.config.config;
  allowedShare = lib.findFirst (share: share.tag == "project") null allowedGuest.microvm.shares;
  refusedHost = permanentHost null {
    ssh = machine "/home/alice/.ssh" "project";
    parent = machine "/home" "project";
    state = machine "/var/lib/microvms/x" "project";
    home = machine "/home/alice" "project";
    reserved = machine "/srv/data" "work0";
  };
  failedAssertions =
    cfg: map (item: item.message) (builtins.filter (item: !item.assertion) cfg.assertions);
  refusedAssertions = failedAssertions refusedHost;
in
assert lib.assertMsg (failedAssertions allowedHost == [ ])
  "permanent share inside the owner's home failed: ${lib.concatStringsSep "; " (failedAssertions allowedHost)}";
assert lib.assertMsg (
  allowedShare != null
  && allowedShare.readOnly
  && allowedShare.proto == "virtiofs"
  && allowedShare.mountPoint == "/mnt/.share/project"
) "permanent share needs a read-only virtiofs lower at /mnt/.share/project";
assert lib.assertMsg (lib.all (
  share: builtins.match "work[0-3]|secrets" share.tag == null
) allowedGuest.microvm.shares) "permanent guest unexpectedly has a disposable export";
assert lib.assertMsg (
  !(allowedGuest.systemd.units ? "dev-ttyS0.device")
) "permanent shell guest unexpectedly configures dev-ttyS0.device";
assert lib.assertMsg (
  !serialDisabledHasUnit
) "serial-disabled x86 disposable shell unexpectedly configures dev-ttyS0.device";
assert lib.assertMsg (
  !nonX86HasUnit
) "serial-enabled aarch64 disposable shell unexpectedly configures dev-ttyS0.device";
assert lib.assertMsg
  (lib.all (reason: lib.any (lib.hasInfix reason) refusedAssertions) [
    "share source /home/alice/.ssh overlaps protected path /home/alice/.ssh"
    "share source /home overlaps protected path /home/alice/.ssh"
    "share source /var/lib/microvms/x overlaps protected path /var/lib/microvms"
    "share source is a home directory: /home/alice"
    "reserved: invalid or reserved share tag work0"
  ])
  "permanent share assertions did not report all refusals: ${lib.concatStringsSep "; " refusedAssertions}";
# stop --force sends QMP `quit` to nixos.sock (#2121), so every disposable
# variant must be QEMU with that control socket.
assert lib.assertMsg
  (lib.all (c: c.hypervisor == "qemu" && c.socket == "nixos.sock") (lib.attrValues controlSockets))
  "stop --force needs QEMU with nixos.sock; these differ: ${
    lib.concatStringsSep ", " (
      lib.attrNames (
        lib.filterAttrs (_: c: c.hypervisor != "qemu" || c.socket != "nixos.sock") controlSockets
      )
    )
  }";
pkgs.runCommand "nixarchy-microvm-template"
  {
    nativeBuildInputs = with pkgs; [
      gnugrep
      coreutils
      git # disposable linked-worktree fixtures
      util-linux # flock, for the CLI half below
      bash
      jq # reads the guest's users-groups.json, for the uid cross-check below
      python3Minimal # console fixture and skill documentation coverage
      procps # pkill, to end a detached stub runner and its children
      socat # a fake QMP control socket for stop --force (#2121)
    ];
    sandboxSkill = ../pkgs/omarchy/skills/microvm-sandbox/SKILL.md;
  }
  ''
    fail=0
    serialDir=dev-ttyS0.device.d
    serialDropIn=$serialDir/overrides.conf
    printf '%s\n' '[Unit]' 'JobRunningTimeoutSec=180s' > expected-serial-drop-in

    ${lib.concatMapStrings (name: ''
      echo "== template: ${name} =="
      kvm=${templates.${name}.kvm}
      tcg=${templates.${name}.tcg}
      run=$kvm/bin/microvm-run

      # bin/microvm-run and bin/microvm-shutdown exist. Breaking this looks
      # like pointing the package at the toplevel instead of declaredRunner.
      for bin in microvm-run microvm-shutdown; do
        for variant in "$kvm" "$tcg"; do
          if [ ! -x "$variant/bin/$bin" ]; then
            echo "${name}: $variant/bin/$bin is missing or not executable" >&2
            fail=1
          fi
        done
      done

      # share/microvm/hypervisor is qemu. Breaking this looks like setting
      # hypervisor = "cloud-hypervisor", which cannot do user networking.
      for variant in "$kvm" "$tcg"; do
        hv=$(cat "$variant/share/microvm/hypervisor" 2>/dev/null || echo "MISSING")
        if [ "$hv" != qemu ]; then
          echo "${name}: $variant/share/microvm/hypervisor is '$hv', not qemu" >&2
          fail=1
        fi
      done

      # No runner carries -icount: it slowed one-vCPU TCG guests about 12x (#2207), and KVM refuses it.
      for variant in "$kvm" "$tcg"; do
        if grep -qF -- '-icount' "$variant/bin/microvm-run"; then
          echo "${name}: $variant/bin/microvm-run has -icount" >&2
          fail=1
        fi
      done

      # Every TCG guest gets the host TSC rate via tsc_early_khz, so PIT calibration cannot hang
      # boot (#2193, #2207). x86-64 only, as disposable-tcg.nix adds it; KVM runners must not set it.
      if ! ${lib.boolToString pkgs.stdenv.hostPlatform.isx86_64}; then
        if grep -qF -- 'tsc_early_khz' "$tcg/bin/microvm-run"; then
          echo "${name} tcg: $tcg/bin/microvm-run is not x86-64 and has tsc_early_khz" >&2
          fail=1
        fi
      else
        if ! grep -qF -- 'tsc_early_khz=$khz' "$tcg/bin/microvm-run"; then
          echo "${name} tcg: $tcg/bin/microvm-run has no tsc_early_khz=\$khz" >&2
          fail=1
        else
          # The whole line, so nothing can sit between the runner's own cmdline and the suffix.
          qemuCmdline=$(grep '^exec ' "$tcg/bin/microvm-run" | grep -oE -- "-append '[^']*'" | sed 's/^-append //' | head -1 || true)
          setLine=$(grep -F -- 'set -- -append' "$tcg/bin/microvm-run" | sed 's/^ *//' || true)
          expected="set -- -append $qemuCmdline\" tsc_early_khz=\$khz\" \"\$@\""
          if [ -z "$qemuCmdline" ] || [ "$setLine" != "$expected" ]; then
            echo "${name} tcg: $tcg/bin/microvm-run preStart line is not the runner's own -append plus tsc_early_khz" >&2
            fail=1
          fi
          # QEMU only sees the new -append if microvm-run passes "$@" on (microvm.nix since #2189).
          if ! grep -qE -- '^exec .*"\$@"$' "$tcg/bin/microvm-run"; then
            echo "${name} tcg: $tcg/bin/microvm-run does not pass \"\$@\" to QEMU" >&2
            fail=1
          fi
        fi
      fi
      if grep -qF -- 'tsc_early_khz' "$kvm/bin/microvm-run"; then
        echo "${name} kvm: $kvm/bin/microvm-run has tsc_early_khz" >&2
        fail=1
      fi

      for variant in "$kvm" "$tcg"; do
        for slot in work0 work1 work2 work3 secrets; do
          socket="$variant/share/microvm/virtiofs/$slot/socket"
          if [ "$(cat "$socket" 2>/dev/null)" != "$slot.sock" ]; then
            echo "${name}: $socket must name $slot.sock" >&2
            fail=1
          fi
        done
      done

      # No store disk on the command line, and mount_tag=ro-store IS present.
      # Breaking this looks like removing the /nix/store share -- an erofs
      # build would appear in the closure, which is the cost this catches.
      if grep -oE -- "-drive '[^']*'" "$run" | grep -q store; then
        echo "${name}: bin/microvm-run has a -drive mentioning a store image -- an image was built for it" >&2
        fail=1
      fi
      if ! grep -q 'mount_tag=ro-store' "$run"; then
        echo "${name}: bin/microvm-run has no ro-store 9p share -- the host store is not shared" >&2
        fail=1
      fi
      if ! grep -qE 'path=/nix/store,[^[:space:]]*readonly=true' "$run"; then
        echo "${name}: bin/microvm-run does not export the host store read-only" >&2
        fail=1
      fi
      # #1076: the read-write share is share/, never the VM directory holding current.
      if ! grep -qF 'path=share,' "$run"; then
        echo "${name}: bin/microvm-run's hostdir share is not path=share -- the guest could write current" >&2
        fail=1
      fi

      # -netdev user, is present (SLiRP -- no root needed), and nothing here
      # asks for a tap interface, which does.
      if ! grep -q -- "-netdev 'user," "$run"; then
        echo "${name}: bin/microvm-run has no SLiRP user networking" >&2
        fail=1
      fi
      if [ -s "$kvm/share/microvm/tap-interfaces" ]; then
        echo "${name}: share/microvm/tap-interfaces is non-empty -- this needs root to run" >&2
        fail=1
      fi

      ${lib.optionalString (volumeImages ? ${name}) ''
        # A volume's `file=` is the RELATIVE image path this template
        # declared, not an absolute one. Breaking this looks like a template
        # writing `microvm.volumes[].image` as
        # "/var/lib/nixarchy/${volumeImages.${name}}" instead of a bare
        # filename -- the whole promise of one closure serving every VM of
        # this template, each with its own disk in its own directory
        # (data/microvm-templates.nix's rule), depends on this staying
        # relative.
        if ! grep -qE -- "file=${volumeImages.${name}}(,|')" "$run"; then
          echo "${name}: bin/microvm-run has no -drive for ${volumeImages.${name}}" >&2
          fail=1
        fi
        if grep -qE -- "file=/[^,']*${volumeImages.${name}}" "$run"; then
          echo "${name}: ${volumeImages.${name}} is on the drive line with an absolute path" >&2
          fail=1
        fi
      ''}

      for variant in kvm tcg; do
        units="''${!variant}/share/microvm/system/etc/systemd/system"
        if [ ! -d "$units" ]; then
          echo "${name} $variant: cannot resolve unit tree $units" >&2
          exit 1
        fi
      done
      kvmSys=$(readlink -e "$kvm/share/microvm/system")
      tcgSys=$(readlink -e "$tcg/share/microvm/system")
      kvmUnits=$(readlink -e "$kvmSys/etc/systemd/system")
      tcgUnits=$(readlink -e "$tcgSys/etc/systemd/system")

      for variant in kvm tcg; do
        if [ "$variant" = kvm ]; then system="$kvmSys"; else system="$tcgSys"; fi
        if ${lib.boolToString pkgs.stdenv.hostPlatform.isx86} &&
           ! grep -qxF evdev "$system/etc/modules-load.d/nixos.conf"; then
          echo "${name} $variant: evdev must load before logind can receive QEMU's power button" >&2
          fail=1
        fi
        if [ ! -x "$system/sw/bin/nixarchy-secrets-shell" ] ||
           ! grep -Eq '^secrets[[:space:]]+/run/nixarchy-secrets[[:space:]]+virtiofs[[:space:]]+([^[:space:]]+,)?ro(,|[[:space:]])' "$system/etc/fstab"; then
          echo "${name} $variant: missing secrets shell or direct read-only secrets mount" >&2
          fail=1
        fi
      done

      if [ -e "$kvmUnits/$serialDropIn" ] || [ -L "$kvmUnits/$serialDropIn" ]; then
        echo "${name} kvm: unexpected $kvmUnits/$serialDropIn" >&2
        fail=1
      fi
      kvmSerial=$(grep -oF -- '-serial chardev:stdio' "$kvm/bin/microvm-run" || true)
      tcgSerial=$(grep -oF -- '-serial chardev:stdio' "$tcg/bin/microvm-run" || true)
      if [ "$kvmSerial" != "$tcgSerial" ]; then
        echo "${name} kvm/tcg: serial consoles differ in $kvm/bin/microvm-run and $tcg/bin/microvm-run" >&2
        fail=1
      fi
      if ${lib.boolToString pkgs.stdenv.hostPlatform.isx86} && [ -n "$tcgSerial" ]; then
        if [ -L "$tcgUnits/$serialDir" ] ||
           ! cmp -s expected-serial-drop-in "$tcgUnits/$serialDropIn"; then
          echo "${name} tcg: missing or incorrect $tcgUnits/$serialDropIn" >&2
          fail=1
        else
          # Preserve the tree's links and exclude only this file and its empty directory.
          tcgUnitFixture=$(mktemp -d)
          cp -a "$tcgUnits/." "$tcgUnitFixture/"
          chmod u+w "$tcgUnitFixture" "$tcgUnitFixture/$serialDir"
          rm -- "$tcgUnitFixture/$serialDropIn"
          if [ ! -d "$kvmUnits/$serialDir" ]; then
            rmdir --ignore-fail-on-non-empty "$tcgUnitFixture/$serialDir"
          fi
          if ! diff -qr --no-dereference "$kvmUnits" "$tcgUnitFixture"; then
            echo "${name} kvm/tcg: unit trees differ at $kvmUnits and $tcgUnits beyond $serialDropIn" >&2
            fail=1
          fi

          ${lib.optionalString (name == "shell") ''
            extraUnit=$(mktemp "$tcgUnitFixture/microvm-template-extra.XXXXXX.service")
            printf '%s\n' '[Unit]' 'Description=Extra unit for tree comparison' > "$extraUnit"
            unitDiffStatus=0
            diff -qr --no-dereference "$kvmUnits" "$tcgUnitFixture" > unit-diff || unitDiffStatus=$?
            if [ "$unitDiffStatus" -ne 1 ] || ! grep -qF -- "$(basename "$extraUnit")" unit-diff; then
              echo "${name} tcg: unit comparison did not reject the extra $extraUnit" >&2
              cat unit-diff >&2
              fail=1
            fi
          ''}
        fi

        for entry in sw kernel initrd; do
          if ! kvmEntry=$(readlink -e "$kvmSys/$entry") ||
             ! tcgEntry=$(readlink -e "$tcgSys/$entry") ||
             [ "$kvmEntry" != "$tcgEntry" ]; then
            echo "${name} kvm/tcg: missing or different $kvmSys/$entry and $tcgSys/$entry" >&2
            fail=1
          fi
        done
        if ! cmp -s "$kvmSys/kernel-params" "$tcgSys/kernel-params"; then
          echo "${name} kvm/tcg: missing or different $kvmSys/kernel-params and $tcgSys/kernel-params" >&2
          fail=1
        fi
      else
        if [ -e "$tcgUnits/$serialDropIn" ] || [ -L "$tcgUnits/$serialDropIn" ]; then
          echo "${name} tcg: unexpected $tcgUnits/$serialDropIn" >&2
          fail=1
        fi
        if [ "$kvmSys" != "$tcgSys" ]; then
          echo "${name} kvm/tcg: guest systems differ at $kvmSys and $tcgSys" >&2
          fail=1
        fi
      fi

      # -enable-kvm only on the KVM runner, -cpu max only on -tcg -- the one
      # option that removes -enable-kvm on the pinned microvm.nix commit.
      if ! grep -q -- '-enable-kvm' "$kvm/bin/microvm-run"; then
        echo "${name}: KVM runner has no -enable-kvm" >&2
        fail=1
      fi
      if grep -q -- '-enable-kvm' "$tcg/bin/microvm-run"; then
        echo "${name}: -tcg runner still passes -enable-kvm" >&2
        fail=1
      fi

      # The -tcg runner's machine line, and each of these is a bug that
      # already shipped or the door it came through.
      #
      # accel=tcg, PINNED. Upstream's default is the `kvm:tcg` fallback
      # chain, under which qemu silently takes KVM wherever /dev/kvm exists
      # -- so every local run of the "-tcg" artifact measured a KVM boot,
      # and the artifact that cannot boot under real TCG went out measured
      # as working. The flake.nix comment on machineOpts says the rest; this
      # grep is what stops the fallback being "optimised" back in.
      if ! grep -q -- 'accel=tcg[^:]' "$tcg/bin/microvm-run"; then
        echo "${name}: -tcg runner does not pin accel=tcg -- the kvm:tcg fallback is back, and with it the unmeasured artifact" >&2
        fail=1
      fi
      # pit=on and pic=on. The microvm machine's pit=off/pic=off default is
      # correct under KVM (kvmclock) and fatal under TCG (no kvmclock, no
      # HPET, nothing to calibrate early timers from): the guest kernel
      # triple-faults or wedges right after "Poking KASLR". Proved by A/B:
      # five minutes of silence with them off, a 2m13s boot to login with
      # them on, `-cpu qemu64` ruling the CPU model out.
      for knob in pit=on pic=on; do
        if ! grep -q -- "$knob" "$tcg/bin/microvm-run"; then
          echo "${name}: -tcg runner's machine line lacks $knob -- under TCG this guest wedges after 'Poking KASLR'" >&2
          fail=1
        fi
      done
      # And the KVM runner keeps upstream's defaults untouched: kvmclock
      # makes pit=off/pic=off correct there, and this fix must not widen
      # into the path every real user runs.
      for knob in pit=off pic=off; do
        if ! grep -q -- "$knob" "$kvm/bin/microvm-run"; then
          echo "${name}: KVM runner's machine line lost $knob -- the -tcg fix leaked into the KVM path" >&2
          fail=1
        fi
      done
    '') names}

    echo "== every template is in the manual's table =="

    # A hand-maintained list naming things that exist elsewhere (CLAUDE.md #4):
    # docs/manual/sandboxes.md's template table is written by hand and the
    # catalogue is not, so the table fails OPEN -- a template added without a
    # row still works, still ships, and is documented nowhere. This names the
    # missing template rather than comparing a count, because a count only
    # says a number moved.
    # A backtick built with printf rather than written here: the table cells
    # are `name` in code ticks, and a literal backtick inside double quotes is
    # command substitution to bash.
    bt=$(printf '\140')
    for name in ${lib.concatStringsSep " " names}; do
      if ! grep -qF "| $bt$name$bt |" ${../docs/manual/sandboxes.md}; then
        echo "data/microvm-templates.nix has '$name' and docs/manual/sandboxes.md has no row for it" >&2
        fail=1
      fi
    done

    ${lib.concatMapStrings (
      name:
      lib.optionalString (lib.hasPrefix "agent" name) ''
        echo "== ${name}: cannot reach what it was not allowed =="

        for variant in ${templates.${name}.kvm} ${templates.${name}.tcg}; do
          runner=$variant/bin/microvm-run
          if ! grep -qF 'path=policy,security_model=none,readonly=true' "$runner"; then
            echo "${name}: policy/ is not a read-only 9p export" >&2
            fail=1
          fi
          if ! grep -qF 'path=share,security_model=none,readonly=false' "$runner"; then
            echo "${name}: work share/ is not distinct and writable" >&2
            fail=1
          fi

          # Everything below reads the guest CLOSURE rather than the qemu command
          # line: an egress policy lives inside the guest, so the assertions the
          # rest of this file makes against bin/microvm-run cannot see any of it.
          # Nothing here boots -- see the header for why that matters.
          sys=$(readlink -e "$variant/share/microvm/system")
          units=$sys/etc/systemd/system

          policyUnit=$units/nixarchy-agent-allowlist.service
          if ! grep -qF 'RequiresMountsFor=/mnt/agent-policy' "$policyUnit"; then
            echo "${name}: allowlist service does not wait for the policy mount" >&2
            fail=1
          fi
          policyScript=$(sed -n 's/^ExecStart=//p' "$policyUnit")
          policyScript=''${policyScript%% *}
          if [ ! -f "$policyScript" ]; then
            echo "${name}: cannot inspect the built allowlist script" >&2
            fail=1
          else
            if ! grep -qF 'for src in /etc/nixarchy-agent/allow-hosts /mnt/agent-policy/allow-hosts' "$policyScript"; then
              echo "${name}: allowlist does not read the protected policy path" >&2
              fail=1
            fi
            if ! grep -qF 'if [ "$src" = /mnt/agent-policy/allow-hosts ] && [ -L "$src" ]; then' "$policyScript" || ! grep -qF 'allow-hosts: refusing symlink $src' "$policyScript"; then
              echo "${name}: allowlist does not scope symlink refusal to the host policy file" >&2
              fail=1
            fi
            if [ "${name}" = agent-claude ] && grep -qF 'if [ -L "$src" ]; then' "$policyScript"; then
              echo "agent-claude: built closure allowlist symlink is refused" >&2
              fail=1
            fi
            if ! grep -qF 'if [ -e /mnt/host/allow-hosts ]; then' "$policyScript" || ! grep -qF 'ignoring legacy /mnt/host/allow-hosts' "$policyScript"; then
              echo "${name}: allowlist does not warn that the legacy list is ignored" >&2
              fail=1
            fi
            if grep -qF 'cat /mnt/host/allow-hosts' "$policyScript" || grep -qF 'for src in /etc/nixarchy-agent/allow-hosts /mnt/host/allow-hosts' "$policyScript"; then
              echo "${name}: allowlist still reads the guest-writable path" >&2
              fail=1
            fi
          fi
          if ! grep -E '/mnt/agent-policy[[:space:]]+9p[[:space:]]+([^[:space:]]+,)?ro(,|[[:space:]])' "$sys/etc/fstab" >/dev/null; then
            echo "${name}: guest policy mount is not read-only" >&2
            fail=1
          fi

          for unit in nftables.service tinyproxy.service nixarchy-agent-allowlist.service; do
            if [ ! -e "$units/$unit" ]; then
              echo "${name}: $unit is not in the guest closure -- the egress restriction is not there" >&2
              fail=1
            fi
          done

          # The allowlist generator runs BEFORE tinyproxy, and tinyproxy does not
          # start without it. tinyproxy reads its filter file once, at start: a
          # tinyproxy that came up first would be enforcing the previous boot's
          # allowlist, or none.
          if [ ! -e "$units/tinyproxy.service.requires/nixarchy-agent-allowlist.service" ]; then
            echo "${name}: tinyproxy does not require nixarchy-agent-allowlist -- it can start without an allowlist" >&2
            fail=1
          fi

          rules=$(grep -oE '/nix/store/[a-z0-9]+-nftables-rules' "$units/nftables.service" | head -1)
          if [ -z "$rules" ] || [ ! -r "$rules" ]; then
            echo "${name}: could not find the nftables ruleset the guest loads at boot" >&2
            fail=1
          else
            if ! grep -q 'table inet nixarchy-agent' "$rules"; then
              echo "${name}: the guest's ruleset has no nixarchy-agent table" >&2
              fail=1
            fi
            # The whole restriction in one line. Without `policy drop` this is an
            # ordinary machine with some accept rules on it.
            if ! grep -qE 'hook output .*policy drop' "$rules"; then
              echo "${name}: the output chain does not default to drop -- egress is unrestricted" >&2
              fail=1
            fi

            # And the accepts are all uid-qualified. An unqualified `dport 53
            # accept` would hand every process in the guest a DNS socket, which is
            # an exfiltration channel needing no allowed host at all -- and it
            # would still LOOK like a locked-down ruleset.
            bare=$(grep -vE '^[[:space:]]*#' "$rules" \
              | grep -E 'dport[^#]*(53|80|443)' \
              | grep -v skuid || true)
            if [ -n "$bare" ]; then
              echo "${name}: these ruleset lines accept traffic from any uid, not just the proxy's:" >&2
              echo "$bare" >&2
              fail=1
            fi

            # The uid in the ruleset is the uid tinyproxy actually gets. Dropping
            # `users.users.tinyproxy.uid` is the quiet version of this bug: the
            # rules still read correctly and permit a uid nothing runs as.
            ruleUid=$(grep -oE 'skuid [0-9]+' "$rules" | head -1 | cut -d' ' -f2)
            usersJson=$(grep -oE '/nix/store/[a-z0-9]+-users-groups.json' "$sys/activate" | head -1)
            realUid=$(jq -r '.users[] | select(.name == "tinyproxy") | .uid' "$usersJson")
            if [ "$ruleUid" != "$realUid" ]; then
              echo "${name}: the ruleset permits uid '$ruleUid' and tinyproxy runs as uid '$realUid'" >&2
              echo "-- the proxy cannot egress, so nothing in this guest can" >&2
              fail=1
            fi
          fi

          conf=$(grep -oE '\-c /nix/store/[^ ]+' "$units/tinyproxy.service" | head -1 | cut -d' ' -f2)
          if [ -z "$conf" ] || [ ! -r "$conf" ]; then
            echo "${name}: could not find tinyproxy's generated configuration" >&2
            fail=1
          else
            # FilterDefaultDeny is what makes the filter file an ALLOWlist. Without
            # it the same file names hosts to refuse and everything else goes
            # through -- the exact inversion of what this template promises, with
            # no other visible difference.
            if ! grep -q '^FilterDefaultDeny yes' "$conf"; then
              echo "${name}: tinyproxy has no FilterDefaultDeny -- the allowlist is a blocklist" >&2
              fail=1
            fi
            # The filter is a runtime path, not a store path: the allowlist is
            # per-VM (data/microvm-templates.nix's rule -- one closure serves every
            # VM of a template), written at boot from /mnt/agent-policy/allow-hosts.
            if ! grep -q '^Filter "/run/nixarchy-agent/allow.filter"' "$conf"; then
              echo "${name}: tinyproxy's Filter is not the per-VM file written at boot:" >&2
              grep '^Filter' "$conf" >&2 || echo "  (no Filter line at all)" >&2
              fail=1
            fi
            if ! grep -q '^ConnectPort 443' "$conf"; then
              echo "${name}: tinyproxy does not restrict CONNECT to 443 -- an allowed host is a tunnel to any port on it" >&2
              fail=1
            fi
            if ! grep -q '^Listen 127.0.0.1' "$conf"; then
              echo "${name}: tinyproxy does not listen on loopback only" >&2
              fail=1
            fi
          fi

          # And the guest tells its own processes where the proxy is, in both
          # spellings -- a tool reading only the uppercase pair would otherwise get
          # a dropped connection and no explanation.
          for var in http_proxy https_proxy HTTP_PROXY HTTPS_PROXY; do
            if ! grep -q "^export $var=\"http://127.0.0.1:8888\"" "$sys/etc/set-environment"; then
              echo "${name}: the guest does not export $var -- nothing in it will find the proxy" >&2
              fail=1
            fi
          done
        done
      ''
    ) names}
    ${lib.optionalString (templates ? agent-claude) ''
      echo "== agent-claude: default hosts in the closure, nothing unfree in it =="
      for variant in ${templates.agent-claude.kvm} ${templates.agent-claude.tcg}; do
        sys=$(readlink -e "$variant/share/microvm/system")
        for host in api.anthropic.com api.openai.com github.com codeload.github.com; do
          if ! grep -qx "$host" "$sys/etc/nixarchy-agent/allow-hosts"; then
            echo "agent-claude: $host is not in the closure-side allowlist" >&2
            fail=1
          fi
        done
        for bin in codex opencode; do
          if [ ! -e "$sys/sw/bin/$bin" ]; then
            echo "agent-claude: $bin is not on the guest's PATH" >&2
            fail=1
          fi
        done
        # CI is a pure evaluation, so this is the public runner. A `claude`
        # here means an unfree package is about to be pushed to a public cache.
        if [ -e "$sys/sw/bin/claude" ]; then
          echo "agent-claude: claude-code is in the runner CI builds -- it must never reach the public cache" >&2
          fail=1
        fi
      done
    ''}
    ${lib.optionalString (templates ? nixarchy-desktop) ''
      echo "== nixarchy-desktop: the power key powers off =="
      # nixosModules.nixarchy sets the power key to "ignore" for Omarchy's menu;
      # in the guest the only press is 'nixarchy vm stop', which then hangs (#1516).
      for variant in ${templates.nixarchy-desktop.kvm} ${templates.nixarchy-desktop.tcg}; do
        sys=$(readlink -e "$variant/share/microvm/system")
        if ! grep -qx 'HandlePowerKey=poweroff' "$sys/etc/systemd/logind.conf"; then
          echo "nixarchy-desktop: logind does not power off on the power key: $(grep HandlePowerKey "$sys/etc/systemd/logind.conf" || echo unset)" >&2
          fail=1
        fi
      done
    ''}

    echo "== nixarchy vm: launch and locking =="

    # A stub `nix` that logs its own argv and then fakes the build: it writes
    # the out-link the real caller asked for, pointing at a stub runner. This
    # is what proves `nix build --out-link` rather than `nix run` without
    # paying for an actual guest build -- checks.microvm-template already
    # does that above, on the real packages.
    mkdir -p bin
    calls=$PWD/nix-calls.log
    export calls
    cat > bin/nix <<'STUB'
    #!${pkgs.bash}/bin/bash
    echo "$*" >> "$calls"
    if [ "$1" != build ]; then
      echo "stub nix: unexpected subcommand '$1'" >&2
      exit 1
    fi
    shift
    if [ "$1" = --impure ]; then shift; fi
    if [ "$#" != 3 ] || [ "$2" != --out-link ]; then
      echo "stub nix build: expected an installable and --out-link" >&2
      exit 1
    fi
    [ "''${STUB_BUILD_FAILURE:-}" != all ] || exit 1
    case "$1" in
      /nix/store/*)
        [ "''${STUB_BUILD_FAILURE:-}" != store ] || exit 1
        ln -sfnT -- "$1" "$3"
        ;;
      */checkout#microvm-nixarchy-clone) ln -sfnT -- ${stubRunner} "$3" ;;
      github:*)
        if [ "''${STUB_BUILD_FAILURE:-}" = pin ] && [[ $1 != */main#* ]]; then exit 1; fi
        if [ -n "''${STUB_FLAKE_RUNNER:-}" ]; then
          ln -sfnT -- "$STUB_FLAKE_RUNNER" "$3"
          exit 0
        fi
        mkdir -p "$3.fixture/bin"
        install -m755 -- ${stubRunner}/bin/* "$3.fixture/bin/"
        ln -sfnT -- "$3.fixture" "$3"
        ;;
      *) echo "stub nix build: unexpected installable '$1'" >&2; exit 1 ;;
    esac
    STUB
    chmod +x bin/nix
    export PATH="$PWD/bin:$PATH"
    export HOME=$PWD/home
    export XDG_STATE_HOME=$HOME/.local/state
    mkdir -p "$HOME"

    ${nixarchyVm}/bin/nixarchy-vm create sandbox
    sandbox_dir="$HOME/.local/state/nixarchy/microvm/sandbox"
    if [ ! -d "$sandbox_dir/policy" ]; then
      echo "create did not make policy/ before the first run" >&2
      fail=1
    fi
    printf 'legacy.example\n' > "$sandbox_dir/share/allow-hosts"
    cp "$sandbox_dir/share/allow-hosts" legacy-allow-hosts.copy

    # First run: builds via the stub, then execs the stub runner, which
    # sleeps -- backgrounded so the check can also try a second run while
    # the first is still "up".
    ( ${nixarchyVm}/bin/nixarchy-vm run sandbox > run1.log 2>&1; echo $? > run1.status ) &
    first=$!

    # Wait for the stub runner to actually be attached, rather than timing:
    # the marker file only appears once bin/microvm-run itself is running.
    for _ in $(seq 1 50); do
      [ -f "$HOME/.local/state/nixarchy/microvm/sandbox/run.marker" ] && break
      sleep 0.2
    done
    if [ ! -f "$HOME/.local/state/nixarchy/microvm/sandbox/run.marker" ]; then
      echo "the first 'run' never reached the stub guest -- see run1.log:" >&2
      cat run1.log >&2
      fail=1
    fi

    if [ "$(cat "$HOME/.local/state/nixarchy/microvm/sandbox/share/hostname" 2>/dev/null)" != sandbox ]; then
      echo "run did not write share/hostname -- the guest's /mnt/host has no name to read (#1076)" >&2
      fail=1
    fi
    if ! cmp -s legacy-allow-hosts.copy "$sandbox_dir/share/allow-hosts"; then
      echo "run changed the legacy guest-writable allow-hosts" >&2
      fail=1
    fi
    if ! grep -qF "ignoring legacy '$sandbox_dir/share/allow-hosts'" run1.log; then
      echo "run did not tell the user to review the ignored legacy allow-hosts" >&2
      fail=1
    fi

    if ! grep -q -- '^build ' "$calls"; then
      echo "nix was never called with 'build' as its first argument:" >&2
      cat "$calls" >&2
      fail=1
    fi
    if grep -q '^run ' "$calls"; then
      echo "nix was called with 'run' -- that registers no GC root:" >&2
      cat "$calls" >&2
      fail=1
    fi
    if ! grep -q -- '--out-link' "$calls"; then
      echo "nix build was never given --out-link:" >&2
      cat "$calls" >&2
      fail=1
    fi

    # A second instance of the same name refuses instead of a second qemu
    # racing the first over the same 9p share and volume image.
    if ${nixarchyVm}/bin/nixarchy-vm run sandbox > run2.log 2>&1; then
      echo "a second 'run sandbox' succeeded while the first was still up:" >&2
      cat run2.log >&2
      fail=1
    else
      echo "second run correctly refused:"
      cat run2.log
    fi

    kill "$first" 2>/dev/null || true
    wait "$first" 2>/dev/null || true

    ${nixarchyVm}/bin/nixarchy-vm create oldpolicy
    old_dir="$HOME/.local/state/nixarchy/microvm/oldpolicy"
    rmdir "$old_dir/policy"
    ( ${nixarchyVm}/bin/nixarchy-vm run oldpolicy > oldpolicy-run.log 2>&1; echo $? > oldpolicy-run.status ) &
    old_pid=$!
    for _ in $(seq 1 50); do
      [ -f "$old_dir/run.marker" ] && break
      sleep 0.2
    done
    if [ ! -d "$old_dir/policy" ]; then
      echo "run did not create policy/ for an old VM" >&2
      fail=1
    fi
    if [ ! -f "$old_dir/run.marker" ]; then
      echo "old VM never reached its stub runner" >&2
      cat oldpolicy-run.log >&2
      fail=1
    fi
    kill "$old_pid" 2>/dev/null || true
    wait "$old_pid" 2>/dev/null || true

    ${nixarchyVm}/bin/nixarchy-vm create policy-link
    link_dir="$HOME/.local/state/nixarchy/microvm/policy-link"
    rmdir "$link_dir/policy"
    mkdir -p outside-policy
    printf 'sentinel\n' > outside-policy/allow-hosts
    ln -s "$PWD/outside-policy" "$link_dir/policy"
    timeout 2s ${nixarchyVm}/bin/nixarchy-vm run policy-link > policy-link.log 2>&1 || true
    if ! grep -qF 'is a symlink; refusing to share it' policy-link.log; then
      echo "run accepted a symlinked policy/" >&2
      fail=1
    fi
    if [ ! -L "$link_dir/policy" ] || [ "$(cat outside-policy/allow-hosts)" != sentinel ]; then
      echo "run changed a policy/ symlink or its external target" >&2
      fail=1
    fi

    # #1076: the 9p share has no security_model, so a guest can replace
    # share/hostname with a symlink pointing anywhere on the host. `run` must
    # not follow it when it writes the next hostname.
    ${nixarchyVm}/bin/nixarchy-vm create canary
    canary_dir="$HOME/.local/state/nixarchy/microvm/canary"
    canary_target="$HOME/canary-outside-share"
    printf 'do-not-touch' > "$canary_target"
    ln -sf "$canary_target" "$canary_dir/share/hostname"

    ( ${nixarchyVm}/bin/nixarchy-vm run canary > canary-run.log 2>&1; echo $? > canary-run.status ) &
    canary_pid=$!
    for _ in $(seq 1 50); do
      [ -f "$canary_dir/run.marker" ] && break
      sleep 0.2
    done
    if [ ! -f "$canary_dir/run.marker" ]; then
      echo "'run canary' never reached the stub guest -- see canary-run.log:" >&2
      cat canary-run.log >&2
      fail=1
    fi
    kill "$canary_pid" 2>/dev/null || true
    wait "$canary_pid" 2>/dev/null || true

    if [ "$(cat "$canary_target")" != "do-not-touch" ]; then
      echo "run followed a symlink at share/hostname and overwrote a file outside share/ (#1076)" >&2
      fail=1
    fi
    if [ -L "$canary_dir/share/hostname" ]; then
      echo "share/hostname is still a symlink after run -- the symlink was not replaced (#1076)" >&2
      fail=1
    fi
    if [ "$(cat "$canary_dir/share/hostname" 2>/dev/null)" != canary ]; then
      echo "share/hostname does not hold the VM's name after a symlink attack (#1076)" >&2
      fail=1
    fi

    echo "== nixarchy vm: a machine built from a dirty or unpushed commit =="

    # The URL baked into the dirty-checkout CLI. "<rev>-dirty" is what
    # self.dirtyRev holds, and github:owner/repo/<rev>-dirty is a ref GitHub
    # cannot resolve -- `nixarchy vm run` on any machine built from a dirty
    # tree 404s at build time, with nix's fetch error as the only word on it.
    if grep -q -- '-dirty' ${dirtyVm}/bin/nixarchy-vm; then
      echo "the dirty-checkout CLI embeds a flake URL ending in -dirty:" >&2
      grep -o 'github:[^"]*' ${dirtyVm}/bin/nixarchy-vm | sort -u >&2
      echo "GitHub has no such ref, so 'nixarchy vm run' can never build" >&2
      fail=1
    fi

    # And the pinned commit itself is only a promise: a stripped dirty rev or
    # a clean but unpushed commit resolves no better. A second stub `nix`
    # that refuses everything except .../main -- exactly what GitHub does for
    # a commit it does not have -- so `run` has to fall back to main, out
    # loud, instead of dying on the fetch.
    mkdir -p bin2
    calls2=$PWD/nix-calls2.log
    cat > bin2/nix <<STUB2
    #!${pkgs.bash}/bin/bash
    echo "\$*" >> $calls2
    case "\$2" in
      */main#*) exec $PWD/bin/nix "\$@" ;;
      *) echo "stub nix: cannot find flake reference '\$2' (no such ref)" >&2; exit 1 ;;
    esac
    STUB2
    chmod +x bin2/nix
    export PATH="$PWD/bin2:$PATH"
    export HOME=$PWD/home2
    export XDG_STATE_HOME=$HOME/.local/state
    mkdir -p "$HOME"

    ${dirtyVm}/bin/nixarchy-vm create pinned
    ( ${dirtyVm}/bin/nixarchy-vm run pinned > run3.log 2>&1; echo $? > run3.status ) &
    third=$!
    for _ in $(seq 1 50); do
      [ -f "$XDG_STATE_HOME/nixarchy/microvm/pinned/run.marker" ] && break
      sleep 0.2
    done
    if [ ! -f "$XDG_STATE_HOME/nixarchy/microvm/pinned/run.marker" ]; then
      echo "'run' did not fall back to main after the pinned commit failed to resolve:" >&2
      echo "a machine built from an unpushed (or dirty) commit cannot run a VM at all" >&2
      echo "-- see run3.log:" >&2
      cat run3.log >&2
      fail=1
    else
      # The pin was still tried first -- falling straight to main would throw
      # away the exact-commit match every pushed machine is entitled to.
      if ! grep -q -- "/${dirtyRev}#" "$calls2"; then
        echo "the fallback skipped the pinned commit entirely:" >&2
        cat "$calls2" >&2
        fail=1
      fi
      # And the switch to main was said out loud, not done silently.
      if ! grep -qi 'falling back' run3.log; then
        echo "the fallback to main happened without a word to the user:" >&2
        cat run3.log >&2
        fail=1
      fi
      echo "the pinned commit was tried, refused, and main took over audibly"
    fi
    kill "$third" 2>/dev/null || true
    wait "$third" 2>/dev/null || true

    echo "== nixarchy vm: the plugin's contract (#762) =="

    # nixarchy.microvm reads this CLI and nothing else: JSON listings, a
    # detached run with a console to attach to later, and a template swap.
    # systemd-run and dtach are runtimeInputs, so a stub FILE on PATH is never
    # reached (writeShellApplication puts runtimeInputs first -- the #778
    # lesson). Exported bash functions win over PATH, so they are stubs.
    export HOME=$PWD/home3
    export XDG_STATE_HOME=$HOME/.local/state
    export PATH="$PWD/bin:$PATH"
    export T=$PWD
    mkdir -p "$HOME"
    vm=${nixarchyVm}/bin/nixarchy-vm
    vmdir=$XDG_STATE_HOME/nixarchy/microvm

    echo "== nixarchy vm: leading subcommand help =="
    export cli_calls=$PWD/cli-runtime.log
    nix() { echo nix >> "$cli_calls"; return 99; }
    systemd-run() { echo systemd-run >> "$cli_calls"; return 99; }
    dtach() { echo dtach >> "$cli_calls"; return 99; }
    systemctl() { echo systemctl >> "$cli_calls"; echo inactive; }
    flock() { echo flock >> "$cli_calls"; command flock "$@"; }
    export -f nix systemd-run dtach systemctl flock
    for op in templates list create run console set-template stop rm secret; do
      for flag in --help -h; do
        export XDG_STATE_HOME="$PWD/help-$op-$flag"
        : > "$cli_calls"
        if ! "$vm" "$op" "$flag" > cli.log 2>&1 ||
          ! grep -q "^usage: nixarchy vm $op " cli.log ||
          [ -e "$XDG_STATE_HOME" ] || [ -s "$cli_calls" ]; then
          echo "CLI help: '$op $flag' did not print usage successfully without side effects" >&2
          cat cli.log "$cli_calls" >&2
          fail=1
        fi
      done
    done

    expect_name_error() {
      if "$vm" "$@" > cli.log 2>&1 ||
        ! grep -qF 'begin with an ASCII letter' cli.log ||
        ! grep -qF "ASCII letters, digits, '-' or '_'" cli.log; then
        printf 'CLI name validation: expected a name error for %s\n' "$*" >&2
        cat cli.log >&2
        fail=1
      fi
    }

    echo "== nixarchy vm: name validation and operand delimiters =="
    export XDG_STATE_HOME="$PWD/invalid-name-state"
    mkdir -p "$XDG_STATE_HOME/nixarchy/microvm"
    for name in -invalid 2invalid ../invalid; do
      expect_name_error create "$name"
      if [ -e "$XDG_STATE_HOME/nixarchy/microvm/$name" ]; then
        echo "CLI name validation: create wrote a directory for '$name'" >&2
        fail=1
      fi
    done

    export XDG_STATE_HOME="$PWD/delimiter-state"
    delimiter_dir="$XDG_STATE_HOME/nixarchy/microvm"
    if ! "$vm" create -- Delimited_1 > cli.log 2>&1 ||
      [ "$(cat "$delimiter_dir/Delimited_1/template" 2>/dev/null || true)" != shell ]; then
      echo "CLI delimiter: 'create -- NAME' did not create the default shell guest" >&2
      cat cli.log >&2
      fail=1
    fi
    if "$vm" create -- surplus --template persistent > cli.log 2>&1 ||
      [ -e "$delimiter_dir/surplus" ]; then
      echo "CLI delimiter: create accepted surplus operands after '--'" >&2
      fail=1
    fi
    if ! "$vm" create swap --template persistent > cli.log 2>&1 ||
      [ "$(cat "$delimiter_dir/swap/template" 2>/dev/null || true)" != persistent ]; then
      echo "CLI options: 'create NAME --template persistent' did not select persistent" >&2
      cat cli.log >&2
      fail=1
    fi
    if ! "$vm" set-template -- swap shell > cli.log 2>&1 ||
      [ "$(cat "$delimiter_dir/swap/template" 2>/dev/null || true)" != shell ]; then
      echo "CLI delimiter: 'set-template -- NAME TEMPLATE' did not use the template operand" >&2
      cat cli.log >&2
      fail=1
    fi
    before=$(cat "$delimiter_dir/swap/template" 2>/dev/null || true)
    if "$vm" set-template -- swap podman --keep-volumes > cli.log 2>&1 ||
      [ "$(cat "$delimiter_dir/swap/template" 2>/dev/null || true)" != "$before" ]; then
      echo "CLI delimiter: set-template accepted surplus operands after '--' or changed the template" >&2
      fail=1
    fi

    echo "== nixarchy vm: explicit legacy cleanup =="
    export XDG_STATE_HOME="$PWD/legacy-name-state"
    legacy_root="$XDG_STATE_HOME/nixarchy/microvm"
    legacy_dir="$legacy_root/-legacy"
    seed_legacy() {
      mkdir -p "$1/current/bin"
      printf 'shell\n' > "$1/template"
      cat > "$1/current/bin/microvm-shutdown" <<'SHUTDOWN'
    #!${pkgs.bash}/bin/bash
    printf 'shutdown %s\n' "$PWD" >> "$cli_calls"
    SHUTDOWN
      cat > "$1/current/bin/microvm-run" <<'PREBUILT'
    #!${pkgs.bash}/bin/bash
    printf 'runner %s\n' "$PWD" >> "$cli_calls"
    PREBUILT
      chmod +x "$1/current/bin/"*
    }
    seed_legacy "$legacy_dir"
    seed_legacy "$legacy_root/--help"
    mkdir -p "$legacy_root/neighbor"

    # #2036: an existing old-rule VM is told how to remove it; anything else
    # keeps the generic message, word for word.
    generic="nixarchy-vm: name must begin with an ASCII letter and contain only ASCII letters, digits, '-' or '_'."
    seed_legacy "$legacy_root/9old"
    seed_legacy "$legacy_root/_old"
    : > "$legacy_root/_old/home.img"
    for op in rm run; do
      status=0
      "$vm" "$op" 9old > old.out 2> old.err || status=$?
      if [ "$status" -ne 1 ] || [ "$(head -1 old.err)" != "$generic" ] ||
        ! grep -qF 'named under the old rule' old.err ||
        ! grep -qF "'nixarchy vm rm -- 9old' removes it" old.err ||
        grep -qF 'It has volumes' old.err || [ ! -d "$legacy_root/9old" ]; then
        echo "CLI old names: '$op 9old' did not explain the old rule (status $status)" >&2
        cat old.err >&2
        fail=1
      fi
    done
    status=0
    "$vm" rm _old > old.out 2> old.err || status=$?
    if [ "$status" -ne 1 ] ||
      ! grep -Fxq "  It has volumes (home.img): 'rm' deletes them, so copy out what you need first." old.err; then
      echo "CLI old names: 'rm _old' did not warn about its volume (status $status)" >&2
      cat old.err >&2
      fail=1
    fi
    for n in 9old _old; do
      if ! "$vm" rm -- "$n" > old.out 2> old.err || [ -e "$legacy_root/$n" ]; then
        echo "CLI old names: 'rm -- $n' did not remove it" >&2
        cat old.err >&2
        fail=1
      fi
    done
    for n in 7missing . ..; do
      status=0
      "$vm" rm "$n" > old.out 2> old.err || status=$?
      printf '%s\n' "$generic" > old.want
      if [ "$status" -ne 1 ] || ! cmp -s old.want old.err; then
        echo "CLI old names: 'rm $n' changed the generic message (status $status)" >&2
        cat old.err >&2
        fail=1
      fi
    done
    : > "$cli_calls"
    expect_name_error stop -legacy
    expect_name_error rm -legacy
    if [ ! -d "$legacy_dir" ] || [ -s "$cli_calls" ]; then
      echo "CLI legacy cleanup: implicit stop or removal touched the guest" >&2
      fail=1
      seed_legacy "$legacy_dir"
    fi

    : > "$cli_calls"
    expect_name_error create -- -legacy
    expect_name_error run -- -legacy
    expect_name_error run --detach -- -legacy
    expect_name_error run --gpg-agent --detach --ssh-agent -- -legacy
    expect_name_error run --prebuilt -- -legacy
    expect_name_error console -- -legacy
    expect_name_error set-template -- -legacy persistent
    expect_name_error run -- --detach
    expect_name_error run --detach --help
    expect_name_error run --prebuilt -h
    if [ -s "$cli_calls" ]; then
      echo "CLI name validation: a rejected name reached a runtime command" >&2
      cat "$cli_calls" >&2
      fail=1
    fi

    exec 7>"$legacy_dir/.lock"
    if ! command flock -n 7; then
      echo "CLI legacy cleanup: could not hold the fixture guest's lock" >&2
      fail=1
    fi
    if "$vm" rm -- -legacy 7>&- > cli.log 2>&1 ||
      ! grep -qF 'already running' cli.log || [ ! -d "$legacy_dir" ]; then
      echo "CLI legacy cleanup: explicit removal did not honor the guest lock" >&2
      cat cli.log >&2
      fail=1
    fi
    exec 7>&-
    if ! "$vm" stop -- -legacy > cli.log 2>&1 ||
      ! grep -qxF "shutdown $legacy_dir" "$cli_calls"; then
      echo "CLI legacy cleanup: explicit stop did not reach the guest's current shutdown command" >&2
      cat cli.log "$cli_calls" >&2
      fail=1
    fi
    if ! "$vm" rm -- -legacy > cli.log 2>&1 || [ -e "$legacy_dir" ] ||
      [ ! -d "$legacy_root/--help" ] || [ ! -d "$legacy_root/neighbor" ]; then
      echo "CLI legacy cleanup: explicit removal did not delete only the selected guest" >&2
      cat cli.log >&2
      fail=1
    fi
    if ! "$vm" stop -- --help > cli.log 2>&1 ||
      ! grep -qxF "shutdown $legacy_root/--help" "$cli_calls"; then
      echo "CLI legacy cleanup: explicit stop did not treat --help as a literal name" >&2
      cat cli.log "$cli_calls" >&2
      fail=1
    fi
    if ! "$vm" rm -- --help > cli.log 2>&1 ||
      [ -e "$legacy_root/--help" ] || [ ! -d "$legacy_root/neighbor" ]; then
      echo "CLI legacy cleanup: explicit removal did not remove the literal --help guest" >&2
      cat cli.log >&2
      fail=1
    fi

    echo "== nixarchy vm: invalid escaped paths =="
    export XDG_STATE_HOME="$PWD/invalid-escaped-state"
    mkdir -p "$XDG_STATE_HOME/nixarchy/"{microvm,neighbor}
    : > "$cli_calls"
    for op in stop rm; do
      for name in . .. ../neighbor 'bad/name' "" 'bad+name'; do
        expect_name_error "$op" -- "$name"
      done
    done
    if [ ! -d "$XDG_STATE_HOME/nixarchy/microvm" ] ||
      [ ! -d "$XDG_STATE_HOME/nixarchy/neighbor" ] || [ -s "$cli_calls" ]; then
      echo "CLI escaped paths: a rejected name touched fixture state or reached a runtime command" >&2
      cat "$cli_calls" >&2
      fail=1
    fi
    unset -f nix systemd-run dtach systemctl flock
    unset cli_calls
    export XDG_STATE_HOME=$HOME/.local/state

    # (a) No VMs is an empty array, not the text line.
    got=$($vm list --json 2>&1 || true)
    if ! printf '%s' "$got" | jq -e 'type == "array" and length == 0' > /dev/null 2>&1; then
      echo "(a) 'list --json' with no VMs is not []: $got" >&2
      fail=1
    fi

    # (b) A stopped VM exposes the public fields and has no forwarded agents.
    $vm create sandbox > /dev/null
    keys=$($vm list --json 2>/dev/null | jq -c '[.[0] | keys[]]' 2>/dev/null || echo unparseable)
    if [ "$keys" != '["dir","forwarding","name","owner","running","secrets","shares","template","timing"]' ]; then
      echo "(b) 'list --json' returned unexpected public fields: $keys" >&2
      fail=1
    fi
    if ! $vm list --json | jq -e '.[0] | has("owner") and .owner == null' >/dev/null; then
      echo "(b) an unlabeled VM must report owner=null" >&2
      fail=1
    fi
    if ! $vm list --json | jq -e '.[0].forwarding == []' >/dev/null; then
      echo "(b) a stopped VM must report forwarding=[]" >&2
      fail=1
    fi
    if ! $vm list --json | jq -e '.[0] | has("timing") and .timing == null' > /dev/null; then
      echo "(b) a never-run VM does not read timing=null" >&2
      fail=1
    fi
    if [ "$($vm list --json 2>/dev/null | jq -r '.[0].running' 2>/dev/null)" != false ]; then
      echo "(b) a stopped VM does not read running=false" >&2
      fail=1
    fi
    exec 7>"$vmdir/sandbox/.lock"
    flock -n 7
    if [ "$($vm list --json 2>/dev/null | jq -r '.[0].running' 2>/dev/null)" != true ]; then
      echo "(b) a VM whose lock is held does not read running=true" >&2
      fail=1
    fi

    # (d) set-template: never under a running VM, never onto a missing
    # template, never without a name, and never over volumes unless told.
    if $vm set-template sandbox persistent > sett.log 2>&1; then
      echo "(d) set-template rewrote a running VM's template" >&2
      fail=1
    fi
    exec 7>&-
    if ! $vm set-template sandbox persistent > sett.log 2>&1; then
      echo "(d) set-template refused a stopped VM:" >&2
      cat sett.log >&2
      fail=1
    elif [ "$(cat "$vmdir/sandbox/template")" != persistent ]; then
      echo "(d) set-template succeeded but the template file says $(cat "$vmdir/sandbox/template")" >&2
      fail=1
    fi
    if $vm set-template sandbox no-such-template > /dev/null 2>&1; then
      echo "(d) set-template accepted a template that does not exist" >&2
      fail=1
    fi
    if $vm set-template > /dev/null 2>&1; then
      echo "(d) set-template with no name succeeded" >&2
      fail=1
    fi
    touch "$vmdir/sandbox/home.img"
    if $vm set-template sandbox shell > /dev/null 2>&1; then
      echo "(d) set-template swapped the template under an existing volume" >&2
      fail=1
    fi
    if ! $vm set-template sandbox shell --keep-volumes > sett.log 2>&1; then
      echo "(d) set-template --keep-volumes refused:" >&2
      cat sett.log >&2
      fail=1
    fi
    rm -f "$vmdir/sandbox/home.img"

    # (c) templates --json is the catalogue, name for name; the clone is off here (#2377).
    idx=$(grep -o 'templates=/nix/store/[^ ]*' "$vm" | head -1 | cut -d= -f2)/index.tsv
    if [ "$($vm templates --json 2>/dev/null | jq -r '.[].name' 2>/dev/null)" != "$(cut -f1 "$idx" | grep -vx nixarchy-clone)" ]; then
      echo "(c) 'templates --json' names do not match the catalogue ($idx)" >&2
      fail=1
    fi
    if [ "$($vm templates --json 2>/dev/null | jq -c '[.[0] | keys[]]' 2>/dev/null)" != '["label","name","note"]' ]; then
      echo "(c) 'templates --json' entries are not {name, label, note}" >&2
      fail=1
    fi

    # (e) run --detach builds here, hands the launch to a user unit wrapped in
    # dtach, and returns only once that unit holds the VM's lock. The stub
    # unit runs its command in the background, so the wait is real.
    systemd-run() {
      echo "$*" > "$T/systemd-run.args"
      while [ "$1" != -- ]; do shift; done
      shift
      shift # the dtach binary
      dtach "$@" 9>&- > "$T/detached.log" 2>&1 &
      echo $! > "$T/detached.pid"
    }
    dtach() {
      case "$1" in
        # Like the service manager, start the child without the stub shell's saved descriptors.
        -N) shift 3; exec "$@" ;;
        -a) echo "$*" > "$T/dtach-attach.args" ;;
      esac
    }
    export -f systemd-run dtach
    echo "== nixarchy vm: bounded stop (#2121) =="
    (
      export XDG_STATE_HOME="$PWD/stop-state"
      root=$XDG_STATE_HOME/nixarchy/microvm
      # A guest whose first $ignore power-offs are lost: each lost call hangs.
      seed_stop() {
        mkdir -p "$root/$1/current/bin"
        printf 'shell\n' > "$root/$1/template"
        printf '%s\n' "$2" > "$root/$1/ignore"
        cat > "$root/$1/current/bin/microvm-shutdown" <<'SHUTDOWN'
    #!${pkgs.bash}/bin/bash
    echo call >> calls
    [ "$(wc -l < calls)" -gt "$(cat ignore)" ] || exec sleep 600
    SHUTDOWN
        chmod +x "$root/$1/current/bin/microvm-shutdown"
      }
      calls() { wc -l < "$root/$1/calls"; }
      # The watchdog is the check's, not the CLI's: 124 means stop hung.
      timed() { local t0=$SECONDS; timeout 30 "$@" > stop.log 2>&1; rc=$?; took=$((SECONDS - t0)); }

      seed_stop lost 1
      NIXARCHY_VM_STOP_RESEND=1 timed "$vm" stop lost
      if [ "$rc" != 0 ] || [ "$(calls lost)" != 2 ]; then
        echo "bounded stop: a lost first power-off was not resent (rc=$rc, calls=$(calls lost))" >&2
        cat stop.log >&2; fail=1
      fi

      # A helper may exit 0 before the runner creates its control socket.
      seed_stop early 0
      cat > "$root/early/current/bin/microvm-shutdown" <<'EARLY'
    #!${pkgs.bash}/bin/bash
    echo call >> calls
    [ "$(wc -l < calls)" -lt 2 ] || touch runner-exit
    EARLY
      flock "$root/early/.lock" bash -c '
        touch "$1/runner-ready"
        for _ in {1..600}; do
          [[ ! -e "$1/runner-exit" ]] || exit 0
          sleep 0.05
        done
      ' bash "$root/early" &
      runner=$!
      for _ in {1..100}; do [ -e "$root/early/runner-ready" ] && break; sleep 0.02; done
      [ -e "$root/early/runner-ready" ] || exit 1
      NIXARCHY_VM_STOP_TIMEOUT=4 NIXARCHY_VM_STOP_RESEND=1 timed "$vm" stop early
      if [ "$rc" != 0 ] || [ "$(calls early)" != 2 ] || [ ! -e "$root/early/runner-exit" ]; then
        echo "bounded stop: helper success before the runner exited was accepted (rc=$rc)" >&2
        cat stop.log >&2; fail=1
      fi
      touch "$root/early/runner-exit"
      wait "$runner"

      seed_stop stuck 99
      exec 7>"$root/stuck/.lock"
      flock -n 7 || exit 1
      NIXARCHY_VM_STOP_TIMEOUT=3 NIXARCHY_VM_STOP_RESEND=1 timed "$vm" stop stuck
      exec 7>&-
      if [ "$rc" != 1 ] || [ "$took" -lt 2 ] || [ "$took" -gt 10 ] ||
        ! grep -qF "'stuck' did not stop within 3s; 'nixarchy vm stop --force stuck'" stop.log; then
        echo "bounded stop: a guest that never stops did not fail at the limit (rc=$rc, took=''${took}s)" >&2
        cat stop.log >&2; fail=1
      fi

      # A helper that fails outright is reported at once, not resent.
      seed_stop broken 0
      printf '%s\n' '#!${pkgs.bash}/bin/bash' 'echo call >> calls' 'exit 3' > "$root/broken/current/bin/microvm-shutdown"
      NIXARCHY_VM_STOP_RESEND=1 timed "$vm" stop broken
      if [ "$rc" != 3 ] || [ "$(calls broken)" != 1 ] || [ "$took" -gt 2 ]; then
        echo "bounded stop: a failing helper was resent or masked (rc=$rc, calls=$(calls broken))" >&2
        fail=1
      fi

      # Invalid settings fall back to the defaults, each shown by a minimum.
      seed_stop badlimit 99
      NIXARCHY_VM_STOP_TIMEOUT=abc NIXARCHY_VM_STOP_RESEND=1 timeout 5 "$vm" stop badlimit > /dev/null 2>&1
      if [ "$?" != 124 ]; then
        echo "bounded stop: an invalid timeout did not fall back to the 60s default" >&2; fail=1
      fi
      seed_stop badresend 1
      exec 7>"$root/badresend/.lock"
      flock -n 7 || exit 1
      NIXARCHY_VM_STOP_TIMEOUT=3 NIXARCHY_VM_STOP_RESEND=abc timed "$vm" stop badresend
      exec 7>&-
      if [ "$rc" != 1 ] || [ "$(calls badresend)" != 1 ]; then
        echo "bounded stop: an invalid resend interval did not fall back to the 10s default (rc=$rc)" >&2; fail=1
      fi

      # --force: QMP quit on nixos.sock, then wait for the socket to close.
      seed_stop force 0
      ( cd "$root/force" && exec socat UNIX-LISTEN:nixos.sock OPEN:qmp.log,creat,append ) &
      listener=$!
      for _ in $(seq 50); do [ -S "$root/force/nixos.sock" ] && break; sleep 0.1; done
      timed "$vm" stop --force force
      # Never block on a listener a regression left waiting in accept().
      kill "$listener" 2> /dev/null; wait "$listener" 2> /dev/null || true
      if [ "$rc" != 0 ] || [ "$(calls force 2> /dev/null || echo 0)" != 0 ] ||
        ! grep -q '"qmp_capabilities"' "$root/force/qmp.log" ||
        [ "$(grep -o '"execute":"[a-z_]*"' "$root/force/qmp.log" | tail -1)" != '"execute":"quit"' ]; then
        echo "bounded stop: --force did not send QMP quit, or ran the graceful path (rc=$rc)" >&2
        cat stop.log "$root/force/qmp.log" >&2; fail=1
      fi

      # A QEMU that never closes its socket: --force gives up at its own limit.
      seed_stop forcestuck 0
      ( cd "$root/forcestuck" && exec socat UNIX-LISTEN:nixos.sock,fork OPEN:/dev/null ) &
      listener=$!
      for _ in $(seq 50); do [ -S "$root/forcestuck/nixos.sock" ] && break; sleep 0.1; done
      NIXARCHY_VM_STOP_TIMEOUT=2 timed "$vm" stop --force forcestuck
      kill "$listener" 2> /dev/null; wait "$listener" 2> /dev/null || true
      if [ "$rc" != 1 ] || ! grep -qF "'forcestuck' did not quit within 2s" stop.log; then
        echo "bounded stop: --force on a socket that stays up did not fail (rc=$rc)" >&2
        cat stop.log >&2; fail=1
      fi

      # Not running and no socket: nothing to do. Running and no socket: refused.
      seed_stop forcegone 0
      timed "$vm" stop --force forcegone
      if [ "$rc" != 0 ]; then
        echo "bounded stop: --force on a stopped VM failed (rc=$rc)" >&2; cat stop.log >&2; fail=1
      fi
      seed_stop forceunknown 0
      exec 7> "$root/forceunknown/.lock"
      flock -n 7
      timed "$vm" stop --force forceunknown 7>&-
      exec 7>&-
      if [ "$rc" != 1 ] || ! grep -qF "'forceunknown' has no QEMU control socket" stop.log; then
        echo "bounded stop: --force reported a running VM without a socket as stopped (rc=$rc)" >&2
        cat stop.log >&2; fail=1
      fi

      # `stop -- --force` still names a legacy VM, gracefully.
      seed_stop --force 0
      timed "$vm" stop -- --force
      if [ "$rc" != 0 ] || [ "$(calls --force)" != 1 ]; then
        echo "bounded stop: 'stop -- --force' did not stop the VM named --force (rc=$rc)" >&2
        cat stop.log >&2; fail=1
      fi
      exit "$fail"
    ) || fail=1

    echo "== nixarchy vm: prebuilt runner and timings (#2088) =="
    kvm_vm=${prebuiltVm "kvm"}/bin/nixarchy-vm
    tcg_vm=${prebuiltVm "tcg"}/bin/nixarchy-vm
    norev_vm=${prebuiltVmNoRev}/bin/nixarchy-vm
    unfree_vm=${prebuiltVmUnfree}/bin/nixarchy-vm
    unfree_runner=${stubRunnerUnfree}
    pinned=github:olafkfreund/nixarchy/${dirtyRev}#microvm-shell
    store_runner=${stubRunner}
    unset NIXPKGS_ALLOW_UNFREE

    check_calls() {
      local fixture=$1
      shift
      if ! diff -u --label "$fixture expected nix calls" <(printf '%s\n' "$@") "$calls"; then
        fail=1
      fi
    }
    check_timing() {
      if ! jq -e --arg source "$2" --arg start_type "$3" '
        .source == $source and (.build_ms | type) == "number"
        and has("start_ms") and (.start_ms | type) == $start_type
        and (.at | type) == "number"
      ' "$vmdir/$1/timing" > /dev/null; then
        echo "$1: expected $2 timing with numeric build_ms and $3 start_ms" >&2
        fail=1
      fi
    }

    : > "$calls"
    "$kvm_vm" create prebuilt > /dev/null
    if ! "$kvm_vm" run --detach prebuilt > prebuilt.log 2>&1; then
      cat prebuilt.log >&2
      fail=1
    fi
    check_calls prebuilt "build $store_runner --out-link $vmdir/prebuilt/current"
    if [ "$(readlink -f "$vmdir/prebuilt/current")" != "$store_runner" ]; then
      echo "prebuilt: current does not point at the requested runner" >&2
      fail=1
    fi
    check_timing prebuilt prebuilt number
    if ! "$kvm_vm" list --json | jq -e --slurpfile timing "$vmdir/prebuilt/timing" '
      any(.[]; .name == "prebuilt" and .timing == $timing[0])
    ' > /dev/null; then
      echo "prebuilt: list --json did not return the recorded timing" >&2
      fail=1
    fi
    if [ -s "$T/detached.pid" ]; then
      pkill -P "$(cat "$T/detached.pid")" 2>/dev/null || true
      kill "$(cat "$T/detached.pid")" 2>/dev/null || true
    fi

    : > "$calls"
    "$tcg_vm" create software > /dev/null
    STUB_RUN_SECONDS=0 "$tcg_vm" run software || fail=1
    check_calls software "build $pinned-tcg --out-link $vmdir/software/current"
    check_timing software flake null

    : > "$calls"
    "$norev_vm" create dirtytree > /dev/null
    STUB_RUN_SECONDS=0 "$norev_vm" run dirtytree || fail=1
    check_calls dirtytree "build $pinned --out-link $vmdir/dirtytree/current"
    check_timing dirtytree flake null

    : > "$calls"
    "$kvm_vm" create unfree > /dev/null
    NIXPKGS_ALLOW_UNFREE=1 STUB_RUN_SECONDS=0 "$kvm_vm" run unfree || fail=1
    check_calls unfree "build --impure $pinned --out-link $vmdir/unfree/current"
    check_timing unfree flake null

    : > "$calls"
    "$unfree_vm" create unfree-prebuilt > /dev/null
    NIXPKGS_ALLOW_UNFREE=1 STUB_RUN_SECONDS=0 "$unfree_vm" run unfree-prebuilt || fail=1
    check_calls unfree-prebuilt "build $unfree_runner --out-link $vmdir/unfree-prebuilt/current"
    check_timing unfree-prebuilt prebuilt null

    : > "$calls"
    "$kvm_vm" create fallback > /dev/null
    STUB_BUILD_FAILURE=store STUB_RUN_SECONDS=0 "$kvm_vm" run fallback || fail=1
    check_calls fallback "build $store_runner --out-link $vmdir/fallback/current" \
      "build $pinned --out-link $vmdir/fallback/current"
    check_timing fallback flake null

    "$kvm_vm" create failed-build > /dev/null
    STUB_RUN_SECONDS=0 "$kvm_vm" run failed-build || fail=1
    check_timing failed-build prebuilt null
    failed_vm=$vmdir/failed-build
    jq '.at = 1' "$failed_vm/timing" > earlier-timing
    cp earlier-timing "$failed_vm/timing"
    rm -f "$failed_vm/run.marker" "$T/systemd-run.args"
    : > "$calls"
    if STUB_BUILD_FAILURE=all STUB_RUN_SECONDS=0 "$kvm_vm" run --detach failed-build > failed-build.log 2>&1; then
      echo "failed-build: run --detach succeeded after all builds failed" >&2
      fail=1
    fi
    check_calls failed-build "build $store_runner --out-link $failed_vm/current" \
      "build $pinned --out-link $failed_vm/current" \
      "build github:olafkfreund/nixarchy/main#microvm-shell --out-link $failed_vm/current"
    if [ -e "$T/systemd-run.args" ] || [ -e "$failed_vm/run.marker" ]; then
      echo "failed-build: attempted to launch after all builds failed" >&2
      fail=1
    fi
    if ! cmp earlier-timing "$failed_vm/timing"; then
      echo "failed-build: changed earlier timing after all builds failed" >&2
      fail=1
    fi

    echo "== nixarchy vm: a later start reuses the built runner (#2404) =="
    reuse_vm=${reuseVm { }}/bin/nixarchy-vm
    reuse_dir=$vmdir/reuse
    export STUB_RUN_SECONDS=0
    expect_runner() {
      if [ "$(readlink "$vmdir/$2/current")" != "$3" ]; then
        echo "$1: current is not the runner this start should use" >&2
        fail=1
      fi
    }
    start_pinned() {
      : > "$calls"
      STUB_FLAKE_RUNNER=$store_runner "$reuse_vm" run "$1" || fail=1
    }

    "$reuse_vm" create reuse > /dev/null
    start_pinned reuse
    check_calls reuse-first "build $pinned --out-link $reuse_dir/current"
    check_timing reuse flake null
    : > "$calls"
    if ! STUB_BUILD_FAILURE=all "$reuse_vm" run reuse || [ -s "$calls" ]; then
      echo "reuse: a second start of an unchanged VM ran nix:" >&2
      cat "$calls" >&2
      fail=1
    fi
    check_timing reuse reused null
    expect_runner reuse reuse "$store_runner"

    # Each of these starts from a saved runner and must build its own, and the
    # next ordinary start must not take what it left behind.
    not_reused() {
      local label=$1 expected=$2
      shift 2
      start_pinned reuse
      : > "$calls"
      STUB_FLAKE_RUNNER=$unfree_runner "$@" run reuse || fail=1
      check_calls "$label" "build $expected --out-link $reuse_dir/current"
      expect_runner "$label" reuse "$unfree_runner"
      start_pinned reuse
      check_calls "after $label" "build $pinned --out-link $reuse_dir/current"
      expect_runner "after $label" reuse "$store_runner"
    }
    not_reused other-commit "github:olafkfreund/nixarchy/${otherRev}#microvm-shell" \
      ${reuseVm { self.rev = otherRev; }}/bin/nixarchy-vm
    not_reused other-system "$pinned" ${reuseVm { stdenv = otherSystemStdenv; }}/bin/nixarchy-vm
    not_reused tcg "$pinned-tcg" ${reuseVm { variantForTest = "tcg"; }}/bin/nixarchy-vm
    not_reused dirty-tree "$pinned" ${reuseVm { self.dirtyRev = "${dirtyRev}-dirty"; }}/bin/nixarchy-vm
    not_reused unfree "--impure $pinned" env NIXPKGS_ALLOW_UNFREE=1 "$reuse_vm"

    # An unfree run does reuse an unfree runner: some hosts always set it.
    export NIXPKGS_ALLOW_UNFREE=1
    "$reuse_vm" create reuse-unfree > /dev/null
    start_pinned reuse-unfree
    check_calls reuse-unfree "build --impure $pinned --out-link $vmdir/reuse-unfree/current"
    : > "$calls"
    if ! STUB_BUILD_FAILURE=all "$reuse_vm" run reuse-unfree || [ -s "$calls" ]; then
      echo "reuse-unfree: a second unfree start of an unchanged VM ran nix:" >&2
      cat "$calls" >&2
      fail=1
    fi
    check_timing reuse-unfree reused null
    # nixpkgs allows unfree for 1 only, so 0 is another runner.
    NIXPKGS_ALLOW_UNFREE=0 start_pinned reuse-unfree
    check_calls unfree-off "build --impure $pinned --out-link $vmdir/reuse-unfree/current"
    unset NIXPKGS_ALLOW_UNFREE

    start_pinned reuse
    "$reuse_vm" set-template reuse python > /dev/null
    start_pinned reuse
    check_calls other-template "build ''${pinned%shell}python --out-link $reuse_dir/current"

    # main stood in for the pin: the next start must try the pin again.
    "$reuse_vm" create reuse-main > /dev/null
    : > "$calls"
    STUB_BUILD_FAILURE=pin STUB_FLAKE_RUNNER=$unfree_runner "$reuse_vm" run reuse-main || fail=1
    check_calls main-fallback "build $pinned --out-link $vmdir/reuse-main/current" \
      "build github:olafkfreund/nixarchy/main#microvm-shell --out-link $vmdir/reuse-main/current"
    start_pinned reuse-main
    check_calls after-main-fallback "build $pinned --out-link $vmdir/reuse-main/current"
    expect_runner after-main-fallback reuse-main "$store_runner"

    # A checkout changes without its path changing. Only the build matters
    # here: the clone's own launch steps are tests/microvm-mutations.sh's.
    mkdir -p checkout "$HOME/.config/ai-mirror"
    touch checkout/flake.nix
    echo '{"chromeProfile":"Default","extraLogins":[]}' > "$HOME/.config/ai-mirror/test-desktop.json"
    "$reuse_vm" create reuse-checkout --template nixarchy-clone --checkout "$PWD/checkout" > /dev/null
    for _ in first second; do
      : > "$calls"
      "$reuse_vm" run reuse-checkout > checkout.log 2>&1 || true
      check_calls checkout \
        "build $PWD/checkout#microvm-nixarchy-clone --out-link $vmdir/reuse-checkout/current"
    done
    rm "$HOME/.config/ai-mirror/test-desktop.json"

    # A saved runner that cannot be run is built again.
    rm "$vmdir/reuse-main/current"
    start_pinned reuse-main
    check_calls missing-runner "build $pinned --out-link $vmdir/reuse-main/current"

    # Whatever sits at the record's path is replaced, never opened.
    rm "$vmdir/reuse-main/built"
    mkfifo "$vmdir/reuse-main/built"
    if ! STUB_FLAKE_RUNNER=$store_runner timeout 20 "$reuse_vm" run reuse-main ||
      [ ! -f "$vmdir/reuse-main/built" ]; then
      echo "odd-record: a record that is not a file blocked the start" >&2
      fail=1
    fi
    unset STUB_RUN_SECONDS

    echo "== nixarchy vm: host profiles (#2028) =="
    (
      set -eu
      export STUB_RUN_SECONDS=0
      # The build sandbox has no daemon. Record the exact GC-root request.
      nix-store() {
        echo "$*" >> "$calls"
        [[ $# == 4 && $1 == --realise && $3 == --add-root && $4 == /*/current ]] || return 1
        case "''${STUB_ROOT_FAILURE:-}" in
          fail) return 1 ;;
          stale) return 0 ;;
        esac
        ln -sfnT -- "$2" "$4"
      }
      export -f nix-store
      "$kvm_vm" templates --json | jq -e '
        any(.[]; . == {name:"twin", label:"twin", note:"Host profile"}) and any(.[]; .name == "shell")
      ' >/dev/null
      "$kvm_vm" templates > rows
      grep -A1 -E '^  twin +twin$' rows | grep -F 'Host profile'
      "$kvm_vm" create prof --template twin
      profdir=$vmdir/prof
      for variant in kvm tcg; do
        cli=$kvm_vm runner=$store_runner marker="stub guest running"
        if [[ $variant == tcg ]]; then
          cli=$tcg_vm runner=$unfree_runner marker="second stub running"
        fi
        : > "$calls"
        "$cli" run prof
        [[ $(cat "$calls") == "--realise $runner --add-root $profdir/current" ]]
        [[ $(readlink "$profdir/current") == "$runner" && $(cat "$profdir/run.marker") == "$marker" ]]
      done

      # A previously successful current is still present throughout these refusals.
      rm "$profdir/run.marker"
      for profile in fast broken twin; do
        "$kvm_vm" set-template prof "$profile"
        cli=$kvm_vm
        case "$profile" in
          fast) cli=$tcg_vm ;;
          twin) cli=$norev_vm ;; # This package sees no host registry.
        esac
        : > "$calls"
        if "$cli" run prof > refusal 2>&1; then exit 1; fi
        grep -F "'$profile'" refusal
        [[ ! -s $calls && ! -e $profdir/run.marker ]]
      done
      for failure in stale fail; do
        # Even a matching old link cannot excuse a failed GC-root registration.
        if [[ $failure == fail ]]; then ln -sfnT "$store_runner" "$profdir/current"; fi
        : > "$calls"
        if STUB_ROOT_FAILURE=$failure "$kvm_vm" run prof > refusal 2>&1; then exit 1; fi
        grep -F "profile 'twin'" refusal
        [[ $(cat "$calls") == "--realise $store_runner --add-root $profdir/current" && ! -e $profdir/run.marker ]]
      done

      # Try another run after registration, while the detached parent hands off.
      systemd-run() {
        if "$kvm_vm" run prof > "$T/profile-contender" 2>&1; then return 1; fi
        grep -q 'already running' "$T/profile-contender" || return 1
        while [[ $1 != -- ]]; do shift; done
        shift 2
        dtach "$@" 9>&- > "$T/profile-detached" 2>&1 &
      }
      export kvm_vm
      export -f systemd-run
      : > "$calls"
      STUB_RUN_SECONDS=2 "$kvm_vm" run --detach prof
      for _ in $(seq 1 50); do [[ -s $profdir/run.marker ]] && break; sleep 0.1; done
      [[ $(cat "$profdir/run.marker") == "stub guest running" ]]
      [[ $(readlink "$profdir/current") == "$store_runner" ]]
      [[ $(cat "$calls") == "--realise $store_runner --add-root $profdir/current" ]]
    )

    $vm create detached > /dev/null
    if ! $vm run --detach detached > detach.log 2>&1; then
      echo "(e) 'run --detach' failed:" >&2
      cat detach.log >&2
      fail=1
    fi
    if [ "$($vm list --json 2>/dev/null | jq -r '.[] | select(.name == "detached") | .running' 2>/dev/null)" != true ]; then
      echo "(e) 'run --detach' returned, and the stub saw no lock taken" >&2
      fail=1
    fi
    if ! grep -q 'nixarchy-vm-detached' "$T/systemd-run.args" 2>/dev/null; then
      echo "(e) the user unit is not named nixarchy-vm-detached: $(cat "$T/systemd-run.args" 2>/dev/null)" >&2
      fail=1
    fi
    if [ -s "$T/detached.pid" ]; then
      pkill -P "$(cat "$T/detached.pid")" 2>/dev/null || true
      kill "$(cat "$T/detached.pid")" 2>/dev/null || true
    fi

    # (f) A unit that never takes the lock is a failure, and says where to look.
    systemd-run() { echo "$*" > "$T/systemd-run.args"; }
    export -f systemd-run
    $vm create neverup > /dev/null
    if NIXARCHY_VM_DETACH_TIMEOUT=2 $vm run --detach neverup > neverup.log 2>&1; then
      echo "(f) 'run --detach' exited 0 where 1 was expected: the unit never started" >&2
      fail=1
    elif ! grep -q 'journalctl --user -u nixarchy-vm-neverup' neverup.log; then
      echo "(f) the timeout does not name the unit's journal:" >&2
      cat neverup.log >&2
      fail=1
    fi

    # (g) console: refuses without a socket, attaches to it when there is one.
    $vm create quiet > /dev/null
    if $vm console quiet > con.log 2>&1; then
      echo "(g) 'console' succeeded on a VM that was never detached" >&2
      fail=1
    fi
    python3 -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$vmdir/quiet/console.sock"
    rm -f "$T/dtach-attach.args"
    $vm console quiet > con.log 2>&1 || true
    if ! grep -qF -- "-a $vmdir/quiet/console.sock -e ^]" "$T/dtach-attach.args" 2>/dev/null; then
      echo "(g) 'console' did not attach with dtach -a <sock> -e ^]: $(cat "$T/dtach-attach.args" 2>/dev/null)" >&2
      fail=1
    fi
    unset -f systemd-run dtach

    # (i), (j): a detached run's build is not a window. The first review of
    # #784 (codex, on the agent bus) found detach building with the lock
    # free: `rm` in that window deleted the VM mid-build, and a second
    # detach passed the status check and unlinked the first one's socket.
    # A nix that blocks mid-build, until told, makes both deterministic.
    mkdir -p bin4
    cat > bin4/nix <<STUB4
    #!${pkgs.bash}/bin/bash
    touch "$T/building"
    while [ ! -e "$T/release" ]; do sleep 0.1; done
    exec $PWD/bin/nix "\$@"
    STUB4
    chmod +x bin4/nix
    systemd-run() {
      while [ "$1" != -- ]; do shift; done
      shift 2
      dtach "$@" 9>&- > "$T/racer.log" 2>&1 &
      echo $! > "$T/racer.pid"
    }
    dtach() { [ "$1" = -N ] && { shift 3; exec "$@"; }; }
    export -f systemd-run dtach
    $vm create racer > /dev/null
    rm -f "$T/building" "$T/release"
    ( PATH="$PWD/bin4:$PATH" $vm run --detach racer > racer-detach.log 2>&1; echo $? > racer.status ) &
    racer=$!
    for _ in $(seq 1 100); do [ -e "$T/building" ] && break; sleep 0.1; done
    if $vm rm racer > racer-rm.log 2>&1; then
      echo "(i) 'rm' deleted a VM while its detached run was still building:" >&2
      cat racer-rm.log >&2
      fail=1
    fi
    if timeout 10 env PATH="$PWD/bin4:$PATH" $vm run --detach racer > racer-second.log 2>&1; then
      echo "(j) a second 'run --detach' of a VM already detaching was not refused" >&2
      fail=1
    elif ! grep -q 'already running' racer-second.log; then
      echo "(j) a second 'run --detach' did not refuse as 'already running' (it built, or hung):" >&2
      cat racer-second.log >&2
      fail=1
    fi
    touch "$T/release"
    wait "$racer" 2>/dev/null || true
    if [ -s "$T/racer.pid" ]; then
      pkill -P "$(cat "$T/racer.pid")" 2>/dev/null || true
      kill "$(cat "$T/racer.pid")" 2>/dev/null || true
    fi
    unset -f systemd-run dtach

    # (k) The handoff gap: detach has let go of the lock, and the unit has
    # not taken it yet. The unit being up is what keeps `rm` and a second
    # run out then.
    # A fresh VM, lock provably free, so only the unit can make it refuse.
    $vm create gap > /dev/null
    exec 6>"$vmdir/gap/.lock"
    if ! flock -n 6; then
      echo "(k) the fixture is wrong: gap's lock is already held" >&2
      fail=1
    fi
    exec 6>&-
    systemctl() { [ "$*" = "--user is-active nixarchy-vm-gap" ] && echo activating; }
    export -f systemctl
    if $vm rm gap > /dev/null 2>&1; then
      echo "(k) 'rm' deleted a VM whose detached unit was still activating" >&2
      fail=1
    fi
    if timeout 10 $vm run gap > /dev/null 2>&1 || [ -e "$vmdir/gap/current" ]; then
      echo "(k) 'run' started a VM whose detached unit was still activating" >&2
      fail=1
    fi
    unset -f systemctl

    # (h) The plugin reads what this CLI can do from `help` alone, with these
    # three patterns (nixarchy-microvm Model.js:973-975 at 481e6c5). A help
    # line reworded is a feature silently switched off in the panel.
    help=$($vm help)
    grep -qE '\brun\b.*--detach' <<<"$help" ||
      { echo "(h) vmDetach pattern no longer matches 'nixarchy vm help'" >&2; fail=1; }
    grep -qE '\bvm console\b' <<<"$help" ||
      { echo "(h) vmConsole pattern no longer matches 'nixarchy vm help'" >&2; fail=1; }
    grep -qE '\bset-template\b' <<<"$help" ||
      { echo "(h) vmSetTemplate pattern no longer matches 'nixarchy vm help'" >&2; fail=1; }

    python3 - "$vm" "$sandboxSkill" "$help" <<'PY' || fail=1
    import re
    import subprocess
    import sys
    from pathlib import Path

    vm, skill_path, help_text = sys.argv[1:]
    commands = sorted(set(re.findall(
        r"^[ \t]+nixarchy vm ([a-z][a-z0-9-]*)(?=[ \t]|$)", help_text, re.M
    )))
    if not commands:
        sys.exit("(h) nixarchy vm help listed no commands for microvm-sandbox")

    # Only fenced blocks and inline code can document a command or flag.
    code = re.finditer(
        r"^ {0,3}(?P<fence>`{3,}|~{3,})[^\n]*\n(?P<block>.*?)^ {0,3}(?P=fence)[ \t]*$"
        r"|(?<!`)(?P<ticks>`+)(?!`)(?P<span>.+?)(?<!`)(?P=ticks)(?!`)",
        Path(skill_path).read_text(encoding="utf-8"),
        re.M | re.S,
    )
    examples = "\n".join(match["block"] or match["span"] or "" for match in code)
    documented_commands = set(re.findall(
        r"(?<![^\s(;|&])nixarchy[ \t]+vm[ \t]+([a-z][a-z0-9-]*)(?=[\s);|&]|$)", examples
    ))
    token_separator = r"[\s\[\]()|;&=]+"
    flag_pattern = r"--(?:[a-zA-Z0-9][\w-]*)?|-[a-zA-Z0-9]"
    documented_tokens = set(re.split(token_separator, examples))

    errors = []
    for flag in ("--ssh-agent", "--gpg-agent"):
        if not re.search(r"nixarchy vm run [^\n]*" + flag + r"(?=\s|$)", examples):
            errors.append(f"microvm-sandbox is missing a run example with {flag}")
        if flag not in subprocess.check_output([vm, "run", "--help"], text=True).split("<name>")[0]:
            errors.append(f"run --help is missing {flag}")
    for command in commands:
        if command not in documented_commands:
            errors.append(f"microvm-sandbox is missing a code example for 'nixarchy vm {command}'")

        subhelp = subprocess.check_output([vm, command, "--help"], text=True)
        usage = re.search(rf"^usage: nixarchy vm {command}(?:[ \t]+(.*))?$", subhelp, re.M)
        if usage is None:
            errors.append(f"'nixarchy vm {command} --help' did not print subcommand usage")
            continue
        usage_tokens = set(re.split(token_separator, usage[1] or ""))
        if command in ("stop", "rm") and "--" in usage_tokens and not re.search(
            rf"nixarchy[ \t]+vm[ \t]+{command}[ \t]+--(?=[ \t]|$)", examples
        ):
            errors.append(f"microvm-sandbox is missing a legacy 'nixarchy vm {command} --' example")
        for token in sorted(usage_tokens - documented_tokens - {"--"}):
            if re.fullmatch(flag_pattern, token):
                errors.append(f"microvm-sandbox is missing flag '{token}' in code for 'nixarchy vm {command}'")

    if "exec" in commands and not re.search(r"nixarchy[ \t]+vm[ \t]+exec[ \t]+[^\n]+[ \t]--[ \t]+\S", examples):
        errors.append("microvm-sandbox is missing an exec example with the program after --")
    if errors:
        sys.exit("\n".join(f"(h) {error}" for error in errors))
    PY

    ${pkgs.python3}/bin/python3 -I ${./microvm-agent-forwarding.py} \
      --helper ${nixarchyVm.agentForwarding} --vm ${nixarchyVm}/bin/nixarchy-vm
    ${pkgs.python3}/bin/python3 -IB ${./microvm-commands.py} --helper ${../pkgs/microvm-commands.py}
    python3 ${./microvm-secrets.py} ${nixarchyVm}/bin/nixarchy-vm
    bash ${./microvm-mutations.sh} ${nixarchyVm}/bin/nixarchy-vm

    [ "$fail" -eq 0 ] || exit 1
    echo "every template's runner is qemu, shares the host store read-only," \
         "uses user networking, and preserves KVM/TCG parity outside the scoped serial drop-in --" \
         "and nixarchy-vm launches it with an out-link, under a flock."
    touch $out
  ''
