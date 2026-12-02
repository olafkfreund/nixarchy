"""Exercise the host endpoint helpers with private synthetic sockets."""

import os
import runpy
import socket
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch


helper = runpy.run_path(str(Path(__file__).resolve().parents[1] / "pkgs/microvm-agent-forwarding.py"))
pin_endpoint = helper["pin_endpoint"]
connect_endpoint = helper["connect_endpoint"]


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


if __name__ == "__main__":
    unittest.main()
