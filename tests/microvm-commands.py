"""Standalone command protocol checks with connected local sockets and synthetic keys."""

import contextlib
import hmac
import importlib.util
import os
from pathlib import Path
import signal
import socket
import sys
import tempfile
import threading
import time
import unittest
from unittest.mock import patch

source = Path(__file__).resolve().parents[1] / "pkgs/microvm-commands.py"
spec = importlib.util.spec_from_file_location("commands", source)
cmd = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cmd)
KEY = bytes(range(32))
PYTHON = os.fsencode(sys.executable)


def deadline():
    return time.monotonic() + 5


@contextlib.contextmanager
def connection(handler):
    host, guest = socket.socketpair()
    errors = []

    def run():
        with guest:
            try:
                handler(guest)
            except Exception as exc:
                errors.append(exc)

    thread = threading.Thread(target=run, daemon=True)
    thread.start()
    try:
        with host:
            yield host
    finally:
        thread.join(6)
        if thread.is_alive():
            raise AssertionError("guest did not finish")
    if errors:
        raise errors[0]


class Commands(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.env = {"HOME": directory.name, "PATH": str(Path(sys.executable).parent)}

    def guest(self, sock):
        cmd.handle(sock, KEY, deadline(), dev_uid=os.geteuid(), env=self.env)

    def execute(self, argv, data=b""):
        with (tempfile.TemporaryFile() as src, tempfile.TemporaryFile() as out,
              tempfile.TemporaryFile() as err, connection(self.guest) as sock):
            src.write(data)
            src.seek(0)
            cmd.authenticate(sock, KEY, deadline())
            cmd.send_exec(sock, argv, deadline())
            code = cmd.stream_result(sock, src.fileno(), out.fileno(), err.fileno())
            out.seek(0)
            err.seek(0)
            return code, out.read(), err.read()

    def test_argv_and_context(self):
        args = [b"", b"two words", b"'", b'"', b"\\", b"\n", b"-n", b"--",
                b"*", b"$(unused)", b"\xff"]
        code = b"""import os,sys
assert os.getcwd() == os.environ['HOME']
assert 'COMMANDS_TEST_PARENT_ONLY' not in os.environ
args = list(map(os.fsencode, sys.argv[1:]))
os.write(1, bytes([len(args)]) + b'\\0'.join(args))
"""
        with patch.dict(os.environ, COMMANDS_TEST_PARENT_ONLY="synthetic"):
            result = self.execute([os.path.basename(PYTHON), b"-c", code, *args])
        self.assertEqual(result, (0, bytes([len(args)]) + b"\0".join(args), b""))

    def test_full_pipes(self):
        data = bytes(range(256)) * 8192
        code = b"""import sys
data = bytes(range(256)) * 8192
sys.stderr.buffer.write(data[::-1])
sys.stdout.buffer.write(data)
assert sys.stdin.buffer.read() == data
"""
        self.assertEqual(self.execute([PYTHON, b"-c", code], data), (0, data, data[::-1]))

    def test_live_output(self):
        # The command cannot exit until the host has received its first byte.
        with (connection(self.guest) as sock, tempfile.TemporaryFile() as err,
              contextlib.ExitStack() as stack):
            def pipe():
                return [stack.enter_context(os.fdopen(fd, mode, buffering=0))
                        for fd, mode in zip(os.pipe(), ("rb", "wb"))]

            src, answer = pipe()
            observation, out = pipe()
            cmd.authenticate(sock, KEY, deadline())
            cmd.send_exec(sock, [PYTHON, b"-c",
                          b"import os; os.write(1,b'?'); assert os.read(0,1)==b'!'"], deadline())

            def reply():
                if observation.read(1) == b"?":
                    answer.write(b"!")
                answer.close()

            thread = threading.Thread(target=reply, daemon=True)
            thread.start()
            self.assertEqual(cmd.stream_result(sock, src.fileno(), out.fileno(), err.fileno()), 0)
            thread.join(1)
            self.assertFalse(thread.is_alive())

    def test_results(self):
        for status in (0, 42, 125, 255):
            with self.subTest(status=status):
                self.assertEqual(self.execute([PYTHON, b"-c", f"exit({status})".encode()])[0],
                                 status)
        self.assertEqual(self.execute([PYTHON, b"-c", b"import os; os.kill(os.getpid(),15)"])[0],
                         128 + signal.SIGTERM)
        self.assertEqual(self.execute([b"no-such-command"])[0], 127)
        program = Path(self.env["HOME"]) / "plain"
        program.write_bytes(b"exit 12\n")
        program.chmod(0o700)
        self.assertEqual(self.execute([os.fsencode(program)])[0], 126)

    def test_probe(self):
        with connection(self.guest) as sock:
            cmd.authenticate(sock, KEY, deadline())
            cmd.probe(sock, deadline())

    def test_stalled_authentication(self):
        def slow_peer(peer):
            cmd._read(peer, 32)
            try:
                for _ in range(32):
                    time.sleep(0.025)
                    peer.sendall(b"x")
            except BrokenPipeError:
                pass

        with connection(slow_peer) as sock:
            start = time.monotonic()
            with self.assertRaises(cmd.TransportError) as error:
                cmd.authenticate(sock, KEY, start + 0.15)
            elapsed = time.monotonic() - start
            self.assertEqual(error.exception.outcome, "not-started")
            self.assertLess(elapsed, 0.65, "partial reads renewed the deadline")

    def test_missing_guest_acceptance(self):
        def unconfirmed(peer):
            host = cmd._read(peer, 32)
            guest = os.urandom(32)
            peer.sendall(guest + cmd._proof(KEY, b"guest", host + guest))
            self.assertEqual(cmd._read(peer, 32), cmd._proof(KEY, b"host", host + guest))
            peer.shutdown(socket.SHUT_WR)
            self.assertEqual(peer.recv(1), b"", "request sent before host proof accepted")

        with connection(unconfirmed) as sock:
            with self.assertRaises(cmd.TransportError) as error:
                cmd.authenticate(sock, KEY, deadline())
                cmd.send_exec(sock, [b"private-operand"], deadline())
            self.assertEqual(error.exception.outcome, "not-started")
            sock.shutdown(socket.SHUT_WR)

    def test_guest_handshake_deadline(self):
        def receiving(peer):
            cmd.handle(peer, KEY, time.monotonic() + 0.15, dev_uid=os.geteuid(), env=self.env)

        with self.assertRaises(TimeoutError), connection(receiving) as sock:
            sock.settimeout(0.75)
            sock.sendall(b"partial")
            try:
                self.assertEqual(sock.recv(1), b"")
            except TimeoutError:
                self.fail("guest did not enforce its own handshake deadline")

    def test_missing_home_is_invocation_failure(self):
        self.env["HOME"] += "/absent"
        self.assertEqual(self.execute([PYTHON, b"-c", b"pass"]), (126, b"", b""))

    def test_predispatch(self):
        with contextlib.ExitStack() as stack:
            host, guest = [stack.enter_context(s) for s in socket.socketpair()]
            with self.assertRaises(cmd.TransportError) as error:
                cmd.send_exec(host, [b"valid"], time.monotonic() - 1)
            self.assertEqual(error.exception.outcome, "not-started")
            for argv in ([], [b""], [b"ok", b"x\0y"], [b"x" * cmd.MAX_REQUEST]):
                with self.assertRaises(ValueError):
                    cmd.send_exec(host, argv, deadline())
            host.shutdown(socket.SHUT_WR)
            self.assertEqual(guest.recv(1), b"")

    def test_bad_guest_never_gets_request(self):
        old = []
        for mode in ("wrong key", "replay", "role reversal", "wrong protocol"):
            def impostor(sock):
                host = cmd._read(sock, 32)
                guest = os.urandom(32)
                if not old:
                    old.extend((host, guest, cmd._proof(KEY, b"guest", host + guest)))
                proof = cmd._proof(b"f" * 32, b"guest", host + guest)
                if mode == "replay":
                    self.assertNotEqual(host, old[0])
                    guest, proof = old[1:]
                if mode == "role reversal":
                    proof = cmd._proof(KEY, b"host", host + guest)
                if mode == "wrong protocol":
                    proof = hmac.digest(KEY, b"forwarding/guest" + host + guest, "sha256")
                sock.sendall(guest + proof)
                sock.shutdown(socket.SHUT_WR)
                self.assertEqual(sock.recv(4096), b"", "unverified guest received client bytes")

            with self.subTest(mode=mode), connection(impostor) as sock:
                with self.assertRaises(cmd.TransportError) as error:
                    cmd.authenticate(sock, KEY, deadline())
                    cmd.send_exec(sock, [b"private-operand"], deadline())
                self.assertEqual(error.exception.outcome, "not-started")
                sock.shutdown(socket.SHUT_WR)

    def test_guest_rejects_host_replay_and_reflection(self):
        saved = []
        for mode in ("reflection", "replay"):
            with self.subTest(mode=mode):
                with self.assertRaisesRegex(OSError, "authentication failed"), connection(self.guest) as sock:
                    host = b"h" * 32
                    sock.sendall(host)
                    guest = cmd._read(sock, 32)
                    proof = cmd._read(sock, 32)
                    if not saved:
                        saved.extend((guest, cmd._proof(KEY, b"host", host + guest)))
                    else:
                        self.assertNotEqual(guest, saved[0])
                    sock.sendall(saved[1] if mode == "replay" else proof)
                    self.assertFalse(sock.recv(1), "guest accepted an invalid host proof")

    def test_malformed_request(self):
        size = cmd.SIZE.pack
        for body, error in [(size(0), ValueError), (size(cmd.MAX_ARGS + 1), ValueError),
                            (size(1) + size(0), ValueError),
                            (size(1) + size(1) + b"\0", ValueError),
                            (size(1) + size(cmd.MAX_REQUEST), ValueError),
                            (size(1) + size(4) + b"x", OSError)]:
            with self.subTest(body=body), self.assertRaises(error), connection(self.guest) as sock:
                cmd.authenticate(sock, KEY, deadline())
                for byte in b"E" + body:
                    sock.sendall(bytes([byte]))
                sock.shutdown(socket.SHUT_WR)
                self.assertEqual(sock.recv(1), b"")

    def test_disconnect_after_dispatch(self):
        def drop(peer):
            self.assertEqual(cmd._read(peer, 10), b"E" + cmd.SIZE.pack(1) + cmd.SIZE.pack(1) + b"x")
            peer.sendall(b"X")  # Truncated final status.

        with connection(drop) as sock, tempfile.TemporaryFile() as stream:
            cmd.send_exec(sock, [b"x"], deadline())
            with self.assertRaises(cmd.TransportError) as error:
                cmd.stream_result(sock, stream.fileno(), stream.fileno(), stream.fileno())
            self.assertEqual(error.exception.outcome, "unknown")

    def test_malformed_output(self):
        frame_size = cmd.SIZE.pack
        for payload, message in (
            (b"Z" + frame_size(1) + b"xX\0", "invalid command output tag"),
            (b"O" + frame_size(0) + b"X\0", "invalid command output size"),
            (b"O" + frame_size(cmd.CHUNK + 1) + b"x" * (cmd.CHUNK + 1) + b"X\0",
             "invalid command output size"),
            (b"O" + frame_size(4) + b"x", "incomplete command message"),
        ):
            def respond(peer):
                cmd._read(peer, 10)
                peer.sendall(payload)

            with (self.subTest(message=message), connection(respond) as sock,
                  tempfile.TemporaryFile() as stream):
                cmd.send_exec(sock, [b"x"], deadline())
                with self.assertRaisesRegex(cmd.TransportError, message) as error:
                    cmd.stream_result(sock, stream.fileno(), stream.fileno(), stream.fileno())
                self.assertEqual(error.exception.outcome, "unknown")


if __name__ == "__main__":
    signal.alarm(30)
    unittest.main()
