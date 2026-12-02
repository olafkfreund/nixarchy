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
from contextlib import ExitStack, contextmanager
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


# Fixed host namespace. The unprivileged fixture supplies its own synthetic root.
HOST_ROOT = "/"
HOST_UID = 0
POLICY = "/etc/nixarchy/microvm-secret-providers.json"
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


def publish(vm, storage, key, verify, *selection):
    temporary = ".secret-" + secrets.token_hex(16)
    fd = os.open(temporary, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600, dir_fd=vm)
    try:
        with os.fdopen(fd, "wb") as output:
            with source(*selection) as stream:
                while chunk := stream.read(65536):
                    require(b"\0" not in chunk, "NUL in input")
                    output.write(chunk)
            identity = os.fstat(fd)
        verify()
        names(storage)
        require(os.path.samestat(identity, os.stat(temporary, dir_fd=vm, follow_symlinks=False)),
                "temporary file changed")
        os.replace(temporary, key, src_dir_fd=vm, dst_dir_fd=storage)
    finally:
        try:
            os.unlink(temporary, dir_fd=vm)
        except FileNotFoundError:
            pass


def transaction(stack, path, op, name, *args):
    require(re.fullmatch(r"[A-Za-z0-9_-]+", name), "invalid VM name")
    if op == "import":
        require(args and NAME.fullmatch(args[0]) and (args[1:] == ("--stdin",) or
                (len(args) == 3 and args[1] in ("--op", "--agenix"))),
                "expected NAME (--stdin | --op FIELD | --agenix PATH)")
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
            publish(vm, storage, args[0], verify_storage, *args[1:])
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


def main():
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


if __name__ == "__main__":
    main()
