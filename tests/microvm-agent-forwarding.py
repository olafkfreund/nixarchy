"""Exercise the host endpoint helpers with private synthetic sockets."""

import asyncio
import importlib.util
import os
import secrets
import sys
import socket
import tempfile
import unittest
from pathlib import Path
from unittest.mock import MagicMock, patch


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


if __name__ == "__main__":
    unittest.main()
