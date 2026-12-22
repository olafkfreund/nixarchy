"""Exercise both sides of forwarding with private synthetic sockets."""

import asyncio
import fcntl
import importlib.util
import inspect
import json
import os
import re
import secrets
import sys
import socket
import signal
import subprocess
import shutil
import threading
import time
import tempfile
import unittest
from contextlib import asynccontextmanager, chdir, contextmanager
from pathlib import Path
from unittest.mock import AsyncMock, MagicMock, patch


path = Path(__file__).resolve().parents[1] / "pkgs/microvm-agent-forwarding.py"
if sys.argv[1:2] == ["--helper"]:
    path = Path(sys.argv[2])
    del sys.argv[1:3]
cli = None
if sys.argv[1:2] == ["--vm"]:
    cli = Path(sys.argv[2]).resolve()
    del sys.argv[1:3]
spec = importlib.util.spec_from_file_location("forwarding", path)
helper = importlib.util.module_from_spec(spec)
spec.loader.exec_module(helper)
pin_endpoint = helper.pin_endpoint
connect_endpoint = helper.connect_endpoint


class EndpointTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.path = Path(directory.name) / "endpoint"

    def listen(self):
        listener = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.addCleanup(listener.close)
        listener.bind(str(self.path))
        listener.listen()
        listener.setblocking(False)
        return listener

    def test_detached_timing(self):
        with chdir(self.path.parent), patch.dict(os.environ, NIXARCHY_VM_FORWARD_TIMING="1000000:4000000:prebuilt"):
            with patch.object(time, "time_ns", return_value=9000000):
                helper.write_detach_timing()
            self.assertIsNone(os.environ.get("NIXARCHY_VM_FORWARD_TIMING"))
            record = Path("timing")
            self.assertEqual(json.loads(record.read_text()),
                             {"build_ms": 3, "start_ms": 5, "source": "prebuilt", "at": 0})
            self.assertFalse(list(Path(".").glob(".timing.*")))

    def test_missing(self):
        with self.assertRaises(FileNotFoundError), pin_endpoint(self.path):
            self.fail("pinned a missing endpoint")

    def test_second_pin_wrong_type(self):
        self.listen()
        other = self.path.with_suffix(".file")
        other.touch()
        before = set(os.listdir("/proc/self/fd"))
        with self.assertRaises(ValueError), pin_endpoint(self.path), pin_endpoint(other):
            self.fail("pinned a regular file")
        self.assertEqual(set(os.listdir("/proc/self/fd")), before)

    def test_wrong_owner(self):
        self.listen()
        with patch.object(os, "getuid", return_value=os.getuid() + 1):
            with self.assertRaises(PermissionError), pin_endpoint(self.path):
                self.fail("pinned another user's socket")

    def test_same_path_replacement(self):
        original = self.listen()
        with pin_endpoint(self.path) as fd:
            self.path.rename(self.path.with_suffix(".old"))
            replacement = self.listen()
            with connect_endpoint(fd) as client:
                with self.assertRaises(BlockingIOError):
                    unexpected, _ = replacement.accept()
                    unexpected.close()
                peer, _ = original.accept()
                with peer:
                    client.sendall(b"A")
                    self.assertEqual(peer.recv(1), b"A")

    def test_unusable_pin(self):
        original = self.listen()
        with pin_endpoint(self.path) as fd:
            original.close()
            self.path.unlink()
            replacement = self.listen()
            before = set(os.listdir("/proc/self/fd"))
            with self.assertRaises(ConnectionRefusedError), connect_endpoint(fd):
                self.fail("connected after the pinned listener closed")
            self.assertEqual(set(os.listdir("/proc/self/fd")), before)
            with self.assertRaises(BlockingIOError):
                unexpected, _ = replacement.accept()
                unexpected.close()


    def test_exclude_ai_mirror_port(self):
        reserved, chosen = MagicMock(), MagicMock()
        reserved.__enter__.return_value = reserved
        chosen.__enter__.return_value = chosen
        reserved.getsockname.return_value = (0, 7000)
        chosen.getsockname.return_value = (0, 7001)
        with patch.object(socket, "socket", side_effect=[reserved, chosen]) as factory:
            listener, port = helper.bind_listener()
        self.assertEqual(port, 7001)
        self.assertIs(listener, chosen.dup.return_value)
        for call in factory.call_args_list:
            self.assertEqual(call.args, (socket.AF_VSOCK, socket.SOCK_STREAM))
        for sock in [reserved, chosen]:
            sock.bind.assert_called_once_with((socket.VMADDR_CID_ANY, socket.VMADDR_PORT_ANY))
            sock.__exit__.assert_called_once()
        reserved.listen.assert_not_called()
        chosen.listen.assert_called_once()

    def test_guest_connects_to_host_cid(self):
        async def run():
            loop = asyncio.get_running_loop()
            with patch.object(socket, "socket") as factory, patch.object(
                loop, "sock_connect", new_callable=AsyncMock
            ) as connect:
                async with helper.host_connection(7011) as sock:
                    factory.assert_called_once_with(socket.AF_VSOCK, socket.SOCK_STREAM)
                    connect.assert_awaited_once_with(sock, (socket.VMADDR_CID_HOST, 7011))

        asyncio.run(run())

    def test_selective_resolution_and_rollback(self):
        self.listen()
        other = self.path.with_suffix(".missing")
        with patch.dict(os.environ, {"SSH_AUTH_SOCK": str(self.path)}, clear=True), patch.object(
            helper.subprocess, "check_output", return_value=os.fsencode(other) + b"\n"
        ) as lookup:
            with helper.pin_lanes(["ssh"]) as pins:
                self.assertEqual(list(pins), ["ssh"])
            lookup.assert_not_called()
            before = set(os.listdir("/proc/self/fd"))
            with self.assertRaises(FileNotFoundError) as failed, helper.pin_lanes(["ssh", "gpg"]):
                self.fail("published partial endpoint set")
            # The launch error names the lane, so it can name its --no-*-agent flag (#2369).
            self.assertIn("lane:gpg", failed.exception.__notes__)
            self.assertEqual(set(os.listdir("/proc/self/fd")), before)
            command = lookup.call_args.args[0]
            self.assertEqual([os.path.basename(command[0]), *command[1:]],
                             ["gpgconf", "--list-dirs", "agent-extra-socket"])
            lookup.return_value = os.fsencode(self.path) + b"\n"
            with patch.dict(os.environ, {}, clear=True), helper.pin_lanes(["gpg"]) as pins:
                self.assertEqual(list(pins), ["gpg"])


class SyntheticListener(socket.socket):
    # Translate a private Unix peer address into the vsock address shape.
    def accept(self):
        client, name = super().accept()
        return client, (int(name.rsplit(b".", 1)[1]), 0)


class BridgeTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.paths = {lane: Path(directory.name, lane) for lane in ("ssh", "gpg")}
        self.agents = {lane: self.responder(path) for lane, path in self.paths.items()}
        self.pins = {lane: self.enterContext(pin_endpoint(path)) for lane, path in self.paths.items()}
        self.prefix = b"\0nxaf-" + secrets.token_hex(12).encode()
        self.names = {}
        self.counts = dict.fromkeys(self.paths, 0)
        self.enterContext(patch.object(helper, "bind_listener", self.listener))

    async def asyncSetUp(self):
        self.loop = asyncio.get_running_loop()

    def responder(self, path):
        sock = self.enterContext(socket.socket(socket.AF_UNIX))
        sock.bind(str(path))
        sock.listen()
        sock.setblocking(False)
        return sock

    def listener(self):
        port = len(self.names) + 1
        name = self.prefix + str(port).encode()
        sock = SyntheticListener(socket.AF_UNIX)
        sock.bind(name)
        sock.listen()
        sock.setblocking(False)
        self.names[port] = name
        return sock, port

    async def client(self, record, lane, cid=31):
        sock = self.enterContext(socket.socket(socket.AF_UNIX))
        sock.bind(self.prefix + secrets.token_hex(6).encode() + f".{cid}".encode())
        sock.setblocking(False)
        await self.loop.sock_connect(sock, self.names[record["ports"][lane]])
        return sock

    async def accepted(self, lane):
        async with asyncio.timeout(2):
            sock, _ = await self.loop.sock_accept(self.agents[lane])
        self.counts[lane] += 1
        return self.enterContext(sock)

    async def closed(self, sock):
        try:
            async with asyncio.timeout(2):
                self.assertEqual(await self.loop.sock_recv(sock, 1), b"")
        except ConnectionResetError:
            pass

    def no_pending(self, sock):
        with self.assertRaises(BlockingIOError):
            client, _ = sock.accept()
            client.close()

    def assert_released(self):
        for name in self.names.values():
            with socket.socket(socket.AF_UNIX) as probe:
                probe.bind(name)

    async def test_reject(self):
        async with helper.host_bridge(31, self.pins) as old:
            pass
        async with helper.host_bridge(31, self.pins) as record:
            secret = record["secret"]
            for cid, frame in [
                (32, helper.auth_frame("ssh", secret)),
                (31, helper.auth_frame("gpg", secret)),
                (31, helper.auth_frame("ssh", old["secret"])),
                (31, (os.fsencode(self.paths["gpg"]) + b"\n") * 8),
            ]:
                sock = await self.client(record, "ssh", cid)
                await self.loop.sock_sendall(sock, frame)
                await self.closed(sock)
            with patch.object(helper, "AUTH_TIMEOUT", 0.1):
                sock = await self.client(record, "ssh")
                await self.loop.sock_sendall(sock, b"NX")
                await self.closed(sock)
            for agent in self.agents.values():
                self.no_pending(agent)

    async def test_relay_and_revoke(self):
        self.paths["ssh"].rename(self.paths["ssh"].with_suffix(".old"))
        replacement = self.responder(self.paths["ssh"])
        clients = []
        async with asyncio.timeout(3), helper.host_bridge(31, self.pins) as record:
            for lane in self.pins:
                client = await self.client(record, lane)
                await self.loop.sock_sendall(client, helper.auth_frame(lane, record["secret"]) + b"?")
                agent = await self.accepted(lane)
                async with asyncio.timeout(2):
                    self.assertEqual(await self.loop.sock_recv(agent, 1), b"?")
                    await self.loop.sock_sendall(agent, lane.encode())
                    self.assertEqual(await self.loop.sock_recv(client, 3), lane.encode())
                clients.extend((client, agent))
            started = asyncio.Event()
            serve = helper.serve_stream

            async def observe(*args):
                started.set()
                await serve(*args)

            with patch.object(helper, "serve_stream", observe):
                incomplete = await self.client(record, "ssh")
                await self.loop.sock_sendall(incomplete, b"NX")
                async with asyncio.timeout(2):
                    await started.wait()
        for sock in [*clients, incomplete]:
            await self.closed(sock)
        self.no_pending(replacement)
        self.assertEqual(self.counts, {"ssh": 1, "gpg": 1})
        for agent in self.agents.values():
            self.no_pending(agent)
        self.assert_released()

    async def test_partial_bind(self):
        first = self.listener()
        with patch.object(helper, "bind_listener", side_effect=[first, OSError("fixture bind failure")]):
            with self.assertRaisesRegex(OSError, "fixture bind failure"):
                async with helper.host_bridge(31, self.pins):
                    self.fail("published partial listener set")
        self.assert_released()


class GuestTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.runtime = Path(directory.name)
        self.record = self.runtime / "forwarding.json"
        self.paths = {"ssh": self.runtime / "nixarchy-ssh-agent.sock",
                      "gpg": self.runtime / "S.gpg-agent"}
        self.ready = asyncio.Event()
        self.stop = asyncio.Event()
        self.secret = secrets.token_hex(32)
        self.ports = {"ssh": 7011, "gpg": 7022}
        self.peers = asyncio.Queue()
        self.lookup = self.enterContext(patch.object(
            helper.subprocess, "check_output", return_value=os.fsencode(self.paths["gpg"]) + b"\n"))
        self.prepare = self.enterContext(patch.object(helper.subprocess, "run"))
        self.enterContext(patch.object(helper, "host_connection", self.connect))

    @asynccontextmanager
    async def connect(self, port):
        host, guest = socket.socketpair()
        host.setblocking(False)
        guest.setblocking(False)
        self.addCleanup(host.close)
        with guest:
            self.peers.put_nowait((port, host))
            yield guest

    def serve(self):
        return helper.guest_bridge(self.record, self.runtime, self.ready.set, self.stop)

    async def test_absent(self):
        with self.assertRaises(FileNotFoundError):
            await self.serve()
        self.assertEqual(list(self.runtime.iterdir()), [])
        self.lookup.assert_not_called()
        self.assertFalse(self.ready.is_set())

    async def test_invalid(self):
        record = {"secret": self.secret, "ports": self.ports}
        values = [None, {}, [], dict(record, secret=None), dict(record, secret="bad"),
                  dict(record, path="endpoint"), dict(record, ports={})]
        for port in (True, -1, 0, 7000, 0xffffffff, "12", [], self.ports["ssh"]):
            values.append(dict(record, ports=dict(self.ports, gpg=port)))
        values.append(dict(record, ports={"other": 9}))
        for data in [*(json.dumps(v) for v in values), "{", " " * 4097,
                     json.dumps(record).replace('"ssh":', '"ssh": 3, "ssh":')]:
            self.record.write_text(data)
            with (
                patch.object(socket, "socket", side_effect=AssertionError("bound before validation")),
                self.assertRaises(ValueError),
            ):
                await self.serve()
            self.assertFalse(self.ready.is_set())
            self.assertEqual(list(self.runtime.iterdir()), [self.record])
        self.assertTrue(self.peers.empty())
        self.lookup.assert_not_called()

    async def test_partial_bind(self):
        self.record.write_text(json.dumps({"ports": self.ports, "secret": self.secret}))
        self.paths["gpg"].touch()
        with self.assertRaises(OSError):
            await self.serve()
        self.assertTrue(self.paths["gpg"].is_file())
        self.assertFalse(self.paths["ssh"].exists())
        self.assertFalse(self.ready.is_set())
        self.assertTrue(self.peers.empty())

    async def check_lanes(self, lanes):
        ports = {lane: self.ports[lane] for lane in lanes}
        self.record.write_text(json.dumps({"ports": ports, "secret": self.secret}))
        loop = asyncio.get_running_loop()
        async with asyncio.timeout(3), asyncio.TaskGroup() as group:
            group.create_task(self.serve())
            await self.ready.wait()
            for lane, path in self.paths.items():
                self.assertEqual(path.is_socket(), lane in lanes)
                if lane in lanes:
                    self.assertEqual(path.stat().st_uid, os.getuid())
                    self.assertEqual(path.stat().st_mode & 0o777, 0o600)
            mask = self.runtime / "systemd/user.control/gpg-agent.socket"
            self.assertEqual(mask.is_symlink(), "gpg" in lanes)
            if "gpg" in lanes:
                self.assertEqual(os.readlink(mask), "/dev/null")
                self.assertEqual(self.lookup.call_args.args[0][1:], ["--list-dirs", "agent-socket"])
            else:
                self.lookup.assert_not_called()
                self.prepare.assert_not_called()
            for lane, port in ports.items():
                number, host = await self.peers.get()
                self.assertEqual(number, port)
                self.assertTrue(host.recv(1024) == f"NXREADY1 {lane} {self.secret}\n".encode())
            for lane, port in ports.items():
                with socket.socket(socket.AF_UNIX) as client:
                    client.setblocking(False)
                    await loop.sock_connect(client, str(self.paths[lane]))
                    await loop.sock_sendall(client, b"request")
                    client.shutdown(socket.SHUT_WR)
                    number, host = await self.peers.get()
                    self.assertEqual(number, port)
                    data = bytearray()
                    while chunk := await loop.sock_recv(host, 1024):
                        data.extend(chunk)
                    self.assertTrue(data == helper.auth_frame(lane, self.secret) + b"request")
                    await loop.sock_sendall(host, b"reply")
                    self.assertEqual(await loop.sock_recv(client, 5), b"reply")
            self.stop.set()
        for path in self.paths.values():
            self.assertFalse(path.exists())
        self.assertFalse(mask.is_symlink())

    async def test_ssh(self):
        await self.check_lanes(["ssh"])

    async def test_gpg(self):
        await self.check_lanes(["gpg"])

    async def test_both(self):
        await self.check_lanes(["ssh", "gpg"])


def fixture_host(namespace):
    # Substitute only the kernel transport, the guest capability probe, and the
    # user manager. Descriptor passing still crosses an exec with close_fds.
    class Listener(socket.socket):
        def accept(self):
            client, _ = super().accept()
            return client, (31, 0)

    def bind():
        sock = Listener(socket.AF_INET)
        sock.bind(("127.0.0.1", 0))
        sock.listen()
        sock.setblocking(False)
        return sock, sock.getsockname()[1]

    original_run = subprocess.run
    original_output = subprocess.check_output

    def run(argv, **kwargs):
        if argv[0] == "systemd-run":
            if Path("sender-failure").exists():
                raise subprocess.CalledProcessError(1, argv)
            index = argv.index("-z") + 1
            subprocess.Popen(argv[index:], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                             stderr=open("unit.log", "ab"), start_new_session=True,
                             env={**os.environ, "SSH_AUTH_SOCK": "/missing-after-handoff"})
            return
        return original_run(argv, **kwargs)

    def output(argv, **kwargs):
        if argv[0] == b"/nix/store/fixture/bin/nixarchy-microvm-args":
            launch = kwargs["env"]["NIXARCHY_VM_LAUNCH_DIR"]
            return (f"-device vhost-vsock-pci,guest-cid=31\n"
                    f"-fsdev local,id=launch,path={launch},security_model=none,readonly=on\n"
                    "-device virtio-9p-pci,fsdev=launch,mount_tag=nixarchy-launch\n").encode()
        if argv[0] == "systemctl":
            if Path("receiver-failure").exists():
                return b"/wrong-unit"
            return next(line[3:] for line in Path("/proc/self/cgroup").read_bytes().splitlines()
                        if line.startswith(b"0::"))
        if os.path.basename(argv[0]) == "gpgconf":
            return os.fsencode(Path(os.environ["HOME"], "gpg.sock")) + b"\n"
        return original_output(argv, **kwargs)

    namespace["bind_listener"] = bind
    subprocess.run = run
    subprocess.check_output = output


def fixture_guest():
    directory = Path(os.environ.get("NIXARCHY_VM_LAUNCH_DIR", "."))
    forwarding = directory / "forwarding.json"
    record = json.loads(forwarding.read_bytes()) if forwarding.exists() else {"ports": {}}
    for lane, port in record["ports"].items():
        if lane == "gpg" and Path("partial").exists():
            continue
        with socket.create_connection(("127.0.0.1", port)) as sock:
            sock.sendall(f"NXREADY1 {lane} {record['secret']}\n".encode())
    commands = directory / "commands.json"
    if commands.exists():
        import runpy
        protocol = runpy.run_path(os.environ["TEST_PROTOCOL"])
        key = protocol["read_key"](commands)
        with socket.socket(socket.AF_UNIX) as listener:
            path = Path("command.sock")
            path.unlink(missing_ok=True)
            listener.bind(str(path))
            listener.listen()
            listener.settimeout(.05)
            Path("booted").touch()
            while not Path("exit").exists():
                try:
                    client, _ = listener.accept()
                except TimeoutError:
                    continue
                with client:
                    if Path("stall").exists():
                        Path("connected").touch()
                        while not Path("exit").exists() and Path("stall").exists():
                            time.sleep(.02)
                        continue
                    if Path("disconnect").exists():
                        # Complete authentication and run the program, then lose its status.
                        def disconnect(sock, child):
                            child.wait(timeout=2)
                            sock.close()
                            return 0
                        protocol["handle"].__globals__["_pump"] = disconnect
                    try:
                        protocol["handle"](client, key, time.monotonic() + 2, dev_uid=os.getuid(),
                                           env={"HOME": os.getcwd(), "PATH": os.environ["PATH"]})
                    except OSError:
                        pass
        return
    Path("booted").touch()
    while not Path("exit").exists():
        time.sleep(.02)


@unittest.skipUnless(cli, "requires rendered nixarchy-vm")
class LifecycleTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        self.root = root
        self.vm = root / "vm"
        helper_copy = root / "forward.py"
        # Keep the fixture outside the shipped helper and its interface.
        hook = 'if __name__ == "__main__" and sys.argv[1:] != ["guest"]:'
        setup = inspect.getsource(fixture_host) + "\nfixture_host(globals())\n"
        self.device = root / "vhost-vsock"
        self.device.touch()
        source = path.read_text().replace('"/dev/vhost-vsock"', repr(str(self.device)))
        self.assertIn(hook, source)
        helper_copy.write_text(source.replace(hook, setup + hook))
        script = cli.read_text()
        self.assertIn(str(path), script)
        self.vm.write_text(script.replace(str(path), str(helper_copy)))
        self.vm.chmod(0o700)
        self.dir = root / "state/nixarchy/microvm/sample"
        self.dir.mkdir(parents=True)
        (self.dir / "template").write_text("shell\n")
        binaries = root / "runner/bin"
        binaries.mkdir(parents=True)
        self.runner = binaries / "microvm-run"
        self.runner.write_text(f"#!{sys.executable}\nimport json, os, socket, time\nfrom pathlib import Path\n"
                               + '"""\nruntime_args=$(/nix/store/fixture/bin/nixarchy-microvm-args)\n"""\n'
                               + inspect.getsource(fixture_guest) + "\nfixture_guest()\n")
        self.runner.chmod(0o700)
        shell = shutil.which("bash")
        self.power = binaries / "microvm-shutdown"
        self.set_shutdown("touch exit\n")
        nix = root / "nix"
        nix.write_text(f'#!{shell}\nln -sfn "$HOME/runner" "${{@: -1}}"\n')
        nix.chmod(0o700)
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("BASH_FUNC_") and k != "XDG_CONFIG_HOME"}
        self.env.update(HOME=str(root), XDG_STATE_HOME=str(root / "state"), XDG_RUNTIME_DIR=str(root),
                        SSH_AUTH_SOCK=str(root / "ssh.sock"), PATH=str(root) + ":" + os.environ["PATH"],
                        NIXARCHY_VM_DETACH_TIMEOUT="4", NIXARCHY_VM_STOP_TIMEOUT="4",
                        NIXARCHY_VM_STOP_RESEND="1")
        # Use synthetic endpoints without operator credentials.
        for lane in ("ssh", "gpg"):
            sock = self.enterContext(socket.socket(socket.AF_UNIX))
            sock.bind(str(root / f"{lane}.sock"))
            sock.listen()
        def cleanup_runner():
            (self.dir / "exit").touch()
            self.await_state(lambda: not any(p.name != ".launch-stale" for p in self.dir.glob(".launch-*")))
        self.addCleanup(cleanup_runner)

    def call(self, *args, check=True):
        return subprocess.run([self.vm, *args], env=self.env, capture_output=True, text=True,
                              timeout=10, check=check)

    def set_shutdown(self, body):
        self.power.write_text(f"#!{shutil.which('bash')}\n" + body)
        self.power.chmod(0o700)

    @contextmanager
    def pending_stop(self):
        self.set_shutdown("touch stopping\n")
        with subprocess.Popen([self.vm, "stop", "sample"], env=self.env) as stop:
            try:
                self.await_state(lambda: (self.dir / "stopping").exists())
                self.assertIsNone(stop.poll())
                yield stop
            finally:
                (self.dir / "exit").touch()
                try:
                    code = stop.wait(6)
                except subprocess.TimeoutExpired:
                    stop.kill()
                    raise
        self.assertEqual(code, 0)
        self.assertFalse(self.listing()["running"])

    def listing(self):
        return json.loads(self.call("list", "--json").stdout)[0]

    def await_state(self, predicate):
        end = time.monotonic() + 5
        while not predicate():
            self.assertLess(time.monotonic(), end, "timed out waiting for fixture")
            time.sleep(.02)

    def assert_clean(self):
        self.await_state(lambda: not self.listing()["running"])
        self.assertEqual(self.listing()["forwarding"], [])
        self.assertFalse(list(self.dir.glob(".launch-*")))
        self.assertFalse(list(self.root.glob("nxaf-*")))
        with (self.dir / ".lock").open() as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)

    def enable_commands(self):
        unit = self.root / "runner/share/microvm/system/etc/systemd/system/nixarchy-commands.service"
        unit.parent.mkdir(parents=True)
        unit.touch()
        script = self.vm.read_text()
        commands = Path(re.search(r" -IB (\S+) host ", script)[1])
        self.env["TEST_PROTOCOL"] = str(commands)
        client = commands.read_text().replace('"/dev/vhost-vsock"', repr(str(self.device)))
        self.assertIn("sock.connect_ex((route[1], 7001))", client)
        client = client.replace("socket.socket(socket.AF_VSOCK)", "socket.socket(socket.AF_UNIX)")
        client = client.replace("sock.connect_ex((route[1], 7001))",
                                'sock.connect_ex(f"/proc/self/fd/{vm}/command.sock")')
        unlock = "                fcntl.flock(lifetime, fcntl.LOCK_UN)"
        self.assertIn(unlock, client)
        client = client.replace(unlock, """
                if Path(root, name, "pause-lookup").exists():
                    Path(root, name, "looking").touch()
                    while Path(root, name, "pause-lookup").exists():
                        pause(deadline)
""" + unlock)
        dispatch = "                        send_exec(sock, argv, deadline)"
        self.assertIn(dispatch, client)
        client = client.replace(dispatch, """
                        if Path(root, name, "pause-send").exists():
                            Path(root, name, "sending").touch()
                            while Path(root, name, "pause-send").exists():
                                pause(deadline)
""" + dispatch)
        barrier = """
                if Path(root, name, "pause").exists():
                    Path(root, name, "authenticated").touch()
                    while Path(root, name, "pause").exists():
                        pause(deadline)
"""
        client = client.replace("                authenticate(sock, key, deadline, check)\n",
                                "                authenticate(sock, key, deadline, check)\n" + barrier)
        fixture = self.root / "client.py"
        fixture.write_text(client)
        self.vm.write_text(script.replace(str(commands), str(fixture)))

    def test_command_only_and_combined_launch(self):
        self.enable_commands()
        old = None
        for lanes in ([], ["--ssh-agent"]):
            self.call("run", "--detach", *lanes, "sample")
            self.call("wait-ready", "sample", "--timeout", "2")
            directory, = self.dir.glob(".launch-*")
            self.assertEqual((directory / "forwarding.json").exists(), bool(lanes))
            key = (directory / "commands.json").read_bytes()
            self.assertTrue(key != old, "command key survived restart")
            old = key
            with tempfile.TemporaryFile() as result:
                fd = result.fileno()
                proc = subprocess.run([self.vm, "exec", "sample", "--result-fd", str(fd), "--",
                                       sys.executable, "-c", "import sys; print(sys.argv[1:]); "
                                       "print('nixarchy-vm: transport failed', file=sys.stderr); sys.exit(125)",
                                       "", "--"], env=self.env, capture_output=True, pass_fds=(fd,), timeout=5)
                self.assertEqual((proc.returncode, proc.stdout), (125, b"['', '--']\n"))
                self.assertEqual(proc.stderr, b"nixarchy-vm: transport failed\n")
                result.seek(0)
                self.assertEqual(json.load(result), {"kind": "exit", "code": 125})
            self.call("stop", "sample")
            self.assertFalse((directory / "commands.json").exists())
            self.assert_clean()
            (self.dir / "exit").unlink()
            (self.dir / "booted").unlink()

    def test_listing_during_stopped_lookup(self):
        self.enable_commands()
        self.call("run", "--detach", "sample")
        (self.dir / "exit").touch()
        self.assert_clean()
        marker = self.dir / "pause-lookup"
        marker.touch()
        with subprocess.Popen([self.vm, "wait-ready", "sample"], env=self.env,
                              stderr=subprocess.PIPE) as lookup:
            try:
                self.await_state(lambda: (self.dir / "looking").exists())
                self.assertFalse(self.listing()["running"])
            finally:
                marker.unlink()
            self.assertEqual(lookup.wait(3), 125)
            self.assertIn(b"stopped", lookup.stderr.read())

    def test_closed_stdin(self):
        self.enable_commands()
        self.call("run", "--detach", "sample")
        result = self.root / "result"
        for options in ([], ["--result-fd", "9"]):
            with self.subTest(options=options):
                proc = subprocess.run([shutil.which("bash"), "-c", 'exec 0<&- 9>"$1"; shift; exec "$@"',
                                       "fixture", result, self.vm, "exec", "sample", *options, "--",
                                       sys.executable, "-c", "import sys; print(len(sys.stdin.buffer.read()))"],
                                      env=self.env, capture_output=True, timeout=5)
                self.assertEqual((proc.returncode, proc.stdout), (0, b"0\n"), proc.stderr)
                if options:
                    self.assertEqual(json.loads(result.read_bytes()), {"kind": "exit", "code": 0})

    def test_no_vsock(self):
        self.enable_commands()
        self.device.unlink()
        self.env["BASH_FUNC_systemd-run%%"] = (
            '() { while [[ $1 != -z ]]; do shift; done; shift; '
            '"$@" 9>&- </dev/null >"$HOME/unit.log" 2>&1 & }')
        for options in ([], ["--detach"]):
            with self.subTest(options=options):
                with subprocess.Popen([self.vm, "run", *options, "sample"], env=self.env) as proc:
                    try:
                        self.await_state(lambda: (self.dir / "booted").exists())
                        self.assertFalse(list(self.dir.glob(".launch-*")))
                        self.assertEqual((self.dir / ".generation").read_bytes(), b"unsupported\n")
                        if options:
                            self.assertEqual(proc.wait(3), 0)
                        for args in (["wait-ready", "sample"], ["exec", "sample", "--", "true"]):
                            refused = self.call(*args, check=False)
                            self.assertEqual(refused.returncode, 125)
                            self.assertIn("does not support", refused.stderr)
                    finally:
                        (self.dir / "exit").touch()
                    self.assertEqual(proc.wait(3), 0)
                self.assert_clean()
                (self.dir / "exit").unlink()
                (self.dir / "booted").unlink()
                refused = self.call("run", *options, "--ssh-agent", "sample", check=False)
                self.assertNotEqual(refused.returncode, 0)
                self.assertIn("cannot open /dev/vhost-vsock", refused.stderr)
                self.assertFalse((self.dir / "booted").exists())

    def test_command_revoked_during_authentication(self):
        self.enable_commands()
        self.call("run", "--detach", "sample")
        self.call("wait-ready", "sample")
        (self.dir / "pause").touch()
        with tempfile.TemporaryFile() as result:
            fd = result.fileno()
            with subprocess.Popen([self.vm, "exec", "sample", "--result-fd", str(fd),
                                   "--", "touch", "dispatched"], env=self.env, pass_fds=(fd,)) as proc:
                try:
                    self.await_state(lambda: (self.dir / "authenticated").exists())
                    with self.pending_stop():
                        (self.dir / "pause").unlink()
                        self.assertEqual(proc.wait(3), 125)
                finally:
                    (self.dir / "pause").unlink(missing_ok=True)
            result.seek(0)
            self.assertEqual(json.load(result), {"kind": "transport", "outcome": "not-started"})
        self.assertFalse((self.dir / "dispatched").exists())
        self.assert_clean()

    def test_command_unknown_and_invalid_operands(self):
        self.enable_commands()
        for args in ([], ["--timeout", "0"], ["--timeout", "-1"], ["--timeout", ""], ["--timeout", "0.5"]):
            self.assertNotEqual(self.call("wait-ready", *(["sample", *args] if args else args),
                                          check=False).returncode, 0)
        for args in ([], ["sample", "x"], ["sample", "--", ""]):
            self.assertNotEqual(self.call("exec", *args, check=False).returncode, 0)
        self.assertIn("--result-fd", self.call("exec", "--help").stdout)
        self.assertIn("--timeout", self.call("wait-ready", "-h").stdout)
        self.call("run", "--detach", "sample")
        (self.dir / "disconnect").touch()
        shell = shutil.which("bash")
        argv = [self.vm, "exec", "sample", "--result-fd", "9", "--", shell, "-c", "echo x >> counter"]
        result = self.root / "result"
        for redirection in ("9>&-", '9<"$1"', '9>&2'):
            result.touch()
            proc = subprocess.run([shell, "-c", 'exec ' + redirection + '; shift; exec "$@"',
                                   "fixture", result, *argv], env=self.env, capture_output=True, timeout=5)
            self.assertEqual(proc.returncode, 125)
            self.assertFalse((self.dir / "counter").exists())
        proc = subprocess.run([shell, "-c", 'exec 9>"$1"; shift; exec "$@"', "fixture", result, *argv],
                              env=self.env, capture_output=True, timeout=5)
        self.assertEqual(proc.returncode, 125)
        self.assertEqual(json.loads(result.read_bytes()), {"kind": "transport", "outcome": "unknown"})
        self.assertEqual((self.dir / "counter").read_text(), "x\n")
        (self.dir / "exit").touch()
        self.assert_clean()

    def test_legacy_foreground_runner(self):
        self.runner.write_text(f"#!{sys.executable}\nimport os, time\nfrom pathlib import Path\n"
                               "assert 'NIXARCHY_VM_LAUNCH_DIR' not in os.environ\n"
                               "Path('booted').touch()\nwhile not Path('exit').exists(): time.sleep(.02)\n")
        with subprocess.Popen([self.vm, "run", "sample"], env=self.env, stdout=subprocess.DEVNULL) as proc:
            try:
                self.await_state(lambda: (self.dir / "booted").exists())
                for args in (["wait-ready", "sample"], ["exec", "sample", "--", "x"]):
                    refused = self.call(*args, check=False)
                    self.assertEqual(refused.returncode, 125)
                    self.assertIn("does not support", refused.stderr)
                self.assertFalse(list(self.dir.glob(".launch-*")))
            finally:
                (self.dir / "exit").touch()
            self.assertEqual(proc.wait(3), 0)

    def test_command_dispatch_lock(self):
        self.enable_commands()
        runner = subprocess.Popen([self.vm, "run", "sample"], env=self.env, stdout=subprocess.DEVNULL)
        def finish_runner():
            (self.dir / "exit").touch()
            runner.wait(5)
        self.addCleanup(finish_runner)
        self.await_state(lambda: (self.dir / "booted").exists())
        self.call("wait-ready", "sample")
        marker = self.dir / "pause-send"
        marker.touch()
        with subprocess.Popen([self.vm, "exec", "sample", "--", sys.executable, "-c",
                               "from pathlib import Path; import time; Path('executing').touch(); "
                               "exec(\"while not Path('finish').exists(): time.sleep(.02)\")"],
                              env=self.env) as proc:
            try:
                self.await_state(lambda: (self.dir / "sending").exists())
                with (self.dir.parent / ".locks/sample.launch").open() as lock:
                    with self.assertRaises(BlockingIOError):
                        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    marker.unlink()
                    self.await_state(lambda: (self.dir / "executing").exists())
                    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            finally:
                marker.unlink(missing_ok=True)
                (self.dir / "finish").touch()
            self.assertEqual(proc.wait(3), 0)

    def test_command_instance_and_restart(self):
        self.enable_commands()
        instance = self.dir / "instance"
        instance.write_text("a" * 32)
        instance.chmod(0o600)
        self.dir.chmod(0o700)
        self.call("run", "--detach", "sample")
        self.call("wait-ready", "sample")
        (self.dir / "pause").touch()
        with subprocess.Popen([self.vm, "wait-ready", "sample", "--timeout", "10"], env=self.env,
                              stderr=subprocess.PIPE) as old:
            try:
                self.await_state(lambda: (self.dir / "authenticated").exists())
                self.call("stop", "sample")
                self.assert_clean()
                (self.dir / "exit").unlink()
                instance.write_text("b" * 32)
                self.call("run", "--detach", "sample")
            finally:
                (self.dir / "pause").unlink()
            self.assertNotEqual(old.wait(3), 0)
        self.call("wait-ready", "sample", "--timeout", "2")
        instance.write_text("c" * 32)
        refused = self.call("exec", "sample", "--", "touch", "replacement", check=False)
        self.assertEqual(refused.returncode, 125)
        self.assertFalse((self.dir / "replacement").exists())

    def test_command_wait_deadline(self):
        self.enable_commands()
        (self.dir / "stall").touch()
        self.call("run", "--detach", "sample")
        start = time.monotonic()
        self.assertNotEqual(self.call("wait-ready", "sample", "--timeout", "1", check=False).returncode, 0)
        self.assertTrue((self.dir / "connected").exists())
        elapsed = time.monotonic() - start
        self.assertGreaterEqual(elapsed, .9)
        self.assertLess(elapsed, 2)
        (self.dir / "connected").unlink()
        (self.dir / "stall").unlink()
        self.call("wait-ready", "sample")
        (self.dir / "stall").touch()
        with subprocess.Popen([self.vm, "wait-ready", "sample", "--timeout", "30"], env=self.env,
                              stderr=subprocess.PIPE) as waiting:
            self.await_state(lambda: (self.dir / "connected").exists())
            with self.pending_stop():
                self.assertNotEqual(waiting.wait(2), 0)
        self.assert_clean()

    def test_detach_and_revoke(self):
        self.call("run", "--gpg-agent", "--detach", "--ssh-agent", "--", "sample")
        self.assertEqual(self.listing()["forwarding"], ["ssh", "gpg"])
        self.assertIn("forwarding=ssh,gpg", self.call("list").stdout)
        record = json.loads(next(self.dir.glob(".launch-*/forwarding.json")).read_bytes())
        self.env["BASH_FUNC_systemctl%%"] = (
            '() { if [[ $* == "--user is-active nixarchy-vm-sample" && -e "$HOME/unit-active" ]]; '
            'then touch "$HOME/unit-queried"; echo active; fi; }')
        # Prove this is still the invoker's descriptor in the detached unit.
        with socket.create_connection(("127.0.0.1", record["ports"]["ssh"]), timeout=2) as client:
            client.sendall(helper.auth_frame("ssh", record["secret"]))
            with self.pending_stop() as stop:
                self.assertEqual(client.recv(1), b"")
                row = self.listing()
                self.assertTrue(row["running"])
                self.assertEqual(row["forwarding"], [])
                # The user unit can outlive the runner's lock.
                unit = self.root / "unit-active"
                unit.touch()
                try:
                    (self.dir / "exit").touch()
                    self.await_state(lambda: (self.root / "unit-queried").exists())
                    self.assertIsNone(stop.poll())
                finally:
                    unit.unlink()
        self.assert_clean()
        (self.dir / ".launch-stale").mkdir()
        self.assertEqual(self.listing()["forwarding"], [])

    def make_clone(self):
        """The sample VM as a nixarchy-clone, with stand-ins for the seed and virtiofsd (#2377)."""
        (self.dir / "template").write_text("nixarchy-clone\n")
        setting = self.root / ".config/ai-mirror/test-desktop.json"
        setting.parent.mkdir(parents=True)
        setting.write_text("{}")
        for tag in ("work0", "secrets", "clone-home"):
            share = self.root / "runner/share/microvm/virtiofs" / tag
            share.mkdir(parents=True)
            (share / "socket").write_text(f"{tag}.sock\n")
        seed = self.root / "seed"
        seed.write_text(f"""#!{sys.executable}
import os, sys, time
from pathlib import Path
root, out = Path({str(self.root)!r}), Path(sys.argv[2])
assert sys.argv[1] == "--out" and not any(out.iterdir()) and out.stat().st_mode & 0o777 == 0o700
assert not Path("/proc/self/fd/9").exists(), "the seed inherited the VM lock"
(out / "files").mkdir()
(out / "files/login").write_text((root / "login").read_text())
(root / "seeding").write_text(str(os.getpid()))
while (root / "hold-seed").exists():
    time.sleep(.02)  # why: polls for the test to release the copy; its caller has the deadline
if (root / "fail-seed").exists():
    sys.exit("ai-mirror-seed: chrome: no such profile")
print("total: 1 file")
""")
        daemon = self.root / "virtiofsd"
        daemon.write_text(f"""#!{sys.executable}
import signal, socket, sys
from pathlib import Path
args = dict(a.split("=", 1) for a in sys.argv[1:] if "=" in a)
name, shared = args["--socket-path"], Path(args["--shared-dir"])
if name == "clone-home.sock":
    assert "--readonly" in sys.argv
    Path({str(self.root)!r}, "served").write_text(str(shared) + "\\n" + (shared / "files/login").read_text())
if name == "secrets.sock":
    Path({str(self.root)!r}, "secret-names").write_text(" ".join(sorted(p.name for p in shared.iterdir())))
with socket.socket(socket.AF_UNIX) as server:
    server.bind(name)
    server.listen()
    signal.pause()
""")
        for program in (seed, daemon):
            program.chmod(0o700)
        script = self.vm.read_text()
        script, seeds = re.subn(r"/nix/store/\S+/libexec/ai-mirror-seed", str(seed), script)
        script, daemons = re.subn(r"/nix/store/\S+/bin/virtiofsd ", f"{daemon} ", script)
        self.assertTrue(seeds == 1 and daemons, "the CLI no longer runs the seed or virtiofsd")
        self.vm.write_text(script)
        self.env["BASH_FUNC_virtiofsd%%"] = f"() {{ exec {daemon} \"$@\"; }}"
        self.env["BASH_FUNC_unshare%%"] = "() { return 0; }"
        (self.root / "login").write_text("first")
        self.snapshot = self.dir.parent / ".snapshots/sample"

    def again(self):
        for name in ("exit", "booted"):
            (self.dir / name).unlink(missing_ok=True)

    def test_clone_serves_this_launchs_logins(self):
        self.make_clone()
        secrets_dir = self.dir / "secrets"
        secrets_dir.mkdir(mode=0o700)
        for name in ("KEYRING_PASSWORD", "TOKEN"):
            (secrets_dir / name).write_text("dummy")
            (secrets_dir / name).chmod(0o600)
        for login, start in (("first", ["run", "--detach"]), ("second", ["run", "--detach", "--no-ssh-agent", "--no-gpg-agent"])):
            (self.root / "login").write_text(login)
            self.call(*start, "sample")
            # Without lanes, `run --detach` returns before the guest boots.
            self.await_state(lambda: (self.dir / "booted").exists())
            self.assertEqual((self.root / "served").read_text().split("\n"), [str(self.snapshot / "clone"), login])
            self.assertEqual((self.root / "secret-names").read_text(), "TOKEN")
            self.assertTrue((self.dir / "mcp-token").exists())
            self.call("stop", "sample")
            self.assert_clean()
            self.await_state(lambda: not self.snapshot.exists())
            self.assertFalse((self.dir / "mcp-token").exists())
            self.again()
        # Another template gets no logins, even where one was served before.
        (self.dir / "template").write_text("shell\n")
        shutil.rmtree(self.root / "runner/share/microvm/virtiofs/clone-home")
        (self.root / "seeding").unlink()
        self.call("run", "--detach", "--ssh-agent", "sample")
        self.assertFalse((self.root / "seeding").exists() or (self.snapshot / "clone").exists())
        self.assertEqual((self.root / "secret-names").read_text(), "KEYRING_PASSWORD TOKEN")

    def test_clone_seed_failures_reach_the_caller(self):
        self.make_clone()
        fake_key = "-----BEGIN OPENSSH " + "PRIVATE KEY-----"
        for start in (["--detach"], [], ["--detach", "--no-ssh-agent", "--no-gpg-agent"]):
            (self.root / "fail-seed").touch()
            r = self.call("run", *start, "sample", check=False)
            self.assertNotEqual(r.returncode, 0)
            self.assertIn("could not copy your logins: ai-mirror-seed: chrome: no such profile", r.stderr)
            (self.root / "fail-seed").unlink()
            (self.root / "login").write_text(fake_key)
            r = self.call("run", *start, "sample", check=False)
            self.assertNotEqual(r.returncode, 0)
            self.assertIn("a private key is in the copied logins: files/login", r.stderr)
            self.assertNotIn(fake_key, r.stderr)
            (self.root / "login").write_text("first")
            self.await_state(lambda: not self.snapshot.exists())
            self.assertFalse((self.dir / "booted").exists())

    def test_clone_interrupted_seed_leaves_nothing(self):
        self.make_clone()
        (self.root / "hold-seed").touch()
        for number in (signal.SIGTERM, signal.SIGKILL):
            (self.root / "seeding").unlink(missing_ok=True)
            with subprocess.Popen([self.vm, "run", "sample"], env=self.env, stdin=subprocess.DEVNULL,
                                  stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) as run:
                self.await_state(lambda: (self.root / "seeding").exists() and (self.root / "seeding").read_text())
                seed = Path("/proc", (self.root / "seeding").read_text())
                self.assertEqual(self.listing()["name"], "sample")  # answers while the logins are copied
                self.assertTrue((self.snapshot / "clone/files/login").exists())
                # SIGTERM to the supervisor; SIGKILL to the launcher under it.
                parent = int((seed / "stat").read_text().rsplit(")", 1)[1].split()[1])
                os.kill(run.pid if number == signal.SIGTERM else parent, number)
                run.wait(5)
            self.await_state(lambda: not seed.exists())
            self.await_state(lambda: not self.snapshot.exists())
        (self.root / "hold-seed").unlink()
        self.call("run", "--detach", "sample")
        self.assertEqual((self.root / "served").read_text().split("\n")[1], "first")

    def test_stop_resends_a_lost_power_off(self):
        self.set_shutdown('echo call >> power-calls\n'
                          '[ "$(wc -l < power-calls)" -gt 1 ] || exec sleep 8\ntouch exit\n')
        self.call("run", "--gpg-agent", "--detach", "--ssh-agent", "--", "sample")
        self.call("stop", "sample")
        self.assertGreaterEqual(len((self.dir / "power-calls").read_text().splitlines()), 2)
        self.assertFalse(self.listing()["running"])
        self.assert_clean()

    def test_stop_before_qemu_listens(self):
        # #2121 review: right after start, microvm-shutdown finds no QEMU socket
        # and exits 0 at once. The CLI must resend while the runner is alive.
        self.set_shutdown('echo call >> power-calls\n'
                          '[ "$(wc -l < power-calls)" -gt 1 ] || exit 0\ntouch exit\n')
        self.call("run", "--gpg-agent", "--detach", "--ssh-agent", "--", "sample")
        self.call("stop", "sample")
        self.assertGreaterEqual(len((self.dir / "power-calls").read_text().splitlines()), 2)
        self.assertFalse(self.listing()["running"])
        self.assert_clean()

    def test_stop_returns_helper_error(self):
        self.set_shutdown("echo call >> power-calls\nexit 3\n")
        self.call("run", "--detach", "--ssh-agent", "sample")
        stop = self.call("stop", "sample", check=False)
        self.assertEqual(stop.returncode, 3, stop.stderr)
        self.assertEqual((self.dir / "power-calls").read_text(), "call\n")
        row = self.listing()
        self.assertTrue(row["running"])
        self.assertEqual(row["forwarding"], [])

    def test_stop_timeout_reaps_helper_group_and_allows_retry(self):
        self.env["NIXARCHY_VM_STOP_TIMEOUT"] = "2"
        group_lock = self.dir / "power-group"
        group_lock.touch()
        # The child inherits both the TERM disposition and the lock.
        self.set_shutdown("trap '' TERM\nexec 3<power-group\nflock -s 3\n"
                          "sleep 8 &\necho started >> power-calls\nwait\n")
        self.call("run", "--detach", "--ssh-agent", "sample")
        start = time.monotonic()
        stop = self.call("stop", "sample", check=False)
        self.assertEqual(stop.returncode, 1, stop.stderr)
        self.assertIn("did not stop within 2s", stop.stderr)
        self.assertTrue(1 <= time.monotonic() - start < 6)
        self.assertIn("started", (self.dir / "power-calls").read_text())
        with group_lock.open() as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        self.assertTrue(self.listing()["running"])
        with chdir(self.dir), socket.socket(socket.AF_UNIX) as owner:
            owner.settimeout(2)
            owner.connect(helper.owner_address())
            owner.sendall(b"list\n")
            with owner.makefile("rb") as stream:
                self.assertEqual(stream.readline(64), b"[]\n")

        self.set_shutdown("touch exit\n")
        self.call("stop", "sample")
        self.assertFalse(self.listing()["running"])
        self.assert_clean()

    @contextmanager
    def qmp_peer(self, stalled=False):
        path = self.dir / "nixos.sock"
        received = []
        release = threading.Event()

        def qmp():
            with sock:
                try:
                    conn, _ = sock.accept()
                    with conn, conn.makefile("rb") as stream:
                        conn.settimeout(5)
                        for line in stream:
                            command = json.loads(line)["execute"]
                            received.append(command)
                            if command == "quit":
                                if stalled:
                                    release.wait()
                                else:
                                    (self.dir / "exit").touch()
                                break
                except TimeoutError:
                    pass
                finally:
                    path.unlink()

        with socket.socket(socket.AF_UNIX) as sock:
            sock.bind(str(path))
            sock.listen()
            sock.settimeout(5)
            thread = threading.Thread(target=qmp, daemon=True)
            thread.start()
            try:
                yield received
            finally:
                release.set()
                thread.join(6)
                self.assertFalse(thread.is_alive())

    def test_forced_stop_after_owner(self):
        self.set_shutdown("exit 3\n")
        self.call("run", "--gpg-agent", "--detach", "--ssh-agent", "--", "sample")
        with self.qmp_peer() as received:
            self.call("stop", "--force", "sample")
        self.assertEqual(received, ["qmp_capabilities", "quit"])
        self.assertFalse(self.listing()["running"])
        self.assert_clean()

    def test_forced_stop_with_stalled_qmp(self):
        self.env["NIXARCHY_VM_STOP_TIMEOUT"] = "2"
        self.call("run", "--detach", "--ssh-agent", "sample")
        with self.qmp_peer(stalled=True) as received:
            start = time.monotonic()
            stop = self.call("stop", "--force", "sample", check=False)
            self.assertEqual(stop.returncode, 1, stop.stderr)
            self.assertIn("did not quit within 2s", stop.stderr)
            self.assertTrue(1 <= time.monotonic() - start < 6)
        self.assertEqual(received, ["qmp_capabilities", "quit"])
        row = self.listing()
        self.assertTrue(row["running"])
        self.assertEqual(row["forwarding"], [])

    def test_handoff_failures_and_exec_failure(self):
        for marker in ("sender-failure", "receiver-failure"):
            with self.subTest(marker=marker):
                (self.dir / marker).touch()
                self.assertNotEqual(self.call("run", "--detach", "--ssh-agent", "sample", check=False).returncode, 0)
                self.assert_clean()
                (self.dir / marker).unlink()
        self.runner.unlink()
        self.assertNotEqual(self.call("run", "--ssh-agent", "sample", check=False).returncode, 0)
        self.assert_clean()

    def test_pending_launch(self):
        (self.dir / "partial").touch()
        for action in ("stop", "interrupt", "exit", "timeout"):
            with self.subTest(action=action):
                env = {**self.env, "NIXARCHY_VM_DETACH_TIMEOUT": "1" if action == "timeout" else "8"}
                proc = subprocess.Popen([self.vm, "run", "--ssh-agent", "--gpg-agent", "sample"],
                                        env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                try:
                    self.await_state(lambda: (self.dir / "booted").exists())
                    self.assertEqual(self.listing()["forwarding"], [])
                    if action == "stop":
                        self.assertNotEqual(self.call("run", "--detach", "sample", check=False).returncode, 0)
                        self.call("stop", "sample")
                    elif action == "interrupt":
                        proc.send_signal(signal.SIGTERM)
                    elif action == "exit":
                        (self.dir / "exit").touch()
                    self.assertNotEqual(proc.wait(6), 0)
                finally:
                    (self.dir / "exit").touch()
                    proc.wait(6)
                self.assert_clean()
                (self.dir / "booted").unlink()
                (self.dir / "exit").unlink()


if __name__ == "__main__":
    unittest.main()
