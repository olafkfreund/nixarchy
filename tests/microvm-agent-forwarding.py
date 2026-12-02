"""Exercise both sides of forwarding with private synthetic sockets."""

import asyncio
import importlib.util
import json
import os
import secrets
import sys
import socket
import tempfile
import unittest
from contextlib import asynccontextmanager
from pathlib import Path
from unittest.mock import AsyncMock, MagicMock, patch


path = Path(__file__).resolve().parents[1] / "pkgs/microvm-agent-forwarding.py"
if sys.argv[1:2] == ["--helper"]:
    path = Path(sys.argv[2])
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
            with self.assertRaises(FileNotFoundError), helper.pin_lanes(["ssh", "gpg"]):
                self.fail("published partial endpoint set")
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


if __name__ == "__main__":
    unittest.main()
