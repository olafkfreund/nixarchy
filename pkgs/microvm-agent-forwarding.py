"""Per-launch host and guest bridges for MicroVM signing-agent forwarding."""

import array
import asyncio
import fcntl
import hmac
import json
import os
import re
import secrets
import signal
import shutil
import socket
import stat
import subprocess
import sys
import struct
import tempfile
import time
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
            if lane not in ("ssh", "gpg"):
                raise ValueError("unknown forwarding lane")
            try:
                if lane == "ssh":
                    path = os.environ.get("SSH_AUTH_SOCK")
                else:
                    path = subprocess.check_output(
                        ["gpgconf", "--list-dirs", "agent-extra-socket"], timeout=5
                    ).removesuffix(b"\n")
                if not path:
                    raise ValueError(f"{lane} requires an agent socket path")
                pins[lane] = stack.enter_context(pin_endpoint(path))
            except (OSError, ValueError, subprocess.SubprocessError) as error:
                # A clone forwards both by default (#2369): the error says which.
                error.add_note(f"lane:{lane}")
                raise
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


async def serve_stream(client, fd, expected, deadline, ready=None, enabled=None):
    loop = asyncio.get_running_loop()
    try:
        async with asyncio.timeout_at(deadline):
            frame = bytearray()
            readiness = expected.replace(b"NXAF1 ", b"NXREADY1 ", 1)
            target = expected
            while len(frame) < len(target):
                chunk = await loop.sock_recv(client, len(target) - len(frame))
                if not chunk:
                    return
                frame.extend(chunk)
                if ready and frame.startswith(b"NXR"):
                    target = readiness
            if target is readiness and loop.time() < deadline and hmac.compare_digest(frame, readiness):
                ready()
                return
            if loop.time() >= deadline or not hmac.compare_digest(frame, expected) or (enabled and not enabled()):
                return
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as agent:
            agent.setblocking(False)
            await loop.sock_connect(agent, pinned_address(fd))
            async with asyncio.TaskGroup() as pumps:
                pumps.create_task(relay(client, agent))
                pumps.create_task(relay(agent, client))
    except* OSError:
        pass  # A timeout, closed peer or unavailable pin ends just this stream.


async def serve_lane(listener, cid, fd, expected, ready=None, enabled=None):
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
            task = streams.create_task(serve_stream(client, fd, expected, loop.time() + AUTH_TIMEOUT,
                                                    ready, enabled))
            clients.add(task)
            # Also closes a socket whose task was cancelled before first scheduling.
            task.add_done_callback(lambda done, sock=client: sock.close())
            task.add_done_callback(clients.discard)


@asynccontextmanager
async def host_bridge(cid, pins, ready=None, enabled=None):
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
                group.create_task(serve_lane(listener, cid, pins[lane], auth_frame(lane, secret),
                                             (lambda lane=lane: ready(lane)) if ready else None, enabled))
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


class LaunchError(Exception):
    pass


def require(condition, message):
    if not condition:
        raise LaunchError(message)


def peer(sock):
    pid, uid, _ = struct.unpack("3i", sock.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12))
    require(uid == os.getuid(), "unexpected control socket owner")
    return pid


def owner_address():
    vm = os.stat(".")
    return f"\0nixarchy-vm-{os.getuid()}-{vm.st_dev}-{vm.st_ino}"


def query_owner(command):
    with socket.socket(socket.AF_UNIX) as sock:
        sock.settimeout(5)
        try:
            sock.connect(owner_address())
        except ConnectionRefusedError:
            if command == "stop":
                return 2  # Ordinary runner. Caller holds the launch gate.
            print("[]")
            return 0
        peer(sock)
        sock.sendall(command.encode() + b"\n")
        with sock.makefile("rb") as stream:
            reply = stream.readline(64)
        if command == "stop":
            require(reply == b"revoked\n", "owner did not acknowledge revocation")
        else:
            require(reply in (b'[]\n', b'["ssh"]\n', b'["gpg"]\n', b'["ssh", "gpg"]\n'),
                    "invalid owner status")
            print(reply.decode().strip())
    return 0


def probe_runner(launch):
    runner = Path("current/bin/microvm-run")
    match = re.search(rb'^runtime_args=\$\((/nix/store/[\w-]+/bin/nixarchy-microvm-args)\)$',
                      runner.read_bytes(), re.M)
    require(match, "runner lacks the private launch export and vsock hook")
    lines = subprocess.check_output([match[1]], timeout=5,
                                    env={**os.environ, "NIXARCHY_VM_LAUNCH_DIR": launch}).splitlines()
    cid = lines and re.fullmatch(rb"-device vhost-vsock-pci,guest-cid=([0-9]+)", lines[0])
    require(cid and lines[1:] == [
        f"-fsdev local,id=launch,path={launch},security_model=none,readonly=on".encode(),
        b"-device virtio-9p-pci,fsdev=launch,mount_tag=nixarchy-launch"],
        "runner lacks the private launch export or vsock device")
    try:
        os.close(os.open("/dev/vhost-vsock", os.O_RDWR | os.O_CLOEXEC))
    except OSError:
        raise LaunchError("cannot open /dev/vhost-vsock") from None
    return int(cid[1])


def verify_lock(fd):
    info = os.fstat(fd)
    require(stat.S_ISREG(info.st_mode) and info.st_uid == os.getuid() and info.st_nlink == 1
            and not info.st_mode & 0o022
            and os.path.samestat(info, os.lstat(".lock")), "invalid VM lock")
    fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)


@contextmanager
def receive_pins(sock, lanes):
    fds = array.array("i")
    label, ancillary, flags, _ = sock.recvmsg(64, socket.CMSG_SPACE(3 * fds.itemsize),
                                              socket.MSG_CMSG_CLOEXEC)
    with ExitStack() as stack:
        for level, kind, data in ancillary:
            if (level, kind) == (socket.SOL_SOCKET, socket.SCM_RIGHTS):
                fds.frombytes(data)
        for fd in fds:
            stack.callback(os.close, fd)
        require(len(ancillary) == 1 and not flags & (socket.MSG_TRUNC | socket.MSG_CTRUNC)
                and label == (",".join(lanes).encode() or b"lock") and len(fds) == 1 + len(lanes),
                "invalid descriptor handoff")
        verify_lock(fds[0])
        pins = dict(zip(lanes, fds[1:]))
        for fd in pins.values():
            info = os.fstat(fd)
            require(stat.S_ISSOCK(info.st_mode) and info.st_uid == os.getuid()
                    and fcntl.fcntl(fd, fcntl.F_GETFL) & os.O_PATH, "invalid handed-off endpoint")
        yield fds[0], pins


async def supervise(cli, lanes, pins, channel, deadline, snapshot):
    loop = asyncio.get_running_loop()
    stopping = asyncio.Event()
    terminate_requested = asyncio.Event()
    revoked = asyncio.Event()
    ready = set()
    runner = None
    requested_stop = False
    committed = False
    clients = set()

    launch_lock = Path("../.locks", Path.cwd().name + ".launch")
    generation = Path(".generation")

    def update_route(expected, replacement):
        with launch_lock.open("rb") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            if generation.read_bytes() != expected:
                return False
            generation.write_bytes(replacement)
            return True

    async def request(reader, writer):
        nonlocal requested_stop
        try:
            peer(writer.get_extra_info("socket"))
            async with asyncio.timeout(3):
                command = await reader.readline()
            if command == b"list\n":
                active = (committed and runner.poll() is None and not stopping.is_set()
                          and not revoked.is_set())
                writer.write(json.dumps(lanes if active else []).encode() + b"\n")
            elif command == b"command " + launch.encode() + b"\n":
                if runner is None or runner.poll() is not None or stopping.is_set() or revoked.is_set():
                    writer.write(b"ended\n")
                else:
                    writer.write(b"ready\n" if committed else b"wait!\n")
            elif command == b"stop\n":
                requested_stop = True
                stopping.set()
                await revoked.wait()
                writer.write(b"revoked\n")
            await writer.drain()
        except (OSError, ValueError, LaunchError):
            pass
        finally:
            writer.close()

    def accept(reader, writer):
        task = asyncio.create_task(request(reader, writer))
        clients.add(task)
        task.add_done_callback(clients.discard)

    def signal_stop():
        terminate_requested.set()
        stopping.set()

    for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        loop.add_signal_handler(sig, signal_stop)
    async with await asyncio.start_unix_server(accept, owner_address(), limit=64):
        with tempfile.TemporaryDirectory(prefix=".launch-", dir=".") as directory:
            launch = Path(directory).name
            route = None
            clone = is_clone()
            if clone:
                private_write(Path(directory, "clone.json"), json.dumps(json.loads(Path("clone-launch.json").read_text())))
                # The ai-mirror listener's per-launch token: the guest reads it from
                # the launch data, `nixarchy vm mcp-connect` from the VM directory.
                token = secrets.token_hex(32) + "\n"
                private_write(Path(directory, "mcp-token"), token)
                Path("mcp-token").unlink(missing_ok=True)
                private_write(Path("mcp-token"), token)

            async def revoke_commands():
                nonlocal route
                if route is not None:
                    await asyncio.to_thread(update_route, route, b"stopped\n")
                    Path(directory, "commands.json").unlink(missing_ok=True)
                    route = None

            try:
                cid = probe_runner(launch)
                async with host_bridge(cid, pins, ready.add,
                                       lambda: committed and not stopping.is_set()
                                       and runner.poll() is None) as record:
                    if lanes:
                        with open(Path(directory, "forwarding.json"), "x") as out:
                            json.dump(record, out)
                    capable = Path("current/share/microvm/system/etc/systemd/system/nixarchy-commands.service").is_file()
                    if capable:
                        with open(Path(directory, "commands.json"), "x", opener=lambda path, flags:
                                  os.open(path, flags, 0o600)) as out:
                            json.dump({"key": secrets.token_hex(32)}, out)
                        instance = Path("instance")
                        route = json.dumps([launch, cid, instance.read_text() if instance.exists() else None]).encode()
                        require(update_route(b"", route), "command launch revoked before startup")
                    runner = subprocess.Popen([cli, "_forward-runner", Path.cwd().name, launch,
                                               str(snapshot.fileno())], pass_fds=(9, snapshot.fileno()))
                    offered = False
                    if channel:
                        channel.setblocking(False)
                        channel.sendall(b"owned")
                    else:
                        os.close(6)
                    while runner.poll() is None and not stopping.is_set():
                        if not committed:
                            require(time.monotonic() < deadline, "guest agent readiness timed out")
                            if channel:
                                try:
                                    data = channel.recv(16)
                                except BlockingIOError:
                                    data = None
                                if data is not None:
                                    require(offered and data == b"commit", "invoker left during startup")
                                    committed = True
                                    channel.sendall(b"active")
                            if ready == set(lanes) and not offered and (
                                    not clone or Path(directory, "seeded").exists()):
                                offered = True
                                if channel:
                                    channel.sendall(b"ready")
                                else:
                                    committed = True
                        await asyncio.sleep(.03)
                await revoke_commands()
                revoked.set()
                if requested_stop and committed:
                    # The CLI owns the power-off deadline after revocation. Keep
                    # reaping the runner and answering retries if it stays alive.
                    while runner.poll() is None and not terminate_requested.is_set():
                        await asyncio.sleep(.1)
                try:
                    failure = Path(directory, "launch-error").read_text()
                except FileNotFoundError:
                    failure = "runner stopped before guest agent readiness"
                require(committed, failure)
                return runner.returncode if runner.returncode is not None else 1
            finally:
                try:
                    await revoke_commands()
                finally:
                    revoked.set()
                    if (runner and runner.poll() is None
                            and (terminate_requested.is_set() or not requested_stop or not committed)):
                        runner.terminate()
                        await asyncio.to_thread(runner.wait)
                    if clients:
                        await asyncio.gather(*clients)


def is_clone():
    """A nixarchy-clone launch, with the record the CLI's clone_prepare wrote (#2369)."""
    try:
        return Path("template").read_text().strip() == "nixarchy-clone" and Path("clone-launch.json").is_file()
    except OSError:
        return False


# Whether this process holds the runner lock on fd 9, so a clone's token is
# its to remove (#2369). The detach parent hands the lock to its
# unit's `receive` process, which holds it from its dup2 on.
holds_lock = False


def clone_cleanup():
    try:
        if holds_lock and Path("template").read_text().strip() == "nixarchy-clone":
            Path("mcp-token").unlink(missing_ok=True)
    except OSError:
        pass


def private_write(path, data):
    with open(path, "x", opener=lambda name, flags: os.open(name, flags | os.O_NOFOLLOW, 0o600)) as out:
        out.write(data)


def remaining(deadline):
    left = deadline - time.monotonic()
    require(left > 0, "forwarding handoff timed out")
    return left


def write_detach_timing():
    timing = os.environ.pop("NIXARCHY_VM_FORWARD_TIMING", "")
    if not timing:
        return
    temporary = None
    try:
        t0, t1, source = timing.split(":")
        t0, t1, t2 = int(t0), int(t1), time.time_ns()
        with tempfile.NamedTemporaryFile(mode="w", dir=".", prefix=".timing.", delete=False) as file:
            temporary = Path(file.name)
            json.dump({"build_ms": (t1 - t0) // 1_000_000, "start_ms": (t2 - t1) // 1_000_000,
                       "source": source, "at": t2 // 1_000_000_000}, file)
        temporary.replace("timing")
    except (OSError, ValueError):
        if temporary is not None:
            try:
                temporary.unlink(missing_ok=True)
            except OSError:
                pass


def detach(cli, lanes, pins, deadline):
    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    info = runtime.lstat()
    require(stat.S_ISDIR(info.st_mode) and info.st_uid == os.getuid()
            and stat.S_IMODE(info.st_mode) == 0o700, "expected private XDG_RUNTIME_DIR")
    name = Path.cwd().name
    with tempfile.TemporaryDirectory(dir=runtime, prefix="nxaf-") as tmp, socket.socket(
        socket.AF_UNIX, socket.SOCK_SEQPACKET
    ) as listener:
        path = str(Path(tmp, "handoff"))
        listener.bind(path)
        listener.listen(1)
        Path("console.sock").unlink(missing_ok=True)
        subprocess.run(["systemd-run", "--user", "--collect", "--quiet",
                        f"--unit=nixarchy-vm-{name}", f"--working-directory={Path.cwd()}",
                        f"--setenv=XDG_STATE_HOME={Path.cwd().parents[2]}",
                        # Where the clone's login copy finds this host's setting (#2377).
                        *(f"--setenv={key}={os.environ[key]}" for key in ("XDG_CONFIG_HOME",) if key in os.environ),
                        "--",
                        shutil.which("dtach"), "-N", "console.sock", "-z",
                        sys.executable, "-I", __file__, "receive", cli, path, str(os.getpid()),
                        str(deadline), *lanes], timeout=remaining(deadline), check=True)
        listener.settimeout(remaining(deadline))
        conn, _ = listener.accept()
        with conn:
            pid = peer(conn)
            unit = subprocess.check_output(["systemctl", "--user", "show", f"nixarchy-vm-{name}",
                                            "-p", "ControlGroup", "--value"], timeout=remaining(deadline))
            require(unit.strip().startswith(b"/") and b"0::" + unit.strip() in
                    Path(f"/proc/{pid}/cgroup").read_bytes().splitlines(), "unexpected handoff unit")
            socket.send_fds(conn, [",".join(lanes).encode() or b"lock"], [9, *pins.values()])
            conn.settimeout(remaining(deadline))
            response = conn.recv(128)
            if response.startswith(b"error "):
                raise LaunchError(response[6:].decode("ascii", errors="replace"))
            require(response == b"owned", "detached owner did not start")
            write_detach_timing()
            global holds_lock
            holds_lock = False
            os.close(9)
            os.close(6)
            conn.settimeout(remaining(deadline))
            response = conn.recv(4096)
            if response.startswith(b"error "):
                raise LaunchError(response[6:].decode(errors="replace"))
            require(response == b"ready", "detached guest did not become ready")
            conn.sendall(b"commit")
            conn.settimeout(remaining(deadline))
            require(conn.recv(16) == b"active", "owner did not acknowledge startup")
    print(f"'{name}' is running in the background. 'nixarchy vm console {name}' to attach.")


def host_main(args, snapshot):
    mode, *args = args
    cli, *args = args
    if mode == "receive":
        path, parent, timestamp, *lanes = args
        deadline = float(timestamp)
    else:
        lanes = args
        default_timeout = "120" if lanes else "30"
        deadline = time.monotonic() + int(os.environ.get("NIXARCHY_VM_DETACH_TIMEOUT", default_timeout))
    require(lanes in ([], ["ssh"], ["gpg"], ["ssh", "gpg"]), "invalid forwarding selection")
    if mode == "receive":
        # Reserve 9 before recvmsg so dup2 cannot overwrite a received pin.
        reserve = os.open("/dev/null", os.O_RDONLY)
        os.dup2(reserve, 9)
        if reserve != 9:
            os.close(reserve)
        with socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET) as conn:
            conn.settimeout(remaining(deadline))
            conn.connect(path)
            require(peer(conn) == int(parent), "unexpected handoff sender")
            with receive_pins(conn, lanes) as (lock, pins):
                os.dup2(lock, 9)
                global holds_lock
                holds_lock = True
                try:
                    return asyncio.run(supervise(cli, lanes, pins, conn, deadline, snapshot))
                except LaunchError as error:
                    conn.sendall(f"error {error}".encode()[:4096])
                    raise
                except ExceptionGroup:
                    conn.sendall(b"error vsock listener or forwarding bridge failed")
                    raise
    verify_lock(9)
    with pin_lanes(lanes) as pins:
        if mode == "detach":
            detach(cli, lanes, pins, deadline)
        elif mode == "attached":
            return asyncio.run(supervise(cli, lanes, pins, None, deadline, snapshot))
        else:
            raise LaunchError("unknown launch mode")


if __name__ == "__main__" and sys.argv[1:] != ["guest"]:
    try:
        if sys.argv[1] in ("list", "stop"):
            sys.exit(query_owner(sys.argv[1]))
        with tempfile.TemporaryFile() as snapshot:
            # Attached and detach start with the CLI's runner lock on fd 9.
            holds_lock = sys.argv[1] in ("attached", "detach")
            try:
                sys.exit(host_main(sys.argv[1:], snapshot))
            finally:
                # Before fd 9 closes, so a later launch cannot write its own first.
                clone_cleanup()
                snapshot.seek(0)
                generation = snapshot.read(128).strip()
                if generation:
                    os.close(9)
                    subprocess.run([sys.argv[2], "_forward-finish", Path.cwd().name, generation],
                                   check=True)
    except LaunchError as error:
        sys.exit(f"nixarchy-vm: {error}")
    except ExceptionGroup as errors:
        cause = errors
        while isinstance(cause, ExceptionGroup):
            cause = cause.exceptions[0]
        sys.exit(f"nixarchy-vm: {cause if isinstance(cause, LaunchError) else 'vsock listener or bridge failed'}")
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        lane = next((n[5:] for n in getattr(error, "__notes__", []) if n.startswith("lane:")), None)
        hint = f"; start the {lane} agent, or run with --no-{lane}-agent" if lane else ""
        sys.exit(f"nixarchy-vm: forwarding {sys.argv[1]} failed ({type(error).__name__}){hint}")
