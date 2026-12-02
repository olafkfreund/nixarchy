"""Linux Unix-socket endpoint pinning for MicroVM forwarding."""

import os
import socket
import stat
from contextlib import contextmanager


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


@contextmanager
def connect_endpoint(fd):
    """Open one connection while the caller holds the pin."""
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection:
        connection.connect(f"/proc/self/fd/{fd}")
        yield connection
