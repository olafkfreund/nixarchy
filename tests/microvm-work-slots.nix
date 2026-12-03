{
  inputs,
  pkgs,
  mkMicrovm,
}:
let
  inherit (pkgs.stdenv.hostPlatform) system;
  vm = inputs.self.packages.${system}.nixarchy-vm;
  templates = import ../data/microvm-templates.nix;
  python = "${pkgs.python3}/bin/python3";
  checkBytes = pkgs.writeText "guest-secret-bytes.py" ''
    import hashlib
    import os
    import sys
    from pathlib import Path

    assert os.geteuid() == 1000
    mount = Path("/run/nixarchy-secrets")
    assert sorted(p.name for p in mount.iterdir()) == ["EMPTY", "SCOPED"]
    for name in ("EMPTY", "SCOPED"):
        value = (os.environb[name.encode()] if sys.argv[1] == "environment"
                 else (mount / name).read_bytes())
        expected = Path("/mnt/host", name + ".sha256").read_text().strip()
        if hashlib.sha256(value).hexdigest() != expected:
            sys.exit("unexpected " + sys.argv[1] + " digest")
  '';
  rootWrite = pkgs.writeText "guest-secret-readonly.py" ''
    import errno
    import os

    assert os.geteuid() == 0
    path = "/run/nixarchy-secrets/SCOPED"
    assert os.path.isfile(path), "existing fixture value missing"
    try:
        fd = os.open(path, os.O_WRONLY)
    except OSError as error:
        assert error.errno == errno.EROFS, "write failed without EROFS"
    else:
        os.close(fd)
        raise SystemExit("secret write opened successfully")
  '';
  runner =
    name:
    let
      agent = name == "agent";
    in
    mkMicrovm {
      inherit system;
      template = templates.${name}.module;
      modules = [
        ../modules/microvm/work-slots.nix
        {
          microvm = {
            mem = 1024;
            cpu = "max";
            qemu.machineOpts = {
              accel = "tcg";
              acpi = "on";
              "mem-merge" = "on";
              pcie = "on";
              pit = "on";
              pic = "on";
              rtc = "on";
              usb = "off";
            };
          };

          # A tag no device offers; QEMU's work0 device and its daemon stay.
          fileSystems."/mnt/.work/0".device = pkgs.lib.mkIf (!agent) (
            pkgs.lib.mkForce "nixarchy-no-such-tag"
          );
          networking.hosts = pkgs.lib.optionalAttrs agent {
            "192.0.2.2" = [
              "allowed.test"
              "denied.test"
            ];
          };
          boot.kernelModules = pkgs.lib.optional agent "veth";
          systemd.services.fixture-http = pkgs.lib.mkIf agent {
            path = [ pkgs.iproute2 ];
            script = ''
              set -eu
              ip netns add endpoint
              ip link add fixture type veth peer name server netns endpoint
              ip addr add 192.0.2.1/30 dev fixture
              ip link set fixture up
              ip -n endpoint addr add 192.0.2.2/30 dev server
              ip -n endpoint link set server up
              mkdir /run/fixture-http
              echo reached > /run/fixture-http/proof
              exec ip netns exec endpoint ${python} -m http.server 80 --bind 192.0.2.2 --directory /run/fixture-http
            '';
          };

          systemd.services.work-slot-probe = {
            wantedBy = [ "multi-user.target" ];
            requires = pkgs.lib.optional agent "fixture-http.service";
            after = [
              "nixarchy-work-mounts.service"
            ]
            ++ pkgs.lib.optionals agent [
              "fixture-http.service"
              "tinyproxy.service"
              "nftables.service"
            ];
            path = [
              pkgs.util-linux
              pkgs.curl
            ];
            serviceConfig = {
              Type = "oneshot";
              User = "dev";
              ExecStartPre = "+${pkgs.writeShellScript "root-probe" ''
                set -eu
                if [ "$(cat /mnt/host/hostname)" = labeled ]; then
                  test ! -e /mnt/host/outside
                  if touch /mnt/host/injected; then exit 1; fi
                  exit 0
                fi
                ${python} ${rootWrite}
                ${pkgs.lib.optionalString agent ''
                  ${pkgs.nftables}/bin/nft list chain inet nixarchy-agent output | grep 'policy drop' >/dev/null
                ''}
              ''}";
              StandardOutput = "journal+console";
              ExecStopPost = "+${pkgs.systemd}/bin/systemctl --no-block poweroff";
            };
            script = ''
              set -eu
              if [ "$(cat /mnt/host/hostname)" = labeled ]; then
                test "$(cat /srv/writable/marker)" = inside
                test ! -e /srv/writable/outside
                echo guest-write > /srv/writable/outside
                exit 0
              fi
              test "$(findmnt -n -M /run/nixarchy-secrets -o SOURCE)" = secrets
              test "$(findmnt -n -M /run/nixarchy-secrets -o FSTYPE)" = virtiofs
              findmnt -n -M /run/nixarchy-secrets -O ro >/dev/null
              ${python} ${checkBytes} mount
              /run/current-system/sw/bin/nixarchy-secrets-shell -c 'exec ${python} ${checkBytes} environment'
              test ! -e /tmp/interpreted
              for share in /mnt/host /srv/share ${pkgs.lib.optionalString (!agent) "/srv/writable"}; do
                for owner in shell agent; do
                  for location in stored snapshot; do
                    link="$share/private-$owner-$location"
                    test -L "$link"
                    test ! -e "$link"
                  done
                done
              done
              ${pkgs.lib.optionalString (!agent) ''
                # Slot 0 really failed, and the later shares mounted anyway (#2024).
                systemctl is-failed --quiet 'mnt-.work-0.mount'
                ! mountpoint -q /mnt/.work/0 || exit 1
                ! mountpoint -q /srv/broken || exit 1
                systemctl is-active --quiet local-fs.target
                systemctl is-active --quiet nixarchy-work-mounts.service
                mountpoint -q /srv/share
                mountpoint -q /srv/writable
                test "$(cat /srv/share/f)" = original
                test "$(cat /srv/writable/f)" = writable
                echo changed > /srv/share/f
                echo new > /srv/share/g
                test "$(cat /srv/share/f)" = changed
                test "$(cat /srv/share/g)" = new
                test "$(cat /mnt/.work/1/f)" = original
                if (echo raw >> /mnt/.work/1/f) 2>/dev/null; then
                  echo 'the raw read-only virtiofs slot accepted a write' >&2
                  exit 1
                fi
                echo guest-write > /srv/writable/from-guest
              ''}
              ${pkgs.lib.optionalString agent ''
                test "$(cat /mnt/agent-policy/allow-hosts)" = allowed.test
                test "$(cat /run/nixarchy-agent/allow.filter)" = '^(.*\.)?allowed\.test$'
                proxy=http://127.0.0.1:8888
                for i in {1..30}; do
                  if curl -fsS --noproxy "" -x "$proxy" --max-time 3 http://allowed.test/proof > /tmp/response; then break; fi
                  sleep 1
                done
                test "$(cat /tmp/response)" = reached
                test "$(curl -sS --noproxy "" -x "$proxy" --max-time 5 -o /dev/null -w '%{http_code}' http://denied.test/proof)" = 403
                rc=0
                curl -sS --noproxy '*' --connect-timeout 3 http://192.0.2.2/proof >/dev/null || rc=$?
                test "$rc" = 28
              ''}
              touch /mnt/host/ready
              for i in {1..60}; do
                test ! -e /mnt/host/inspected || break
                sleep 1
              done
              test -e /mnt/host/inspected
              echo ok > /mnt/host/result
            '';
          };
        }
      ];
    };
in
# Boot the TCG guest directly so this check does not depend on nested emulation.
pkgs.runCommand "nixarchy-microvm-work-slots" { } ''
  export HOME="$TMPDIR/home"
  export XDG_STATE_HOME="$TMPDIR/state" XDG_CONFIG_HOME="$TMPDIR/config" XDG_DATA_HOME="$TMPDIR/data"
  export XDG_CACHE_HOME="$TMPDIR/cache" XDG_RUNTIME_DIR="$TMPDIR/runtime"
  mkdir -m 700 "$XDG_RUNTIME_DIR"
  mkdir -p "$HOME/broken" "$HOME/ro" "$HOME/rw"
  echo original > "$HOME/ro/f"
  echo writable > "$HOME/rw/f"

  vm=${vm}/bin/nixarchy-vm
  state="$XDG_STATE_HOME/nixarchy/microvm"
  unset SCOPED EMPTY
  mkdir -m 700 values
  for name in shell agent; do
    args=(--share "$HOME/ro:/srv/share")
    if [ "$name" = shell ]; then
      args=(--share "$HOME/broken:/srv/broken" "''${args[@]}" --share "$HOME/rw:/srv/writable:rw")
    fi
    "$vm" create "$name" --template "$name" "''${args[@]}" > "$name.create"
    dir="$state/$name"
    case $name in
      shell) ln -s ${runner "shell"} "$dir/current" ;;
      agent) ln -s ${runner "agent"} "$dir/current" ;;
    esac
    # A printable random prefix remains searchable in escaped diagnostics.
    ${python} -c 'import secrets,sys;sys.stdout.buffer.write(secrets.token_hex(32).encode() + b" \xff\t\x22\x27$`touch /tmp/interpreted`$(touch /tmp/interpreted)\ninside\n\n")' > "values/$name"
    "$vm" secret import "$name" SCOPED --stdin < "values/$name" >> "$name.create" 2>&1
    "$vm" secret import "$name" EMPTY --stdin </dev/null >> "$name.create" 2>&1
    sha256sum "values/$name" | cut -d' ' -f1 > "$dir/share/SCOPED.sha256"
    sha256sum /dev/null | cut -d' ' -f1 > "$dir/share/EMPTY.sha256"
  done
  if cmp -s values/shell values/agent; then exit 1; fi
  echo allowed.test > "$state/agent/policy/allow-hosts"
  echo ignored.test > "$state/agent/share/allow-hosts"
  "$vm" list --json > listing.json
  ${pkgs.jq}/bin/jq -e 'length == 2 and all(.[]; .secrets == ["EMPTY","SCOPED"])' listing.json >/dev/null
  "$vm" list > listing.txt
  test "$(grep -c 'secrets=EMPTY,SCOPED' listing.txt)" = 2

  # Old manifests and host redirects must be rejected again at launch.
  dir="$state/shell"
  mv "$dir/work" "$dir/work.valid"
  printf 'work0\t%s\t/srv/broken\tro\n' "$XDG_STATE_HOME" > "$dir/work"
  if timeout -k 5 30 "$vm" run --prebuilt shell </dev/null >ancestor.log 2>&1; then exit 1; fi
  grep -Eq 'overlaps (private VM state|protected path)' ancestor.log
  mv "$dir/work.valid" "$dir/work"
  mv "$dir/share" "$dir/share.valid"
  ln -s "$state/agent/secrets" "$dir/share"
  if timeout -k 5 30 "$vm" run --prebuilt shell </dev/null >redirect.log 2>&1; then exit 1; fi
  grep -q 'redirected staging' redirect.log
  test ! -e "$state/agent/secrets/hostname"
  rm "$dir/share"
  mv "$dir/share.valid" "$dir/share"

  for share in "$state"/{shell,agent}/share "$HOME"/{ro,rw}; do
    for owner in shell agent; do
      ln -sr "$state/$owner/secrets/SCOPED" "$share/private-$owner-stored"
      ln -sr "$state/.snapshots/$owner/export/SCOPED" "$share/private-$owner-snapshot"
    done
  done

  before=$(sha256sum "$HOME/ro/f")
  for name in shell agent; do
    dir="$state/$name"
    staged="$dir/share"
    identity=$(stat -c '%d:%i:%a:%s' "$dir/secrets/SCOPED")
    timeout -k 10 600 "$vm" run --prebuilt "$name" </dev/null > "$name.log" 2>&1 &
    boot=$!
    while kill -0 "$boot" 2>/dev/null && [ ! -e "$staged/ready" ]; do sleep 1; done
    if [ -e "$staged/ready" ]; then
      ${python} ${pkgs.writeText "inspect-vm-processes.py" ''
        import sys
        from pathlib import Path
        pending = [int(sys.argv[1])]
        markers = [p.read_bytes()[:64] for p in Path("values").iterdir()]
        saw_qemu = False
        while pending:
            pid = pending.pop()
            proc = Path("/proc", str(pid))
            try:
                pending.extend(map(int, (proc / f"task/{pid}/children").read_text().split()))
                cmd = (proc / "cmdline").read_bytes()
                assert all(m not in cmd for m in markers), "value in host argv"
                # A namespace daemon may have made itself non-dumpable.
                try:
                    env = (proc / "environ").read_bytes()
                except PermissionError:
                    if b"virtiofsd" not in cmd:
                        raise
                    continue
                assert all(m not in env for m in markers), "value in host environment"
                assert not any(e.startswith((b"SCOPED=", b"EMPTY=")) for e in env.split(b"\0")), "imported host variable"
                saw_qemu |= (proc / "exe").readlink().name.lstrip(".").startswith("qemu-system-")
            except FileNotFoundError:
                continue
        assert saw_qemu, "missing live QEMU process"
      ''} "$boot"
      cmp -s "$state/.snapshots/$name/export/SCOPED" "values/$name"
      touch "$staged/inspected"
    fi
    if ! wait "$boot" || ! grep -qsx ok "$staged/result"; then
      echo "$name guest proof failed" >&2
      # Emit fixed assertion labels only. A regression could put fixture bytes in the log.
      for reason in 'unexpected mount digest' 'unexpected environment digest' \
        'secret write opened successfully' 'write failed without EROFS'; do
        if grep -Fq "$reason" "$name.log"; then echo "$name: $reason" >&2; fi
      done
      exit 1
    fi
    test "$(stat -c '%d:%i:%a:%s' "$dir/secrets/SCOPED")" = "$identity"
    cmp -s "$dir/secrets/SCOPED" "values/$name"
    test ! -e "$state/.snapshots/$name"
  done
  grep -q 'ignoring legacy' agent.log
  ${python} ${pkgs.writeText "inspect-vm-records.py" ''
    import sys
    from pathlib import Path
    markers = [p.read_bytes()[:64] for p in Path("values").iterdir()]
    for path in sys.argv[1:]:
        data = Path(path).read_bytes()
        assert all(m not in data for m in markers), "value in metadata or diagnostics"
        assert b"op://" not in data and b"/run/agenix/" not in data, "provider reference in public output"
  ''} *.log *.create listing.* "$state"/{shell,agent}/{work,share/work,template}
  test "$(sha256sum "$HOME/ro/f")" = "$before"
  test ! -e "$HOME/ro/g"
  test "$(cat "$HOME/rw/from-guest")" = guest-write
  # Swap the original pathname after the verified FD has been bind-mounted,
  # immediately before the actual packaged virtiofsd opens its serving root.
  export fixtureRepo="$HOME/selected"
  ${pkgs.git}/bin/git init -q "$fixtureRepo"
  mkdir "$fixtureRepo/source" "$HOME/replacement"
  echo inside > "$fixtureRepo/source/marker"
  echo outside > "$HOME/replacement/outside"
  "$vm" create labeled --owner agent --worktree "$fixtureRepo" \
    --share "$HOME/ro:/unused" --share "$fixtureRepo/source:/srv/writable:rw"
  dir="$state/labeled"
  ln -s ${runner "shell"} "$dir/current"
  echo implicit > "$dir/share/outside"
  # Instrument a private copy at the acquisition boundary. Everything after
  # the barrier, including virtiofsd and QEMU, is the packaged implementation.
  ${python} - "$vm" <<'PYTHON'
  import sys
  from pathlib import Path
  cli = Path(sys.argv[1]).read_text()
  barrier = 'exec 6<&- 7<&-'
  assert cli.count(barrier) == 1
  Path("barrier-vm").write_text(cli.replace(barrier, barrier + """
                  mv "$fixtureRepo/source" "$fixtureRepo/original"
                  mv "$HOME/replacement" "$fixtureRepo/source"
  """))
  PYTHON
  chmod +x barrier-vm
  timeout -k 10 600 ./barrier-vm run --prebuilt labeled </dev/null > labeled.log 2>&1
  test "$(cat "$fixtureRepo/original/outside")" = guest-write
  test "$(cat "$fixtureRepo/source/outside")" = outside
  test ! -e "$dir/share/injected"
  test "$(cat "$dir/share/outside")" = implicit
  touch "$out"
''
