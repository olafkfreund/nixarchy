"""Caller-owned MicroVM configuration transaction. All paths below state use dir_fds."""

import fcntl
import os
import re
import secrets
import shutil
import signal
import stat
import subprocess
import sys
from contextlib import ExitStack
from pathlib import Path

DIRECTORY = os.O_DIRECTORY | os.O_NOFOLLOW | os.O_RDONLY
NAME = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
UID = os.getuid()


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def cancelled(_signum, _frame):
    raise ValueError("secret operation interrupted")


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


def publish(vm, storage, key, verify):
    temporary = ".secret-" + secrets.token_hex(16)
    fd = os.open(temporary, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600, dir_fd=vm)
    try:
        with os.fdopen(fd, "wb") as output:
            while chunk := sys.stdin.buffer.read(65536):
                require(b"\0" not in chunk, "NUL in input")
                output.write(chunk)
            output.flush()
            verify()
            names(storage)
            still_named(vm, temporary, fd)
            os.replace(temporary, key, src_dir_fd=vm, dst_dir_fd=storage)
    finally:
        try:
            os.unlink(temporary, dir_fd=vm)
        except FileNotFoundError:
            pass


def transaction(stack, path, op, name, *args):
    require(re.fullmatch(r"[A-Za-z0-9_-]+", name), "invalid VM name")
    if op == "import":
        require(len(args) == 2 and NAME.fullmatch(args[0]) and args[1] == "--stdin",
                "expected a valid variable name and --stdin")
    else:
        require((op in ("list", "clear") and not args) or (op == "remove" and len(args) == 1),
                "invalid operation")

    state = state_directory(stack, path)
    vm = opened(stack, name, DIRECTORY, state)
    check_directory(vm)
    if op == "remove":
        lifetime = opened(stack, ".lock", os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW | os.O_NONBLOCK, vm)
        regular(os.fstat(lifetime), private=False)
        # flock in the shell locks our open file description and checks the detached unit.
        subprocess.run([args[0], "-c", 'name=$1; dir=$2; lock_stopped_fd "$3"',
                        "bash", name, os.path.join(path, name), str(lifetime)],
                       pass_fds=(lifetime,), check=True)

    locks = directory(stack, state, ".config-locks", create=True)
    lock = opened(stack, name, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW | os.O_NONBLOCK, locks)
    regular(os.fstat(lock))
    fcntl.flock(lock, fcntl.LOCK_EX)

    def verify_vm():
        with ExitStack() as check:
            require(os.path.samestat(os.fstat(state_directory(check, path)), os.fstat(state)),
                    "state directory changed")
        still_named(state, ".config-locks", locks)
        still_named(locks, name, lock)
        still_named(state, name, vm)
        check_directory(vm)

    verify_vm()
    try:
        storage = directory(stack, vm, "secrets", create=op == "import")
    except FileNotFoundError:
        storage = None

    if storage is not None:
        def verify_storage():
            verify_vm()
            still_named(vm, "secrets", storage)
            check_directory(storage, private=True)

        entries = names(storage)
        if op == "import":
            publish(vm, storage, args[0], verify_storage)
        elif op == "list":
            for entry in entries:
                print(entry)
        elif op == "clear":
            verify_storage()
            for entry in entries:
                os.unlink(entry, dir_fd=storage)
    if op == "remove":
        verify_vm()
        still_named(vm, ".lock", lifetime)
        shutil.rmtree(name, dir_fd=state)


if __name__ == "__main__":
    os.umask(0o077)
    signal.signal(signal.SIGTERM, cancelled)
    try:
        with ExitStack() as stack:
            transaction(stack, *sys.argv[1:])
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        # An unexpected filename can contain arbitrary bytes. Never echo it.
        message = error.strerror if isinstance(error, OSError) else str(error)
        if isinstance(error, subprocess.CalledProcessError):
            sys.exit(1)
        sys.exit("nixarchy-vm: " + message)
