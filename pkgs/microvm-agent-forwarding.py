"""Per-launch host bridge for MicroVM signing-agent forwarding."""

import asyncio
import hmac
import os
import secrets
import socket
import stat
import subprocess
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
