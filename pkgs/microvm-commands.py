"""One command per connected socket. The caller owns the socket and launch lock."""

import hashlib
import hmac
import json
import os
from pathlib import Path
import pwd
import re
import runpy
import selectors
import socket
import socketserver
import struct
import subprocess
import sys
import time


SIZE = struct.Struct("!I")
CHUNK = 64 * 1024
MAX_ARGS = 65536
MAX_REQUEST = 2 * 1024 * 1024
DOMAIN = b"nixarchy/microvm-commands/v1\0"


class TransportError(OSError):
    def __init__(self, outcome, message):
        super().__init__(message)
        self.outcome = outcome


def _timeout(sock, deadline):
    remaining = deadline - time.monotonic()
    if remaining <= 0:
        raise TimeoutError("command deadline expired")
    sock.settimeout(remaining)


def _read(sock, size, deadline=None):
    data = bytearray()
    while len(data) < size:
        if deadline is not None:
            _timeout(sock, deadline)
        part = sock.recv(size - len(data))
        if not part:
            raise OSError("incomplete command message")
        data.extend(part)
    return bytes(data)


def _send(sock, data, deadline):
    _timeout(sock, deadline)
    sock.sendall(data)


def _proof(key, role, transcript):
    if not isinstance(key, bytes) or len(key) != 32:
        raise ValueError("command key must be 32 bytes")
    return hmac.digest(key, DOMAIN + role + transcript, hashlib.sha256)


def _verify(sock, expected, deadline):
    if not hmac.compare_digest(_read(sock, len(expected), deadline), expected):
        raise OSError("command authentication failed")


def authenticate(sock, key, deadline):
    """Host handshake. Deadlines are absolute time.monotonic() values."""
    try:
        host = os.urandom(32)
        _send(sock, host, deadline)
        transcript = host + _read(sock, 32, deadline)
        _verify(sock, _proof(key, b"guest", transcript), deadline)
        _send(sock, _proof(key, b"host", transcript), deadline)
        _verify(sock, _proof(key, b"accepted", transcript), deadline)
    except OSError as exc:
        raise TransportError("not-started", str(exc)) from exc


def probe(sock, deadline):
    """Request readiness after authenticate(), under the original deadline."""
    try:
        _send(sock, b"?", deadline)
        if _read(sock, 1, deadline) != b"!":
            raise OSError("invalid command readiness reply")
    except OSError as exc:
        raise TransportError("not-started", str(exc)) from exc


def _check_arg(index, arg):
    if type(arg) is not bytes or b"\0" in arg or (index == 0 and not arg):
        raise ValueError("invalid command argument")


def send_exec(sock, argv, deadline):
    """After authenticate(), revalidate under the launch lock and call once."""
    if not 0 < len(argv) <= MAX_ARGS:
        raise ValueError("invalid argument count")
    request = bytearray(b"E" + SIZE.pack(len(argv)))
    for index, arg in enumerate(argv):
        _check_arg(index, arg)
        if len(request) + SIZE.size + len(arg) > MAX_REQUEST:
            raise ValueError("command request too large")
        request.extend(SIZE.pack(len(arg)))
        request.extend(arg)
    try:
        _timeout(sock, deadline)
    except OSError as exc:
        raise TransportError("not-started", str(exc)) from exc
    try:
        sock.sendall(request)
    except OSError as exc:
        raise TransportError("unknown", str(exc)) from exc


def _argv(sock, deadline):
    count, = SIZE.unpack(_read(sock, SIZE.size, deadline))
    if not 0 < count <= MAX_ARGS:
        raise ValueError("invalid argument count")
    budget = MAX_REQUEST - 1 - SIZE.size * (count + 1)
    argv = []
    for index in range(count):
        size, = SIZE.unpack(_read(sock, SIZE.size, deadline))
        if size > budget:
            raise ValueError("command request too large")
        budget -= size
        arg = _read(sock, size, deadline)
        _check_arg(index, arg)
        argv.append(arg)
    return argv


def stream_result(sock, stdin, stdout, stderr):
    """After send_exec(), release the lock and pump blocking file descriptors."""
    try:
        sock.settimeout(None)
        with selectors.PollSelector() as poll:
            poll.register(sock, selectors.EVENT_READ)
            poll.register(stdin, selectors.EVENT_READ)
            pending = b""
            while True:
                for entry, events in poll.select():
                    if entry.fileobj is not sock:
                        pending = os.read(stdin, CHUNK)
                        poll.unregister(stdin)
                        if pending:
                            poll.modify(sock, selectors.EVENT_READ | selectors.EVENT_WRITE)
                        else:
                            try:
                                sock.shutdown(socket.SHUT_WR)
                            except OSError:
                                pass  # A completed result may already be buffered.
                        continue
                    if events & selectors.EVENT_READ:
                        tag = _read(sock, 1)
                        if tag == b"X":
                            return _read(sock, 1)[0]
                        if tag not in (b"O", b"D"):
                            raise OSError("invalid command output tag")
                        size, = SIZE.unpack(_read(sock, SIZE.size))
                        if not 0 < size <= CHUNK:
                            raise OSError("invalid command output size")
                        data = _read(sock, size)
                        dest = stdout if tag == b"O" else stderr
                        while data:
                            data = data[os.write(dest, data):]
                    if events & selectors.EVENT_WRITE:
                        try:
                            sent = sock.send(pending, socket.MSG_DONTWAIT)
                        except BlockingIOError:
                            continue
                        except BrokenPipeError:
                            poll.modify(sock, selectors.EVENT_READ)
                            continue
                        pending = pending[sent:]
                        if not pending:
                            poll.modify(sock, selectors.EVENT_READ)
                            poll.register(stdin, selectors.EVENT_READ)
    except (OSError, ValueError) as exc:
        raise TransportError("unknown", str(exc)) from exc


def _pump(sock, child):
    with selectors.PollSelector() as poll:
        poll.register(sock, selectors.EVENT_READ)
        poll.register(child.stdout, selectors.EVENT_READ, b"O")
        poll.register(child.stderr, selectors.EVENT_READ, b"D")
        outputs = 2
        pending = b""
        while outputs or child.poll() is None:
            # A child can close both outputs and continue reading stdin until exit.
            for entry, _ in poll.select(None if outputs else 0.1):
                if entry.fileobj is sock:
                    pending = sock.recv(CHUNK)
                    poll.unregister(sock)
                    if pending:
                        poll.register(child.stdin, selectors.EVENT_WRITE)
                    else:
                        child.stdin.close()
                elif entry.fileobj is child.stdin:
                    try:
                        pending = pending[os.write(entry.fd, pending):]
                    except BlockingIOError:
                        continue
                    except BrokenPipeError:
                        poll.unregister(child.stdin)
                        child.stdin.close()
                        continue
                    if not pending:
                        poll.unregister(child.stdin)
                        poll.register(sock, selectors.EVENT_READ)
                else:
                    data = os.read(entry.fd, CHUNK)
                    if data:
                        sock.sendall(entry.data + SIZE.pack(len(data)) + data)
                    else:
                        poll.unregister(entry.fd)
                        outputs -= 1
    return child.wait()


def handle(sock, key, deadline, *, dev_uid, env):
    """Serve one host-CID-checked socket in the template's confined dev service.

    Integration supplies dev's UID and explicit launch environment (HOME, PATH
    and granted access). Groups and sandbox restrictions come from the service.
    """
    home = env.get("HOME", "")
    if os.geteuid() != dev_uid or not env.get("PATH") or not os.path.isabs(home):
        raise ValueError("invalid dev command context")
    host = _read(sock, 32, deadline)
    guest = os.urandom(32)
    transcript = host + guest
    _send(sock, guest + _proof(key, b"guest", transcript), deadline)
    _verify(sock, _proof(key, b"host", transcript), deadline)
    _send(sock, _proof(key, b"accepted", transcript), deadline)
    verb = _read(sock, 1, deadline)
    if verb == b"?":
        _send(sock, b"!", deadline)
        return
    if verb != b"E":
        raise ValueError("invalid command verb")
    argv = _argv(sock, deadline)
    sock.settimeout(None)
    try:
        child = subprocess.Popen(argv, cwd=home, env=env, stdin=subprocess.PIPE,
                                 stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    except FileNotFoundError:
        code = 127 if os.path.isdir(home) else 126
    except OSError:
        code = 126
    else:
        with child:
            try:
                os.set_blocking(child.stdin.fileno(), False)
                code = _pump(sock, child)
            finally:
                if child.poll() is None:
                    child.kill()
        if code < 0:
            code = 128 - code
    sock.sendall(b"X" + bytes([code]))


def read_key(path):
    with path.open("rb") as record:
        data = record.read(4097)
    if len(data) > 4096:
        raise ValueError("oversized command record")

    def single_field(pairs):
        if len(pairs) != 1:
            raise ValueError("expected one command record field")
        return dict(pairs)

    record = json.loads(data, object_pairs_hook=single_field)
    if not isinstance(record, dict) or not isinstance(record.get("key"), str):
        raise ValueError("invalid command record")
    if not re.fullmatch("[0-9a-f]{64}", record["key"]):
        raise ValueError("invalid command key")
    return bytes.fromhex(record["key"])


class GuestServer(socketserver.ForkingMixIn, socketserver.TCPServer):
    address_family = socket.AF_VSOCK

    def verify_request(self, request, address):
        return address[0] == socket.VMADDR_CID_HOST


def child_environment(dev, template, secrets, ssh):
    runtime = f"/run/user/{dev.pw_uid}"
    identity = dict(USER=dev.pw_name, LOGNAME=dev.pw_name, HOME=dev.pw_dir,
                    SHELL=dev.pw_shell, XDG_RUNTIME_DIR=runtime)
    raw = subprocess.check_output([template], cwd=dev.pw_dir, env=identity)
    env = {os.fsdecode(k): os.fsdecode(v) for k, v in secrets.items()}
    env.update(os.fsdecode(item).split("=", 1) for item in raw.split(b"\0") if item)
    env.update(identity)
    env.pop("CREDENTIALS_DIRECTORY", None)
    env.pop("SSH_AUTH_SOCK", None)
    if ssh:
        env["SSH_AUTH_SOCK"] = runtime + "/nixarchy-ssh-agent.sock"
    return env


def guest(template, secret_reader, forwarding_reader):
    key = read_key(Path(os.environ["CREDENTIALS_DIRECTORY"], "commands.json"))
    forwarding = Path("/run/nixarchy-private/launch/forwarding.json")
    read_forwarding = runpy.run_path(forwarding_reader)["read_record"]
    try:
        lanes = read_forwarding(forwarding)["ports"]
    except FileNotFoundError:
        lanes = {}

    dev = pwd.getpwnam("dev")
    if dev.pw_uid == 0:
        raise ValueError("invalid dev UID")
    os.initgroups(dev.pw_name, dev.pw_gid)
    os.setgid(dev.pw_gid)
    os.setuid(dev.pw_uid)
    secrets = runpy.run_path(secret_reader)["read_secrets"]()
    env = child_environment(dev, template, secrets, "ssh" in lanes)

    def serve(sock, address, server):
        try:
            handle(sock, key, time.monotonic() + 30, dev_uid=dev.pw_uid, env=env)
        except (OSError, ValueError):
            pass  # An incomplete or invalid request only closes this connection.

    with GuestServer((socket.VMADDR_CID_ANY, 7001), serve) as server:
        server.serve_forever()


if __name__ == "__main__":
    try:
        guest(*sys.argv[1:])
    except (OSError, ValueError, KeyError, subprocess.SubprocessError):
        sys.exit("nixarchy-vm: guest command service setup failed")
