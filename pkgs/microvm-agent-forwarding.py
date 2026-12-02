"""Per-launch host and guest bridges for MicroVM signing-agent forwarding."""

import asyncio
import hmac
import json
import os
import re
import secrets
import signal
import socket
import stat
import subprocess
import sys
from pathlib import Path
from contextlib import ExitStack, asynccontextmanager, contextmanager


@contextmanager
def pin_endpoint(path):
    """Hold a validated socket inode for the lifetime of this context."""
    fd = os.open(path, os.O_PATH | os.O_CLOEXEC)
    try:
        info = os.fstat(fd)
        if not stat.S_ISSOCK(info.st_mode):
            raise ValueError("endpoint is not a Unix socket")
        if info.st_uid != os.getuid():
            raise PermissionError("endpoint belongs to another user")
        yield fd
    finally:
        os.close(fd)


def pinned_address(fd):
    return f"/proc/self/fd/{fd}"


@contextmanager
def connect_endpoint(fd):
    """Open one connection while the caller holds the pin."""
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection:
        connection.connect(pinned_address(fd))
        yield connection


@contextmanager
def pin_lanes(lanes):
    """Resolve requested lanes once, in the invoking operator's environment."""
    with ExitStack() as stack:
        pins = {}
        for lane in lanes:
            if lane == "ssh":
                path = os.environ.get("SSH_AUTH_SOCK")
            elif lane == "gpg":
                path = subprocess.check_output(
                    ["gpgconf", "--list-dirs", "agent-extra-socket"], timeout=5
                ).removesuffix(b"\n")
            else:
                raise ValueError("unknown forwarding lane")
            if not path:
                raise ValueError(f"{lane} requires an agent socket path")
            pins[lane] = stack.enter_context(pin_endpoint(path))
        yield pins


def bind_listener():
    with ExitStack() as stack:
        while True:
            listener = stack.enter_context(socket.socket(socket.AF_VSOCK, socket.SOCK_STREAM))
            listener.bind((socket.VMADDR_CID_ANY, socket.VMADDR_PORT_ANY))
            port = listener.getsockname()[1]
            if port != 7000:
                listener.listen()
                listener.setblocking(False)
                # The caller owns the returned listener. Release any reservation of 7000.
                return listener.dup(), port


AUTH_TIMEOUT = 3


def auth_frame(lane, secret):
    return f"NXAF1 {lane} {secret}\n".encode("ascii")


async def relay(source, destination):
    loop = asyncio.get_running_loop()
    while chunk := await loop.sock_recv(source, 65536):
        await loop.sock_sendall(destination, chunk)
        await asyncio.sleep(0)  # Sustained traffic must still yield to cancellation.
    destination.shutdown(socket.SHUT_WR)


async def serve_stream(client, fd, expected, deadline):
    loop = asyncio.get_running_loop()
    try:
        async with asyncio.timeout_at(deadline):
            frame = bytearray()
            while len(frame) < len(expected):
                chunk = await loop.sock_recv(client, len(expected) - len(frame))
                if not chunk:
                    return
                frame.extend(chunk)
            if loop.time() >= deadline or not hmac.compare_digest(frame, expected):
                return
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as agent:
            agent.setblocking(False)
            await loop.sock_connect(agent, pinned_address(fd))
            async with asyncio.TaskGroup() as pumps:
                pumps.create_task(relay(client, agent))
                pumps.create_task(relay(agent, client))
    except* OSError:
        pass  # A timeout, closed peer or unavailable pin ends just this stream.


async def serve_lane(listener, cid, fd, expected):
    loop = asyncio.get_running_loop()
    async with asyncio.TaskGroup() as streams:
        clients = set()
        while True:
            # A busy backlog can make sock_accept complete without yielding to revocation.
            await asyncio.sleep(0)
            client, address = await loop.sock_accept(listener)
            if address[0] != cid or len(clients) >= 64:
                client.close()
                continue
            task = streams.create_task(serve_stream(client, fd, expected, loop.time() + AUTH_TIMEOUT))
            clients.add(task)
            # Also closes a socket whose task was cancelled before first scheduling.
            task.add_done_callback(lambda done, sock=client: sock.close())
            task.add_done_callback(clients.discard)


@asynccontextmanager
async def host_bridge(cid, pins):
    """Yield private record data after all listeners bind. Caller holds pins until exit."""
    if not 3 <= cid < 0xffffffff or set(pins) - {"ssh", "gpg"}:
        raise ValueError("invalid forwarding route")
    secret = secrets.token_hex(32)
    ports = {}
    with ExitStack() as sockets:
        listeners = {}
        for lane in pins:
            listener, ports[lane] = bind_listener()
            listeners[lane] = sockets.enter_context(listener)
        async with asyncio.TaskGroup() as group:
            tasks = [
                group.create_task(serve_lane(listener, cid, pins[lane], auth_frame(lane, secret)))
                for lane, listener in listeners.items()
            ]
            try:
                yield {"ports": ports, "secret": secret}
            finally:
                for task in tasks:
                    task.cancel()


def read_record(path):
    def unique(pairs):
        result = dict(pairs)
        if len(result) != len(pairs):
            raise ValueError("duplicate field")
        return result

    with path.open("rb") as source:
        data = source.read(4097)
    if len(data) > 4096:
        raise ValueError("oversized forwarding record")
    record = json.loads(data, object_pairs_hook=unique)
    if not isinstance(record, dict) or record.keys() != {"ports", "secret"}:
        raise ValueError("invalid forwarding record")
    ports, secret = record["ports"], record["secret"]
    if not isinstance(secret, str) or not re.fullmatch("[0-9a-f]{64}", secret):
        raise ValueError("invalid forwarding credential")
    if not isinstance(ports, dict) or not ports or ports.keys() - {"ssh", "gpg"}:
        raise ValueError("invalid forwarding lanes")
    if any(type(p) is not int or not 0 < p < 0xffffffff or p == 7000 for p in ports.values()):
        raise ValueError("invalid forwarding port")
    if len(set(ports.values())) != len(ports):
        raise ValueError("duplicate forwarding port")
    return record


@asynccontextmanager
async def host_connection(port):
    with socket.socket(socket.AF_VSOCK, socket.SOCK_STREAM) as sock:
        sock.setblocking(False)
        async with asyncio.timeout(AUTH_TIMEOUT):
            await asyncio.get_running_loop().sock_connect(sock, (socket.VMADDR_CID_HOST, port))
        yield sock


async def guest_stream(client, port, frame):
    try:
        async with host_connection(port) as host:
            await asyncio.get_running_loop().sock_sendall(host, frame)
            async with asyncio.TaskGroup() as pumps:
                pumps.create_task(relay(client, host))
                pumps.create_task(relay(host, client))
    except* OSError:
        pass


async def guest_lane(listener, port, frame):
    loop = asyncio.get_running_loop()
    async with asyncio.TaskGroup() as group:
        clients = set()
        while True:
            await asyncio.sleep(0)
            client, _ = await loop.sock_accept(listener)
            if len(clients) >= 64:
                client.close()
                continue
            task = group.create_task(guest_stream(client, port, frame))
            clients.add(task)
            task.add_done_callback(lambda done, sock=client: sock.close())
            task.add_done_callback(clients.discard)


def guest_gpg_path():
    subprocess.run(["gpgconf", "--create-socketdir"], check=True, timeout=5)
    path = subprocess.check_output(["gpgconf", "--list-dirs", "agent-socket"], timeout=5)
    return Path(os.fsdecode(path.removesuffix(b"\n")))


async def guest_bridge(record_path, runtime, ready, stop):
    record = read_record(record_path)
    ports, secret = record["ports"], record["secret"]
    with ExitStack() as stack:
        listeners = {}
        for lane in ports:
            path = runtime / "nixarchy-ssh-agent.sock" if lane == "ssh" else guest_gpg_path()
            listener = stack.enter_context(socket.socket(socket.AF_UNIX, socket.SOCK_STREAM))
            listener.bind(os.fspath(path))
            stack.callback(path.unlink, missing_ok=True)
            path.chmod(0o600)
            listener.listen()
            listener.setblocking(False)
            listeners[lane] = listener

        if "gpg" in ports:
            # The user manager starts after READY and reads these runtime masks first.
            masks = runtime / "systemd/user.control"
            masks.mkdir(parents=True, exist_ok=True)
            for unit in ("gpg-agent.service", "gpg-agent.socket", "gpg-agent-ssh.socket",
                         "gpg-agent-extra.socket", "gpg-agent-browser.socket"):
                mask = masks / unit
                mask.symlink_to("/dev/null")
                stack.callback(mask.unlink, missing_ok=True)

        async with asyncio.TaskGroup() as group:
            tasks = [group.create_task(guest_lane(listeners[lane], port, auth_frame(lane, secret)))
                     for lane, port in ports.items()]
            for lane, port in ports.items():
                async with host_connection(port) as host:
                    await asyncio.get_running_loop().sock_sendall(
                        host, f"NXREADY1 {lane} {secret}\n".encode("ascii")
                    )
            ready()
            await stop.wait()
            for task in tasks:
                task.cancel()


async def guest_main():
    def notify():
        address = os.environ["NOTIFY_SOCKET"]
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as sock:
            sock.sendto(b"READY=1", address.replace("@", "\0", 1) if address.startswith("@") else address)

    stop = asyncio.Event()
    asyncio.get_running_loop().add_signal_handler(signal.SIGTERM, stop.set)
    await guest_bridge(Path(os.environ["CREDENTIALS_DIRECTORY"]) / "forwarding.json",
                       Path(os.environ["XDG_RUNTIME_DIR"]), notify, stop)


if __name__ == "__main__" and sys.argv[1:] == ["guest"]:
    try:
        asyncio.run(guest_main())
    except Exception:
        sys.exit("guest agent forwarding failed")
