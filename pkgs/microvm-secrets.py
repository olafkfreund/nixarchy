"""Caller-owned MicroVM configuration transaction. All paths below state use dir_fds."""

import errno
import fcntl
import json
import os
import re
import secrets
import shutil
import signal
import stat
import subprocess
import sys
import time
from contextlib import ExitStack, contextmanager, suppress
from pathlib import Path

DIRECTORY = os.O_DIRECTORY | os.O_NOFOLLOW | os.O_RDONLY
NAME = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
UID = os.getuid()


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


class Cancelled(ValueError):
    pass


def cancelled(_signum, _frame):
    raise Cancelled("secret operation interrupted")


def opened(stack, name, flags, parent=None):
    fd = os.open(name, flags, 0o600, dir_fd=parent)
    stack.callback(os.close, fd)
    return fd


def state_directory(stack, path):
    parts = Path(path).parts
    require(parts and parts[0] == "/" and ".." not in parts, "invalid state path")
    fd = opened(stack, "/", DIRECTORY)
    for part in parts[1:]:
        fd = opened(stack, part, DIRECTORY, fd)
        info = os.fstat(fd)
        # A sticky temporary root protects a trusted owner's child from replacement.
        require(info.st_uid in (0, UID) and
                (not info.st_mode & 0o022 or info.st_mode & stat.S_ISVTX),
                "unsafe state ancestor")
    check_directory(fd)
    return fd


def unmapped_process_root(info):
    # A user namespace can expose its fixed process root with an overflow owner.
    overflow = int(Path("/proc/sys/kernel/overflowuid").read_text())
    if info.st_uid != overflow or info.st_mode & 0o022:
        return False
    uid_map = Path("/proc/self/uid_map").read_text().splitlines()
    return bool(uid_map) and all(not start <= overflow < start + count
                                 for start, _, count in (map(int, line.split()) for line in uid_map))


def verify_export_path(path):
    # virtiofsd reopens the root after namespace setup. A second UID must
    # not be able to replace any component between this check and that open.
    with ExitStack() as stack:
        fd = opened(stack, "/", DIRECTORY)
        for index, part in enumerate(Path(path).parts[1:]):
            parent = os.fstat(fd)
            trusted_owner = parent.st_uid in (0, UID) or (index == 0 and unmapped_process_root(parent))
            require(trusted_owner and
                    (not parent.st_mode & 0o022 or parent.st_mode & stat.S_ISVTX),
                    "substitutable share ancestor")
            fd = opened(stack, part, os.O_PATH | os.O_DIRECTORY | os.O_NOFOLLOW, fd)
            if parent.st_mode & 0o022:
                require(os.fstat(fd).st_uid in (0, UID), "substitutable share directory")
        require(os.path.samestat(os.fstat(fd), os.fstat(8)), "share identity changed")


def check_directory(fd, private=False):
    info = os.fstat(fd)
    require(info.st_uid == UID and
            (stat.S_IMODE(info.st_mode) == 0o700 if private else not info.st_mode & 0o022),
            "unsafe directory ownership or mode")


def directory(stack, parent, name, create=False):
    if create:
        try:
            os.mkdir(name, 0o700, dir_fd=parent)
        except FileExistsError:
            pass
    fd = opened(stack, name, DIRECTORY, parent)
    check_directory(fd, private=True)
    return fd


def still_named(parent, name, fd):
    require(os.path.samestat(os.stat(name, dir_fd=parent, follow_symlinks=False), os.fstat(fd)),
            "selected directory or file changed")


def regular(info, private=True):
    require(stat.S_ISREG(info.st_mode) and info.st_nlink == 1 and info.st_uid == UID and
            (stat.S_IMODE(info.st_mode) == 0o600 if private else not info.st_mode & 0o022),
            "unsafe file type, ownership or mode")


def names(storage):
    entries = sorted(os.listdir(storage))
    for entry in entries:
        require(NAME.fullmatch(entry), "unexpected secret directory entry")
        regular(os.stat(entry, dir_fd=storage, follow_symlinks=False))
    return entries


# Fixed host namespace. The unprivileged fixture supplies its own synthetic root.
HOST_ROOT = "/"
HOST_UID = 0
POLICY = "/etc/nixarchy/microvm-secret-providers.json"
CLONE_KEYRING = "/etc/nixarchy/microvm-clone-keyring.json"
KEYRING_PASSWORD = "KEYRING_PASSWORD"
PATH_FD = os.O_PATH | os.O_NOFOLLOW


def parts(path):
    require(isinstance(path, str) and path.startswith("/"), "expected absolute path")
    result = path[1:].split("/")
    require(all(p not in ("", ".", "..") and not any(c in p for c in "*?[]\0")
                for p in result), "expected literal path")
    return result


def check_host_dir(fd, store=False):
    info = os.fstat(fd)
    require(stat.S_ISDIR(info.st_mode) and info.st_uid == HOST_UID and
            (not info.st_mode & 0o022 or (store and info.st_mode & stat.S_ISVTX)),
            "unsafe provider directory")


def host_dir(stack, parent, part, store=False):
    fd = opened(stack, part, PATH_FD | os.O_DIRECTORY, parent)
    check_host_dir(fd, store)
    return fd


def host_parent(stack, components):
    fd = opened(stack, HOST_ROOT, PATH_FD | os.O_DIRECTORY)
    for i, part in enumerate(components):
        fd = host_dir(stack, fd, part, store=components[:i + 1] == ["nix", "store"])
    return fd


def host_file(stack, path):
    components = parts(path)
    parent = host_parent(stack, components[:-1])
    fd = opened(stack, components[-1], PATH_FD, parent)
    info = os.fstat(fd)
    require(stat.S_ISREG(info.st_mode) and info.st_uid == HOST_UID and not info.st_mode & 0o022,
            "unsafe provider file")
    return fd


def agenix_file(stack, roots, path):
    requested = parts(path)
    matches = [r for r in map(parts, roots) if requested[:len(r)] == r and len(requested) > len(r)]
    require(matches, "unauthorized agenix path")
    root = max(matches, key=len)
    parent = host_parent(stack, root[:-1])
    alias = opened(stack, root[-1], PATH_FD, parent)
    info = os.fstat(alias)
    if stat.S_ISLNK(info.st_mode):
        require(info.st_uid == HOST_UID, "unsafe generation alias")
        target = os.readlink("", dir_fd=alias)
        generation = parts(target) if target.startswith("/") else root[:-1] + target.split("/")
        require(generation[:-1] == root[:-1] + [root[-1] + ".d"] and
                re.fullmatch(r"[0-9]+", generation[-1]), "unexpected agenix generation")
        fd = host_dir(stack, parent, generation[-2])
        fd = host_dir(stack, fd, generation[-1])
    else:
        check_host_dir(alias)
        fd = alias
    for part in requested[len(root):-1]:
        fd = host_dir(stack, fd, part)
    fd = opened(stack, requested[-1], PATH_FD, fd)
    info = os.fstat(fd)
    require(stat.S_ISREG(info.st_mode) and info.st_nlink == 1, "unsafe agenix file")
    return fd


@contextmanager
def op_source(stack, policy, ref):
    require(re.fullmatch(r"op://[^/$?#\x00-\x1f]+(?:/[^/$?#\x00-\x1f]+){2,3}", ref),
            "invalid field reference")
    grants = policy["opFields"]
    require(isinstance(grants, dict), "invalid field grants")
    selected = os.environ.get("OP_ACCOUNT")
    accounts = [account for account, fields in grants.items()
                if account and isinstance(fields, list) and ref in fields
                and selected in (None, account)]
    require(len(accounts) == 1, "unauthorized or ambiguous field")
    exe = host_file(stack, policy["opExecutable"])
    require(not os.fstat(exe).st_mode & (stat.S_ISUID | stat.S_ISGID),
            "privileged provider executable")
    exe_path = f"/proc/self/fd/{exe}"
    try:
        os.getxattr(exe_path, "security.capability")
    except OSError as error:
        if error.errno not in (errno.ENODATA, errno.ENOTSUP):
            raise
    else:
        raise ValueError("privileged provider executable")
    # Select the granted account explicitly, without ambient service-account or Connect tokens.
    env = {k: os.environ[k] for k in ("HOME", "XDG_CONFIG_HOME", "XDG_RUNTIME_DIR", "OP_SESSION")
           if k in os.environ}
    with subprocess.Popen(["op", "read", "--account", accounts[0], "--no-newline", ref],
                          executable=exe_path, pass_fds=(exe,),
                          stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL, env=env) as proc:
        try:
            yield proc.stdout
            require(proc.wait() == 0, "field read failed")
        finally:
            if proc.poll() is None:
                proc.kill()


@contextmanager
def source(mode, ref=None):
    if mode == "--stdin":
        yield sys.stdin.buffer
        return
    try:
        with ExitStack() as stack:
            policy_fd = host_file(stack, POLICY)
            with open(f"/proc/self/fd/{policy_fd}", "rb") as stream:
                policy = json.load(stream)
            if mode == "--agenix":
                roots = policy["agenixRoots"]
                require(isinstance(roots, list), "invalid agenix roots")
                fd = agenix_file(stack, roots, ref)
                with open(f"/proc/self/fd/{fd}", "rb") as stream:
                    yield stream
            else:
                with op_source(stack, policy, ref) as stream:
                    yield stream
    except (OSError, ValueError, KeyError, TypeError):
        raise ValueError(f"{mode[2:]} import failed") from None


def publish(vm, storage, key, publication_lock, *selection):
    temporary = ".secret-" + secrets.token_hex(16)
    fd = os.open(temporary, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600, dir_fd=vm)
    try:
        with os.fdopen(fd, "wb") as output:
            with source(*selection) as stream:
                while chunk := stream.read(65536):
                    require(b"\0" not in chunk, "NUL in input")
                    output.write(chunk)
            identity = os.fstat(fd)
        with publication_lock:
            names(storage)
            require(os.path.samestat(identity, os.stat(temporary, dir_fd=vm, follow_symlinks=False)),
                    "temporary file changed")
            os.replace(temporary, key, src_dir_fd=vm, dst_dir_fd=storage)
    finally:
        try:
            os.unlink(temporary, dir_fd=vm)
        except FileNotFoundError:
            pass


# A cross-boot marker distinguishes an interrupted exporter supervisor from a
# completed one. In the former case even an unexpectedly dropped FD is safe.
EXPORTING = "exporting"
SNAPSHOT = "identity"
EXPORT = "export"


def host_keyring_password():
    """The password file the host names for clones (#2381), or None. Never stops a launch."""
    path = "the host's setting"
    try:
        with ExitStack() as stack:
            try:
                policy = host_file(stack, CLONE_KEYRING)
            except FileNotFoundError:
                return None
            with open(f"/proc/self/fd/{policy}", "rb") as stream:
                setting = json.load(stream)["passwordFile"]
            parts(setting)
            path = setting
            fd = agenix_file(stack, [os.path.dirname(path)], path)
            with open(f"/proc/self/fd/{fd}", "rb") as stream:
                value = stream.read(65537)
        require(value.strip(b"\n") and len(value) <= 65536 and b"\0" not in value, "invalid password file")
        return value
    except Cancelled:
        raise
    except (OSError, ValueError, KeyError, TypeError) as error:
        reason = error.strerror if isinstance(error, OSError) else str(error)
        print(f"nixarchy-vm: no keyring password from {path} ({reason}); the clone's keyring stays locked",
              file=sys.stderr)
        return None


def boot_id():
    return Path("/proc/sys/kernel/random/boot_id").read_bytes().strip()


def snapshot_inode(fd):
    info = os.fstat(fd)
    return f"{info.st_dev}:{info.st_ino}"


def read_marker(control, name):
    try:
        fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=control)
    except FileNotFoundError:
        return None
    with os.fdopen(fd, "rb") as stream:
        regular(os.fstat(fd))
        return stream.read(256)


def clear_marker(control, name):
    with suppress(FileNotFoundError):
        os.unlink(name, dir_fd=control)


def write_marker(control, name, value):
    pending = f".{name}"
    fd = os.open(pending, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600, dir_fd=control)
    try:
        with os.fdopen(fd, "wb") as stream:
            stream.write(value)
        os.replace(pending, name, src_dir_fd=control, dst_dir_fd=control)
    finally:
        clear_marker(control, pending)


def snapshot_generation(control, snap, name):
    marker = read_marker(control, SNAPSHOT)
    if marker is None:
        return None
    prefix = f"{name}:{snapshot_inode(snap)}:".encode()
    require(marker.startswith(prefix) and re.fullmatch(rb"[0-9a-f]{32}", marker[len(prefix):]),
            "snapshot identity changed")
    return marker.decode("ascii").split(":", 1)[1]


def reclaim(stack, root, name, expected=None):
    try:
        control = directory(stack, root, name)
    except FileNotFoundError:
        return
    try:
        snap = directory(stack, control, EXPORT)
    except FileNotFoundError:
        require(not os.listdir(control), "snapshot export is missing")
        still_named(root, name, control)
        os.rmdir(name, dir_fd=root)
        return
    generation = snapshot_generation(control, snap, name)
    if expected is not None and expected != generation:
        return
    try:
        fcntl.flock(snap, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        raise ValueError("snapshot export is busy") from None
    if generation is None:
        require(not os.listdir(snap), "unidentified snapshot contents")
    marker = read_marker(control, EXPORTING)
    if marker is not None:
        # A verified exporter inherited the kernel lock until its last holder exited.
        require(marker == boot_id() + b":verified" or marker.split(b":")[0] != boot_id(),
                "snapshot teardown unverified or busy")
    still_named(root, name, control)
    still_named(control, EXPORT, snap)
    for entry in names(snap):
        os.unlink(entry, dir_fd=snap)
    for key in (EXPORTING, SNAPSHOT):
        clear_marker(control, key)
        clear_marker(control, f".{key}")
    still_named(control, EXPORT, snap)
    os.rmdir(EXPORT, dir_fd=control)
    still_named(root, name, control)
    os.rmdir(name, dir_fd=root)


def export_snapshot(path, identity, executable, *args):
    import ctypes  # The provider helper also loads this file under minimal Python.

    # FD 7 is a new open description of the snapshot. The supervisor keeps
    # an unlocked descriptor to clear the marker only after its last child.
    with ExitStack() as stack:
        export = Path(path)
        require(export.name == EXPORT and export.parent.parent.name == ".snapshots", "invalid snapshot parent")
        state = state_directory(stack, str(export.parent.parent.parent))
        root = directory(stack, state, ".snapshots")
        control = directory(stack, root, export.parent.name)
        snap = directory(stack, control, EXPORT)
        require(snapshot_generation(control, snap, export.parent.name) == identity and
                os.path.samestat(os.fstat(snap), os.fstat(7)), "snapshot identity changed")
        fcntl.flock(7, fcntl.LOCK_EX | fcntl.LOCK_NB)
        libc = ctypes.CDLL(None, use_errno=True)
        require(libc.prctl(36, 1, 0, 0, 0) == 0, "cannot supervise exporter descendants")
        stopping = False

        def stop(_sig, _frame):
            nonlocal stopping
            stopping = True

        signal.signal(signal.SIGTERM, stop)
        signal.signal(signal.SIGINT, stop)
        require(read_marker(control, EXPORTING) is None, "snapshot export already marked")
        write_marker(control, EXPORTING, boot_id())
        try:
            child = subprocess.Popen([executable, *args], pass_fds=(7,))
        except OSError:
            clear_marker(control, EXPORTING)
            raise

        def reap_exporter():
            nonlocal stopping
            # Reap the namespace worker as well if its original parent exits.
            while True:
                try:
                    pid, status = os.waitpid(-1, os.WNOHANG)
                except ChildProcessError:
                    return
                if pid == child.pid:
                    child.returncode = os.waitstatus_to_exitcode(status)
                    stopping = True
                if stopping:
                    children = Path("/proc/thread-self/children").read_text().split()
                    for descendant in children:
                        with suppress(ProcessLookupError):
                            os.kill(int(descendant), signal.SIGKILL)
                if pid == 0:
                    time.sleep(0.05)

        try:
            os.close(7)
            write_marker(control, EXPORTING, boot_id() + b":ready")
            reap_exporter()
        finally:
            stopping = True
            reap_exporter()
            clear_marker(control, EXPORTING)


def snapshot_operation(stack, state, op, name, storage, args, verify):
    root = directory(stack, state, ".snapshots", create=True)
    if op == "leased":
        control = directory(stack, root, name)
        snap = directory(stack, control, EXPORT)
        require(snapshot_generation(control, snap, name) == args[0], "snapshot identity changed")
        boot = boot_id()
        # The daemon can bind its socket before the supervisor closes its lease FD.
        for _ in range(50):
            marker = read_marker(control, EXPORTING)
            if marker == boot + b":ready":
                break
            require(marker == boot, "exporter supervision missing")
            time.sleep(0.1)
        else:
            raise ValueError("exporter supervision did not become ready")
        try:
            fcntl.flock(snap, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            write_marker(control, EXPORTING, boot + b":verified")
            return
        raise ValueError("exporter did not retain snapshot lease")
    reclaim(stack, root, name, expected=args[0] if op == "finish" else None)
    if op != "prepare":
        return
    entries = names(storage) if storage is not None else []
    if args == ("legacy",):
        require(not entries, "runner lacks the secrets export; rebuild the disposable runner")
        verify()
        return
    # Lifecycle metadata stays beside the exported files on ordinary filesystems.
    os.mkdir(name, 0o700, dir_fd=root)
    control = directory(stack, root, name)
    snap = directory(stack, control, EXPORT, create=True)
    generation = f"{snapshot_inode(snap)}:{secrets.token_hex(16)}"
    try:
        write_marker(control, SNAPSHOT, f"{name}:{generation}".encode())
    except OSError:
        reclaim(stack, root, name)
        raise
    try:
        for entry in entries:
            with ExitStack() as files:
                src = opened(files, entry, os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW, storage)
                regular(os.fstat(src))
                dst = opened(files, entry, os.O_WRONLY | os.O_CREAT | os.O_EXCL, snap)
                with os.fdopen(src, "rb", closefd=False) as inp, os.fdopen(dst, "wb", closefd=False) as out:
                    shutil.copyfileobj(inp, out)
                still_named(storage, entry, src)
        # A clone's own import wins. The host's value goes in the snapshot only,
        # so every launch reads the current one.
        if args == ("current", "clone") and KEYRING_PASSWORD not in entries:
            password = host_keyring_password()
            if password is not None:
                with ExitStack() as files:
                    dst = opened(files, KEYRING_PASSWORD, os.O_WRONLY | os.O_CREAT | os.O_EXCL, snap)
                    with os.fdopen(dst, "wb", closefd=False) as out:
                        out.write(password)
        verify()
        still_named(state, ".snapshots", root)
        still_named(root, name, control)
        still_named(control, EXPORT, snap)
        print(generation)
    except BaseException:
        reclaim(stack, root, name, expected=generation)
        raise


def transaction(stack, path, op, name, *args):
    require(re.fullmatch(r"[A-Za-z0-9_-]+", name), "invalid VM name")
    if op == "import":
        require(args and NAME.fullmatch(args[0]) and (args[1:] == ("--stdin",) or
                (len(args) == 3 and args[1] in ("--op", "--agenix"))),
                "expected NAME (--stdin | --op FIELD | --agenix PATH)")
    else:
        require((op in ("list", "clear") and not args) or (op == "remove" and len(args) == 1) or
                (op == "prepare" and args in (("legacy",), ("current",), ("current", "clone"))) or
                (op in ("leased", "finish") and len(args) == 1),
                "invalid operation")

    state = state_directory(stack, path)
    try:
        vm = opened(stack, name, DIRECTORY, state)
        if op == "finish":
            lifetime = opened(stack, ".lock", os.O_RDWR | os.O_NOFOLLOW | os.O_NONBLOCK, vm)
            regular(os.fstat(lifetime), private=False)
            try:
                fcntl.flock(lifetime, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                return  # A surviving runner or the next launch owns cleanup.
    except FileNotFoundError:
        if op == "finish":
            return  # Removal won the race after the runner released its lock.
        raise
    check_directory(vm)
    if op == "remove":
        lifetime = opened(stack, ".lock", os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW | os.O_NONBLOCK, vm)
        regular(os.fstat(lifetime), private=False)
        # flock in the shell locks our open file description and checks the detached unit.
        subprocess.run([args[0], "-c", 'name=$1; dir=$2; lock_stopped_fd "$3"',
                        "bash", name, os.path.join(path, name), str(lifetime)],
                       pass_fds=(lifetime,), check=True)

    if op in ("prepare", "leased"):
        still_named(vm, ".lock", 9)
        regular(os.fstat(9), private=False)
        # The caller must own this open description before entering the config lock.
        fcntl.flock(9, fcntl.LOCK_EX | fcntl.LOCK_NB)

    locks = directory(stack, state, ".config-locks", create=True)
    config_lock = None

    def verify_vm():
        with ExitStack() as check:
            require(os.path.samestat(os.fstat(state_directory(check, path)), os.fstat(state)),
                    "state directory changed")
        still_named(state, ".config-locks", locks)
        check_directory(locks, private=True)
        if config_lock is not None:
            still_named(locks, name, config_lock)
        still_named(state, name, vm)
        check_directory(vm)

    def acquire(scope, filename, mode):
        fd = opened(scope, filename, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW | os.O_NONBLOCK, locks)
        regular(os.fstat(fd))
        fcntl.flock(fd, mode)
        still_named(locks, filename, fd)
        regular(os.fstat(fd))
        return fd

    name_lock = name + ".names"
    if op == "list":
        with ExitStack() as reader:
            acquire(reader, name_lock, fcntl.LOCK_SH)
            verify_vm()
            try:
                storage = directory(reader, vm, "secrets")
            except FileNotFoundError:
                entries = []
            else:
                entries = names(storage)
                still_named(vm, "secrets", storage)
        for entry in entries:
            print(entry)
        return

    config_lock = acquire(stack, name, fcntl.LOCK_EX)
    verify_vm()
    if op == "prepare":
        try:
            staging = opened(stack, "share", DIRECTORY, vm)
        except FileNotFoundError:
            pass  # Legacy VM; the launcher creates staging under the checked VM.
        except NotADirectoryError:
            raise ValueError("refusing redirected staging directory") from None
        else:
            check_directory(staging)
    try:
        storage = directory(stack, vm, "secrets", create=op == "import")
    except FileNotFoundError:
        if op == "import":
            raise
        storage = None

    def verify_storage():
        verify_vm()
        if storage is not None:
            still_named(vm, "secrets", storage)
            check_directory(storage, private=True)

    if op in ("prepare", "leased", "finish", "remove"):
        snapshot_operation(stack, state, op, name, storage, args, verify_storage)
        if op == "prepare":
            return  # Prepare published only after verifying all source descriptors.
        verify_storage()

    @contextmanager
    def publication_lock():
        with ExitStack() as writer:
            acquire(writer, name_lock, fcntl.LOCK_EX)
            verify_storage()
            yield

    if op == "import":
        names(storage)
        publish(vm, storage, args[0], publication_lock(), *args[1:])
    elif op in ("clear", "remove"):
        with publication_lock():
            entries = names(storage) if storage is not None else []
            if op == "remove":
                verify_vm()
                still_named(vm, ".lock", lifetime)
                shutil.rmtree(name, dir_fd=state)
            else:
                for entry in entries:
                    os.unlink(entry, dir_fd=storage)
    elif storage is not None:
        names(storage)


def main():
    os.umask(0o077)
    signal.signal(signal.SIGTERM, cancelled)
    try:
        if sys.argv[1] == "verify-source":
            verify_export_path(sys.argv[2])
            return
        if sys.argv[1] == "export":
            export_snapshot(*sys.argv[2:])
            return
        with ExitStack() as stack:
            transaction(stack, *sys.argv[1:])
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        # An unexpected filename can contain arbitrary bytes. Never echo it.
        message = error.strerror if isinstance(error, OSError) else str(error)
        if isinstance(error, subprocess.CalledProcessError):
            sys.exit(1)
        sys.exit("nixarchy-vm: " + message)


if __name__ == "__main__":
    main()
